import Foundation

/// How Mosaic recognizes an agent CLI that the user started inside a shell,
/// rather than from an agent tile's startup command.
public enum AgentHostDiscovery {
  public struct ProcessSnapshot: Equatable, Sendable {
    public var pid: Int32
    public var executableName: String
    public var arguments: [String]

    public init(pid: Int32, executableName: String, arguments: [String] = []) {
      self.pid = pid
      self.executableName = executableName
      self.arguments = arguments
    }
  }

  /// Returns a configuration only when the session id is known. Guessing
  /// would resume the wrong conversation after quit.
  public static func configuration(
    processes: [ProcessSnapshot],
    locator: AgentSessionLocator,
    workingDirectory: String?,
    excluding bound: Set<UUID> = [],
    createdAfter: Date = .distantPast
  ) -> AgentTileConfiguration? {
    let pids = Set(processes.map(\.pid))
    if let session = locator.grokSession(matchingPids: pids) {
      return AgentTileConfiguration(
        tool: .grok,
        sessionID: session.sessionID,
        workingDirectory: Self.storedDirectory(
          session.workingDirectory,
          relativeTo: workingDirectory
        )
      )
    }

    for process in processes {
      guard let tool = AgentTool.hosted(in: process), tool != .pi else { continue }
      if let parsed = AgentTool.sessionID(inArguments: process.arguments) {
        return AgentTileConfiguration(
          tool: tool,
          sessionID: parsed
        )
      }
      switch tool {
      case .grok, .pi, .prime, .kiro, .generic:
        continue
      case .claude:
        if let id = locator.newestClaudeSessionID(
          workingDirectory: workingDirectory,
          excluding: bound,
          createdAfter: createdAfter
        ) {
          return AgentTileConfiguration(tool: .claude, sessionID: id)
        }
      case .codex:
        if let id = locator.newestCodexSessionID(
          workingDirectory: workingDirectory,
          excluding: bound,
          createdAfter: createdAfter
        ) {
          return AgentTileConfiguration(tool: .codex, sessionID: id)
        }
      }
    }
    return nil
  }

  static func storedDirectory(_ session: String?, relativeTo tile: String?) -> String? {
    let sessionPath = AgentSessionLocator.trimmedPath(session)
    let tilePath = AgentSessionLocator.trimmedPath(tile)
    guard let sessionPath, sessionPath != tilePath else { return nil }
    return sessionPath
  }
}

extension AgentTool {
  public init?(executableName: String) {
    let name = URL(fileURLWithPath: executableName).lastPathComponent.lowercased()
    self.init(rawValue: name)
  }

  public static func hosted(in process: AgentHostDiscovery.ProcessSnapshot) -> AgentTool? {
    if let tool = AgentTool(executableName: process.executableName) {
      return tool
    }
    for argument in process.arguments {
      if let tool = AgentTool(executableName: argument) {
        return tool
      }
    }
    return nil
  }

  public static func sessionID(inArguments arguments: [String]) -> UUID? {
    let flags: Set<String> = ["--session-id", "--resume", "resume"]
    var index = arguments.startIndex
    while index < arguments.endIndex {
      let argument = arguments[index]
      if flags.contains(argument) {
        let next = arguments.index(after: index)
        if next < arguments.endIndex, let id = UUID(uuidString: arguments[next]) {
          return id
        }
      } else {
        for prefix in ["--session-id=", "--resume="] where argument.hasPrefix(prefix) {
          let value = String(argument.dropFirst(prefix.count))
          if let id = UUID(uuidString: value) {
            return id
          }
        }
      }
      index = arguments.index(after: index)
    }
    return nil
  }
}
