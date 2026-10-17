import Foundation
import Observation

/// The version the user was looking at when making a decision. A delayed
/// click must not approve a plan or attempt that replaced that view.
public struct LoopDecisionContext: Equatable, Sendable {
  public let taskID: UUID
  public let runID: UUID?
  public let planRevision: Int
  public init(_ task: LoopTask) {
    taskID = task.id; runID = task.runID; planRevision = task.activeRevision
  }
}

public enum LoopPhase: String, Codable, Equatable, Sendable {
  case legacy, planning, planReady, implementing, awaitingReview, stopping, executionUnknown, paused, completed

  public var title: String {
    switch self {
    case .legacy: "Prototype history"
    case .planning: "Planning"
    case .planReady: "Plan ready"
    case .implementing: "Implementing this step"
    case .awaitingReview: "Waiting for you to review this step"
    case .stopping: "Stopping"
    case .executionUnknown: "Execution state unknown"
    case .paused: "Paused"
    case .completed: "This round has ended"
    }
  }

  public var detail: String {
    switch self {
    case .legacy: "This record came from an early prototype. New tasks use a new goal."
    case .planning: "The agent is reading the project and settling the goal. Nothing is edited in this phase."
    case .planReady: "Add feedback in the original session, or start this step."
    case .implementing: "This round implements only the first planned step, then records its change and checks."
    case .awaitingReview: "Feedback in the original session can trigger a new plan; a redo creates a new attempt."
    case .stopping: "No new work is being scheduled; waiting for the stop receipt of the current turn. Existing changes are kept."
    case .executionUnknown: "The connection is gone, so it cannot confirm the original turn stopped. Interrupt in the original terminal and reconnect."
    case .paused: "Existing content is kept. Return to the original session to add feedback, or start again."
    case .completed: "History is kept. This prototype implements only the first step; later steps are not done. The next task creates a new goal."
    }
  }
}

public extension LoopTask {
  var isOpen: Bool { !abandoned && phase != .legacy && phase != .completed }
  var adoptedPlan: LoopRevision? {
    revisions.indices.contains(activeRevision) ? revisions[activeRevision] : revisions.last
  }

  mutating func beginPlanning(session: String, prompt: String, text: String) {
    sourceSessionID = session
    promptID = prompt
    feedback = text
    failure = nil
    phase = .planning
    runID = UUID()
  }

  mutating func pause(_ reason: String) {
    phase = .paused
    failure = reason
  }
}

/// Runtime connection state is deliberately not restored from disk.
@MainActor @Observable
public final class LoopConnectionState {
  public static let shared = LoopConnectionState()
  nonisolated public static let protocolVersion = 3
  nonisolated public static let leaseDuration: TimeInterval = 10
  public let instanceID = UUID()
  public struct Binding: Equatable, Sendable {
    public var launchID: UUID
    public var sessionID: String?
    public var directory: String?
    public var bridgeID: UUID?
    public var toolsListed = false
    public var heartbeat: Date?
    public var ended = false

    public func isReady(at now: Date) -> Bool {
      sessionID != nil && !ended && bridgeID != nil && toolsListed
        && heartbeat.map { now.timeIntervalSince($0) < LoopConnectionState.leaseDuration } == true
    }
  }
  public private(set) var bindings: [UUID: Binding] = [:]
  public var failure: String?
  public init() {}

  @discardableResult
  public func register(tileID: UUID) -> UUID {
    let launch = UUID()
    bindings[tileID] = Binding(launchID: launch)
    return launch
  }

  public func matches(tileID: UUID, launchID: UUID, instanceID: UUID) -> Bool {
    self.instanceID == instanceID && bindings[tileID]?.launchID == launchID
  }

  @discardableResult
  public func sessionStarted(tileID: UUID, sessionID: String, directory: String) -> Bool {
    guard var binding = bindings[tileID] else { return false }
    // The TUI bridge has a per-PTY launch identity. Reusing it for a different
    // session would let the previous MCP process authorize the new session.
    // Until a protocol-owned session transport exists, require a fresh tile.
    guard !binding.ended, binding.sessionID == nil || binding.sessionID == sessionID.lowercased() else {
      binding.ended = true
      binding.toolsListed = false
      bindings[tileID] = binding
      return false
    }
    binding.sessionID = sessionID.lowercased()
    binding.directory = directory
    binding.ended = false
    bindings[tileID] = binding
    return true
  }

  public func bridgeConnected(tileID: UUID, bridgeID: UUID, listed: Bool, now: Date = Date()) {
    guard var binding = bindings[tileID] else { return }
    if binding.bridgeID != bridgeID { binding.toolsListed = false }
    binding.bridgeID = bridgeID
    binding.toolsListed = binding.toolsListed || listed
    binding.heartbeat = now
    bindings[tileID] = binding
  }

  public func bridgeClosed(tileID: UUID, bridgeID: UUID) {
    guard bindings[tileID]?.bridgeID == bridgeID else { return }
    bindings[tileID]?.heartbeat = nil
    bindings[tileID]?.toolsListed = false
  }

  public func sessionEnded(tileID: UUID, sessionID: String) {
    guard bindings[tileID]?.sessionID == sessionID.lowercased() else { return }
    bindings[tileID]?.ended = true
    bindings[tileID]?.toolsListed = false
  }

  public func remove(tileID: UUID) { bindings[tileID] = nil }

  public func isReady(tileID: UUID, sessionID: String? = nil, now: Date = Date()) -> Bool {
    guard let binding = bindings[tileID], binding.isReady(at: now) else { return false }
    return sessionID == nil || binding.sessionID == sessionID?.lowercased()
  }

  /// Publishes lease expiry even when there are no hook events or visible tiles.
  public func expire(now: Date = Date()) -> Set<UUID> {
    let expired = Set(bindings.compactMap { id, value in
      value.toolsListed && !value.isReady(at: now) && value.heartbeat.map {
        now.timeIntervalSince($0) >= Self.leaseDuration
      } == true ? id : nil
    })
    for id in expired { bindings[id]?.toolsListed = false }
    return expired
  }
}
