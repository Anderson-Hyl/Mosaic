import Foundation
import MosaicCore
import Testing

struct LoopScopeTests {
  private func task() -> LoopTask {
    let id = UUID()
    let snapshot = LoopSnapshot.make(head: "abc1234", status: " M retry.py", diff: "initial")
    var task = LoopTask(
      id: id, roomID: UUID(), sourceTileID: UUID(), directory: "/tmp/loop-scope",
      revisions: [LoopRevision(goal: "Retry within 24 hours", understanding: "Keep the boundary strict",
        acceptance: "Boundary tests pass", stepTitle: "Implement retry",
        steps: ["Implement retry", "Add regression coverage"],
        planSteps: [.init(id: id, name: "Implement retry", relation: .carried),
          .init(id: UUID(), name: "Add regression coverage", relation: .carried)])],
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

  private func publishing(_ original: LoopTask, label: String, path: String) -> LoopTask {
    var task = original
    let attemptID = UUID()
    let snapshot = LoopSnapshot.make(head: "abc1234", status: " M \(path)", diff: label)
    task.attempts.append(.init(id: attemptID, snapshot: snapshot, groups: [], checks: [],
      outcome: .waiting, planRevision: task.activeRevision))
    task.selectedAttempt = task.attempts.count - 1
    task.phase = .implementing
    task.showsChange = false
    task.showsVerification = false
    task = task.stampingAttemptContext(attemptID)
    task = task.recordingChange(groups: [.init(title: label, intent: label,
      files: [.init(path: path, patch: "+\(label)", noise: false)])],
      snapshot: snapshot, whileClosed: false)
    task = task.recordingCheck(command: "python3 -m unittest", exitCode: 0,
      evidence: "passed", verdict: "Passed", whileClosed: false)
    task.phase = .awaitingReview
    return task
  }

  private func secondStep() -> LoopTask {
    let first = task().accepting()
    let second = first.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    return publishing(second, label: "regression coverage", path: "test_retry.py").accepting()
  }

  @Test func recordingDiscoveriesKeepsAcceptedEvidenceAndAddsNoRequirement() throws {
    let initial = secondStep()
    let before = initial.sharedContext
    let withC = try initial.recordingDiscovery("Reject the 12-hour boundary", evidence: "retry.py:3")
    let withD = try withC.recordingDiscovery("Add a 12-hour regression case")
    #expect(withD.scopeState?.discoveries.count == 2)
    #expect(withD.scopeState?.additions.isEmpty == true)
    #expect(!withD.hasUncoveredScope)
    #expect(withD.sharedContext.steps == before.steps)
    #expect(withD.sharedContext.version == before.version + 2)
    #expect(withD.keptSteps == initial.keptSteps)
    #expect(withD.revisions == initial.revisions)
    #expect(withD.phase == initial.phase)
    #expect(withD.activeStepID == initial.activeStepID)
  }

  @Test func adoptingAndAppendingKeepsOldResultsWhileNewObligationsRemainUncovered() throws {
    let initial = secondStep()
    let before = initial.sharedContext
    let oldIDs = before.steps.map(\.id)
    let oldAttempts = before.steps.map(\.attempts)
    var task = try initial.recordingDiscovery("Reject the 12-hour boundary", evidence: "retry.py:3")
    let cID = try #require(task.scopeState?.discoveries.first?.id)
    task = try task.recordingDiscovery("Add a 12-hour regression case")
    let dID = try #require(task.scopeState?.discoveries.last?.id)
    #expect(!task.hasUncoveredScope)

    task = try task.adoptingDiscovery(cID, acceptance: "can_retry(12) is false")
    task = try task.adoptingDiscovery(dID, acceptance: "Regression coverage rejects 12 hours")
    #expect(task.hasUncoveredScope)
    #expect(task.sharedContext.scope?.version == 3)
    #expect(task.sharedContext.scope?.additions.count == 2)
    #expect(task.sharedContext.scope?.additions.allSatisfy { $0.coverage == .unplanned } == true)
    #expect(task.sharedContext.steps.map(\.id) == oldIDs)
    #expect(task.sharedContext.steps.map(\.attempts) == oldAttempts)
    #expect(task.sharedContext.steps.allSatisfy { $0.isCurrent && $0.acceptanceIsCurrent && $0.checksAreCurrent })

    task = try task.appendingScopeStep(for: cID, title: "Honor the 12-hour upper bound")
    task = try task.appendingScopeStep(for: dID, title: "Cover the 12-hour boundary in regression tests")
    let after = task.sharedContext
    #expect(after.steps.count == 4)
    #expect(Array(after.steps.prefix(2)).map(\.id) == oldIDs)
    #expect(Array(after.steps.prefix(2)).map(\.attempts) == oldAttempts)
    #expect(after.steps[2].name == "Honor the 12-hour upper bound")
    #expect(after.steps[3].name == "Cover the 12-hour boundary in regression tests")
    #expect(after.steps[2].codeTileID == nil && after.steps[2].verificationTileID == nil)
    #expect(after.steps[3].codeTileID == nil && after.steps[3].verificationTileID == nil)
    #expect(!after.steps[2].hasOutput && !after.steps[3].hasOutput)
    #expect(!after.steps[2].acceptanceIsCurrent && !after.steps[3].acceptanceIsCurrent)
    #expect(after.steps[0].codeTileID == before.steps[0].codeTileID)
    #expect(after.steps[1].verificationTileID == before.steps[1].verificationTileID)
    #expect(after.scope?.additions.allSatisfy { $0.coverage == .unverified && $0.stepID != nil } == true)
    #expect(task.hasUncoveredScope)
    #expect(task.activeStepID == initial.activeStepID)
    #expect(task.phase == initial.phase)
    #expect(task.revisions.count == initial.revisions.count + 2)

    let decoded = try JSONDecoder().decode(LoopTask.self, from: JSONEncoder().encode(task))
    #expect(decoded == task)
    #expect(decoded.sharedContext == after)
  }

  @Test func scopeMutationsRejectUnadoptedOrUnknownDiscoveries() throws {
    let initial = secondStep()
    let discovery = try initial.recordingDiscovery("Missing 12-hour case")
    let id = try #require(discovery.scopeState?.discoveries.first?.id)
    #expect(throws: LoopScopeMutationError.unknownDiscovery) {
      try initial.adoptingDiscovery(UUID(), acceptance: "Rejects 12 hours")
    }
    #expect(throws: LoopScopeMutationError.missingAcceptance) {
      try discovery.adoptingDiscovery(id, acceptance: "  ")
    }
    #expect(throws: LoopScopeMutationError.notAdopted) {
      try discovery.appendingScopeStep(for: id, title: "Fix it")
    }
    let adopted = try discovery.adoptingDiscovery(id, acceptance: "Rejects 12 hours")
    #expect(throws: LoopScopeMutationError.alreadyAdopted) {
      try adopted.adoptingDiscovery(id, acceptance: "Rejects 12 hours")
    }
    let appended = try adopted.appendingScopeStep(for: id, title: "Fix it")
    #expect(throws: LoopScopeMutationError.alreadyPlanned) {
      try appended.appendingScopeStep(for: id, title: "Fix it again")
    }
    #expect(throws: LoopContextMutationError.emptyText) {
      try initial.recordingDiscovery("   ")
    }
    let unknown = UUID()
    #expect(throws: LoopContextMutationError.unknownStep(unknown)) {
      try initial.recordingDiscovery("Case", stepID: unknown)
    }
  }

  @Test func aDiscoveryCanBeRecordedDuringImplementationButAdoptionWaitsForTheTurn() throws {
    var busy = secondStep()
    busy.phase = .implementing
    let recorded = try busy.recordingDiscovery("Found another case while implementing")
    let id = try #require(recorded.scopeState?.discoveries.first?.id)
    #expect(recorded.phase == .implementing)
    #expect(throws: LoopContextMutationError.busy(.implementing)) {
      try recorded.adoptingDiscovery(id, acceptance: "Rejects 12 hours")
    }
    var closed = secondStep()
    closed.phase = .completed
    #expect(throws: LoopContextMutationError.taskClosed) {
      try closed.recordingDiscovery("Too late")
    }
  }

  @Test func acceptingAnAppendedStepCoversOnlyItsOwnObligation() throws {
    let initial = secondStep()
    var task = try initial.recordingDiscovery("Reject the 12-hour boundary", evidence: "retry.py:3")
    let cID = try #require(task.scopeState?.discoveries.first?.id)
    task = try task.recordingDiscovery("Add a 12-hour regression case")
    let dID = try #require(task.scopeState?.discoveries.last?.id)
    task = try task.adoptingDiscovery(cID, acceptance: "can_retry(12) is false")
    task = try task.adoptingDiscovery(dID, acceptance: "Regression coverage rejects 12 hours")
    task = try task.appendingScopeStep(for: cID, title: "Honor the 12-hour upper bound")
    task = try task.appendingScopeStep(for: dID, title: "Cover the 12-hour boundary in regression tests")
    let boundStepID = try #require(task.scopeState?.additions.first?.stepID)
    let regressionStepID = try #require(task.scopeState?.additions.last?.stepID)

    var first = task.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    #expect(first.activeStepID == boundStepID)
    first = publishing(first, label: "12-hour bound", path: "retry.py").accepting()
    #expect(first.scopeStepIsVerified(boundStepID))
    #expect(!first.scopeStepIsVerified(regressionStepID))
    #expect(first.hasUncoveredScope)
    #expect(first.sharedContext.scope?.additions.map(\.coverage) == [.verified, .unverified])
    #expect(first.sharedContext.steps.prefix(2).allSatisfy { $0.acceptanceIsCurrent })

    var second = first.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    #expect(second.activeStepID == regressionStepID)
    second = publishing(second, label: "12-hour regression", path: "test_retry.py").accepting()
    #expect(second.scopeStepIsVerified(boundStepID))
    #expect(second.scopeStepIsVerified(regressionStepID))
    #expect(!second.hasUncoveredScope)
    #expect(second.sharedContext.scope?.additions.allSatisfy { $0.coverage == .verified } == true)
    #expect(second.sharedContext.steps.allSatisfy { $0.acceptanceIsCurrent && $0.checksAreCurrent })

    let decoded = try JSONDecoder().decode(LoopTask.self, from: JSONEncoder().encode(second))
    #expect(decoded == second)
    #expect(decoded.sharedContext.scope == second.sharedContext.scope)

    let revised = try second.revisingGoal("Retry within 12 hours")
    #expect(revised.hasUncoveredScope)
    #expect(revised.sharedContext.scope?.additions.allSatisfy { $0.coverage != .verified } == true)
  }

  @Test func completedTopicReopensForANewDiscoveryAndKeepsItsHistory() throws {
    let initial = secondStep()
    var task = try initial.recordingDiscovery("Reject the 12-hour boundary", evidence: "retry.py:3")
    let cID = try #require(task.scopeState?.discoveries.first?.id)
    task = try task.recordingDiscovery("Add a 12-hour regression case")
    let dID = try #require(task.scopeState?.discoveries.last?.id)
    task = try task.adoptingDiscovery(cID, acceptance: "can_retry(12) is false")
    task = try task.adoptingDiscovery(dID, acceptance: "Regression coverage rejects 12 hours")
    task = try task.appendingScopeStep(for: cID, title: "Honor the 12-hour upper bound")
    task = try task.appendingScopeStep(for: dID, title: "Cover the 12-hour boundary in regression tests")
    let boundStepID = try #require(task.scopeState?.additions.first?.stepID)
    let regressionStepID = try #require(task.scopeState?.additions.last?.stepID)

    var first = task.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    #expect(first.activeStepID == boundStepID)
    first = publishing(first, label: "12-hour bound", path: "retry.py").accepting()
    var second = first.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    #expect(second.activeStepID == regressionStepID)
    second = publishing(second, label: "12-hour regression", path: "test_retry.py").accepting()
    #expect(!second.hasUncoveredScope)

    let completed = second.completing()
    #expect(completed.phase == .completed)
    #expect(completed.completions.count == 1)
    #expect(completed.completions[0].steps.count == 4)
    #expect(completed.completions[0].scope?.additions.allSatisfy { $0.coverage == .verified } == true)
    #expect(throws: LoopContextMutationError.taskClosed) {
      try completed.recordingDiscovery("A six-hour case was missed")
    }
    #expect(throws: LoopReopenError.notCompleted) {
      try second.reopening(reason: "Not completed yet")
    }
    #expect(throws: LoopReopenError.emptyReason) {
      try completed.reopening(reason: "   ")
    }

    let reopened = try completed.reopening(reason: "Found a six-hour boundary case")
    #expect(reopened.phase == .awaitingReview)
    #expect(reopened.completions == completed.completions)
    #expect(reopened.reopens.count == 1)
    #expect(reopened.reopens[0].completionID == completed.completions[0].id)
    #expect(reopened.activeStepID == completed.activeStepID)
    #expect(reopened.sharedContext.steps.allSatisfy { $0.acceptanceIsCurrent })
    #expect(reopened.sharedContext.completions == completed.completions)
    #expect(reopened.sharedContext.reopens == reopened.reopens)
    #expect(!reopened.hasUncoveredScope)

    var added = try reopened.recordingDiscovery("Handle a six-hour boundary")
    let eID = try #require(added.scopeState?.discoveries.last?.id)
    added = try added.adoptingDiscovery(eID, acceptance: "can_retry(6) is false")
    added = try added.appendingScopeStep(for: eID, title: "Honor the 6-hour upper bound")
    #expect(added.hasUncoveredScope)
    #expect(added.completing() == added)
    #expect(added.completions.count == 1)

    var third = added.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    #expect(third.activeStepID == added.scopeState?.additions.last?.stepID)
    third = publishing(third, label: "six-hour bound", path: "retry.py").accepting()
    #expect(!third.hasUncoveredScope)
    #expect(third.scopeState?.additions.allSatisfy { $0.coverage == .verified } == true)

    let finished = third.completing()
    #expect(finished.phase == .completed)
    #expect(finished.completions.count == 2)
    #expect(finished.completions[0] == completed.completions[0])
    #expect(finished.completions[1].steps.count == 5)
    #expect(finished.reopens == reopened.reopens)
    #expect(finished.sharedContext.completions == finished.completions)

    let decoded = try JSONDecoder().decode(LoopTask.self, from: JSONEncoder().encode(finished))
    #expect(decoded == finished)
    #expect(decoded.completions == finished.completions)
    #expect(decoded.reopens == finished.reopens)
  }
}
