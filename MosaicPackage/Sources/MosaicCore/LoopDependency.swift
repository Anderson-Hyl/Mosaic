import Foundation

/// A user correction to the adopted plan's dependency edges. Corrections are
/// scoped to one plan revision; a new plan does not silently inherit them.
public struct LoopDependencyEdit: Equatable, Sendable, Codable, Identifiable {
  public var id: UUID
  public var stepID: UUID
  public var dependsOn: [UUID]
  public var rationale: String
  public var planRevision: Int

  public init(
    id: UUID = UUID(), stepID: UUID, dependsOn: [UUID], rationale: String, planRevision: Int
  ) {
    self.id = id
    self.stepID = stepID
    self.dependsOn = dependsOn
    self.rationale = rationale
    self.planRevision = planRevision
  }
}

public enum LoopDependencySource: String, Equatable, Sendable, Codable {
  case serialAssumption
  case explicitPlan
  case userCorrection
}

public struct LoopDependencyEdge: Equatable, Sendable {
  public var stepID: UUID
  public var dependsOn: [UUID]
  public var source: LoopDependencySource

  public init(stepID: UUID, dependsOn: [UUID], source: LoopDependencySource) {
    self.stepID = stepID
    self.dependsOn = dependsOn
    self.source = source
  }
}

public struct LoopDependencyImpact: Equatable, Sendable {
  public var stepIDs: [UUID]
  public var usesSerialAssumption: Bool
  public var usesUserCorrection: Bool

  public init(stepIDs: [UUID], usesSerialAssumption: Bool, usesUserCorrection: Bool) {
    self.stepIDs = stepIDs
    self.usesSerialAssumption = usesSerialAssumption
    self.usesUserCorrection = usesUserCorrection
  }
}

public extension LoopTask {
  /// Corrections apply only to the plan revision that was on screen when the
  /// user made them. Older corrections stay in the record for reading.
  var activeDependencyEdits: [LoopDependencyEdit] {
    dependencyEdits.filter { $0.planRevision == activeRevision }
  }

  func dependencyEdit(for stepID: UUID) -> LoopDependencyEdit? {
    dependencyEdit(for: stepID, planRevision: activeRevision)
  }

  func dependencyEdit(for stepID: UUID, planRevision: Int) -> LoopDependencyEdit? {
    dependencyEdits.last { $0.planRevision == planRevision && $0.stepID == stepID }
  }

  var canEditDependencies: Bool { dependencyEditBlockReason == nil }

  var dependencyEditBlockReason: String? {
    guard isOpen else { return "This task is no longer open." }
    guard adoptedPlan != nil else { return "There is no complete plan to edit yet." }
    guard selectedRevision == activeRevision else {
      return "View the adopted plan before changing dependencies."
    }
    guard repair == nil else { return "Finish the current repair or recheck first." }
    guard recheckStepIDs.isEmpty else { return "Finish the pending rechecks first." }
    switch phase {
    case .planReady, .awaitingReview, .paused:
      return nil
    case .planning:
      return "Wait for the next complete plan before changing dependencies."
    case .implementing, .stopping:
      return "Stop the current attempt before changing dependencies."
    case .executionUnknown:
      return "Confirm the original terminal before changing dependencies."
    case .legacy, .completed:
      return "This task is no longer open."
    }
  }

  /// The current effective edges: a user correction, otherwise the plan's
  /// explicit edge, otherwise the serial predecessor.
  func dependencyEdges(includeUserEdits: Bool = true) -> [LoopDependencyEdge] {
    guard let revision = adoptedPlan else { return [] }
    return dependencyEdges(
      for: revision, planRevision: activeRevision, includeUserEdits: includeUserEdits
    )
  }

  /// Edges for the plan version being read. Old pages keep their own
  /// corrections instead of borrowing the adopted plan's edges.
  func dependencyEdges(
    for revision: LoopRevision, planRevision: Int, includeUserEdits: Bool = true
  ) -> [LoopDependencyEdge] {
    let steps = planSteps(for: revision)
    return steps.enumerated().map { index, step in
      let earlier = Set(steps.prefix(index).map(\.id))
      if includeUserEdits, let edit = dependencyEdit(for: step.id, planRevision: planRevision) {
        return LoopDependencyEdge(
          stepID: step.id,
          dependsOn: sanitizedDependencies(edit.dependsOn, within: earlier),
          source: .userCorrection
        )
      }
      if revision.dependencyPolicy == .explicit {
        return LoopDependencyEdge(
          stepID: step.id,
          dependsOn: sanitizedDependencies(step.dependsOn, within: earlier),
          source: .explicitPlan
        )
      }
      return LoopDependencyEdge(
        stepID: step.id,
        dependsOn: index > 0 ? [steps[index - 1].id] : [],
        source: .serialAssumption
      )
    }
  }

  func effectiveDependsOn(_ stepID: UUID) -> [UUID] {
    dependencyEdges().first { $0.stepID == stepID }?.dependsOn ?? []
  }

  func effectiveDependencySource(_ stepID: UUID) -> LoopDependencySource? {
    dependencyEdges().first { $0.stepID == stepID }?.source
  }

  /// Steps affected by a problem on `stepID`, following the effective edges.
  /// `usesSerialAssumption` is true only when a traversed edge is still the
  /// serial predecessor; a user correction on an untraversed step does not
  /// make the impact look proof-backed.
  func effectiveAffectedSteps(for stepID: UUID) -> LoopDependencyImpact {
    let current = impact(
      for: stepID, edges: dependencyEdges(includeUserEdits: true)
    )
    let baseline = impact(
      for: stepID, edges: dependencyEdges(includeUserEdits: false)
    )
    return LoopDependencyImpact(
      stepIDs: current.stepIDs,
      usesSerialAssumption: current.serial,
      usesUserCorrection: current.stepIDs != baseline.stepIDs || current.corrected
    )
  }

  private func impact(
    for stepID: UUID, edges: [LoopDependencyEdge]
  ) -> (stepIDs: [UUID], serial: Bool, corrected: Bool) {
    guard edges.contains(where: { $0.stepID == stepID }) else {
      return ([], false, false)
    }
    var affected: Set<UUID> = []
    var frontier = [stepID]
    var serial = false
    var corrected = false
    while let current = frontier.popLast() {
      for edge in edges
      where edge.stepID != stepID && edge.dependsOn.contains(current)
        && !affected.contains(edge.stepID) {
        affected.insert(edge.stepID)
        frontier.append(edge.stepID)
        if edge.source == .serialAssumption { serial = true }
        if edge.source == .userCorrection { corrected = true }
      }
    }
    return (edges.map(\.stepID).filter { affected.contains($0) }, serial, corrected)
  }

  /// Saves a user correction. Invalid references, a missing reason, or an
  /// active repair/recheck leave the task unchanged.
  func editingDependencies(
    stepID: UUID, dependsOn: [UUID], rationale: String
  ) -> LoopTask {
    guard canEditDependencies else { return self }
    let steps = placedDependencySteps()
    guard let index = steps.firstIndex(where: { $0.id == stepID }), index > 0 else { return self }
    let earlier = Set(steps.prefix(index).map(\.id))
    var seen: Set<UUID> = []
    guard dependsOn.allSatisfy({ earlier.contains($0) && seen.insert($0).inserted }) else {
      return self
    }
    let trimmed = rationale.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return self }
    var copy = self
    copy.dependencyEdits.append(LoopDependencyEdit(
      stepID: stepID, dependsOn: dependsOn, rationale: trimmed,
      planRevision: activeRevision
    ))
    copy.recalculateDependencyImpacts()
    return copy
  }

  /// Removes the active correction for one step and returns to the plan or
  /// serial edge. Older plan revisions keep their own corrections.
  func resettingDependencies(stepID: UUID) -> LoopTask {
    guard canEditDependencies,
      placedDependencySteps().contains(where: { $0.id == stepID })
    else { return self }
    var copy = self
    copy.dependencyEdits.removeAll {
      $0.planRevision == activeRevision && $0.stepID == stepID
    }
    guard copy.dependencyEdits.count != dependencyEdits.count else { return self }
    copy.recalculateDependencyImpacts()
    return copy
  }

  /// Recomputes the current impact on unresolved problems without touching
  /// their words, owner, status, original plan version, or repair records.
  mutating func recalculateDependencyImpacts() {
    let placed = Set(placedDependencySteps().map(\.id))
    for index in issues.indices where issues[index].status.blocksAdvance {
      guard placed.contains(issues[index].stepID) else {
        issues[index].affectedStepIDs = []
        issues[index].assumedSerialDependency = false
        continue
      }
      let impact = effectiveAffectedSteps(for: issues[index].stepID)
      issues[index].affectedStepIDs = impact.stepIDs
      issues[index].assumedSerialDependency = impact.usesSerialAssumption
    }
  }

  internal func placedDependencySteps() -> [LoopPlanStep] {
    guard let revision = adoptedPlan else { return [] }
    return planSteps(for: revision)
  }

  private func planSteps(for revision: LoopRevision) -> [LoopPlanStep] {
    if let steps = revision.planSteps, !steps.isEmpty { return steps }
    return synthesizedPlanSteps(from: revision)
  }

  private func sanitizedDependencies(_ ids: [UUID], within allowed: Set<UUID>) -> [UUID] {
    var seen: Set<UUID> = []
    return ids.filter { allowed.contains($0) && seen.insert($0).inserted }
  }
}
