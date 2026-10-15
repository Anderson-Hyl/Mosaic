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
    case .legacy: "原型历史"
    case .planning: "正在规划"
    case .planReady: "计划就绪"
    case .implementing: "正在实施这一步"
    case .awaitingReview: "等待查看本步结果"
    case .stopping: "正在停止"
    case .executionUnknown: "执行状态未知"
    case .paused: "已暂停"
    case .completed: "本轮已结束"
    }
  }

  public var detail: String {
    switch self {
    case .legacy: "这是早期原型留下的记录。新任务会使用新的目标。"
    case .planning: "Agent 正在阅读项目和明确目标，此阶段不会实施修改。"
    case .planReady: "可以在原会话补充意见，或开始这一步。"
    case .implementing: "本轮只实施计划中的第一步，然后记录改动与检查。"
    case .awaitingReview: "在原会话提出意见可以重新规划；重做会创建新的尝试。"
    case .stopping: "已停止安排新动作，等待当前回合的停止回执。已有改动会保留。"
    case .executionUnknown: "接入已失效，不能确认原回合是否停止。请在原终端中断并重新接入。"
    case .paused: "保留已有内容。回到原会话补充意见，或重新开始。"
    case .completed: "历史保留。本原型只实施第一步，其余步骤不表示已完成。下一条任务会创建新的目标。"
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
