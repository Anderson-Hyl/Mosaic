import Foundation

/// The explicit, user-picked binding of an unbound Prime tile to one existing
/// Prime session. The pick is the only evidence: nothing here chooses by
/// recency, cwd or name. Every check runs again in the reducer, so a stale
/// picker row cannot bind anything the current canvas would refuse.
public enum PrimeManualBinding {
  public enum Failure: Error, Equatable, LocalizedError, Sendable {
    case notAnUnboundPrimeTile
    case taskSession
    case notLive
    case childSession
    case alreadyBoundToTile
    case alreadyBoundToTask
    case invalidSession(PrimeTaskError)

    public var errorDescription: String? {
      switch self {
      case .notAnUnboundPrimeTile: "Only a Prime tile without a bound conversation can be bound."
      case .taskSession: "This tile belongs to a task. Its conversation has not been replaced."
      case .notLive: "Only a live Prime session can be bound. Nothing was changed."
      case .childSession: "A sub-session cannot be bound to a tile."
      case .alreadyBoundToTile: "That Prime session is already bound to another tile."
      case .alreadyBoundToTask: "That Prime session already belongs to a task."
      case let .invalidSession(error):
        (error.errorDescription ?? "The session did not validate.") + " Nothing was changed."
      }
    }
  }

  /// Whether the tile may be bound at all (used to offer the menu row).
  public static func isBindable(_ node: CanvasNode, taskOwners: Set<CanvasNodeID>) -> Bool {
    guard node.kind == .agent, let configuration = node.agentConfiguration,
      configuration.tool == .prime, configuration.sessionFile == nil,
      configuration.requiresExplicitResume != true,
      !taskOwners.contains(node.id)
    else { return false }
    return true
  }

  /// Whether the tile holds a Prime binding that can be cleared by hand.
  public static func isClearable(_ node: CanvasNode, taskOwners: Set<CanvasNodeID>) -> Bool {
    guard node.kind == .agent, let configuration = node.agentConfiguration,
      configuration.tool == .prime, configuration.sessionFile != nil,
      configuration.requiresExplicitResume != true,
      !taskOwners.contains(node.id)
    else { return false }
    return true
  }

  /// Who already holds this durable session: another tile, or a Task's owner.
  public static func holder(
    of sessionID: UUID, excluding tileID: CanvasNodeID, nodes: [CanvasNode], taskOwners: Set<CanvasNodeID>
  ) -> Failure? {
    for node in nodes where node.id != tileID {
      guard node.agentConfiguration?.sessionID == sessionID else { continue }
      return taskOwners.contains(node.id)
        ? .alreadyBoundToTask : .alreadyBoundToTile
    }
    return nil
  }

  public static func validate(
    tileID: CanvasNodeID, session: PrimeSessionDiscovery.ListedSession,
    nodes: [CanvasNode], taskOwners: Set<CanvasNodeID>
  ) -> Result<PrimeTaskSessionReference, Failure> {
    guard let node = nodes.first(where: { $0.id == tileID }),
      let configuration = node.agentConfiguration, configuration.tool == .prime
    else { return .failure(.notAnUnboundPrimeTile) }
    if taskOwners.contains(tileID) { return .failure(.taskSession) }
    guard isBindable(node, taskOwners: taskOwners),
      configuration.sessionID == nil || configuration.sessionID == session.sessionID
    else { return .failure(.notAnUnboundPrimeTile) }
    guard !session.isChild else { return .failure(.childSession) }
    guard session.lifecycle == "live" else { return .failure(.notLive) }
    if let held = holder(of: session.sessionID, excluding: tileID, nodes: nodes, taskOwners: taskOwners) {
      return .failure(held)
    }
    do {
      return .success(try PrimeTaskSessionReference(
        sessionID: session.sessionID, sessionFile: session.sessionFile,
        workingDirectory: session.workingDirectory))
    } catch let error as PrimeTaskError {
      return .failure(.invalidSession(error))
    } catch {
      return .failure(.invalidSession(.session(.invalidSessionFile)))
    }
  }
}
