import Foundation
import MosaicCore
import Testing

struct LoopReviewRecoveryTests {
  private func revised(_ task: LoopTask = emptyRoomReview()) -> LoopTask {
    task.writingPlan(
      understanding: "Also cover restoring the room.",
      acceptance: "Guidance hides after creation and stays correct after restore.",
      stepTitle: "Wire up the empty canvas state",
      steps: ["Wire up the empty canvas state", "Check create and hide", "Finish the full regression"]
    )
  }

  @Test func aReusedReportCanResumeReviewWithoutDispatchingImplementation() throws {
    var paused = revised().reusingRecord()
    paused.runID = UUID()
    paused.promptID = "old-permit"
    #expect(paused.phase == .paused)
    #expect(paused.canResumeReview)
    #expect(paused.canStartRevisedStep)
    let resumed = paused.resumingReview(live: paused.snapshot)
    #expect(resumed.phase == .awaitingReview)
    #expect(resumed.runID == nil)
    #expect(resumed.promptID == nil)
    #expect(resumed.attempts == paused.attempts)
    #expect(resumed.activeStepID == paused.activeStepID)
    #expect(resumed.activeRevision == paused.activeRevision)
    #expect(resumed.recordReuse == paused.recordReuse)
    #expect(resumed.acceptance == nil)
    #expect(!resumed.canOpenNextStep)
    #expect(LoopStepProjection.current(resumed)?.decision != nil)
    let accepted = resumed.acceptingLimited()
    #expect(accepted.acceptance?.planRevision == resumed.activeRevision)
    #expect(accepted.canOpenNextStep)
  }

  @Test func resumingReviewCannotBorrowChecksForAChangedTree() {
    let paused = revised().reusingRecord()
    let changed = LoopSnapshot.make(head: "abc1234", status: " M Canvas.swift", diff: "a later edit")
    #expect(paused.canResumeReview)
    #expect(paused.resumingReview(live: changed) == paused)
    #expect(paused.accepting() == paused)
    #expect(paused.acceptingLimited() == paused)
  }

  @Test func aNewPlanRequiresAnExplicitReuseAndFreshAcceptance() {
    let accepted = emptyRoomReview().acceptingLimited()
    let paused = revised(accepted)
    #expect(!paused.canResumeReview)
    #expect(paused.canStartRevisedStep)
    #expect(paused.resumingReview(live: paused.snapshot) == paused)
    let reused = paused.reusingRecord()
    let resumed = reused.resumingReview(live: reused.snapshot)
    #expect(resumed.acceptance == accepted.acceptance, "The old acceptance remains a historical fact")
    #expect(LoopStepProjection.current(resumed)?.judgment == LoopStepProjection.observationOpen)
    #expect(LoopStepProjection.current(resumed)?.decision != nil)
    #expect(!resumed.canOpenNextStep, "Old-plan acceptance does not approve the revised contract")
    #expect(LoopPresentation.verification(resumed, live: resumed.snapshot).contains {
      $0.text == "The user accepted this attempt under plan v1. The adopted plan v2 needs a new acceptance."
    })
    #expect(resumed.acceptingLimited().canOpenNextStep)
  }

  @Test func recoveryCannotApproveHistoryOrBypassAProblemOrRecheck() {
    let paused = revised().reusingRecord()
    #expect(!paused.selectingRevision(0).canResumeReview)
    #expect(!paused.selectingRevision(0).canStartRevisedStep)
    var withHistory = paused
    withHistory.attempts.insert(paused.attempts[0], at: 0)
    withHistory.selectedAttempt = 0
    #expect(!withHistory.canResumeReview)
    #expect(!withHistory.canStartRevisedStep)
    #expect(!paused.reportingIssue("Still wrong").canResumeReview)
    #expect(!paused.reportingIssue("Still wrong").canStartRevisedStep)
    var recheck = paused
    recheck.recheckStepIDs = [paused.activeStepID]
    #expect(!recheck.canResumeReview)
    #expect(!recheck.canStartRevisedStep)
    let removed = paused.writingPlan(
      understanding: "The current step is no longer required.", acceptance: "Only the later step counts.",
      stepTitle: "Check create and hide", steps: ["Check create and hide"]
    )
    #expect(!removed.canResumeReview)
    #expect(!removed.canStartRevisedStep)
    var accepted = emptyRoomReview().acceptingLimited()
    accepted.phase = .paused
    #expect(!accepted.canStartRevisedStep)
  }

  @Test func cancellingACurrentStepRepairPreservesEveryAttemptAndItsEvidence() throws {
    let original = emptyRoomReview().acceptingLimited()
    let reported = original.reportingIssue("The empty state is incorrect.")
    let issue = try #require(reported.issues.first)
    let repairID = UUID()
    var repaired = reported.startingRepair(issueID: issue.id, attemptID: repairID, snapshot: original.snapshot)
    let repairSnapshot = LoopSnapshot.make(head: "abc1234", status: " M Canvas.swift", diff: "repair")
    repaired = repaired.recordingChange(groups: [LoopDiffGroup(
      title: "Repair", intent: "Correct the empty condition.",
      files: [LoopDiffFile(path: "Canvas.swift", patch: "+repair", noise: false)]
    )], snapshot: repairSnapshot, whileClosed: false)
    repaired = repaired.recordingCheck(
      command: "repair-check", exitCode: 0, evidence: "repair passed", verdict: "Passed", whileClosed: false
    )
    // A follow-up repair is still part of the cancelled scope, including a
    // frozen report that was produced before that follow-up.
    let followupID = UUID()
    repaired.attempts.append(LoopAttempt(
      id: followupID, prompt: "Refine the repair", snapshot: repairSnapshot,
      groups: [], checks: [], outcome: .waiting, planRevision: repaired.activeRevision,
      repairIssueID: issue.id
    ))
    repaired.repair?.attemptID = followupID
    repaired.selectedAttempt = repaired.attempts.count - 1
    repaired.phase = .awaitingReview
    let cancelled = repaired.cancellingRepair()
    #expect(cancelled.repair == nil)
    #expect(cancelled.phase == reported.phase)
    #expect(cancelled.activeStepID == original.activeStepID)
    #expect(cancelled.selectedAttempt == original.selectedAttempt)
    #expect(cancelled.attempts.count == repaired.attempts.count)
    #expect(cancelled.attempts[0] == original.attempts[0])
    #expect(cancelled.attempts[1].outcome == .cancelled)
    #expect(cancelled.attempts[2].outcome == .cancelled)
    #expect(cancelled.attempts[1].groups == repaired.attempts[1].groups)
    #expect(cancelled.attempts[1].checks == repaired.attempts[1].checks)
    #expect(cancelled.acceptance == original.acceptance)
    #expect(cancelled.issues.first?.status == .reported)
    #expect(cancelled.issues.first?.repairAttemptID == nil)
    #expect(!cancelled.canOpenNextStep)
    #expect(!cancelled.canResumeReview)
    let deferred = cancelled.deferringIssue(issue.id)
    #expect(LoopStepProjection.current(deferred)?.decision == nil)
    #expect(deferred.accepting() == deferred)
    #expect(deferred.acceptingLimited() == deferred)
    let readRepair = cancelled.selectingAttempt(1)
    #expect(LoopPresentation.code(readRepair).contains { $0.text.contains("cancelled without accepting") })
    #expect(try JSONDecoder().decode(LoopTask.self, from: JSONEncoder().encode(cancelled)) == cancelled)
    let late = cancelled.recordingCheck(
      command: "late-repair-check", exitCode: 0, evidence: "late pass", verdict: "Passed",
      whileClosed: true, attemptID: repairID
    )
    #expect(late.attempts[1].outcome == .cancelled)
    #expect(late.attempts[1].checks.last?.command == "late-repair-check")
    #expect(!late.canOpenNextStep)
  }

  @Test func cancellingAnEarlierRepairRestoresTheLaterStepAndOriginalSelection() throws {
    let first = emptyRoomReview().acceptingLimited()
    var second = first.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    second = second.recordingChange(groups: [], snapshot: first.snapshot, whileClosed: false)
    second.attempts.append(LoopAttempt(
      id: UUID(), snapshot: first.snapshot, groups: [], checks: [], outcome: .recorded
    ))
    second.selectedAttempt = 1
    second.phase = .awaitingReview
    let reported = second.reportingIssue("First step still fails.", onStep: first.id)
    let issue = try #require(reported.issues.first)
    var repairing = reported.startingRepair(issueID: issue.id, attemptID: UUID(), snapshot: first.snapshot)
    repairing = repairing.recordingCheck(
      command: "repair-check", exitCode: 1, evidence: "still fails", verdict: "Failed", whileClosed: false
    )
    repairing.phase = .awaitingReview
    let cancelled = repairing.cancellingRepair()
    #expect(cancelled.activeStepID == second.activeStepID)
    #expect(cancelled.attempts == second.attempts)
    #expect(cancelled.selectedAttempt == second.selectedAttempt)
    #expect(cancelled.showsChange == second.showsChange)
    #expect(cancelled.showsVerification == second.showsVerification)
    #expect(cancelled.codeTileID == second.codeTileID)
    #expect(cancelled.verificationTileID == second.verificationTileID)
    let earlier = try #require(cancelled.keptSteps.first { $0.stepID == first.id })
    #expect(earlier.selectedAttempt == first.selectedAttempt, "Do not reuse the later step's attempt index")
    #expect(earlier.attempts.count == first.attempts.count + 1)
    #expect(earlier.attempts.last?.outcome == .cancelled)
    #expect(earlier.attempts.last?.checks.last?.command == "repair-check")
    #expect(earlier.acceptance == first.acceptance)
    #expect(cancelled.issues.first?.status == .reported)
  }

  @Test func cancellingARecheckKeepsItsEvidenceWithoutClearingThePendingRecheck() {
    var task = emptyRoomReview().acceptingLimited()
    task.recheckStepIDs = [task.activeStepID]
    var rechecking = task.startingRecheck(stepID: task.activeStepID, attemptID: UUID(), snapshot: task.snapshot)
    rechecking = rechecking.recordingCheck(
      command: "recheck", exitCode: 0, evidence: "passed", verdict: "Passed", whileClosed: false
    )
    rechecking.phase = .awaitingReview
    let cancelled = rechecking.cancellingRepair()
    #expect(cancelled.attempts.last?.outcome == .cancelled)
    #expect(cancelled.attempts.last?.checks.last?.command == "recheck")
    #expect(cancelled.recheckStepIDs == task.recheckStepIDs)
    #expect(cancelled.acceptance == task.acceptance)
    #expect(LoopStepProjection.current(cancelled)?.decision == nil)
    #expect(!cancelled.canOpenNextStep)
  }

  @Test func olderScopedRecordsDecodeAndKeepTheirCancelledAttempt() throws {
    let original = emptyRoomReview()
    let reported = original.reportingIssue("Still wrong")
    let issue = try #require(reported.issues.first)
    var repairing = reported.startingRepair(issueID: issue.id, attemptID: UUID(), snapshot: original.snapshot)
    repairing = repairing.recordingCheck(
      command: "repair-check", exitCode: 0, evidence: "passed", verdict: "Passed", whileClosed: false
    )
    repairing.phase = .awaitingReview
    let data = try JSONEncoder().encode(repairing)
    var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    var repair = try #require(object["repair"] as? [String: Any])
    for key in ["previousAttemptCount", "previousShowsChange", "previousShowsVerification"] {
      repair.removeValue(forKey: key)
    }
    object["repair"] = repair
    let legacy = try JSONDecoder().decode(LoopTask.self, from: JSONSerialization.data(withJSONObject: object))
    #expect(legacy.repair?.previousAttemptCount == nil)
    let cancelled = legacy.cancellingRepair()
    #expect(cancelled.attempts.count == repairing.attempts.count)
    #expect(cancelled.attempts.last?.outcome == .cancelled)
    #expect(cancelled.attempts.last?.checks.last?.command == "repair-check")
    #expect(cancelled.accepting() == cancelled)
  }
}
