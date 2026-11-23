import CryptoKit
import Darwin
import Foundation
import MosaicCanvas
import MosaicCore

/// Starts and guards a Task owner that is any MCP-capable CLI the user names.
/// This is the degraded mode: Mosaic mints the conversation id (the CLI never
/// sees it), writes nothing to the CLI's settings (the user registers the
/// `mosaic` server once, see `registrationHint`), validates no session of the
/// CLI and cannot resume it. What it keeps is the same review guarantee as the
/// other blocking providers: the reviewed bytes are hashed by Mosaic and must
/// match what the bridge reported, for this launch's capability only.
@MainActor
final class GenericTaskRuntime {
  enum RuntimeError: Error, LocalizedError {
    case missingDependencies
    case invalidFolder
    case invalidCommand
    case missingExecutable(String)
    case alreadyRunning
    case unconfirmed
    case recoveryUnavailable

    var errorDescription: String? {
      switch self {
      case .missingDependencies: "Node or Plannotator is not installed, or the Mosaic bridge is missing. Nothing was installed."
      case .invalidFolder: "Choose an existing absolute project folder."
      case .invalidCommand: "Enter a command such as `gemini` or `agy {prompt}`: an executable and plain arguments, with {prompt} at most once."
      case let .missingExecutable(name): "`\(name)` was not found on your PATH."
      case .alreadyRunning: "This task conversation already has a running owner. It has not been restarted."
      case .unconfirmed: "The CLI has not confirmed this launch. It has not been replaced."
      case .recoveryUnavailable: "Mosaic cannot resume a generic CLI conversation: it has no validated session. Resume it in the terminal yourself, or start a new Task."
      }
    }
  }

  struct Launch {
    let task: MosaicTask
    let sessionID: UUID
    let directory: String
    let capability: String
    let configurationFile: URL
    let scriptFile: URL
    let planDirectory: URL
    var sessionFile: String?
    var confirmed = false
  }

  /// Largest reviewed text Mosaic will hash.
  static let maxPlanBytes = 2 * 1024 * 1024

  private var launches: [UUID: Launch] = [:]
  private let terminals: TerminalSessionStore
  private let supportDirectory: URL
  private let bridgeURL: URL?
  private let executable: (String) -> String?
  var endpoint: String?
  var browser: String?

  init(
    terminals: TerminalSessionStore, supportDirectory: URL,
    bridgeURL: URL? = Bundle.module.url(forResource: "mcp", withExtension: "mjs", subdirectory: "CodexTask"),
    executable: @escaping (String) -> String? = GenericTaskRuntime.findExecutable
  ) {
    self.terminals = terminals
    self.supportDirectory = supportDirectory
    self.bridgeURL = bridgeURL
    self.executable = executable
  }

  /// What the user registers once in their CLI. Idle (no tools) in any session
  /// Mosaic did not start; the launch file reaches it through the environment.
  var registrationHint: String? {
    bridgeURL.map { "Register once in your CLI as an MCP server named mosaic: command node, arguments \($0.path) --optional-launch. The server must inherit the MOSAIC_TASK_LAUNCH_FILE environment variable." }
  }

  func checkDependencies(directory: String, command: String) throws {
    var isDirectory: ObjCBool = false
    guard !directory.contains("\0"), (directory as NSString).isAbsolutePath,
      FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory), isDirectory.boolValue
    else { throw RuntimeError.invalidFolder }
    guard let parsed = GenericTaskCommand(command) else { throw RuntimeError.invalidCommand }
    guard executable(parsed.executable) != nil else { throw RuntimeError.missingExecutable(parsed.executable) }
    guard let bridgeURL, FileManager.default.fileExists(atPath: bridgeURL.path),
      executable("node") != nil, executable("plannotator") != nil, endpoint != nil, browser != nil
    else { throw RuntimeError.missingDependencies }
  }

  /// Only a fresh launch exists: the id is Mosaic's own and no session of the
  /// CLI is validated, so recovery has nothing safe to resume.
  func start(task: MosaicTask, owner: CanvasNode, recovering: Bool) throws {
    guard !recovering else { throw RuntimeError.recoveryUnavailable }
    guard let configuration = owner.agentConfiguration, configuration.tool == .generic,
      let sessionID = configuration.sessionID, let directory = configuration.workingDirectory,
      let line = configuration.command, let command = GenericTaskCommand(line),
      owner.id == task.sessionTileID, configuration.sessionFile == nil
    else { throw RuntimeError.unconfirmed }
    try checkDependencies(directory: directory, command: line)
    guard !terminals.isRunning(owner.id) else { throw RuntimeError.alreadyRunning }
    guard let endpoint, let browser, let cli = executable(command.executable),
      let node = executable("node"), let plannotator = executable("plannotator")
    else { throw RuntimeError.missingDependencies }
    let descriptor = TaskProviderDescriptor.generic(command)
    let launchDirectory = supportDirectory.appendingPathComponent("TaskLaunches")
    let planDirectory = supportDirectory.appendingPathComponent("GenericTaskPlans/" + UUID().uuidString.lowercased())
    for directory in [launchDirectory, planDirectory] {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700])
    }
    let configurationFile = launchDirectory.appendingPathComponent(UUID().uuidString + ".json")
    let capability = UUID().uuidString + UUID().uuidString
    let id = sessionID.uuidString.lowercased()
    let payload: [String: Any] = [
      "provider": "generic", "taskID": task.id.uuidString, "capability": capability, "socketPath": endpoint,
      "browser": browser, "workingDirectory": directory, "planDirectory": planDirectory.path,
      "plannotator": plannotator, "sessionID": id, "sessionFile": NSNull(),
    ]
    try JSONSerialization.data(withJSONObject: payload).write(to: configurationFile, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configurationFile.path)
    let quote = { (value: String) in AgentLaunch.shellQuoted(value)! }
    let words = [quote(cli)] + descriptor.words(
      recovering: false,
      values: .init(sessionID: id, prompt: Self.initialInstruction(task: task)), quote: quote)
    let binaryDirectories = [cli, node, plannotator].map { URL(fileURLWithPath: $0).deletingLastPathComponent().path }
    // The typed command stays short (PTY canonical input is bounded); the long
    // prompt lives in a private script. A review blocks until the reviewer decides.
    let script = "#!/bin/sh\n"
      + "PATH=" + quote(binaryDirectories.joined(separator: ":")) + ":\"$PATH\"; export PATH\n"
      + "MOSAIC_TASK_LAUNCH_FILE=" + quote(configurationFile.path) + "; export MOSAIC_TASK_LAUNCH_FILE\n"
      + descriptor.launchEnvironmentPairs.map { $0.0 + "=" + $0.1 + "; export " + $0.0 + "\n" }.joined()
      + "exec " + words.joined(separator: " ") + "\n"
    let scriptFile = launchDirectory.appendingPathComponent(UUID().uuidString + ".sh")
    try Data(script.utf8).write(to: scriptFile, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptFile.path)
    launches[task.id] = Launch(
      task: task, sessionID: sessionID, directory: directory, capability: capability,
      configurationFile: configurationFile, scriptFile: scriptFile, planDirectory: planDirectory)
    _ = terminals.startOrReuse(
      for: owner.id, workingDirectory: directory, startupCommand: "exec /bin/sh " + quote(scriptFile.path))
  }

  /// Accepts the bridge's confirmation of this launch's own minted id. There is
  /// no session file to find, so the placeholder it returns only ties a review
  /// to this launch; it is not a path and is never read.
  func bind(task: MosaicTask, capability: String, sessionID: UUID) throws -> String {
    guard var launch = launches[task.id], launch.task == task, launch.capability == capability,
      terminals.isRunning(task.sessionTileID), launch.sessionID == sessionID
    else { throw RuntimeError.unconfirmed }
    let placeholder = Self.sessionPlaceholder(taskID: task.id)
    if let file = launch.sessionFile, file != placeholder { throw RuntimeError.unconfirmed }
    launch.sessionFile = placeholder
    launch.confirmed = true
    launches[task.id] = launch
    return placeholder
  }

  static func sessionPlaceholder(taskID: UUID) -> String { "mosaic-minted:" + taskID.uuidString.lowercased() }

  func requireBound(task: MosaicTask, owner: CanvasNode?, capability: String?) throws {
    guard let launch = launches[task.id], launch.task == task, launch.confirmed,
      launch.capability == capability, terminals.isRunning(task.sessionTileID),
      owner?.id == task.sessionTileID, let configuration = owner?.agentConfiguration,
      configuration.tool == .generic, configuration.sessionID == launch.sessionID,
      configuration.workingDirectory == launch.directory, configuration.sessionFile == launch.sessionFile
    else { throw RuntimeError.unconfirmed }
  }

  func requireActive(task: MosaicTask, owner: CanvasNode?) throws {
    guard let launch = launches[task.id] else { throw RuntimeError.unconfirmed }
    try requireBound(task: task, owner: owner, capability: launch.capability)
  }

  /// Approval evidence: Mosaic hashes the exact bytes of the file the page
  /// showed and compares them with the hash the bridge took when it opened it.
  func requireReviewDelivery(
    task: MosaicTask, owner: CanvasNode?, capability: String?, delivery: CodexReviewDelivery
  ) throws -> TaskReviewReceipt {
    try requireBound(task: task, owner: owner, capability: capability)
    let handoff = delivery.handoff
    guard let launch = launches[task.id], handoff.taskID == task.id, handoff.sessionID == launch.sessionID,
      handoff.sessionFile == launch.sessionFile, handoff.workingDirectory == launch.directory,
      delivery.decision != .staleApproval, handoff.receiptEntryID == "sha256:" + delivery.sha256,
      delivery.sha256.count == 64, delivery.sha256.allSatisfy({ $0.isHexDigit && !$0.isUppercase })
    else { throw RuntimeError.unconfirmed }
    guard let plan = Self.canonical(delivery.planPath), let root = Self.canonical(launch.planDirectory.path),
      plan.hasPrefix(root + "/"),
      let data = FileManager.default.contents(atPath: plan), !data.isEmpty, data.count <= Self.maxPlanBytes,
      let text = String(data: data, encoding: .utf8),
      !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == delivery.sha256
    else { throw TaskReviewReceiptError.unconfirmed }
    return TaskReviewReceipt(
      handoff: handoff, decision: delivery.decision, path: plan, sha256: delivery.sha256,
      reviewedText: text, feedback: delivery.feedback)
  }

  func removeLaunchFiles() {
    for launch in launches.values {
      try? FileManager.default.removeItem(at: launch.configurationFile)
      try? FileManager.default.removeItem(at: launch.scriptFile)
      try? FileManager.default.removeItem(at: launch.planDirectory)
    }
    launches.removeAll()
  }

  private nonisolated static func canonical(_ path: String) -> String? {
    guard !path.contains("\0"), let resolved = realpath(path, nil) else { return nil }
    defer { free(resolved) }
    return String(cString: resolved)
  }

  // The prefix the CLI shows before an MCP tool name is unknown, so the text names
  // the bare tool and says a prefix may be shown.
  static let bindInstruction = "Mosaic Task: your first action must be a call to the \(TaskProviderDescriptor.bindTool) tool of the mosaic MCP server (no arguments; your CLI may show a prefix such as mosaic__ or mcp_mosaic_ before the name). It confirms this launch to Mosaic; do nothing else before it succeeds."
  static let reviewInstruction = "When Markdown is ready for review (an implementation plan, explanation, exercises, or learning notes), call \(TaskProviderDescriptor.submitPlanTool) with the Markdown text. It opens Plannotator in Mosaic and returns the reviewer's decision to you in this same conversation; the call blocks until the reviewer decides. An approval applies only to the exact reviewed text and does not by itself authorize implementation unless that text is the agreed implementation plan. On feedback, revise and resubmit. " + TaskProviderDescriptor.explainGuidance(tool: TaskProviderDescriptor.submitExplanationTool)

  static func initialInstruction(task: MosaicTask) -> String {
    bindInstruction + " Treat the Task title and goal as a discussion starting point. Creating a Task does not by itself authorize repository exploration or changes. If the intent is vague, clarify it before exploring the repository. " + reviewInstruction
      + "\n\nTask title: " + task.title + "\nGoal: " + task.goal
  }

  nonisolated private static func findExecutable(_ name: String) -> String? {
    if name.hasPrefix("/") { return FileManager.default.isExecutableFile(atPath: name) ? name : nil }
    guard !name.contains("/") else { return nil }
    let directories = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
      + ["/opt/homebrew/bin", "/usr/local/bin", NSHomeDirectory() + "/.local/bin"]
    return directories.map { URL(fileURLWithPath: $0).appendingPathComponent(name).path }
      .first { FileManager.default.isExecutableFile(atPath: $0) }
  }
}
