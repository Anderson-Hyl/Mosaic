import Foundation
import Testing
@testable import MosaicCore

@Suite struct LoopKeyTests {
  private func keyPlan() -> LoopTask {
    emptyRoomReview().writingPlan(
      understanding: "Four steps with one reading marker.",
      acceptance: "The empty-room behavior is checked in order.",
      stepTitle: "A",
      steps: ["A", "B", "C", "D"],
      keySteps: [2], keyReason: "B is the behavior the room shows."
    )
  }

  @Test func aPlanCanMarkAKeyStep() throws {
    let task = keyPlan()
    let steps = try #require(task.adoptedPlan?.planSteps)
    #expect(steps[0].isKey == false)
    #expect(steps[1].isKey)
    #expect(steps[1].keyReason == "B is the behavior the room shows.")
    #expect(task.effectiveKey(for: steps[1].id))
    #expect(task.effectiveKeyReason(for: steps[1].id) == "B is the behavior the room shows.")
    let rows = LoopStepProjection.rows(task)
    #expect(rows[1].isKey)
    #expect(rows[1].keyReason == "B is the behavior the room shows.")
    #expect(rows[1].line.contains("Key"))
  }

  @Test func aUserCanMarkAndClearAKeyStepForOneRevision() throws {
    let task = keyPlan()
    let steps = try #require(task.adoptedPlan?.planSteps)
    #expect(task.canEditKey)
    let marked = task.settingKey(
      stepID: steps[0].id, isKey: true, rationale: "A is the boundary."
    )
    #expect(marked != task)
    #expect(marked.effectiveKey(for: steps[0].id))
    #expect(marked.effectiveKeyReason(for: steps[0].id) == "A is the boundary.")
    #expect(marked.keyEdit(for: steps[0].id)?.planRevision == task.activeRevision)

    let cleared = marked.settingKey(stepID: steps[1].id, isKey: false, rationale: "")
    #expect(!cleared.effectiveKey(for: steps[1].id))
    #expect(cleared.effectiveKeyReason(for: steps[1].id) == nil)
    #expect(cleared.keyEdit(for: steps[1].id)?.isKey == false)

    let missingReason = cleared.settingKey(stepID: steps[2].id, isKey: true, rationale: "  ")
    #expect(missingReason == cleared)
  }

  @Test func aNewPlanDoesNotInheritAUserKeyEdit() throws {
    let task = keyPlan()
    let steps = try #require(task.adoptedPlan?.planSteps)
    let cleared = task.settingKey(stepID: steps[1].id, isKey: false, rationale: "")
    let revised = cleared.writingPlan(
      understanding: "A new plan.",
      acceptance: "Same behavior.",
      stepTitle: "A",
      steps: ["A", "B", "C", "D"]
    )
    let revisedSteps = try #require(revised.adoptedPlan?.planSteps)
    // The plan's own marker is carried forward; the user's revision-scoped
    // correction is not.
    #expect(revised.effectiveKey(for: revisedSteps[1].id))
    #expect(revised.keyEdit(for: revisedSteps[1].id) == nil)
    let old = revised.selectingRevision(1)
    #expect(!old.effectiveKey(for: steps[1].id))
    #expect(old.keyEdit(for: steps[1].id)?.isKey == false)
  }

  @Test func oldPlansDefaultKeyFieldsToFalse() throws {
    let task = keyPlan()
    let data = try JSONEncoder().encode(task)
    var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    var revisions = try #require(object["revisions"] as? [[String: Any]])
    var plan = revisions[1]
    var planSteps = try #require(plan["planSteps"] as? [[String: Any]])
    planSteps[1].removeValue(forKey: "isKey")
    planSteps[1].removeValue(forKey: "keyReason")
    plan["planSteps"] = planSteps
    revisions[1] = plan
    object["revisions"] = revisions
    let legacy = try JSONSerialization.data(withJSONObject: object)
    let decoded = try JSONDecoder().decode(LoopTask.self, from: legacy)
    let steps = try #require(decoded.adoptedPlan?.planSteps)
    #expect(steps[1].isKey == false)
    #expect(steps[1].keyReason == nil)
  }
}
