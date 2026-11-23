import CryptoKit
import Darwin
import Foundation
import MosaicCanvas
import MosaicCore

/// Starts and guards a Codex Task owner. Codex cannot be given a session id, so
/// the id is adopted from the `_meta.threadId` of the owner's first Mosaic tool
/// call (`mosaic_task_bind`). Nothing here looks a conversation up by folder or recency.
@MainActor
final class CodexTaskRuntime {
  enum RuntimeError: Error, LocalizedError {
    case missingDependencies
    case invalidFolder
    case alreadyRunning
    case unconfirmed
    case conflictingSession

    var errorDescription: String? {
      switch self {
      case .missingDependencies: "Codex, Node or Plannotator is not installed, or the Mosaic Codex bridge is missing. Nothing was installed."
      case .invalidFolder: "Choose an existing absolute project folder."
      case .alreadyRunning: "This task conversation already has a running owner. It has not been restarted."
      case .unconfirmed: "The Codex conversation has not confirmed its session id for this launch. It has not been replaced."
      case .conflictingSession: "Codex reported a different session id for this launch. The first one was kept."
      }
    }
  }

  struct Launch {
    let task: MosaicTask
    let directory: String
    let capability: String
    let configurationFile: URL
    let scriptFile: URL
    let planDirectory: URL
    var sessionID: UUID?
    var sessionFile: String?
    var confirmed = false
  }

  /// Largest reviewed text Mosaic will hash.
  static let maxPlanBytes = 2 * 1024 * 1024

  private var launches: [UUID: Launch] = [:]
  private let terminals: TerminalSessionStore
  private let supportDirectory: URL
  private let bridgeURL: URL?
  private let sessionsRoot: URL
  private let executable: (String) -> String?
  var endpoint: String?
  var browser: String?

  init(
    terminals: TerminalSessionStore, supportDirectory: URL,
    bridgeURL: URL? = Bundle.module.url(forResource: "mcp", withExtension: "mjs", subdirectory: "CodexTask"),
    sessionsRoot: URL = CodexTaskSessionReference.defaultSessionsRoot,
    executable: @escaping (String) -> String? = CodexTaskRuntime.findExecutable
  ) {
    self.terminals = terminals
    self.supportDirectory = supportDirectory
    self.bridgeURL = bridgeURL
    self.sessionsRoot = sessionsRoot
    self.executable = executable
  }

  func checkDependencies(directory: String) throws {
    var isDirectory: ObjCBool = false
    guard !directory.contains("\0"), (directory as NSString).isAbsolutePath,
      FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory), isDirectory.boolValue
    else { throw RuntimeError.invalidFolder }
    guard let bridgeURL, FileManager.default.fileExists(atPath: bridgeURL.path),
      executable("codex") != nil, executable("node") != nil, executable("plannotator") != nil,
      endpoint != nil, browser != nil
    else { throw RuntimeError.missingDependencies }
  }

  /// Fresh launch (`recovering == false`): the owner has no id yet. Recovery
  /// resumes exactly the bound id and rollout, never "latest".
  func start(task: MosaicTask, owner: CanvasNode, recovering: Bool, continuing: Bool = false) throws {
    guard let configuration = owner.agentConfiguration, configuration.tool == .codex,
      let directory = configuration.workingDirectory, owner.id == task.sessionTileID
    else { throw RuntimeError.unconfirmed }
    try checkDependencies(directory: directory)
    guard !terminals.isRunning(owner.id) else { throw RuntimeError.alreadyRunning }
    var resumeID: UUID?
    if recovering {
      guard TaskSessionBinding.codexReference(for: configuration) != nil, let id = configuration.sessionID else {
        throw RuntimeError.unconfirmed
      }
      resumeID = id
    } else if configuration.sessionID != nil || configuration.sessionFile != nil {
      throw RuntimeError.unconfirmed
    }
    guard let endpoint, let browser, let bridgeURL, let codex = executable("codex"),
      let node = executable("node"), let plannotator = executable("plannotator")
    else { throw RuntimeError.missingDependencies }
    let launchDirectory = supportDirectory.appendingPathComponent("TaskLaunches")
    let planDirectory = supportDirectory.appendingPathComponent("CodexTaskPlans/" + UUID().uuidString.lowercased())
    for directory in [launchDirectory, planDirectory] {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700])
    }
    let configurationFile = launchDirectory.appendingPathComponent(UUID().uuidString + ".json")
    let capability = UUID().uuidString + UUID().uuidString
    var payload: [String: Any] = [
      "taskID": task.id.uuidString, "capability": capability, "socketPath": endpoint, "browser": browser,
      "workingDirectory": directory, "planDirectory": planDirectory.path, "plannotator": plannotator,
      "sessionID": resumeID?.uuidString.lowercased() as Any? ?? NSNull(),
      "sessionFile": configuration.sessionFile as Any? ?? NSNull(),
    ]
    if let ask = TaskProviderDescriptor.codex.forkedAskPayload(executable: codex) { payload["ask"] = ask }
    try JSONSerialization.data(withJSONObject: payload).write(to: configurationFile, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configurationFile.path)
    let quote = { (value: String) in AgentLaunch.shellQuoted(value)! }
    let prompt = recovering ? (continuing ? Self.continueInstruction : Self.resumeInstruction) : Self.initialInstruction(task: task)
    let descriptor = TaskProviderDescriptor.codex
    let words = [quote(codex)] + descriptor.words(
      recovering: recovering,
      values: .init(
        sessionID: resumeID?.uuidString.lowercased(), prompt: prompt,
        bridgeTOML: Self.tomlString(bridgeURL.path)),
      quote: quote)
    let binaryDirectories = [codex, node, plannotator].map { URL(fileURLWithPath: $0).deletingLastPathComponent().path }
    // The typed command stays short (PTY canonical input is bounded); the long
    // prompt and flags live in a private script.
    let script = "#!/bin/sh\n"
      + "PATH=" + quote(binaryDirectories.joined(separator: ":")) + ":\"$PATH\"; export PATH\n"
      + "MOSAIC_TASK_LAUNCH_FILE=" + quote(configurationFile.path) + "; export MOSAIC_TASK_LAUNCH_FILE\n"
      + descriptor.launchEnvironmentPairs.map { $0.0 + "=" + $0.1 + "; export " + $0.0 + "\n" }.joined()
      + "exec " + words.joined(separator: " ") + "\n"
    let scriptFile = launchDirectory.appendingPathComponent(UUID().uuidString + ".sh")
    try Data(script.utf8).write(to: scriptFile, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptFile.path)
    let command = "exec /bin/sh " + quote(scriptFile.path)
    launches[task.id] = Launch(
      task: task, directory: directory, capability: capability, configurationFile: configurationFile,
      scriptFile: scriptFile, planDirectory: planDirectory, sessionID: resumeID,
      sessionFile: configuration.sessionFile
    )
    _ = terminals.startOrReuse(for: owner.id, workingDirectory: directory, startupCommand: command)
  }

  /// Accepts the id from this launch's own first tool call. The first id wins;
  /// the rollout must exist for exactly that id and the owner's directory.
  func bind(task: MosaicTask, capability: String, sessionID: UUID) throws -> CodexTaskSessionReference {
    guard var launch = launches[task.id], launch.task == task, launch.capability == capability,
      terminals.isRunning(task.sessionTileID)
    else { throw RuntimeError.unconfirmed }
    if let existing = launch.sessionID, existing != sessionID { throw RuntimeError.conflictingSession }
    guard let reference = CodexTaskSessionReference.locate(
      sessionID: sessionID, workingDirectory: launch.directory, sessionsRoot: sessionsRoot)
    else { throw RuntimeError.unconfirmed }
    if let file = launch.sessionFile, file != reference.sessionFile { throw RuntimeError.conflictingSession }
    launch.sessionID = sessionID
    launch.sessionFile = reference.sessionFile
    launch.confirmed = true
    launches[task.id] = launch
    return reference
  }

  func requireBound(task: MosaicTask, owner: CanvasNode?, capability: String?) throws {
    guard let launch = launches[task.id], launch.task == task, launch.confirmed,
      launch.capability == capability, terminals.isRunning(task.sessionTileID),
      owner?.id == task.sessionTileID, let configuration = owner?.agentConfiguration,
      configuration.tool == .codex, configuration.sessionID == launch.sessionID,
      configuration.workingDirectory == launch.directory, configuration.sessionFile == launch.sessionFile,
      TaskSessionBinding.codexReference(for: configuration) != nil
    else { throw RuntimeError.unconfirmed }
  }

  func requireActive(task: MosaicTask, owner: CanvasNode?) throws {
    guard let launch = launches[task.id] else { throw RuntimeError.unconfirmed }
    try requireBound(task: task, owner: owner, capability: launch.capability)
  }

  /// Approval evidence for Codex: Plannotator's Codex path returns no snapshot,
  /// so Mosaic hashes the exact bytes of the file the page showed and compares
  /// them with the hash the bridge took when it opened the page.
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

  nonisolated static func tomlString(_ value: String) -> String {
    var result = "\""
    for scalar in value.unicodeScalars {
      switch scalar {
      case "\"": result += "\\\""
      case "\\": result += "\\\\"
      case "\n": result += "\\n"
      default:
        result += scalar.value < 0x20 || scalar.value == 0x7F
          ? String(format: "\\u%04X", scalar.value) : String(scalar)
      }
    }
    return result + "\""
  }

  private nonisolated static func canonical(_ path: String) -> String? {
    guard !path.contains("\0"), let resolved = realpath(path, nil) else { return nil }
    defer { free(resolved) }
    return String(cString: resolved)
  }

  static let bindInstruction = "Mosaic Task: your first action must be a call to the \(TaskProviderDescriptor.bindTool) tool (no arguments). It confirms this exact conversation to Mosaic; do nothing else before it succeeds."
  static let reviewInstruction = "When Markdown is ready for review (an implementation plan, explanation, exercises, or learning notes), call \(TaskProviderDescriptor.submitPlanTool) with the Markdown text. It opens Plannotator in Mosaic and returns the reviewer's decision to you in this same conversation; the call blocks until the reviewer decides. An approval applies only to the exact reviewed text and does not by itself authorize implementation unless that text is the agreed implementation plan. On feedback, revise and resubmit. " + TaskProviderDescriptor.explainGuidance(tool: TaskProviderDescriptor.submitExplanationTool)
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
