import CryptoKit
import Darwin
import Foundation
import MosaicCanvas
import MosaicCore

/// Starts and guards a Claude Code Task owner. Mosaic chooses the session id
/// (`--session-id`) and recovers with `--resume <id>`; reviews run through the
/// same blocking MCP bridge as Codex, which Claude reaches through a per-launch
/// `--mcp-config` file. Nothing is written to Claude's or the project's config.
@MainActor
final class ClaudeTaskRuntime {
  enum RuntimeError: Error, LocalizedError {
    case missingDependencies
    case invalidFolder
    case alreadyRunning
    case unconfirmed
    case conflictingSession

    var errorDescription: String? {
      switch self {
      case .missingDependencies: "Claude, Node or Plannotator is not installed, or the Mosaic bridge is missing. Nothing was installed."
      case .invalidFolder: "Choose an existing absolute project folder."
      case .alreadyRunning: "This task conversation already has a running owner. It has not been restarted."
      case .unconfirmed: "The Claude conversation has not confirmed this launch. It has not been replaced."
      case .conflictingSession: "Claude reported a different session id for this launch. The first one was kept."
      }
    }
  }

  struct Launch {
    let task: MosaicTask
    let sessionID: UUID
    let directory: String
    let capability: String
    let configurationFile: URL
    let mcpConfigFile: URL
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
  private let configDirectories: () -> [URL]
  private let executable: (String) -> String?
  var endpoint: String?
  var browser: String?

  init(
    terminals: TerminalSessionStore, supportDirectory: URL,
    bridgeURL: URL? = Bundle.module.url(forResource: "mcp", withExtension: "mjs", subdirectory: "CodexTask"),
    configDirectories: @escaping () -> [URL] = { ClaudeTaskSessionReference.configDirectories() },
    executable: @escaping (String) -> String? = ClaudeTaskRuntime.findExecutable
  ) {
    self.terminals = terminals
    self.supportDirectory = supportDirectory
    self.bridgeURL = bridgeURL
    self.configDirectories = configDirectories
    self.executable = executable
  }

  func checkDependencies(directory: String) throws {
    var isDirectory: ObjCBool = false
    guard !directory.contains("\0"), (directory as NSString).isAbsolutePath,
      FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory), isDirectory.boolValue
    else { throw RuntimeError.invalidFolder }
    guard let bridgeURL, FileManager.default.fileExists(atPath: bridgeURL.path),
      executable("claude") != nil, executable("node") != nil, executable("plannotator") != nil,
      endpoint != nil, browser != nil
    else { throw RuntimeError.missingDependencies }
  }

  /// Fresh launch (`recovering == false`) starts the id Mosaic chose; recovery
  /// resumes exactly the bound id, never "latest".
  func start(task: MosaicTask, owner: CanvasNode, recovering: Bool, continuing: Bool = false) throws {
    guard let configuration = owner.agentConfiguration, configuration.tool == .claude,
      let sessionID = configuration.sessionID,
      let directory = configuration.workingDirectory, owner.id == task.sessionTileID
    else { throw RuntimeError.unconfirmed }
    try checkDependencies(directory: directory)
    guard !terminals.isRunning(owner.id) else { throw RuntimeError.alreadyRunning }
    if recovering {
      guard TaskSessionBinding.claudeReference(for: configuration) != nil else { throw RuntimeError.unconfirmed }
    } else if configuration.sessionFile != nil {
      throw RuntimeError.unconfirmed
    }
    guard let endpoint, let browser, let bridgeURL, let claude = executable("claude"),
      let node = executable("node"), let plannotator = executable("plannotator")
    else { throw RuntimeError.missingDependencies }
    let launchDirectory = supportDirectory.appendingPathComponent("TaskLaunches")
    let planDirectory = supportDirectory.appendingPathComponent("ClaudeTaskPlans/" + UUID().uuidString.lowercased())
    for directory in [launchDirectory, planDirectory] {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700])
    }
    let configurationFile = launchDirectory.appendingPathComponent(UUID().uuidString + ".json")
    let capability = UUID().uuidString + UUID().uuidString
    let id = sessionID.uuidString.lowercased()
    var payload: [String: Any] = [
      "provider": "claude", "taskID": task.id.uuidString, "capability": capability, "socketPath": endpoint,
      "browser": browser, "workingDirectory": directory, "planDirectory": planDirectory.path,
      "plannotator": plannotator, "sessionID": id,
      "sessionFile": configuration.sessionFile as Any? ?? NSNull(),
    ]
    if let ask = TaskProviderDescriptor.claude.forkedAskPayload(executable: claude) { payload["ask"] = ask }
    try JSONSerialization.data(withJSONObject: payload).write(to: configurationFile, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configurationFile.path)
    let quote = { (value: String) in AgentLaunch.shellQuoted(value)! }
    let mcpConfigFile = launchDirectory.appendingPathComponent(UUID().uuidString + ".mcp.json")
    let mcpConfig: [String: Any] = ["mcpServers": ["mosaic": [
      "command": node, "args": [bridgeURL.path], "env": ["MOSAIC_TASK_LAUNCH_FILE": configurationFile.path],
    ]]]
    try JSONSerialization.data(withJSONObject: mcpConfig).write(to: mcpConfigFile, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: mcpConfigFile.path)
    let prompt = recovering ? (continuing ? Self.continueInstruction : Self.resumeInstruction) : Self.initialInstruction(task: task)
    let descriptor = TaskProviderDescriptor.claude
    let words = [quote(claude)] + descriptor.words(
      recovering: recovering,
      values: .init(sessionID: id, prompt: prompt, mcpConfigFile: mcpConfigFile.path), quote: quote)
    let binaryDirectories = [claude, node, plannotator].map { URL(fileURLWithPath: $0).deletingLastPathComponent().path }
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
      configurationFile: configurationFile, mcpConfigFile: mcpConfigFile, scriptFile: scriptFile, planDirectory: planDirectory,
      sessionFile: configuration.sessionFile
    )
    _ = terminals.startOrReuse(
      for: owner.id, workingDirectory: directory, startupCommand: "exec /bin/sh " + quote(scriptFile.path))
  }

  /// Accepts the bridge's confirmation of this launch's own id. The transcript
  /// must exist for exactly that id and the owner's directory.
  func bind(
    task: MosaicTask, capability: String, sessionID: UUID, configDirectory: String? = nil
  ) throws -> ClaudeTaskSessionReference {
    guard var launch = launches[task.id], launch.task == task, launch.capability == capability,
      terminals.isRunning(task.sessionTileID)
    else { throw RuntimeError.unconfirmed }
    guard launch.sessionID == sessionID else { throw RuntimeError.conflictingSession }
    guard let reference = ClaudeTaskSessionReference.locate(
      sessionID: sessionID, workingDirectory: launch.directory,
      configDirectories: Self.reported(configDirectory) + configDirectories())
    else { throw RuntimeError.unconfirmed }
    if let file = launch.sessionFile, file != reference.sessionFile { throw RuntimeError.conflictingSession }
    launch.sessionFile = reference.sessionFile
    launch.confirmed = true
    launches[task.id] = launch
    return reference
  }

  func requireBound(task: MosaicTask, owner: CanvasNode?, capability: String?) throws {
    guard let launch = launches[task.id], launch.task == task, launch.confirmed,
      launch.capability == capability, terminals.isRunning(task.sessionTileID),
      owner?.id == task.sessionTileID, let configuration = owner?.agentConfiguration,
      configuration.tool == .claude, configuration.sessionID == launch.sessionID,
      configuration.workingDirectory == launch.directory, configuration.sessionFile == launch.sessionFile,
      TaskSessionBinding.claudeReference(for: configuration) != nil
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
      try? FileManager.default.removeItem(at: launch.mcpConfigFile)
      try? FileManager.default.removeItem(at: launch.scriptFile)
      try? FileManager.default.removeItem(at: launch.planDirectory)
    }
    launches.removeAll()
  }

  /// The config directory the launched Claude says it uses, if it is a plain absolute path.
  private nonisolated static func reported(_ path: String?) -> [URL] {
    guard let path, path.hasPrefix("/"), !path.contains("\0") else { return [] }
    return [URL(fileURLWithPath: path)]
  }

  private nonisolated static func canonical(_ path: String) -> String? {
    guard !path.contains("\0"), let resolved = realpath(path, nil) else { return nil }
    defer { free(resolved) }
    return String(cString: resolved)
  }

  private static let descriptor = TaskProviderDescriptor.claude
  static let allowedTools = descriptor.allowedTools
  static let bindInstruction = "Mosaic Task: your first action must be a call to the \(descriptor.toolName(TaskProviderDescriptor.bindTool)) tool (no arguments). It confirms this exact conversation to Mosaic; do nothing else before it succeeds."
  static let reviewInstruction = "When Markdown is ready for review (an implementation plan, explanation, exercises, or learning notes), call \(descriptor.toolName(TaskProviderDescriptor.submitPlanTool)) with the Markdown text. It opens Plannotator in Mosaic and returns the reviewer's decision to you in this same conversation; the call blocks until the reviewer decides. An approval applies only to the exact reviewed text and does not by itself authorize implementation unless that text is the agreed implementation plan. On feedback, revise and resubmit. " + TaskProviderDescriptor.explainGuidance(tool: descriptor.toolName(TaskProviderDescriptor.submitExplanationTool))
  static let resumeInstruction = bindInstruction + " " + reviewInstruction + " Continue this conversation where it stopped."
  /// Continue in Task resumes a live conversation that usually has nothing pending.
  static let continueInstruction = bindInstruction + " " + reviewInstruction + " " + TaskProviderDescriptor.continueGuidance

  static func initialInstruction(task: MosaicTask) -> String {
    bindInstruction + " Treat the Task title and goal as a discussion starting point. Creating a Task does not by itself authorize repository exploration or changes. If the intent is vague, clarify it before exploring the repository. " + reviewInstruction
      + "\n\nTask title: " + task.title + "\nGoal: " + task.goal
  }

  nonisolated private static func findExecutable(_ name: String) -> String? {
    let directories = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
      + ["/opt/homebrew/bin", "/usr/local/bin", NSHomeDirectory() + "/.local/bin"]
    return directories.map { URL(fileURLWithPath: $0).appendingPathComponent(name).path }
      .first { FileManager.default.isExecutableFile(atPath: $0) }
  }
}
