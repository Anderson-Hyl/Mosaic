import Foundation

/// A user's reading marker on one plan step. The marker belongs to the plan
/// revision that was on screen; a later plan does not silently inherit it.
/// It never acts as a gate or changes acceptance.
public struct LoopKeyEdit: Equatable, Sendable, Codable, Identifiable {
  public var id: UUID
  public var stepID: UUID
  public var isKey: Bool
  public var rationale: String
  public var planRevision: Int

  public init(
    id: UUID = UUID(), stepID: UUID, isKey: Bool, rationale: String, planRevision: Int
  ) {
    self.id = id
    self.stepID = stepID
    self.isKey = isKey
    self.rationale = rationale
    self.planRevision = planRevision
  }
}

public extension LoopTask {
  var canEditKey: Bool { keyEditBlockReason == nil }

  var keyEditBlockReason: String? {
    guard isOpen else { return "This task is no longer open." }
    guard adoptedPlan != nil else { return "There is no complete plan to mark yet." }
    guard selectedRevision == activeRevision else {
      return "View the adopted plan before changing its Key steps."
    }
    guard revisions.indices.contains(selectedRevision) else { return "This plan is unavailable." }
    return nil
  }

  func keyEdit(for stepID: UUID) -> LoopKeyEdit? {
    keyEdit(for: stepID, planRevision: selectedRevision)
  }

  func keyEdit(for stepID: UUID, planRevision: Int) -> LoopKeyEdit? {
    keyEdits.last { $0.planRevision == planRevision && $0.stepID == stepID }
  }

  /// The selected plan's marker, unless the user corrected it for that same
  /// revision. Plan-supplied keys stay readable on older pages.
  func effectiveKey(for stepID: UUID) -> Bool {
    if let edit = keyEdit(for: stepID) { return edit.isKey }
    return planStep(stepID, revision: selectedRevision)?.isKey == true
  }

  func effectiveKeyReason(for stepID: UUID) -> String? {
    if let edit = keyEdit(for: stepID) {
      return edit.isKey ? edit.rationale : nil
    }
    return planStep(stepID, revision: selectedRevision)?.keyReason
  }

  /// Marks or clears a key step for the adopted plan. Marking requires a
  /// reason; clearing stores an explicit false so it can override a plan key.
  func settingKey(stepID: UUID, isKey: Bool, rationale: String) -> LoopTask {
    guard canEditKey, planStep(stepID, revision: activeRevision) != nil else { return self }
    let trimmed = rationale.trimmingCharacters(in: .whitespacesAndNewlines)
    if isKey && trimmed.isEmpty { return self }
    var copy = self
    if let index = copy.keyEdits.lastIndex(where: {
      $0.planRevision == activeRevision && $0.stepID == stepID
    }) {
      copy.keyEdits[index].isKey = isKey
      copy.keyEdits[index].rationale = isKey ? trimmed : ""
    } else {
      copy.keyEdits.append(LoopKeyEdit(
        stepID: stepID, isKey: isKey, rationale: isKey ? trimmed : "",
        planRevision: activeRevision
      ))
    }
    return copy
  }

  private func planStep(_ stepID: UUID, revision: Int) -> LoopPlanStep? {
    guard revisions.indices.contains(revision) else { return nil }
    let plan = revisions[revision]
    if let steps = plan.planSteps, !steps.isEmpty {
      return steps.first { $0.id == stepID }
    }
    let names = (plan.steps ?? [plan.stepTitle])
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { !$0.isEmpty }
    let fallback = names.isEmpty ? [plan.stepTitle] : names
    return fallback.enumerated().first { index, _ in
      LoopStepIdentity.id(taskID: id, index: index) == stepID
    }.map { index, name in
      LoopPlanStep(
        id: LoopStepIdentity.id(taskID: id, index: index), name: name, relation: .carried
      )
    }
  }
}
