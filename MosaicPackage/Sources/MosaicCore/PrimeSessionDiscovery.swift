import Foundation

/// Finds which Prime session a tile's own `prime-agent` process is running, so
/// the tile can later resume that exact session.
///
/// Identity comes from the process tree only: a listed session counts when its
/// `workerPid` is one of the tile's PTY-tree pids. Recency, "newest in this
/// folder" and name similarity are never evidence. Anything short of exactly
/// one valid match leaves the tile unbound.
public enum PrimeSessionDiscovery {
  /// One row of `prime-agent list --json` (`sessions[]`), reduced to the
  /// fields matching needs. Rows without a usable durable UUID are dropped.
  public struct ListedSession: Equatable, Sendable {
    public var sessionID: UUID
    public var sessionFile: String
    public var workingDirectory: String
    public var workerPid: Int32?
    public var lifecycle: String
    public var attachedClients: Int
    /// Sub-sessions (RLM children) are not a tile's own conversation.
    public var isChild: Bool
    /// The daemon's live agent id (`list --json` `id`), the argument `send` takes.
    public var agentID: String?
    /// The conversation's first user message, for the manual picker's row.
    public var firstMessage: String?

    public init(
      sessionID: UUID, sessionFile: String, workingDirectory: String, workerPid: Int32?,
      lifecycle: String = "live", attachedClients: Int = 1, isChild: Bool = false,
      agentID: String? = nil, firstMessage: String? = nil
    ) {
      self.firstMessage = firstMessage
      self.agentID = agentID
      self.sessionID = sessionID
      self.sessionFile = sessionFile
      self.workingDirectory = workingDirectory
      self.workerPid = workerPid
      self.lifecycle = lifecycle
      self.attachedClients = attachedClients
      self.isChild = isChild
    }
  }

  public enum Outcome: Equatable, Sendable {
    /// Exactly one live session belongs to this tile's process tree and its
    /// file passed `PrimeTaskSessionReference` validation.
    case bound(PrimeTaskSessionReference)
    /// Nothing in the tile's process tree is a listed session, or the only
    /// candidate failed a check. Nothing is recorded.
    case unbound
    /// More than one distinct session claims this tile's process tree.
    case ambiguous
  }

  /// Parses `prime-agent list --json`. Returns nil when the text is not the
  /// expected `{"sessions": [...]}` document.
  public static func parse(_ data: Data) -> [ListedSession]? {
    guard let document = try? JSONDecoder().decode(Document.self, from: data) else { return nil }
    return document.sessions.compactMap { row in
      guard let rawID = row.sessionId, let id = UUID(uuidString: rawID),
        let file = row.sessionFile, let cwd = row.cwd
      else { return nil }
      return ListedSession(
        sessionID: id, sessionFile: file, workingDirectory: cwd, workerPid: row.workerPid,
        lifecycle: row.lifecycle ?? "", attachedClients: row.attachedClients ?? 0,
        isChild: row.parentSessionId != nil || (row.rlmDepth ?? 0) > 0, agentID: row.id,
        firstMessage: row.firstMessage)
    }
  }

  /// - Parameters:
  ///   - treePids: the tile's shell, its descendants and its foreground group.
  ///   - tileWorkingDirectory: where the tile started Prime. When known, a
  ///     session in another folder is rejected rather than trusted.
  ///   - boundElsewhere: durable ids already stored on other tiles.
  public static func match(
    treePids: Set<Int32>,
    sessions: [ListedSession],
    tileWorkingDirectory: String?,
    boundElsewhere: Set<UUID> = []
  ) -> Outcome {
    guard !treePids.isEmpty else { return .unbound }
    let tileDirectory = AgentSessionLocator.normalizedPath(tileWorkingDirectory)
    let claimants = sessions.filter { session in
      guard !session.isChild, session.lifecycle == "live", session.attachedClients > 0,
        let pid = session.workerPid, treePids.contains(pid)
      else { return false }
      return true
    }
    let distinct = Set(claimants.map(\.sessionID))
    if distinct.count > 1 { return .ambiguous }
    guard let session = claimants.first, !boundElsewhere.contains(session.sessionID) else {
      return .unbound
    }
    if let tileDirectory,
      AgentSessionLocator.normalizedPath(session.workingDirectory) != tileDirectory
    {
      return .unbound
    }
    guard let reference = try? PrimeTaskSessionReference(
      sessionID: session.sessionID, sessionFile: session.sessionFile,
      workingDirectory: session.workingDirectory)
    else { return .unbound }
    return .bound(reference)
  }

  private struct Document: Decodable {
    var sessions: [Row]
  }

  private struct Row: Decodable {
    var id: String?
    var sessionId: String?
    var sessionFile: String?
    var cwd: String?
    var workerPid: Int32?
    var lifecycle: String?
    var attachedClients: Int?
    var parentSessionId: String?
    var rlmDepth: Int?
    var firstMessage: String?
  }
}

extension AgentTileConfiguration {
  /// The durable record of a discovered Prime session. Keeps the tile's profile.
  public func bindingPrimeSession(_ reference: PrimeTaskSessionReference) -> AgentTileConfiguration {
    AgentTileConfiguration(
      tool: .prime, sessionID: reference.sessionID, workingDirectory: reference.workingDirectory,
      profile: profile, sessionFile: reference.sessionFile)
  }
}
