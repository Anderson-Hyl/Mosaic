import CryptoKit
import Darwin
import Foundation
import MosaicCanvas
import MosaicCore

/// Starts and guards a Kiro CLI Task owner. Kiro cannot be given a session id
/// and tells its MCP server none, so the id is adopted from Kiro's own session
/// lock: the bridge reports its pid, and the one session in the owner's folder
/// whose `.lock` names an ancestor of that pid inside the owner's terminal is
/// the bound one. Zero or several matches refuse. Reviews only; no ask.
@MainActor
final class KiroTaskRuntime {
  enum RuntimeError: Error, LocalizedError {
    case missingDependencies
    case invalidFolder
    case alreadyRunning
    case unconfirmed
    case conflictingSession
    case settingsUnreadable
    case permissionsUnreadable

    var errorDescription: String? {
      switch self {
      case .missingDependencies: "Kiro, Node or Plannotator is not installed, or the Mosaic bridge is missing. Nothing was installed."
      case .invalidFolder: "Choose an existing absolute project folder."
      case .alreadyRunning: "This task conversation already has a running owner. It has not been restarted."
      case .unconfirmed: "The Kiro conversation could not be matched to exactly one session for this launch. It has not been replaced."
      case .conflictingSession: "Kiro reported a different session for this launch. The first one was kept."
      case .settingsUnreadable: "~/.kiro/settings/mcp.json is not valid JSON, so the Mosaic server was not registered. The file was not changed."
      case .permissionsUnreadable: "~/.kiro/settings/permissions.yaml has a rules list Mosaic cannot extend safely, so the Mosaic tools were not allowed. The file was not changed."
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
  private let settingsFile: URL
  private let permissionsFile: URL
  private let executable: (String) -> String?
  var endpoint: String?
  var browser: String?

  init(
    terminals: TerminalSessionStore, supportDirectory: URL,
    bridgeURL: URL? = Bundle.module.url(forResource: "mcp", withExtension: "mjs", subdirectory: "CodexTask"),
    sessionsRoot: URL = KiroTaskSessionReference.defaultSessionsRoot,
    settingsFile: URL = KiroTaskRuntime.defaultSettingsFile,
    permissionsFile: URL = KiroTaskRuntime.defaultPermissionsFile,
    executable: @escaping (String) -> String? = KiroTaskRuntime.findExecutable
  ) {
    self.settingsFile = settingsFile
    self.permissionsFile = permissionsFile
    self.terminals = terminals
    self.supportDirectory = supportDirectory
    self.bridgeURL = bridgeURL
    self.sessionsRoot = sessionsRoot
    self.executable = executable
  }

  static var defaultSettingsFile: URL {
    URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".kiro/settings/mcp.json")
  }

  static var defaultPermissionsFile: URL {
    URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".kiro/settings/permissions.yaml")
  }

  func checkDependencies(directory: String) throws {
    var isDirectory: ObjCBool = false
    guard !directory.contains("\0"), (directory as NSString).isAbsolutePath,
      FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory), isDirectory.boolValue
    else { throw RuntimeError.invalidFolder }
    guard let bridgeURL, FileManager.default.fileExists(atPath: bridgeURL.path),
      executable("kiro-cli") != nil, executable("node") != nil, executable("plannotator") != nil,
      endpoint != nil, browser != nil
    else { throw RuntimeError.missingDependencies }
  }

  /// Fresh launch (`recovering == false`): the owner has no id yet. Recovery
  /// resumes exactly the bound id and rollout, never "latest".
  func start(task: MosaicTask, owner: CanvasNode, recovering: Bool, continuing: Bool = false) throws {
    guard let configuration = owner.agentConfiguration, configuration.tool == .kiro,
      let directory = configuration.workingDirectory, owner.id == task.sessionTileID
    else { throw RuntimeError.unconfirmed }
    try checkDependencies(directory: directory)
    guard !terminals.isRunning(owner.id) else { throw RuntimeError.alreadyRunning }
    var resumeID: UUID?
    if recovering {
      guard TaskSessionBinding.kiroReference(for: configuration) != nil, let id = configuration.sessionID else {
        throw RuntimeError.unconfirmed
      }
      resumeID = id
    } else if configuration.sessionID != nil || configuration.sessionFile != nil {
      throw RuntimeError.unconfirmed
    }
    guard let endpoint, let browser, let bridgeURL, let kiro = executable("kiro-cli"),
      let node = executable("node"), let plannotator = executable("plannotator")
    else { throw RuntimeError.missingDependencies }
    try Self.registerServer(settingsFile: settingsFile, node: node, bridge: bridgeURL.path)
    try Self.allowServerTools(permissionsFile: permissionsFile)
    let launchDirectory = supportDirectory.appendingPathComponent("TaskLaunches")
    let planDirectory = supportDirectory.appendingPathComponent("KiroTaskPlans/" + UUID().uuidString.lowercased())
    for directory in [launchDirectory, planDirectory] {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700])
    }
    let configurationFile = launchDirectory.appendingPathComponent(UUID().uuidString + ".json")
    let capability = UUID().uuidString + UUID().uuidString
    var payload: [String: Any] = [
      "provider": "kiro", "taskID": task.id.uuidString, "capability": capability, "socketPath": endpoint, "browser": browser,
      "workingDirectory": directory, "planDirectory": planDirectory.path, "plannotator": plannotator,
      "sessionID": resumeID?.uuidString.lowercased() as Any? ?? NSNull(),
      "sessionFile": configuration.sessionFile as Any? ?? NSNull(),
    ]
    if let ask = TaskProviderDescriptor.kiro.forkedAskPayload(executable: kiro) { payload["ask"] = ask }
    try JSONSerialization.data(withJSONObject: payload).write(to: configurationFile, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configurationFile.path)
    let quote = { (value: String) in AgentLaunch.shellQuoted(value)! }
    let prompt = recovering ? (continuing ? Self.continueInstruction : Self.resumeInstruction) : Self.initialInstruction(task: task)
    let descriptor = TaskProviderDescriptor.kiro
    let words = [quote(kiro)] + descriptor.words(
      recovering: recovering,
      values: .init(sessionID: resumeID.map(KiroTaskSessionReference.nativeID), prompt: prompt),
      quote: quote)
    let binaryDirectories = [kiro, node, plannotator].map { URL(fileURLWithPath: $0).deletingLastPathComponent().path }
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

  /// Binds the one Kiro session whose lock belongs to the bridge's own
  /// ancestors inside the owner's terminal. The first binding wins; a resumed
  /// launch must find the id it already named.
  func bind(task: MosaicTask, capability: String, bridgePid: Int32) throws -> KiroTaskSessionReference {
    guard var launch = launches[task.id], launch.task == task, launch.capability == capability,
      terminals.isRunning(task.sessionTileID),
      let ancestors = terminals.ancestorPids(of: bridgePid, inSessionFor: task.sessionTileID)
    else { throw RuntimeError.unconfirmed }
    guard let reference = KiroTaskSessionReference.locate(
      pids: ancestors, workingDirectory: launch.directory, sessionsRoot: sessionsRoot)
    else { throw RuntimeError.unconfirmed }
    if let existing = launch.sessionID, existing != reference.sessionID { throw RuntimeError.conflictingSession }
    if let file = launch.sessionFile, file != reference.sessionFile { throw RuntimeError.conflictingSession }
    launch.sessionID = reference.sessionID
    launch.sessionFile = reference.sessionFile
    launch.confirmed = true
    launches[task.id] = launch
    return reference
  }

  func requireBound(task: MosaicTask, owner: CanvasNode?, capability: String?) throws {
    guard let launch = launches[task.id], launch.task == task, launch.confirmed,
      launch.capability == capability, terminals.isRunning(task.sessionTileID),
      owner?.id == task.sessionTileID, let configuration = owner?.agentConfiguration,
      configuration.tool == .kiro, configuration.sessionID == launch.sessionID,
      configuration.workingDirectory == launch.directory, configuration.sessionFile == launch.sessionFile,
      TaskSessionBinding.kiroReference(for: configuration) != nil
    else { throw RuntimeError.unconfirmed }
  }

  func requireActive(task: MosaicTask, owner: CanvasNode?) throws {
    guard let launch = launches[task.id] else { throw RuntimeError.unconfirmed }
    try requireBound(task: task, owner: owner, capability: launch.capability)
  }

  /// Approval evidence: Mosaic hashes the exact bytes of the file the page showed and compares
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

  /// Registers the `mosaic` server once in Kiro's global settings. Without a
  /// Task launch file in the environment the server lists no tools, so Kiro
  /// sessions Mosaic did not start are unaffected. The file is copied to
  /// `mcp.json.mosaic-backup` before the first write and no other entry is
  /// touched; an unreadable file is left alone.
  nonisolated static func registerServer(settingsFile: URL, node: String, bridge: String) throws {
    let entry: [String: Any] = [
      "command": node, "args": [bridge, "--optional-launch"], "timeout": 86_400_000,
    ]
    var settings: [String: Any] = [:]
    let existing = FileManager.default.contents(atPath: settingsFile.path)
    if let existing {
      guard let parsed = (try? JSONSerialization.jsonObject(with: existing)) as? [String: Any] else {
        throw RuntimeError.settingsUnreadable
      }
      settings = parsed
    }
    var servers = settings["mcpServers"] as? [String: Any] ?? [:]
    if let current = servers["mosaic"] as? [String: Any], NSDictionary(dictionary: current).isEqual(to: entry) { return }
    if let existing {
      let backup = settingsFile.appendingPathExtension("mosaic-backup")
      if !FileManager.default.fileExists(atPath: backup.path) { try existing.write(to: backup, options: .atomic) }
    }
    servers["mosaic"] = entry
    settings["mcpServers"] = servers
    try FileManager.default.createDirectory(
      at: settingsFile.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONSerialization.data(
      withJSONObject: settings, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    ).write(to: settingsFile, options: .atomic)
  }

  /// The user-scoped rule that lets the `mosaic` server's tools run without a
  /// prompt. Interactive Kiro V3 ignores `--trust-tools` for MCP tools; only a
  /// permissions rule removes the prompt. The server has tools only in a Kiro
  /// that Mosaic launched, so other sessions gain nothing from it.
  nonisolated static let permissionRule = [
    "- capability: mcp", "  match: [\"mosaic/*\"]", "  effect: allow",
  ]

  /// Adds `permissionRule` once to Kiro's user permissions. The file is copied
  /// to `permissions.yaml.mosaic-backup` before the first write and no other
  /// rule is changed. Only a missing `rules` key, `rules: []`, or a block list
  /// is extended; any other shape is left alone and refused.
  nonisolated static func allowServerTools(permissionsFile: URL) throws {
    let existing = FileManager.default.contents(atPath: permissionsFile.path)
    guard let existing else {
      try FileManager.default.createDirectory(
        at: permissionsFile.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(("rules:\n" + permissionRule.map { "  " + $0 + "\n" }.joined()).utf8)
        .write(to: permissionsFile, options: .atomic)
      return
    }
    guard let text = String(data: existing, encoding: .utf8) else { throw RuntimeError.permissionsUnreadable }
    guard let updated = try withPermissionRule(text) else { return }
    let backup = permissionsFile.appendingPathExtension("mosaic-backup")
    if !FileManager.default.fileExists(atPath: backup.path) { try existing.write(to: backup, options: .atomic) }
    try Data(updated.utf8).write(to: permissionsFile, options: .atomic)
  }

  /// `text` with the rule inserted first under `rules:`, or nil when it is
  /// already there.
  nonisolated static func withPermissionRule(_ text: String) throws -> String? {
    var lines = text.components(separatedBy: "\n")
    if lines.contains(where: { $0.trimmingCharacters(in: .whitespaces) == permissionRule[1].trimmingCharacters(in: .whitespaces) }) {
      return nil
    }
    let keys = lines.indices.filter { lines[$0].hasPrefix("rules:") }
    guard keys.count <= 1 else { throw RuntimeError.permissionsUnreadable }
    guard let key = keys.first else {
      if let last = lines.last, last.isEmpty { lines.removeLast() }
      return (lines + ["rules:"] + permissionRule.map { "  " + $0 } + [""]).joined(separator: "\n")
    }
    let value = lines[key].dropFirst("rules:".count).trimmingCharacters(in: .whitespaces)
    let indent: String
    if value == "[]" {
      indent = "  "
    } else if value.isEmpty || value.hasPrefix("#") {
      // A block list: match the indentation of its first item. Nothing, or
      // the next top-level key, means the list is empty.
      let next = lines[(key + 1)...].first(where: {
        let trimmed = $0.trimmingCharacters(in: .whitespaces)
        return !trimmed.isEmpty && !trimmed.hasPrefix("#")
      })
      if let next, next.trimmingCharacters(in: .whitespaces).hasPrefix("- ") {
        indent = String(next.prefix { $0 == " " })
      } else if next == nil || next?.first?.isWhitespace == false {
        indent = "  "
      } else {
        throw RuntimeError.permissionsUnreadable
      }
    } else {
      throw RuntimeError.permissionsUnreadable
    }
    lines[key] = value == "[]" ? "rules:" : lines[key]
    lines.insert(contentsOf: permissionRule.map { indent + $0 }, at: key + 1)
    return lines.joined(separator: "\n")
  }

  private nonisolated static func canonical(_ path: String) -> String? {
    guard !path.contains("\0"), let resolved = realpath(path, nil) else { return nil }
    defer { free(resolved) }
    return String(cString: resolved)
  }

  private static let descriptor = TaskProviderDescriptor.kiro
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
