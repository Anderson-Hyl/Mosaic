import Foundation

public struct MosaicTask: Equatable, Identifiable, Sendable {
  public var id: UUID
  public var title: String
  public var goal: String
  public var sourceTileID: CanvasNodeID
  public var sessionTileID: CanvasNodeID
  public var createdAt: Date

  public init(
    id: UUID = UUID(), title: String, goal: String,
    sourceTileID: CanvasNodeID, sessionTileID: CanvasNodeID,
    createdAt: Date = Date()
  ) {
    self.id = id
    self.title = title
    self.goal = goal
    self.sourceTileID = sourceTileID
    self.sessionTileID = sessionTileID
    self.createdAt = createdAt
  }
}

public struct TaskReviewBinding: Equatable, Sendable, Codable {
  public var taskID: UUID

  public init(taskID: UUID) {
    self.taskID = taskID
  }
}

public enum TaskSessionError: Error, Equatable, LocalizedError, Sendable {
  case missingOwner
  case unconfirmedSession
  case sessionUnavailable
  case ownerAlreadyBound

  public var errorDescription: String? {
    switch self {
    case .missingOwner: "The task's session tile is missing. Its conversation has not been replaced."
    case .unconfirmedSession: "Choose an agent tile with an explicit conversation ID."
    case .sessionUnavailable: "The bound conversation is unavailable. It has not been replaced."
    case .ownerAlreadyBound: "This session tile already belongs to a task."
    }
  }
}

public enum TaskSessionBinding {
  public static func configuration(for owner: CanvasNode?) throws -> AgentTileConfiguration {
    guard let owner else { throw TaskSessionError.missingOwner }
    guard let configuration = owner.agentConfiguration, configuration.sessionID != nil else {
      throw TaskSessionError.unconfirmedSession
    }
    return configuration
  }

  /// Pi (review bridge), Codex, Grok, Claude and Kiro (blocking MCP) and Prime (`plannotator-prime`) have a review adapter.
  /// A generic CLI is never offered: its id is Mosaic's own and nothing validates a session for it.
  /// Do not offer a conversation that would enter Task
  /// without a way to open a review. A Prime conversation is offered only with
  /// an explicit durable ID and a session file that validates for that ID.
  public static func availableOwners(in nodes: [CanvasNode], tasks: [MosaicTask]) -> [CanvasNode] {
    nodes.filter { node in
      guard !tasks.contains(where: { $0.sessionTileID == node.id }),
        let configuration = node.agentConfiguration, configuration.sessionID != nil
      else { return false }
      switch configuration.tool {
      case .pi: return true
      case .prime: return primeReference(for: configuration) != nil
      case .codex: return codexReference(for: configuration) != nil
      case .grok: return grokReference(for: configuration) != nil
      case .claude: return claudeReference(for: configuration) != nil
      case .kiro: return kiroReference(for: configuration) != nil
      default: return false
      }
    }
  }

  /// The exact Codex conversation named by a configuration. Needs an id adopted
  /// from Codex's own tool call and the rollout file that validates for it;
  /// never a folder or recency guess.
  public static func codexReference(for configuration: AgentTileConfiguration) -> CodexTaskSessionReference? {
    guard configuration.tool == .codex, let sessionID = configuration.sessionID,
      let sessionFile = configuration.sessionFile, let directory = configuration.workingDirectory
    else { return nil }
    return try? CodexTaskSessionReference(
      sessionID: sessionID, sessionFile: sessionFile, workingDirectory: directory)
  }

  /// The exact Grok session named by a configuration: the id Mosaic chose and
  /// the `summary.json` that validates for it. Never a folder or recency guess.
  public static func grokReference(for configuration: AgentTileConfiguration) -> GrokTaskSessionReference? {
    guard configuration.tool == .grok, let sessionID = configuration.sessionID,
      let sessionFile = configuration.sessionFile, let directory = configuration.workingDirectory
    else { return nil }
    return try? GrokTaskSessionReference(
      sessionID: sessionID, sessionFile: sessionFile, workingDirectory: directory)
  }

  /// The exact Claude transcript named by a configuration: the id Mosaic chose
  /// and the `<id>.jsonl` that validates for it. Never a folder or recency guess.
  public static func claudeReference(for configuration: AgentTileConfiguration) -> ClaudeTaskSessionReference? {
    guard configuration.tool == .claude, let sessionID = configuration.sessionID,
      let sessionFile = configuration.sessionFile, let directory = configuration.workingDirectory
    else { return nil }
    return try? ClaudeTaskSessionReference(
      sessionID: sessionID, sessionFile: sessionFile, workingDirectory: directory)
  }

  /// The exact Kiro session named by a configuration: the id adopted from its
  /// session lock and the `session.json` that validates for it.
  public static func kiroReference(for configuration: AgentTileConfiguration) -> KiroTaskSessionReference? {
    guard configuration.tool == .kiro, let sessionID = configuration.sessionID,
      let sessionFile = configuration.sessionFile, let directory = configuration.workingDirectory
    else { return nil }
    return try? KiroTaskSessionReference(
      sessionID: sessionID, sessionFile: sessionFile, workingDirectory: directory)
  }

  /// The exact Prime conversation named by a configuration, or nil when the ID,
  /// session file or directory is missing or does not validate.
  public static func primeReference(for configuration: AgentTileConfiguration) -> PrimeTaskSessionReference? {
    guard configuration.tool == .prime, let sessionID = configuration.sessionID,
      let sessionFile = configuration.sessionFile, let directory = configuration.workingDirectory
    else { return nil }
    return try? PrimeTaskSessionReference(
      sessionID: sessionID, sessionFile: sessionFile, workingDirectory: directory)
  }
}

public struct PlannotatorReviewURL: Equatable, Sendable {
  public let rawValue: String
  public let url: URL

  public init?(_ rawValue: String) {
    guard !rawValue.contains(where: \.isWhitespace),
      let parts = URLComponents(string: rawValue),
      parts.scheme == "http", parts.user == nil, parts.password == nil,
      let host = parts.host?.lowercased(),
      ["localhost", "127.0.0.1", "[::1]", "::1"].contains(host),
      let port = parts.port, (1...65535).contains(port),
      let url = URL(string: rawValue)
    else { return nil }
    self.rawValue = rawValue
    self.url = url
  }

  public func allowsNavigation(to url: URL) -> Bool {
    url.scheme == self.url.scheme && url.host() == self.url.host()
      && url.port == self.url.port && url.user() == nil && url.password() == nil
  }
}
