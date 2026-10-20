import Foundation
import MosaicCore
import Testing

struct LoopSharedContextTests {
  private func task() -> LoopTask {
    let id = UUID()
    let snapshot = LoopSnapshot.make(head: "abc1234", status: " M retry.py", diff: "initial")
    var task = LoopTask(
      id: id, roomID: UUID(), sourceTileID: UUID(), directory: "/tmp/loop-context",
      revisions: [LoopRevision(goal: "Retry within 24 hours", understanding: "Keep the boundary strict",
        acceptance: "Boundary tests pass", stepTitle: "Implement retry",
        steps: ["Implement retry", "Add regression coverage", "Document the behavior"],
        planSteps: [.init(id: id, name: "Implement retry", relation: .carried),
          .init(id: UUID(), name: "Add regression coverage", relation: .carried),
          .init(id: UUID(), name: "Document the behavior", relation: .carried)])],
      snapshot: snapshot, groups: [.init(title: "Retry", intent: "Correct the boundary",
        files: [.init(path: "retry.py", patch: "-hours <= 24\n+hours < 24", noise: false)])],
      checks: [.init(name: "Boundary", command: "python3 -m unittest", exitCode: 0,
        evidence: "7 tests passed", verdict: "Passed", snapshot: snapshot)],
      docTileID: UUID(), codeTileID: UUID(), verificationTileID: UUID()
    )
    task.phase = .awaitingReview
    task.showsChange = true
    task.showsVerification = true
    return task
  }

  private func publishing(_ original: LoopTask, label: String) -> LoopTask {
    var task = original
    let attemptID = UUID()
    let snapshot = LoopSnapshot.make(head: "abc1234", status: " M retry.py", diff: label)
    task.attempts.append(.init(id: attemptID, snapshot: snapshot, groups: [], checks: [],
      outcome: .waiting, planRevision: task.activeRevision))
    task.selectedAttempt = task.attempts.count - 1
    task.phase = .implementing
    task.showsChange = false
    task.showsVerification = false
    task = task.stampingAttemptContext(attemptID)
    task = task.recordingChange(groups: [.init(title: label, intent: label,
      files: [.init(path: "retry.py", patch: "+\(label)", noise: false)])],
      snapshot: snapshot, whileClosed: false)
    task = task.recordingCheck(command: "python3 -m unittest", exitCode: 0,
      evidence: "passed", verdict: "Passed", whileClosed: false)
    task.phase = .awaitingReview
    return task
  }

  private func secondStep() -> LoopTask {
    let first = task().accepting()
    let second = first.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    return publishing(second, label: "regression coverage").accepting()
  }

  @Test func everyTileReadsTheLatestTaskWhileHistorySelectionDoesNotMoveExecution() throws {
    let initial = secondStep()
    let changed = try initial.revisingGoal("Retry within 12 hours")
    let pointer = changed.activeStepID
    let context = changed.sharedContext
    #expect(context.goal == "Retry within 12 hours")
    #expect(context.version > initial.sharedContext.version)
    #expect(context.steps.filter(\.hasOutput).allSatisfy { $0.needsRefresh })
    #expect(context.steps.filter(\.hasOutput).allSatisfy { !$0.acceptanceIsCurrent && !$0.checksAreCurrent })
    #expect(changed.selectingRevision(0).sharedContext == context)
    #expect(changed.selectingAttempt(0).activeStepID == pointer)
    #expect(changed.keptSteps == initial.keptSteps)
    #expect(changed.acceptance == initial.acceptance)
    #expect(changed.revisions.first == initial.revisions.first)
  }

  @Test func editingAStepPreservesItsIdentityAndInvalidatesOnlyItAndLaterSteps() throws {
    let initial = secondStep()
    let before = initial.sharedContext
    let target = try #require(before.steps.dropFirst().first)
    let changed = try initial.revisingStep(target.id, text: "Cover the 12-hour boundary")
    #expect(changed.sharedContext.steps.map(\.id) == before.steps.map(\.id))
    #expect(changed.sharedContext.steps.map(\.codeTileID) == before.steps.map(\.codeTileID))
    #expect(changed.sharedContext.steps[0].isCurrent)
    #expect(changed.sharedContext.steps[0].acceptanceIsCurrent)
    #expect(!changed.sharedContext.steps[1].isCurrent)
    #expect(changed.sharedContext.steps[1].name == "Cover the 12-hour boundary")
    #expect(changed.sharedContext.steps[2].inputVersion == changed.sharedContext.version)
    #expect(changed.activeStepID == initial.activeStepID)
    #expect(changed.revisions[0].planSteps?[1].name == target.name)
  }

  @Test func sequentialRefreshRestoresExistingStepsAndKeepsAllRecordsAndTileIDs() throws {
    let initial = secondStep()
    let first = initial.sharedContext.steps[0]
    let second = initial.sharedContext.steps[1]
    let revised = try initial.revisingGoal("Retry within 12 hours")
    #expect(throws: LoopContextMutationError.staleUpstream(first.id)) {
      try revised.preparingRefresh(second.id)
    }
    let prepared = try revised.preparingRefresh(first.id)
    #expect(prepared.phase == .planReady)
    #expect(prepared.activeStepID == first.id)
    #expect(prepared.runID == nil)
    #expect(prepared.attempts == first.attempts)
    #expect(prepared.keptSteps.first { $0.stepID == second.id }?.attempts == second.attempts)
    #expect(!prepared.contextIsCurrent(stepID: first.id))
    let refreshed = publishing(prepared, label: "12-hour implementation").accepting()
    #expect(refreshed.contextIsCurrent(stepID: first.id))
    #expect(refreshed.attempts.count == first.attempts.count + 1)
    #expect(refreshed.attempts.first == first.attempts.first)
    #expect(refreshed.canOpenNextStep)
    let next = refreshed.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    #expect(next.activeStepID == second.id)
    #expect(next.codeTileID == second.codeTileID)
    #expect(next.verificationTileID == second.verificationTileID)
    #expect(next.attempts == second.attempts)
    #expect(Set(next.keptSteps.map(\.stepID)).count == next.keptSteps.count)
    #expect(!next.contextIsCurrent(stepID: second.id))
    let regenerated = publishing(next, label: "12-hour regression").accepting()
    #expect(regenerated.contextIsCurrent(stepID: first.id))
    #expect(regenerated.contextIsCurrent(stepID: second.id))
    #expect(regenerated.sharedContext.steps[1].acceptanceIsCurrent)
  }

  @Test func oldPassingChecksCannotBeRestampedOrAcceptedUnderNewInputs() throws {
    let initial = task().accepting()
    let changed = try initial.revisingGoal("Retry within 12 hours")
    let attemptID = try #require(changed.attempts.last?.id)
    let stamped = changed.stampingAttemptContext(attemptID)
    #expect(stamped == changed)
    #expect(stamped.accepting() == changed)
    #expect(!changed.contextIsCurrent(stepID: initial.activeStepID))
    #expect(changed.sharedContext.steps[0].acceptance == initial.acceptance)
    #expect(!changed.sharedContext.steps[0].acceptanceIsCurrent)
    var late = changed.recordingCheck(command: "old check", exitCode: 0, evidence: "passed",
      verdict: "Passed", whileClosed: false, attemptID: attemptID)
    late.phase = .awaitingReview
    #expect(!late.contextIsCurrent(stepID: initial.activeStepID))
    #expect(late.accepting() == late)
  }

  @Test func anAttemptStartedBeforeAnotherPlanCannotPublishAsCurrent() throws {
    var started = try task().revisingGoal("Retry within 12 hours")
    started = try started.preparingRefresh(started.activeStepID)
    let id = UUID()
    started.attempts.append(.init(id: id, snapshot: started.snapshot, groups: [], checks: [],
      outcome: .waiting, planRevision: started.activeRevision))
    started.showsChange = false
    started.showsVerification = false
    started = started.stampingAttemptContext(id)
    let revised = started.writingPlan(understanding: "A newer premise", acceptance: "New tests",
      stepTitle: "Implement retry", steps: started.sharedContext.steps.map(\.name))
    let published = revised.recordingChange(groups: [.init(title: "Late", intent: "Old premise", files: [])],
      snapshot: started.snapshot, whileClosed: false)
    #expect(!published.contextIsCurrent(stepID: published.activeStepID))
  }

  @Test func sharedContextAndHistoricalReferencesSurviveJSONReopenAndLegacyDefaults() throws {
    var original = secondStep()
    let feedback = LoopFeedbackContext(task: original, tileID: original.codeTileID, role: .code)
    original.feedbackMessages.append(.init(context: feedback, intent: .ask, text: "Explain this result"))
    let changed = try original.revisingStep(original.activeStepID, text: "Revisit the boundary")
    let data = try JSONEncoder().encode(changed)
    let decoded = try JSONDecoder().decode(LoopTask.self, from: data)
    #expect(decoded == changed)
    #expect(decoded.sharedContext == changed.sharedContext)
    #expect(decoded.feedbackMessages.first?.context == feedback)
    var legacy = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
    legacy.removeValue(forKey: "contextState")
    let restored = try JSONDecoder().decode(LoopTask.self, from: JSONSerialization.data(withJSONObject: legacy))
    #expect(restored.contextState == nil)
    #expect(restored.contextIsCurrent(stepID: restored.activeStepID))
  }

  @Test func mutationsRejectBusyOrUnknownTargetsAndNeverWriteFiles() throws {
    var busy = task()
    busy.phase = .implementing
    #expect(throws: LoopContextMutationError.busy(.implementing)) { try busy.revisingGoal("A new goal") }
    let initial = task()
    let unknown = UUID()
    #expect(throws: LoopContextMutationError.unknownStep(unknown)) { try initial.revisingStep(unknown, text: "x") }
    #expect(throws: LoopContextMutationError.emptyText) { try initial.revisingGoal("  ") }
    #expect(try initial.revisingGoal(initial.sharedContext.goal) == initial)
  }
}
