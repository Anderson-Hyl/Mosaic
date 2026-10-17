import Foundation

/// A user-reported defect on one step. It is a fact with its own history: it
/// keeps the words the user reported, the step it points at, and which later
/// steps were assumed to depend on that step.
public enum LoopIssueStatus: String, Codable, Equatable, Sendable {
  /// Recorded; impact analysis has not concluded yet.
  case reported
  /// Confirmed to need a repair on the current code.
  case repairNeeded
  /// Neither reproduced nor disproved, or still missing evidence.
  case unresolved
  /// Repaired and rechecked.
  case resolved
  /// The user chose to continue with the known problem. It is not resolved.
  case deferred

  public var title: String {
    switch self {
    case .reported: "Reported · needs analysis"
    case .repairNeeded: "Confirmed · repair needed"
    case .unresolved: "Unresolved · evidence pending"
    case .resolved: "Resolved"
    case .deferred: "Known problem · continued"
    }
  }

  public var blocksAdvance: Bool {
    self == .reported || self == .repairNeeded
  }
}

public struct LoopIssue: Equatable, Sendable, Codable, Identifiable {
  public var id: UUID
  public var text: String
  public var stepID: UUID
  public var attemptID: UUID?
  public var planRevision: Int
  public var status: LoopIssueStatus
  /// Later steps in the adopted plan. The first version has no explicit
  /// dependency record, so these are serial-prefix assumptions, not proof
  /// that the work is actually dependent.
  public var affectedStepIDs: [UUID]
  public var assumedSerialDependency: Bool

  public init(
    id: UUID,
    text: String,
    stepID: UUID,
    attemptID: UUID? = nil,
    planRevision: Int,
    status: LoopIssueStatus = .reported,
    affectedStepIDs: [UUID] = [],
    assumedSerialDependency: Bool = true
  ) {
    self.id = id
    self.text = text
    self.stepID = stepID
    self.attemptID = attemptID
    self.planRevision = planRevision
    self.status = status
    self.affectedStepIDs = affectedStepIDs
    self.assumedSerialDependency = assumedSerialDependency
  }
}

public extension LoopTask {
  var unresolvedIssues: [LoopIssue] {
    issues.filter { $0.status.blocksAdvance }
  }

  func blockingIssue(onStep stepID: UUID) -> LoopIssue? {
    unresolvedIssues.last { $0.stepID == stepID }
  }

  func blockingIssue(affecting stepID: UUID) -> LoopIssue? {
    unresolvedIssues.last { $0.affectedStepIDs.contains(stepID) }
  }

  /// Records the user's words without rewriting the step's evidence or
  /// acceptance. If work is happening after the reported step, this stops
  /// further dispatch and leaves the current attempt where it is.
  func reportingIssue(
    _ text: String, onStep stepID: UUID? = nil, attemptID: UUID? = nil, id: UUID = UUID()
  ) -> LoopTask {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !abandoned else { return self }
    let target = stepID ?? activeStepID
    let rows = LoopStepProjection.rows(self)
    guard let row = rows.first(where: { $0.id == target && $0.placed }) else { return self }
    guard !issues.contains(where: { $0.stepID == target && $0.text == trimmed && $0.status != .resolved })
    else { return self }

    let placed = rows.filter(\.placed)
    let index = placed.firstIndex { $0.id == target } ?? placed.count - 1
    let affected = Array(placed.dropFirst(index + 1).map(\.id))
    let keptAttempt = keptSteps.first { $0.stepID == target }.flatMap { kept -> UUID? in
      if kept.attempts.indices.contains(kept.selectedAttempt) {
        return kept.attempts[kept.selectedAttempt].id
      }
      return kept.attempts.last?.id
    }
    let ownerAttempt = attemptID ?? (target == activeStepID ? attempts.last?.id : keptAttempt)
    var copy = self
    copy.issues.append(LoopIssue(
      id: id, text: trimmed, stepID: target, attemptID: ownerAttempt,
      planRevision: activeRevision, affectedStepIDs: affected,
      assumedSerialDependency: !affected.isEmpty
    ))

    let pointerIndex = placed.firstIndex(where: \.isPointer) ?? 0
    let stepWasBeforePointer = index < pointerIndex
    if [.planReady, .implementing, .awaitingReview].contains(phase),
      stepWasBeforePointer || target == activeStepID {
      copy.phase = .paused
      copy.failure = "A problem was reported on “\(row.name)”. No new work will be dispatched; the current step’s record is kept."
    }
    return copy
  }

  /// The user explicitly chooses to continue with a known problem. The issue
  /// stays in the record with its words and impact; it is not presented as
  /// resolved. An accepted step can be opened again, but no old permit returns.
  func deferringIssue(_ id: UUID) -> LoopTask {
    guard let index = issues.firstIndex(where: { $0.id == id && $0.status.blocksAdvance }) else {
      return self
    }
    var copy = self
    copy.issues[index].status = .deferred
    let name = LoopStepProjection.rows(self).first { $0.id == copy.issues[index].stepID }?.name
      ?? copy.issues[index].text
    if copy.unresolvedIssues.isEmpty, copy.phase == .paused {
      if let acceptance = copy.acceptance, acceptance.attemptID == copy.attempts.last?.id {
        copy.phase = .awaitingReview
      }
      copy.failure = "Continuing with a known problem on “\(name)”. It is not resolved."
    }
    return copy
  }
}
