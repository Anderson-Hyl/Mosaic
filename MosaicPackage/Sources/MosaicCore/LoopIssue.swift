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
  /// The attempt that repaired this issue, once one is accepted.
  public var repairAttemptID: UUID?

  public init(
    id: UUID,
    text: String,
    stepID: UUID,
    attemptID: UUID? = nil,
    planRevision: Int,
    status: LoopIssueStatus = .reported,
    affectedStepIDs: [UUID] = [],
    assumedSerialDependency: Bool = true,
    repairAttemptID: UUID? = nil
  ) {
    self.id = id
    self.text = text
    self.stepID = stepID
    self.attemptID = attemptID
    self.planRevision = planRevision
    self.status = status
    self.affectedStepIDs = affectedStepIDs
    self.assumedSerialDependency = assumedSerialDependency
    self.repairAttemptID = repairAttemptID
  }
}

public enum LoopRepairKind: String, Codable, Equatable, Sendable {
  /// Fix the reported behavior; code changes are expected.
  case repair
  /// Re-run checks against the current code; no file changes are expected.
  case recheck
}

/// A scoped execution context that temporarily moves the live pointer to an
/// earlier step without rebuilding the tree. The step that was live is kept
/// intact and restored when the repair (or recheck) is accepted.
public struct LoopRepair: Equatable, Sendable, Codable {
  public var issueID: UUID?
  public var stepID: UUID
  public var kind: LoopRepairKind
  public var returnStepID: UUID
  public var returnPhase: LoopPhase
  public var suspendedStep: LoopKeptStep?
  public var attemptID: UUID?
  /// The attempt that was selected before the scoped attempt was appended.
  public var previousSelectedAttempt: Int
  /// Attempts from this index onward belong to this scoped repair/recheck.
  /// Optional so records written before cancellation kept history still load.
  public var previousAttemptCount: Int?
  public var previousShowsChange: Bool?
  public var previousShowsVerification: Bool?

  public init(
    issueID: UUID?, stepID: UUID, kind: LoopRepairKind, returnStepID: UUID,
    returnPhase: LoopPhase, suspendedStep: LoopKeptStep? = nil, attemptID: UUID? = nil,
    previousSelectedAttempt: Int = 0, previousAttemptCount: Int? = nil,
    previousShowsChange: Bool? = nil, previousShowsVerification: Bool? = nil
  ) {
    self.issueID = issueID
    self.stepID = stepID
    self.kind = kind
    self.returnStepID = returnStepID
    self.returnPhase = returnPhase
    self.suspendedStep = suspendedStep
    self.attemptID = attemptID
    self.previousSelectedAttempt = previousSelectedAttempt
    self.previousAttemptCount = previousAttemptCount
    self.previousShowsChange = previousShowsChange
    self.previousShowsVerification = previousShowsVerification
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
    guard !trimmed.isEmpty, !abandoned, repair == nil, selectedRevision == activeRevision
    else { return self }
    let target = stepID ?? activeStepID
    let rows = LoopStepProjection.rows(self)
    guard let row = rows.first(where: { $0.id == target && $0.placed }) else { return self }
    guard !issues.contains(where: { $0.stepID == target && $0.text == trimmed && $0.status != .resolved })
    else { return self }

    let impact = effectiveAffectedSteps(for: target)
    let affected = impact.stepIDs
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
      assumedSerialDependency: impact.usesSerialAssumption
    ))

    let affectsActiveStep = affected.contains(activeStepID)
    if [.planReady, .implementing, .awaitingReview].contains(phase),
      target == activeStepID || affectsActiveStep {
      copy.phase = .paused
      copy.failure = "A problem was reported on “\(row.name)”. No new work will be dispatched; the current step’s record is kept."
    }
    return copy
  }

  /// The user explicitly chooses to continue with a known problem. The issue
  /// stays in the record with its words and impact; it is not presented as
  /// resolved. An accepted step can be opened again, but no old permit returns.
  func deferringIssue(_ id: UUID) -> LoopTask {
    guard repair == nil, selectedRevision == activeRevision,
      let index = issues.firstIndex(where: { $0.id == id && $0.status.blocksAdvance })
    else { return self }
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

  var canStartRepair: Bool {
    guard repair == nil, !abandoned, selectedRevision == activeRevision,
      [.planReady, .paused, .awaitingReview].contains(phase)
    else { return false }
    let placed = Set(LoopStepProjection.rows(self).filter(\.placed).map(\.id))
    return unresolvedIssues.contains { placed.contains($0.stepID) }
  }

  var pendingRecheckStepID: UUID? { recheckStepIDs.first }

  /// Moves the live pointer to the reported step and opens a repair attempt on
  /// the current code. Later records stay where they are; the step that was
  /// live is kept in the repair context and restored on acceptance.
  func startingRepair(
    issueID: UUID, attemptID: UUID, snapshot: LoopSnapshot, note: String = ""
  ) -> LoopTask {
    guard canStartRepair,
      let issueIndex = issues.firstIndex(where: {
        $0.id == issueID && ($0.status == .reported || $0.status == .repairNeeded)
      }),
      LoopStepProjection.rows(self).contains(where: {
        $0.id == issues[issueIndex].stepID && $0.placed
      })
    else { return self }
    return startingScopedAttempt(
      issueID: issueID, stepID: issues[issueIndex].stepID, kind: .repair,
      attemptID: attemptID, snapshot: snapshot,
      prompt: "Repair the reported problem: \(issues[issueIndex].text)\(note)"
    )
  }

  /// Runs checks for an affected step against the current code. No file edits
  /// are expected; accepting the attempt clears the recheck flag.
  func startingRecheck(
    stepID: UUID, attemptID: UUID, snapshot: LoopSnapshot
  ) -> LoopTask {
    guard repair == nil, recheckStepIDs.contains(stepID), !abandoned,
      selectedRevision == activeRevision,
      [.planReady, .paused, .awaitingReview].contains(phase)
    else { return self }
    return startingScopedAttempt(
      issueID: nil, stepID: stepID, kind: .recheck, attemptID: attemptID,
      snapshot: snapshot,
      prompt: "Recheck this step's behavior on the current code. Do not edit files; record the real checks and stop."
    )
  }

  private func startingScopedAttempt(
    issueID: UUID?, stepID: UUID, kind: LoopRepairKind, attemptID: UUID,
    snapshot: LoopSnapshot, prompt: String
  ) -> LoopTask {
    var copy = self
    let returnStepID = copy.activeStepID
    let returnPhase = copy.phase
    var suspended: LoopKeptStep?
    if stepID != copy.activeStepID {
      guard let index = copy.keptSteps.firstIndex(where: { $0.stepID == stepID }) else { return self }
      let record = copy.keptSteps.remove(at: index)
      suspended = copy.archivingActiveStep()
      copy.attempts = record.attempts
      copy.selectedAttempt = record.selectedAttempt
      copy.showsChange = record.showsChange
      copy.showsVerification = record.showsVerification
      copy.acceptance = record.acceptance
      copy.codeTileID = record.codeTileID
      copy.verificationTileID = record.verificationTileID
      copy.pointerStepID = stepID
    }
    let previousSelectedAttempt = copy.selectedAttempt
    let previousAttemptCount = copy.attempts.count
    let previousShowsChange = copy.showsChange
    let previousShowsVerification = copy.showsVerification
    copy.attempts.append(LoopAttempt(
      id: attemptID, prompt: prompt, snapshot: snapshot, groups: [], checks: [],
      outcome: .waiting, planRevision: copy.activeRevision, repairIssueID: issueID
    ))
    copy.selectedAttempt = copy.attempts.count - 1
    copy.showsChange = false
    copy.showsVerification = false
    copy.phase = .implementing
    copy.runID = attemptID
    copy.promptID = nil
    copy.feedback = prompt
    copy.failure = nil
    copy.recordReuse = nil
    copy.repair = LoopRepair(
      issueID: issueID, stepID: stepID, kind: kind, returnStepID: returnStepID,
      returnPhase: returnPhase, suspendedStep: suspended, attemptID: attemptID,
      previousSelectedAttempt: previousSelectedAttempt,
      previousAttemptCount: previousAttemptCount,
      previousShowsChange: previousShowsChange,
      previousShowsVerification: previousShowsVerification
    )
    if let issueID, let index = copy.issues.firstIndex(where: { $0.id == issueID }) {
      copy.issues[index].status = .repairNeeded
    }
    return copy
  }

  private func archivingActiveStep() -> LoopKeptStep {
    LoopKeptStep(
      stepID: activeStepID, attempts: attempts, selectedAttempt: selectedAttempt,
      showsChange: showsChange, showsVerification: showsVerification,
      acceptance: acceptance, codeTileID: codeTileID, verificationTileID: verificationTileID
    )
  }

  private func hasEvidence(_ stepID: UUID) -> Bool {
    if stepID == activeStepID {
      return showsChange || showsVerification
        || attempts.contains { !$0.groups.isEmpty || !$0.checks.isEmpty }
    }
    if let suspended = repair?.suspendedStep, suspended.stepID == stepID {
      return suspended.showsChange || suspended.showsVerification
        || suspended.attempts.contains { !$0.groups.isEmpty || !$0.checks.isEmpty }
    }
    guard let kept = keptSteps.first(where: { $0.stepID == stepID }) else { return false }
    return kept.showsChange || kept.showsVerification
      || kept.attempts.contains { !$0.groups.isEmpty || !$0.checks.isEmpty }
  }

  /// The repair attempt's changed files also appear in a later kept step.
  /// This is a warning for review, not an automatic merge.
  var repairConflictStepIDs: [UUID] {
    guard let repair, let attempt = attempts.first(where: { $0.id == repair.attemptID }) else {
      return []
    }
    let paths = Set(attempt.groups.flatMap { $0.files.map(\.path) })
    guard !paths.isEmpty else { return [] }
    var conflicts: [UUID] = []
    if let suspended = repair.suspendedStep,
      suspended.attempts.contains(where: { step in
        step.groups.contains { group in group.files.contains { paths.contains($0.path) } }
      }) {
      conflicts.append(suspended.stepID)
    }
    for kept in keptSteps where !conflicts.contains(kept.stepID) {
      if kept.attempts.contains(where: { step in
        step.groups.contains { group in group.files.contains { paths.contains($0.path) } }
      }) {
        conflicts.append(kept.stepID)
      }
    }
    return conflicts
  }

  /// Leaves a scoped context without accepting it. The working tree is not
  /// rolled back. Every scoped attempt stays readable as cancelled history;
  /// the previous report selection returns and the problem stays open.
  func cancellingRepair() -> LoopTask {
    guard let repair,
      [.paused, .executionUnknown, .awaitingReview, .planReady].contains(phase)
    else { return self }
    var copy = self
    let firstScopedAttempt = repair.previousAttemptCount
      ?? repair.attemptID.flatMap { id in copy.attempts.firstIndex { $0.id == id } }
      ?? copy.attempts.count
    if firstScopedAttempt >= 0, firstScopedAttempt < copy.attempts.count {
      for index in firstScopedAttempt..<copy.attempts.count {
        copy.attempts[index].outcome = .cancelled
      }
    }
    copy.selectedAttempt = min(repair.previousSelectedAttempt, max(0, copy.attempts.count - 1))
    // The step still has output if either its prior report or the cancelled
    // work has evidence. Selecting the old report does not hide new history.
    copy.showsChange = (repair.previousShowsChange ?? false)
      || copy.showsChange
      || copy.attempts.contains { $0.groups.contains { !$0.files.isEmpty } }
    copy.showsVerification = (repair.previousShowsVerification ?? false)
      || copy.showsVerification
      || copy.attempts.contains { !$0.checks.isEmpty }
    if repair.stepID != repair.returnStepID {
      let record = copy.archivingActiveStep()
      copy.keptSteps.removeAll { $0.stepID == repair.stepID }
      copy.keptSteps.append(record)
      if let suspended = repair.suspendedStep {
        copy.attempts = suspended.attempts
        copy.selectedAttempt = suspended.selectedAttempt
        copy.showsChange = suspended.showsChange
        copy.showsVerification = suspended.showsVerification
        copy.acceptance = suspended.acceptance
        copy.codeTileID = suspended.codeTileID
        copy.verificationTileID = suspended.verificationTileID
        copy.pointerStepID = suspended.stepID
      } else {
        copy.pointerStepID = repair.returnStepID
      }
    }
    copy.phase = repair.returnPhase
    if let issueID = repair.issueID, let index = copy.issues.firstIndex(where: { $0.id == issueID }),
      copy.issues[index].status == .repairNeeded {
      copy.issues[index].status = .reported
    }
    copy.repair = nil
    copy.runID = nil
    copy.promptID = nil
    copy.feedback = ""
    copy.recordReuse = nil
    copy.failure = repair.kind == .recheck
      ? "The recheck was cancelled. The step still needs a recheck on the current code."
      : "The repair was cancelled. Existing files and records are kept; the reported problem is still open."
    return copy
  }

  /// Closes the scoped context. Acceptance records the repair result, resolves
  /// the issue (or clears the recheck flag), and restores the step that was
  /// live. It never restores an implementation permit.
  func finishingRepair(accepted: Bool) -> LoopTask {
    guard let repair else { return self }
    var copy = self
    if let issueID = repair.issueID, let index = copy.issues.firstIndex(where: { $0.id == issueID }) {
      if accepted {
        copy.issues[index].status = .resolved
        copy.issues[index].repairAttemptID = repair.attemptID
        for stepID in copy.issues[index].affectedStepIDs where stepID != repair.stepID {
          guard copy.hasEvidence(stepID), !copy.recheckStepIDs.contains(stepID) else { continue }
          copy.recheckStepIDs.append(stepID)
        }
      } else {
        copy.issues[index].status = .reported
      }
    }
    if accepted {
      copy.recheckStepIDs.removeAll { $0 == repair.stepID }
    }
    if repair.stepID != repair.returnStepID {
      let record = copy.archivingActiveStep()
      copy.keptSteps.removeAll { $0.stepID == repair.stepID }
      copy.keptSteps.append(record)
      if let suspended = repair.suspendedStep {
        copy.attempts = suspended.attempts
        copy.selectedAttempt = suspended.selectedAttempt
        copy.showsChange = suspended.showsChange
        copy.showsVerification = suspended.showsVerification
        copy.acceptance = suspended.acceptance
        copy.codeTileID = suspended.codeTileID
        copy.verificationTileID = suspended.verificationTileID
        copy.pointerStepID = suspended.stepID
      } else {
        copy.pointerStepID = repair.returnStepID
      }
      copy.phase = repair.returnPhase
    } else {
      copy.phase = accepted ? .awaitingReview : self.phase
    }
    copy.repair = nil
    copy.runID = nil
    copy.promptID = nil
    copy.feedback = ""
    copy.recordReuse = nil
    if accepted {
      let noun = repair.kind == .recheck ? "recheck" : "repair"
      copy.failure = copy.recheckStepIDs.isEmpty
        ? "The \(noun) was accepted on the current code. Earlier records stay readable."
        : "The \(noun) was accepted. Steps whose old evidence no longer covers this code are marked Recheck pending."
    }
    return copy
  }

}
