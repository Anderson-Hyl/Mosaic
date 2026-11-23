import CryptoKit
import Darwin
import Foundation
import MosaicCanvas
import MosaicCore

/// Writes and removes the managed `[mcp_servers.mosaic]` block in a project's
/// `.grok/config.toml`. Grok has no per-launch way to add an MCP server (its
/// `GROK_CONFIG` overlay drops `mcp_servers`), so a Task adds this block for as
/// long as its Grok process runs. Everything outside the markers is untouched.
enum GrokProjectConfig {
  static let begin = "# >>> mosaic task bridge (managed by Mosaic; removed when the Task's Grok exits)"
  static let end = "# <<< mosaic task bridge"

  enum ConfigError: Error, LocalizedError {
    case conflict
    case unreadable

    var errorDescription: String? {
      switch self {
      case .conflict: "This project's .grok/config.toml already defines an MCP server named mosaic. Mosaic did not change it."
      case .unreadable: "Mosaic could not update this project's .grok/config.toml."
      }
    }
  }

  static func file(in directory: String) -> URL {
    URL(fileURLWithPath: directory).appendingPathComponent(".grok/config.toml")
  }

  static func block(node: String, bridge: String) -> String {
    [
      begin,
      "[mcp_servers.mosaic]",
      "command = \(CodexTaskRuntime.tomlString(node))",
      "args = [\(CodexTaskRuntime.tomlString(bridge))]",
      "env = { MOSAIC_TASK_LAUNCH_FILE = \"${MOSAIC_TASK_LAUNCH_FILE}\" }",
      "startup_timeout_sec = 30",
      "tool_timeout_sec = \(TaskProviderDescriptor.grok.toolTimeoutSeconds)",
      end,
    ].joined(separator: "\n")
  }

  /// `text` without the managed block, with the blank lines it leaves trimmed.
  static func stripped(_ text: String) -> String {
    guard let start = text.range(of: begin) else { return text }
    let tail = text[start.upperBound...]
    guard let close = tail.range(of: end) else { return String(text[..<start.lowerBound]) }
    let rest = String(text[..<start.lowerBound]) + String(tail[close.upperBound...])
    return rest.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      ? "" : rest.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
  }

  static func install(directory: String, node: String, bridge: String) throws {
    let url = file(in: directory)
    let existing: String
    if FileManager.default.fileExists(atPath: url.path) {
      guard let text = try? String(contentsOf: url, encoding: .utf8) else { throw ConfigError.unreadable }
      existing = stripped(text)
    } else {
      existing = ""
    }
    guard !existing.contains("[mcp_servers.mosaic]"), !existing.contains("[mcp_servers.\"mosaic\"]") else {
      throw ConfigError.conflict
    }
    let text = (existing.isEmpty ? "" : existing + "\n") + block(node: node, bridge: bridge) + "\n"
    do {
      try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(text.utf8).write(to: url, options: .atomic)
    } catch { throw ConfigError.unreadable }
  }

  /// Removes the block; deletes the file (and `.grok`) only when nothing else is left.
  static func remove(directory: String) {
    let url = file(in: directory)
    guard let text = try? String(contentsOf: url, encoding: .utf8), text.contains(begin) else { return }
    let rest = stripped(text)
    if rest.isEmpty {
      try? FileManager.default.removeItem(at: url)
      let folder = url.deletingLastPathComponent()
      if (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.isEmpty == true {
        try? FileManager.default.removeItem(at: folder)
      }
    } else {
      try? Data(rest.utf8).write(to: url, options: .atomic)
    }
  }
}

/// Starts and guards a Grok Task owner. Mosaic chooses the session id (`grok -s`)
/// and recovers with `grok -r <id>`; reviews run through the same blocking MCP
/// bridge as Codex, which Grok reaches through a managed project config block.
@MainActor
final class GrokTaskRuntime {
  enum RuntimeError: Error, LocalizedError {
    case missingDependencies
    case invalidFolder
    case untrustedFolder
    case alreadyRunning
    case unconfirmed
    case conflictingSession

    var errorDescription: String? {
      switch self {
      case .missingDependencies: "Grok, Node or Plannotator is not installed, or the Mosaic bridge is missing. Nothing was installed."
      case .invalidFolder: "Choose an existing absolute project folder."
      case .untrustedFolder: "Grok does not trust this folder yet, so it would not start the Mosaic review bridge. Run grok here once, trust the folder, then start the Task."
      case .alreadyRunning: "This task conversation already has a running owner. It has not been restarted."
      case .unconfirmed: "The Grok conversation has not confirmed this launch. It has not been replaced."
      case .conflictingSession: "Grok reported a different session id for this launch. The first one was kept."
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
  /// Tasks currently holding the managed config block, by canonical directory.
  private var configHolders: [String: Set<UUID>] = [:]
  private let terminals: TerminalSessionStore
  private let supportDirectory: URL
  private let bridgeURL: URL?
  private let sessionsRoot: URL
  private let trustedFile: URL
  private let executable: (String) -> String?
  var endpoint: String?
  var browser: String?

  init(
    terminals: TerminalSessionStore, supportDirectory: URL,
    bridgeURL: URL? = Bundle.module.url(forResource: "mcp", withExtension: "mjs", subdirectory: "CodexTask"),
    sessionsRoot: URL = GrokTaskSessionReference.defaultSessionsRoot,
    trustedFile: URL = GrokTrustedFolders.defaultFile,
    executable: @escaping (String) -> String? = GrokTaskRuntime.findExecutable
  ) {
    self.terminals = terminals
    self.supportDirectory = supportDirectory
    self.bridgeURL = bridgeURL
    self.sessionsRoot = sessionsRoot
    self.trustedFile = trustedFile
    self.executable = executable
  }

  func checkDependencies(directory: String) throws {
    var isDirectory: ObjCBool = false
    guard !directory.contains("\0"), (directory as NSString).isAbsolutePath,
      FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory), isDirectory.boolValue
    else { throw RuntimeError.invalidFolder }
    guard let bridgeURL, FileManager.default.fileExists(atPath: bridgeURL.path),
      executable("grok") != nil, executable("node") != nil, executable("plannotator") != nil,
      endpoint != nil, browser != nil
    else { throw RuntimeError.missingDependencies }
    guard GrokTrustedFolders.isTrusted(directory, file: trustedFile) else { throw RuntimeError.untrustedFolder }
  }

  /// Fresh launch (`recovering == false`) starts the id Mosaic chose; recovery
  /// resumes exactly the bound id, never "latest".
  func start(task: MosaicTask, owner: CanvasNode, recovering: Bool, continuing: Bool = false) throws {
    guard let configuration = owner.agentConfiguration, configuration.tool == .grok,
      let sessionID = configuration.sessionID,
      let directory = configuration.workingDirectory, owner.id == task.sessionTileID
    else { throw RuntimeError.unconfirmed }
    try checkDependencies(directory: directory)
    guard !terminals.isRunning(owner.id) else { throw RuntimeError.alreadyRunning }
    if recovering {
      guard TaskSessionBinding.grokReference(for: configuration) != nil else { throw RuntimeError.unconfirmed }
    } else if configuration.sessionFile != nil {
      throw RuntimeError.unconfirmed
    }
    guard let endpoint, let browser, let bridgeURL, let grok = executable("grok"),
      let node = executable("node"), let plannotator = executable("plannotator")
    else { throw RuntimeError.missingDependencies }
    let canonicalDirectory = Self.canonical(directory) ?? directory
    let launchDirectory = supportDirectory.appendingPathComponent("TaskLaunches")
    let planDirectory = supportDirectory.appendingPathComponent("GrokTaskPlans/" + UUID().uuidString.lowercased())
    for directory in [launchDirectory, planDirectory] {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700])
    }
    let configurationFile = launchDirectory.appendingPathComponent(UUID().uuidString + ".json")
    let capability = UUID().uuidString + UUID().uuidString
    let id = sessionID.uuidString.lowercased()
    var payload: [String: Any] = [
      "provider": "grok", "taskID": task.id.uuidString, "capability": capability, "socketPath": endpoint,
      "browser": browser, "workingDirectory": directory, "planDirectory": planDirectory.path,
      "plannotator": plannotator, "sessionID": id,
      "sessionFile": configuration.sessionFile as Any? ?? NSNull(),
    ]
    if let ask = TaskProviderDescriptor.grok.forkedAskPayload(executable: grok) { payload["ask"] = ask }
    try JSONSerialization.data(withJSONObject: payload).write(to: configurationFile, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configurationFile.path)
    let quote = { (value: String) in AgentLaunch.shellQuoted(value)! }
    let prompt = recovering ? (continuing ? Self.continueInstruction : Self.resumeInstruction) : Self.initialInstruction(task: task)
    let descriptor = TaskProviderDescriptor.grok
    let words = [quote(grok)] + descriptor.words(
      recovering: recovering, values: .init(sessionID: id, prompt: prompt), quote: quote)
    let binaryDirectories = [grok, node, plannotator].map { URL(fileURLWithPath: $0).deletingLastPathComponent().path }
    // The typed command stays short (PTY canonical input is bounded); the long
    // prompt lives in a private script.
    let script = "#!/bin/sh\n"
      + "PATH=" + quote(binaryDirectories.joined(separator: ":")) + ":\"$PATH\"; export PATH\n"
      + "MOSAIC_TASK_LAUNCH_FILE=" + quote(configurationFile.path) + "; export MOSAIC_TASK_LAUNCH_FILE\n"
      + "exec " + words.joined(separator: " ") + "\n"
    let scriptFile = launchDirectory.appendingPathComponent(UUID().uuidString + ".sh")
    try Data(script.utf8).write(to: scriptFile, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: scriptFile.path)
    do {
      try GrokProjectConfig.install(directory: canonicalDirectory, node: node, bridge: bridgeURL.path)
    } catch {
      try? FileManager.default.removeItem(at: configurationFile)
      try? FileManager.default.removeItem(at: scriptFile)
      throw error
    }
    configHolders[canonicalDirectory, default: []].insert(task.id)
    launches[task.id] = Launch(
      task: task, sessionID: sessionID, directory: directory, capability: capability,
      configurationFile: configurationFile, scriptFile: scriptFile, planDirectory: planDirectory,
      sessionFile: configuration.sessionFile
    )
    _ = terminals.startOrReuse(
      for: owner.id, workingDirectory: directory, startupCommand: "exec /bin/sh " + quote(scriptFile.path))
  }

  /// The Task's Grok ended: stop advertising the bridge in the project.
  /// The last Task using a directory removes the managed block.
  func release(taskID: UUID) {
    for (directory, holders) in configHolders where holders.contains(taskID) {
      var remaining = holders
      remaining.remove(taskID)
      if remaining.isEmpty {
        configHolders.removeValue(forKey: directory)
        GrokProjectConfig.remove(directory: directory)
      } else {
        configHolders[directory] = remaining
      }
    }
  }

  /// Accepts the bridge's confirmation of this launch's own id. The summary
  /// must exist for exactly that id and the owner's directory.
  func bind(task: MosaicTask, capability: String, sessionID: UUID) throws -> GrokTaskSessionReference {
    guard var launch = launches[task.id], launch.task == task, launch.capability == capability,
      terminals.isRunning(task.sessionTileID)
    else { throw RuntimeError.unconfirmed }
    guard launch.sessionID == sessionID else { throw RuntimeError.conflictingSession }
    guard let reference = GrokTaskSessionReference.locate(
      sessionID: sessionID, workingDirectory: launch.directory, sessionsRoot: sessionsRoot)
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
      configuration.tool == .grok, configuration.sessionID == launch.sessionID,
      configuration.workingDirectory == launch.directory, configuration.sessionFile == launch.sessionFile,
      TaskSessionBinding.grokReference(for: configuration) != nil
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
    for directory in configHolders.keys { GrokProjectConfig.remove(directory: directory) }
    configHolders.removeAll()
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

  private static let descriptor = TaskProviderDescriptor.grok
  static let bindInstruction = "Mosaic Task: your first action must be a call to the \(TaskProviderDescriptor.bindTool) tool of the mosaic MCP server (its catalog name is \(descriptor.toolName(TaskProviderDescriptor.bindTool)); find it with search_tool if needed; no arguments). It confirms this exact conversation to Mosaic; do nothing else before it succeeds."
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
