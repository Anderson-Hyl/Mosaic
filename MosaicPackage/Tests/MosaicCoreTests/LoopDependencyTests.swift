import Foundation
import Testing
@testable import MosaicCore

@Suite struct LoopDependencyTests {
  private func fourStepPlan() -> LoopTask {
    emptyRoomReview().writingPlan(
      understanding: "Four steps with a serial default.",
      acceptance: "The empty-room behavior is checked in order.",
      stepTitle: "A",
      steps: ["A", "B", "C", "D"]
    )
  }

  @Test func aCorrectionCanMakeAStepIndependent() throws {
    let planned = fourStepPlan()
    let steps = try #require(planned.adoptedPlan?.planSteps)
    #expect(planned.canEditDependencies)
    #expect(planned.effectiveDependsOn(steps[3].id) == [steps[2].id])
    #expect(planned.effectiveDependencySource(steps[3].id) == .serialAssumption)

    let edited = planned.editingDependencies(
      stepID: steps[3].id, dependsOn: [], rationale: "D does not share state."
    )
    #expect(edited != planned)
    #expect(edited.effectiveDependsOn(steps[3].id).isEmpty)
    #expect(edited.effectiveDependencySource(steps[3].id) == .userCorrection)
    #expect(edited.dependencyEdit(for: steps[3].id)?.rationale == "D does not share state.")

    let reported = edited.reportingIssue("A is wrong.", onStep: steps[0].id, id: UUID())
    let issue = try #require(reported.issues.first)
    #expect(issue.affectedStepIDs == [steps[1].id, steps[2].id])
    #expect(issue.assumedSerialDependency)
    let rows = LoopStepProjection.rows(reported)
    #expect(rows[1].status.contains(LoopStepProjection.dependencyReview))
    #expect(rows[2].status.contains(LoopStepProjection.dependencyReview))
    #expect(!rows[3].status.contains(LoopStepProjection.dependencyReview))

    let doc = LoopPresentation.doc(reported).map(\.text)
    #expect(doc.contains("“D” is independent (you corrected this)."))
    #expect(doc.contains("Reason: D does not share state."))
    #expect(doc.contains("Impact recalculated after your correction."))
  }

  @Test func aCorrectionCanAddADependency() throws {
    let planned = emptyRoomReview().writingPlan(
      understanding: "Four steps with recorded dependencies.",
      acceptance: "The same behavior, checked in order.",
      stepTitle: "A",
      steps: ["A", "B", "C", "D"],
      dependencies: [[], [1], [], [2]]
    )
    let steps = try #require(planned.adoptedPlan?.planSteps)
    let reported = planned.reportingIssue("A is wrong.", onStep: steps[0].id, id: UUID())
    #expect(reported.issues.first?.affectedStepIDs == [steps[1].id, steps[3].id])

    let edited = reported.editingDependencies(
      stepID: steps[2].id, dependsOn: [steps[0].id], rationale: "C reads A's state."
    )
    let issue = try #require(edited.issues.first)
    #expect(issue.affectedStepIDs == [steps[1].id, steps[2].id, steps[3].id])
    #expect(!issue.assumedSerialDependency)
    let doc = LoopPresentation.doc(edited).map(\.text)
    #expect(doc.contains("“C” depends on “A”. You corrected this."))
    #expect(doc.contains("Impact recalculated after your correction."))
  }

  @Test func aCorrectionDoesNotSurviveANewPlanRevision() throws {
    let planned = fourStepPlan()
    let steps = try #require(planned.adoptedPlan?.planSteps)
    let edited = planned.editingDependencies(
      stepID: steps[3].id, dependsOn: [], rationale: "D is independent."
    )
    #expect(edited.effectiveDependsOn(steps[3].id).isEmpty)

    let revised = edited.writingPlan(
      understanding: "A new plan.",
      acceptance: "Same behavior.",
      stepTitle: "A",
      steps: ["A", "B", "C", "D"]
    )
    let newSteps = try #require(revised.adoptedPlan?.planSteps)
    #expect(newSteps.map(\.id) == steps.map(\.id))
    #expect(revised.effectiveDependsOn(newSteps[3].id) == [newSteps[2].id])
    #expect(revised.activeDependencyEdits.isEmpty)
    #expect(revised.dependencyEdits.count == 1)
    let doc = LoopPresentation.doc(revised).map(\.text)
    #expect(doc.contains {
      $0.contains("earlier plan versions")
        && $0.contains("plan v\(revised.activeRevision + 1)")
    })
  }

  @Test func readingAnOldPlanShowsItsOwnCorrection() throws {
    let planned = fourStepPlan()
    let steps = try #require(planned.adoptedPlan?.planSteps)
    let edited = planned.editingDependencies(
      stepID: steps[3].id, dependsOn: [], rationale: "D is independent."
    )
    let revised = edited.writingPlan(
      understanding: "A new plan.",
      acceptance: "Same behavior.",
      stepTitle: "A",
      steps: ["A", "B", "C", "D"]
    )
    let old = revised.selectingRevision(planned.activeRevision)
    #expect(old.selectedRevision == planned.activeRevision)
    let oldDoc = LoopPresentation.doc(old).map(\.text)
    #expect(oldDoc.contains { $0.contains("You corrected 1 step on plan v2.") })
    #expect(oldDoc.contains("“D” is independent (you corrected this)."))
    #expect(oldDoc.contains("Reason: D is independent."))
    let currentDoc = LoopPresentation.doc(revised).map(\.text)
    #expect(currentDoc.contains { $0.contains("earlier plan versions") })
  }

  @Test func invalidOrBlockedEditsAreIgnored() throws {
    let planned = fourStepPlan()
    let steps = try #require(planned.adoptedPlan?.planSteps)
    #expect(planned.editingDependencies(
      stepID: steps[0].id, dependsOn: [], rationale: "first step"
    ) == planned)
    #expect(planned.editingDependencies(
      stepID: steps[1].id, dependsOn: [steps[1].id], rationale: "self"
    ) == planned)
    #expect(planned.editingDependencies(
      stepID: steps[1].id, dependsOn: [steps[3].id], rationale: "forward"
    ) == planned)
    #expect(planned.editingDependencies(
      stepID: steps[1].id, dependsOn: [steps[0].id, steps[0].id], rationale: "duplicate"
    ) == planned)
    #expect(planned.editingDependencies(
      stepID: steps[1].id, dependsOn: [], rationale: "   "
    ) == planned)

    var rechecking = planned
    rechecking.recheckStepIDs = [steps[1].id]
    #expect(!rechecking.canEditDependencies)
    #expect(rechecking.dependencyEditBlockReason?.contains("recheck") == true)
    #expect(rechecking.editingDependencies(
      stepID: steps[1].id, dependsOn: [], rationale: "x"
    ) == rechecking)

    var running = planned
    running.phase = .implementing
    #expect(!running.canEditDependencies)
    #expect(running.dependencyEditBlockReason?.contains("Stop") == true)

    var readingOld = planned
    readingOld.selectedRevision = 0
    #expect(!readingOld.canEditDependencies)
    #expect(readingOld.dependencyEditBlockReason?.contains("adopted plan") == true)
  }

  @Test func resettingReturnsToThePlanEdgeAndEncodes() throws {
    let planned = fourStepPlan()
    let steps = try #require(planned.adoptedPlan?.planSteps)
    let edited = planned.editingDependencies(
      stepID: steps[3].id, dependsOn: [], rationale: "D is independent."
    )
    let reported = edited.reportingIssue("A is wrong.", onStep: steps[0].id, id: UUID())
    let reset = reported.resettingDependencies(stepID: steps[3].id)
    #expect(reset.effectiveDependsOn(steps[3].id) == [steps[2].id])
    #expect(reset.activeDependencyEdits.isEmpty)
    #expect(reset.issues.first?.affectedStepIDs == [steps[1].id, steps[2].id, steps[3].id])
    #expect(reset.issues.first?.assumedSerialDependency == true)

    let data = try JSONEncoder().encode(reported)
    let decoded = try JSONDecoder().decode(LoopTask.self, from: data)
    #expect(decoded == reported)
    #expect(decoded.dependencyEdits.count == 1)
    #expect(decoded.effectiveDependsOn(steps[3].id).isEmpty)
  }
}
