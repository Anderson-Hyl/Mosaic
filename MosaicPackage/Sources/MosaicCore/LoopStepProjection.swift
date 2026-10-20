import CryptoKit
import Foundation

enum LoopStepIdentity {
  static func id(taskID: UUID, index: Int) -> UUID {
    if index == 0 { return taskID }
    let digest = Array(SHA256.hash(data: Data("\(taskID.uuidString.lowercased())#\(index)".utf8)))
    let bytes = (0..<16).map { offset -> UInt8 in
      var byte = digest[offset]
      if offset == 6 { byte = (byte & 0x0F) | 0x50 }
      if offset == 8 { byte = (byte & 0x3F) | 0x80 }
      return byte
    }
    return UUID(uuid: (
      bytes[0], bytes[1], bytes[2], bytes[3],
      bytes[4], bytes[5], bytes[6], bytes[7],
      bytes[8], bytes[9], bytes[10], bytes[11],
      bytes[12], bytes[13], bytes[14], bytes[15]
    ))
  }
}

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
  /// Stable IDs of earlier steps this step depends on. Only meaningful when
  /// the revision records explicit dependencies.
  public var dependsOn: [UUID]
  /// A reading marker, not a gate. Key steps are the ones a reviewer should
  /// look at first; they do not change execution or acceptance.
  public var isKey: Bool
  public var keyReason: String?

  public init(
    id: UUID, name: String, relation: Relation, formerNumber: Int? = nil,
    dependsOn: [UUID] = [], isKey: Bool = false, keyReason: String? = nil
  ) {
    self.id = id
    self.name = name
    self.relation = relation
    self.formerNumber = formerNumber
    self.dependsOn = dependsOn
    self.isKey = isKey
    let reason = keyReason?.trimmingCharacters(in: .whitespacesAndNewlines)
    self.keyReason = reason?.isEmpty == false ? reason : nil
  }

  private enum CodingKeys: String, CodingKey {
    case id, name, relation, formerNumber, dependsOn, isKey, keyReason
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      id: try container.decode(UUID.self, forKey: .id),
      name: try container.decode(String.self, forKey: .name),
      relation: try container.decode(Relation.self, forKey: .relation),
      formerNumber: try container.decodeIfPresent(Int.self, forKey: .formerNumber),
      dependsOn: try container.decodeIfPresent([UUID].self, forKey: .dependsOn) ?? [],
      isKey: try container.decodeIfPresent(Bool.self, forKey: .isKey) ?? false,
      keyReason: try container.decodeIfPresent(String.self, forKey: .keyReason)
    )
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(id, forKey: .id)
    try container.encode(name, forKey: .name)
    try container.encode(relation, forKey: .relation)
    try container.encodeIfPresent(formerNumber, forKey: .formerNumber)
    if !dependsOn.isEmpty { try container.encode(dependsOn, forKey: .dependsOn) }
    if isKey { try container.encode(isKey, forKey: .isKey) }
    if let keyReason { try container.encode(keyReason, forKey: .keyReason) }
  }
}

public enum LoopStepScope {
  public static func name(_ task: LoopTask) -> String {
    LoopStepProjection.rows(task).first(where: \.isPointer)?.name ?? task.adoptedPlan?.stepTitle ?? ""
  }

  public static func agentSentence(_ task: LoopTask) -> String {
    let step = name(task)
    if task.keptSteps.isEmpty {
      return "Implement ONLY the first step: \(step)."
    }
    return "Implement ONLY this step: \(step). Accepted earlier steps stay recorded. Do not redo them or start a later step."
  }

  public static func notice(_ task: LoopTask) -> String? {
    guard !task.keptSteps.isEmpty else { return nil }
    let step = name(task)
    if task.phase == .planReady {
      return "The previous step was accepted. The next step is “\(step)”. Implementation starts only when you start this step."
    }
    if task.phase == .implementing {
      return "This step implements only “\(step)”. Accepted steps stay recorded."
    }
    return nil
  }
}

public struct LoopDisplay: Equatable, Sendable {
  public var pinned: Bool
  public var folded: Bool
  public var readingStepID: UUID?

  public init(pinned: Bool, folded: Bool, readingStepID: UUID? = nil) {
    self.pinned = pinned
    self.folded = folded
    self.readingStepID = readingStepID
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
    case accept
  }

  public static let observationOpen = "human observation still open"
  public static let observationPending = "observation still open"
  public static let checksPassed = "checks passed"
  public static let unverifiedChange = "current change is not verified yet"
  public static let accepted = "Accepted"
  public static let recheck = "recorded result to recheck"
  public static let issueReported = "problem reported · needs review"
  public static let dependencyReview = "dependency needs review"
  public static let recheckPending = "recheck pending after an earlier repair"
  public static let removed = "Removed"
  public static let removedAccepted = "Accepted · removed"
  public static let notStarted = "Not started"
  public static let insertedNotStarted = "Not started · added in this revision"

  /// The task id is the live step id until a later step is opened; after
  /// that the pointer carries the step id.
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
  /// The report that currently makes this step need review, if any.
  public var issue: LoopIssue?
  /// A problem on an earlier step that this step is assumed to depend on.
  public var dependencyIssue: LoopIssue?

  public var visibleJudgment: String {
    guard let displayMark else { return judgment }
    return "\(judgment) · \(displayMark)"
  }

  /// Pin is a display mark. The stored judgment stays “Accepted”.
  public func marked(_ display: LoopDisplay) -> LoopStepProjection {
    guard display.pinned, judgment == Self.accepted || judgment == Self.removedAccepted else { return self }
    var copy = self
    copy.displayMark = "pinned"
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
    let place = place(task, revision: revision)
    let recordRevision = task.revisions.indices.contains(attempt.planRevision)
      ? task.revisions[attempt.planRevision] : nil
    let gapSource = recordRevision ?? revision
    let gapOwner = gapSource.observationGapStepID ?? task.id
    let gap = task.activeStepID == gapOwner ? gapSource.observationGap : nil
    let failed = attempt.checks.contains { $0.verdict == "Failed" || ($0.exitCode != nil && $0.exitCode != 0) }
    let passed = attempt.checks.contains { $0.exitCode == 0 && $0.verdict == "Passed" }
    let hasChange = task.showsChange || attempt.groups.contains { !$0.files.isEmpty }
    let investigation = task.readsAsInvestigation(attempt)
    let acceptance = task.acceptance
    let acceptanceMatches = acceptance?.attemptID == attempt.id
      && acceptance?.codeFingerprint == attempt.snapshot.fingerprint
    let currentAcceptanceMatches = acceptanceMatches && acceptance?.planRevision == task.activeRevision

    let judgment: String
    let limitation: String?
    let decision: Decision?
    let repairing = task.repair?.stepID == task.activeStepID
    let issue = repairing ? nil : task.blockingIssue(onStep: task.activeStepID)
    let dependencyIssue = issue == nil ? task.blockingIssue(affecting: task.activeStepID) : nil
    let rechecking = !repairing && task.recheckStepIDs.contains(task.activeStepID)
    let reuseKept = task.recordReuse?.attemptID == attempt.id
      && task.recordReuse?.recordPlanRevision == attempt.planRevision
      && task.recordReuse?.adoptedPlanRevision == task.activeRevision
    let planMoved = !reuseKept && attempt.planRevision != task.activeRevision && (hasChange || !attempt.checks.isEmpty)
    if issue != nil {
      judgment = Self.issueReported
      limitation = nil
      decision = nil
    } else if dependencyIssue != nil {
      judgment = Self.dependencyReview
      limitation = nil
      decision = nil
    } else if rechecking {
      judgment = Self.recheckPending
      limitation = nil
      decision = nil
    } else if attempt.outcome == .cancelled {
      judgment = "Cancelled · not accepted"
      limitation = nil
      decision = nil
    } else if place.removed {
      judgment = acceptanceMatches ? Self.removedAccepted : Self.removed
      limitation = acceptance?.limitation
      decision = nil
    } else if planMoved {
      judgment = Self.recheck
      limitation = nil
      decision = nil
    } else if currentAcceptanceMatches, let acceptance {
      judgment = Self.accepted
      limitation = acceptance.limitation.isEmpty ? nil : acceptance.limitation
      decision = nil
    } else if (task.phase == .awaitingReview || task.phase == .paused), attempt.outcome == .recorded,
      task.observationStillOpen(attempt) {
      judgment = Self.observationPending
      limitation = nil
      decision = nil
    } else if (task.phase == .awaitingReview || task.phase == .paused), attempt.outcome == .recorded, passed, !failed {
      if let gap {
        judgment = Self.observationOpen
        limitation = gap
        decision = task.phase == .awaitingReview ? .limitedAccept(limitation: gap) : nil
      } else {
        judgment = Self.checksPassed
        limitation = nil
        decision = task.phase == .awaitingReview ? .accept : nil
      }
    } else if (task.phase == .awaitingReview || task.phase == .paused), attempt.outcome == .recorded, hasChange, !passed, !failed {
      judgment = Self.unverifiedChange
      limitation = gap
      decision = nil
    } else {
      return nil
    }
    let planVersion = attempt.planRevision + 1
    let attemptNumber = attemptIndex + 1
    let headline = place.removed
      ? "was \(place.index) · \(judgment)"
      : "Step \(place.index) / \(place.count) · \(judgment)"
    return LoopStepProjection(
      stepID: task.activeStepID,
      name: place.name,
      index: place.index,
      count: place.count,
      judgment: judgment,
      headline: headline,
      attemptNumber: attemptNumber,
      attemptID: attempt.id,
      planVersion: planVersion,
      codeVersion: investigation ? "Investigation record" : attempt.snapshot.label,
      limitation: limitation,
      observation: attempt.observation,
      decision: decision,
      isHistory: false,
      liveAttemptNumber: attemptNumber,
      displayMark: nil,
      issue: issue,
      dependencyIssue: dependencyIssue
    )
  }

  /// The attempt on screen. An older attempt stays labeled as history.
  public static func reading(_ task: LoopTask) -> LoopStepProjection? {
    guard task.attempts.count > 1, task.selectedAttempt < task.attempts.count - 1 else { return current(task) }
    guard !task.abandoned, task.selectedRevision == task.activeRevision,
      let revision = task.adoptedPlan,
      task.attempts.indices.contains(task.selectedAttempt)
    else { return nil }
    let attempt = task.attempts[task.selectedAttempt]
    let place = place(task, revision: revision)
    let liveAttemptNumber = task.attempts.count
    let acceptedEarlier = task.acceptance?.attemptID == attempt.id
      && task.acceptance?.codeFingerprint == attempt.snapshot.fingerprint
    let repairing = task.repair?.stepID == task.activeStepID
    let issue = repairing ? nil : task.blockingIssue(onStep: task.activeStepID)
    let dependencyIssue = issue == nil ? task.blockingIssue(affecting: task.activeStepID) : nil
    let rechecking = !repairing && task.recheckStepIDs.contains(task.activeStepID)
    var judgment = acceptedEarlier
      ? "Accepted · not a pass for attempt \(liveAttemptNumber)"
      : "History · not a pass for attempt \(liveAttemptNumber)"
    if issue != nil {
      judgment += " · problem reported"
    } else if dependencyIssue != nil {
      judgment += " · dependency needs review"
    } else if rechecking {
      judgment += " · recheck pending"
    }
    let limitation = acceptedEarlier && task.acceptance?.limitation.isEmpty == false
      ? task.acceptance?.limitation : nil
    let headline = place.removed
      ? "was \(place.index) · \(judgment)"
      : "Step \(place.index) / \(place.count) · \(judgment)"
    return LoopStepProjection(
      stepID: task.activeStepID,
      name: place.name,
      index: place.index,
      count: place.count,
      judgment: judgment,
      headline: headline,
      attemptNumber: task.selectedAttempt + 1,
      attemptID: attempt.id,
      planVersion: task.activeRevision + 1,
      codeVersion: attempt.snapshot.label,
      limitation: limitation,
      observation: attempt.observation,
      decision: nil,
      isHistory: true,
      liveAttemptNumber: liveAttemptNumber,
      displayMark: nil,
      issue: issue,
      dependencyIssue: dependencyIssue
    )
  }

  public static func rows(_ task: LoopTask, display: LoopDisplay = .plain) -> [LoopStepRow] {
    guard let revision = task.revision else { return [] }
    let live = current(task)?.marked(display)
    let placed = placedSteps(task, revision: revision)
    var rows = placed.enumerated().map { offset, step in
      row(step, task: task, live: live, number: offset + 1, placed: true, display: display)
    }
    rows.append(contentsOf: (revision.removedSteps ?? []).map { step in
      row(step, task: task, live: live, number: nil, placed: false, display: display)
    })
    return rows
  }

  private struct StepPlace {
    var name: String
    var index: Int
    var count: Int
    var removed: Bool
  }

  private static func place(_ task: LoopTask, revision: LoopRevision) -> StepPlace {
    let placed = placedSteps(task, revision: revision)
    let removed = revision.removedSteps ?? []
    let names = revision.steps?.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? []
    let livePlaced = placed.first { $0.id == task.activeStepID }
    let liveRemoved = removed.first { $0.id == task.activeStepID }
    let count = placed.isEmpty ? max(names.count, 1) : placed.count
    let index = livePlaced.flatMap { step in placed.firstIndex { $0.id == step.id }.map { $0 + 1 } }
      ?? liveRemoved?.formerNumber ?? 1
    let name = livePlaced?.name ?? liveRemoved?.name ?? revision.stepTitle
    return StepPlace(name: name, index: index, count: count, removed: liveRemoved != nil)
  }

  private static func placedSteps(_ task: LoopTask, revision: LoopRevision) -> [LoopPlanStep] {
    if let steps = revision.planSteps, !steps.isEmpty { return steps }
    guard revision.understanding != "No understanding written yet." else { return [] }
    let names = (revision.steps ?? [revision.stepTitle])
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
    let fallback = names.isEmpty ? [revision.stepTitle] : names
    return fallback.enumerated().map { index, name in
      LoopPlanStep(id: LoopStepIdentity.id(taskID: task.id, index: index), name: name, relation: .carried)
    }
  }

  private static func row(
    _ step: LoopPlanStep, task: LoopTask, live: LoopStepProjection?, number: Int?, placed: Bool,
    display: LoopDisplay
  ) -> LoopStepRow {
    let pointer = step.id == task.activeStepID
    let suspended = task.repair?.suspendedStep.flatMap { $0.stepID == step.id ? $0 : nil }
    let kept = task.keptSteps.first { $0.stepID == step.id } ?? suspended
    let repairingThisStep = task.repair?.stepID == step.id
    let hasOutput = (kept.map { $0.showsChange || $0.showsVerification }
      ?? (pointer && (task.showsChange || task.showsVerification))) || repairingThisStep
    let issue = repairingThisStep ? nil : task.blockingIssue(onStep: step.id)
    let dependency = issue == nil ? task.blockingIssue(affecting: step.id) : nil
    let recheck = task.recheckStepIDs.contains(step.id) && !repairingThisStep
    let status: String
    if pointer, let live {
      status = live.visibleJudgment
    } else if repairingThisStep {
      status = task.phase == .implementing
        ? (task.repair?.kind == .recheck ? "rechecking · current code" : "repairing · current code")
        : task.phase.title
    } else if let kept, let keptStatus = keptJudgment(kept, display: display) {
      if issue != nil {
        status = "\(keptStatus) · problem reported"
      } else if dependency != nil {
        status = "\(keptStatus) · dependency needs review"
      } else if recheck {
        status = "\(keptStatus) · recheck pending"
      } else {
        status = keptStatus
      }
    } else if step.relation == .inserted {
      status = issue != nil
        ? "\(insertedNotStarted) · problem reported"
        : dependency != nil ? "\(insertedNotStarted) · dependency needs review" : insertedNotStarted
    } else if !placed {
      if pointer {
        status = removed
      } else if issue != nil {
        status = "Removed · problem reported"
      } else if dependency != nil {
        status = "Removed · dependency needs review"
      } else {
        status = ""
      }
    } else if issue != nil {
      status = issueReported
    } else if dependency != nil {
      status = dependencyReview
    } else if hasOutput {
      status = ""
    } else {
      status = notStarted
    }
    return LoopStepRow(
      id: step.id,
      number: number,
      formerNumber: step.formerNumber,
      name: step.name,
      status: status,
      isPointer: pointer,
      hasOutput: hasOutput,
      placed: placed,
      isKey: task.effectiveKey(for: step.id),
      keyReason: task.effectiveKeyReason(for: step.id)
    )
  }

  private static func keptJudgment(_ kept: LoopKeptStep, display: LoopDisplay) -> String? {
    guard kept.attempts.indices.contains(kept.selectedAttempt) || !kept.attempts.isEmpty,
      let attempt = kept.attempts.indices.contains(kept.selectedAttempt)
        ? kept.attempts[kept.selectedAttempt] : kept.attempts.last,
      let acceptance = kept.acceptance,
      acceptance.attemptID == attempt.id,
      acceptance.codeFingerprint == attempt.snapshot.fingerprint
    else { return nil }
    return display.pinned ? "\(accepted) · pinned" : accepted
  }
}

public struct LoopStepRow: Equatable, Sendable, Identifiable {
  public var id: UUID
  public var number: Int?
  public var formerNumber: Int?
  public var name: String
  public var status: String
  public var isPointer: Bool
  public var hasOutput: Bool
  public var placed: Bool
  public var isKey: Bool
  public var keyReason: String?

  public var line: String {
    let prefix: String
    if placed {
      prefix = "\(number ?? 0). \(name)"
    } else {
      let former = formerNumber.map { "was \($0)" } ?? "was"
      prefix = "\(former). \(name)"
    }
    let line = status.isEmpty ? prefix : "\(prefix) · \(status)"
    return isKey ? "\(line) · Key" : line
  }
}
