import Darwin
import Foundation
import MosaicCanvas
import MosaicCore

@MainActor
final class PiTaskRuntime {
  enum RuntimeError: Error, LocalizedError {
    case missingDependencies
    case invalidFolder
    case alreadyRunning
    case unconfirmed

    var errorDescription: String? {
      switch self {
      case .missingDependencies: "Pi or Plannotator is not installed, or the Mosaic Pi bridge is missing. Nothing was installed."
      case .invalidFolder: "Choose an existing absolute project folder."
      case .alreadyRunning: "This task conversation already has a running owner. It has not been restarted."
      case .unconfirmed: "The Pi conversation has not confirmed this launch. It has not been replaced."
      }
    }
  }

  struct Launch {
    let task: MosaicTask
    let sessionID: UUID
    let directory: String
    let sessionDirectory: URL
    let capability: String
    let configurationFile: URL
    var sessionFile: String?
    var confirmed = false
    var durable = false
  }

  private var launches: [UUID: Launch] = [:]
  private let terminals: TerminalSessionStore
  private let supportDirectory: URL
  private let extensionURL: URL?
  private let executable: (String) -> String?
  var endpoint: String?
  var browser: String?

  init(
    terminals: TerminalSessionStore, supportDirectory: URL,
    extensionURL: URL? = Bundle.module.url(forResource: "extension", withExtension: "mjs", subdirectory: "PiTask"),
    executable: @escaping (String) -> String? = PiTaskRuntime.findExecutable
  ) {
    self.terminals = terminals
    self.supportDirectory = supportDirectory
    self.extensionURL = extensionURL
    self.executable = executable
  }

  nonisolated static func projectDirectory(_ path: String) throws -> String {
    guard !path.contains("\0"), (path as NSString).isAbsolutePath,
      let resolved = realpath(path, nil)
    else { throw RuntimeError.invalidFolder }
    defer { free(resolved) }
    return String(cString: resolved)
  }

  func checkDependencies(directory: String) throws {
    var isDirectory: ObjCBool = false
    guard !directory.contains("\0"), (directory as NSString).isAbsolutePath,
      FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory), isDirectory.boolValue
    else { throw RuntimeError.invalidFolder }
    guard let extensionURL, FileManager.default.fileExists(atPath: extensionURL.path),
      executable("pi") != nil, executable("plannotator") != nil, endpoint != nil, browser != nil
    else { throw RuntimeError.missingDependencies }
  }

  func start(task: MosaicTask, owner: CanvasNode, recovering: Bool) throws {
    let configuration = try TaskSessionBinding.configuration(for: owner)
    guard configuration.tool == .pi, let sessionID = configuration.sessionID,
      let directory = configuration.workingDirectory, owner.id == task.sessionTileID
    else { throw RuntimeError.unconfirmed }
    try checkDependencies(directory: directory)
    guard !terminals.isRunning(owner.id) else { throw RuntimeError.alreadyRunning }
    if recovering {
      guard let file = configuration.sessionFile else { throw RuntimeError.unconfirmed }
      _ = try PiTaskSessionReference(sessionID: sessionID, sessionFile: file, workingDirectory: directory)
    } else if configuration.sessionFile != nil {
      throw RuntimeError.unconfirmed
    }
    guard let endpoint, let browser, let extensionURL, let pi = executable("pi"),
      let plannotator = executable("plannotator")
    else { throw RuntimeError.missingDependencies }
    let sessionDirectory = supportDirectory.appendingPathComponent("PiTaskSessions/" + sessionID.uuidString.lowercased())
    try FileManager.default.createDirectory(at: sessionDirectory, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    let launchDirectory = supportDirectory.appendingPathComponent("TaskLaunches")
    try FileManager.default.createDirectory(at: launchDirectory, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    let configurationFile = launchDirectory.appendingPathComponent(UUID().uuidString + ".json")
    let capability = UUID().uuidString + UUID().uuidString
    let payload: [String: Any] = [
      "taskID": task.id.uuidString, "sessionID": sessionID.uuidString.lowercased(),
      "capability": capability, "socketPath": endpoint, "browser": browser,
      "workingDirectory": directory, "sessionDirectory": sessionDirectory.path,
      "sessionFile": configuration.sessionFile as Any? ?? NSNull(),
      "goal": recovering ? NSNull() : task.goal as Any, "title": task.title,
      "plannotator": plannotator,
    ]
    try JSONSerialization.data(withJSONObject: payload).write(to: configurationFile, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: configurationFile.path)
    let quote = { (value: String) in AgentLaunch.shellQuoted(value)! }
    var arguments = ["--offline", "--no-extensions", "--no-skills", "--no-prompt-templates", "--extension", extensionURL.path]
    if recovering, let file = configuration.sessionFile {
      arguments += ["--session", file]
    } else {
      arguments += ["--session-id", sessionID.uuidString.lowercased(), "--session-dir", sessionDirectory.path]
    }
    let binaryDirectories = [pi, plannotator].map { URL(fileURLWithPath: $0).deletingLastPathComponent().path }
    let command = "PATH=" + quote(binaryDirectories.joined(separator: ":")) + ":\"$PATH\" "
      + "MOSAIC_TASK_LAUNCH_FILE=" + quote(configurationFile.path)
      + " exec " + quote(pi) + " " + arguments.map(quote).joined(separator: " ")
    launches[task.id] = Launch(
      task: task, sessionID: sessionID, directory: directory, sessionDirectory: sessionDirectory,
      capability: capability, configurationFile: configurationFile, sessionFile: configuration.sessionFile
    )
    _ = terminals.startOrReuse(for: owner.id, workingDirectory: directory, startupCommand: command)
  }

  func confirm(
    task: MosaicTask, capability: String, sessionID: UUID, sessionFile: String,
    directory: String, durable: Bool
  ) throws {
    guard var launch = launches[task.id], launch.task == task, launch.capability == capability,
      launch.sessionID == sessionID, launch.directory == directory,
      terminals.isRunning(task.sessionTileID), (sessionFile as NSString).isAbsolutePath
    else { throw RuntimeError.unconfirmed }
    if let expected = launch.sessionFile {
      guard expected == sessionFile else { throw RuntimeError.unconfirmed }
    } else {
      guard URL(fileURLWithPath: sessionFile).deletingLastPathComponent().standardizedFileURL.path == launch.sessionDirectory.standardizedFileURL.path
      else { throw RuntimeError.unconfirmed }
    }
    if durable {
      _ = try PiTaskSessionReference(sessionID: sessionID, sessionFile: sessionFile, workingDirectory: directory)
    }
    launch.sessionFile = sessionFile
    launch.confirmed = true
    launch.durable = launch.durable || durable
    launches[task.id] = launch
  }

  func requireConfirmed(task: MosaicTask, owner: CanvasNode?, capability: String?) throws {
    guard let launch = launches[task.id], launch.task == task, launch.confirmed, launch.durable,
      launch.capability == capability, terminals.isRunning(task.sessionTileID),
      owner?.id == task.sessionTileID,
      let configuration = owner?.agentConfiguration, configuration.tool == .pi,
      configuration.sessionID == launch.sessionID, configuration.workingDirectory == launch.directory,
      configuration.sessionFile == launch.sessionFile
    else { throw RuntimeError.unconfirmed }
  }

  func requireReviewHandoff(
    task: MosaicTask, owner: CanvasNode?, capability: String?, handoff: TaskReviewHandoff
  ) throws -> TaskReviewReceipt {
    try requireConfirmed(task: task, owner: owner, capability: capability)
    guard let launch = launches[task.id], handoff.taskID == task.id,
      handoff.sessionID == launch.sessionID, handoff.sessionFile == launch.sessionFile,
      handoff.workingDirectory == launch.directory
    else { throw RuntimeError.unconfirmed }
    return try TaskReviewReceipt.read(handoff: handoff)
  }

  func requireActive(task: MosaicTask, owner: CanvasNode?) throws {
    guard let launch = launches[task.id] else { throw RuntimeError.unconfirmed }
    try requireConfirmed(task: task, owner: owner, capability: launch.capability)
  }

  func removeLaunchFiles() {
    for launch in launches.values { try? FileManager.default.removeItem(at: launch.configurationFile) }
    launches.removeAll()
  }

  nonisolated private static func findExecutable(_ name: String) -> String? {
    let directories = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
      + ["/opt/homebrew/bin", "/usr/local/bin", NSHomeDirectory() + "/.local/bin"]
    return directories.map { URL(fileURLWithPath: $0).appendingPathComponent(name).path }
      .first { FileManager.default.isExecutableFile(atPath: $0) }
  }
}
