import Foundation

public struct LoopPlanStep: Equatable, Sendable, Codable {
  public enum Relation: String, Equatable, Sendable, Codable {
    case carried
    case inserted
    case removed
  }

  public var id: UUID
  public var name: String
  public var relation: Relation
  public var formerNumber: Int?

  public init(id: UUID, name: String, relation: Relation, formerNumber: Int? = nil) {
    self.id = id
    self.name = name
    self.relation = relation
    self.formerNumber = formerNumber
  }
}

public struct LoopDisplay: Equatable, Sendable {
  public var pinned: Bool
  public var folded: Bool

  public init(pinned: Bool, folded: Bool) {
    self.pinned = pinned
    self.folded = folded
  }

  public static let plain = LoopDisplay(pinned: false, folded: false)
}

public struct LoopRecordReuse: Equatable, Sendable, Codable {
  public var attemptID: UUID
  public var recordPlanRevision: Int
  public var adoptedPlanRevision: Int

  public init(attemptID: UUID, recordPlanRevision: Int, adoptedPlanRevision: Int) {
    self.attemptID = attemptID
    self.recordPlanRevision = recordPlanRevision
    self.adoptedPlanRevision = adoptedPlanRevision
  }
}

public struct LoopStepAcceptance: Equatable, Sendable, Codable {
  public var attemptID: UUID
  public var planRevision: Int
  public var codeFingerprint: String
  public var limitation: String

  public init(attemptID: UUID, planRevision: Int, codeFingerprint: String, limitation: String) {
    self.attemptID = attemptID
    self.planRevision = planRevision
    self.codeFingerprint = codeFingerprint
    self.limitation = limitation
  }
}

/// One reading of the live step. The goal line and both output tiles take their judgment from here.
public struct LoopStepProjection: Equatable, Sendable {
  public enum Decision: Equatable, Sendable {
    case limitedAccept(limitation: String)
  }

  public static let observationOpen = "人工观察未完成"
  public static let unverifiedChange = "当前改动尚未验证"
  public static let accepted = "已接受"
  public static let recheck = "原记录待核对"
  public static let removed = "已移出"
  public static let removedAccepted = "已接受 · 已移出"

  /// This prototype carries one live step, so the step id is the task id.
  public var stepID: UUID
  public var name: String
  public var index: Int
  public var count: Int
  public var judgment: String
  public var headline: String
  public var attemptNumber: Int
  public var attemptID: UUID
  public var planVersion: Int
  public var codeVersion: String
  public var limitation: String?
  public var observation: String?
  public var decision: Decision?
  public var isHistory: Bool
  public var liveAttemptNumber: Int
  public var displayMark: String?

  public var visibleJudgment: String {
    guard let displayMark else { return judgment }
    return "\(judgment) · \(displayMark)"
  }

  /// Pin is a display mark. The stored judgment stays 「已接受」.
  public func marked(_ display: LoopDisplay) -> LoopStepProjection {
    guard display.pinned, judgment == Self.accepted || judgment == Self.removedAccepted else { return self }
    var copy = self
    copy.displayMark = "已钉住"
    if let range = copy.headline.range(of: judgment, options: .backwards) {
      copy.headline.replaceSubrange(range, with: copy.visibleJudgment)
    }
    return copy
  }

  /// The latest attempt. Browsing an older attempt does not change this.
  public static func current(_ task: LoopTask) -> LoopStepProjection? {
    guard !task.abandoned,
      task.phase == .awaitingReview || task.phase == .paused || task.acceptance != nil,
      task.selectedRevision == task.activeRevision,
      let revision = task.adoptedPlan,
      let attemptIndex = task.attempts.indices.last
    else { return nil }
    let attempt = task.attempts[attemptIndex]
    let placed = revision.planSteps ?? []
    let removed = revision.removedSteps ?? []
    let names = revision.steps?.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? []
    let livePlaced = placed.first { $0.id == task.id }
    let liveRemoved = removed.first { $0.id == task.id }
    let count = placed.isEmpty ? max(names.count, 1) : placed.count
    let index = livePlaced.flatMap { step in placed.firstIndex { $0.id == step.id }.map { $0 + 1 } }
      ?? liveRemoved?.formerNumber ?? 1
    let name = livePlaced?.name ?? liveRemoved?.name ?? revision.stepTitle
    let recordRevision = task.revisions.indices.contains(attempt.planRevision)
      ? task.revisions[attempt.planRevision] : nil
    let gap = recordRevision?.observationGap ?? revision.observationGap
    let failed = attempt.checks.contains { $0.verdict == "失败" || ($0.exitCode != nil && $0.exitCode != 0) }
    let passed = attempt.checks.contains { $0.exitCode == 0 && $0.verdict == "通过" }
    let hasChange = !attempt.groups.isEmpty
    let acceptance = task.acceptance
    let acceptanceMatches = acceptance?.attemptID == attempt.id
      && acceptance?.codeFingerprint == attempt.snapshot.fingerprint

    let judgment: String
    let limitation: String?
    let decision: Decision?
    let reuseKept = task.recordReuse?.attemptID == attempt.id
      && task.recordReuse?.recordPlanRevision == attempt.planRevision
      && task.recordReuse?.adoptedPlanRevision == task.activeRevision
    let planMoved = !reuseKept && attempt.planRevision != task.activeRevision && (hasChange || !attempt.checks.isEmpty)
    if liveRemoved != nil {
      judgment = acceptanceMatches ? Self.removedAccepted : Self.removed
      limitation = acceptance?.limitation
      decision = nil
    } else if planMoved {
      judgment = Self.recheck
      limitation = nil
      decision = nil
    } else if acceptanceMatches, let acceptance {
      judgment = Self.accepted
      limitation = acceptance.limitation
      decision = nil
    } else if (task.phase == .awaitingReview || task.phase == .paused), let gap, attempt.outcome == .recorded, passed, !failed {
      judgment = Self.observationOpen
      limitation = gap
      decision = task.phase == .awaitingReview ? .limitedAccept(limitation: gap) : nil
    } else if (task.phase == .awaitingReview || task.phase == .paused), let gap, attempt.outcome == .recorded, hasChange, !passed, !failed {
      judgment = Self.unverifiedChange
      limitation = gap
      decision = nil
    } else {
      return nil
    }
    let planVersion = attempt.planRevision + 1
    let attemptNumber = attemptIndex + 1
    let headline = liveRemoved == nil
      ? "第 \(index) / \(count) 步 · \(judgment)"
      : "原 \(index) · \(judgment)"
    return LoopStepProjection(
      stepID: task.id,
      name: name,
      index: index,
      count: count,
      judgment: judgment,
      headline: headline,
      attemptNumber: attemptNumber,
      attemptID: attempt.id,
      planVersion: planVersion,
      codeVersion: attempt.snapshot.label,
      limitation: limitation,
      observation: attempt.observation,
      decision: decision,
      isHistory: false,
      liveAttemptNumber: attemptNumber,
      displayMark: nil
    )
  }

  /// The attempt on screen. An older attempt stays labeled as history.
  public static func reading(_ task: LoopTask) -> LoopStepProjection? {
    guard task.attempts.count > 1, task.selectedAttempt < task.attempts.count - 1 else { return current(task) }
    guard !task.abandoned, task.selectedRevision == task.activeRevision,
      let revision = task.adoptedPlan,
      task.attempts.indices.contains(task.selectedAttempt)
    else { return nil }
    let names = revision.steps?.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? []
    let attempt = task.attempts[task.selectedAttempt]
    let liveAttemptNumber = task.attempts.count
    let judgment = "历史记录 · 不作为尝试 \(liveAttemptNumber) 的通过"
    return LoopStepProjection(
      stepID: task.id,
      name: revision.stepTitle,
      index: 1,
      count: max(names.count, 1),
      judgment: judgment,
      headline: "第 1 / \(max(names.count, 1)) 步 · \(judgment)",
      attemptNumber: task.selectedAttempt + 1,
      attemptID: attempt.id,
      planVersion: task.activeRevision + 1,
      codeVersion: attempt.snapshot.label,
      limitation: nil,
      observation: attempt.observation,
      decision: nil,
      isHistory: true,
      liveAttemptNumber: liveAttemptNumber,
      displayMark: nil
    )
  }
}
