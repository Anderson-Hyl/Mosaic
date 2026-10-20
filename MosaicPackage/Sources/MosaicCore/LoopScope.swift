import Foundation

/// A recorded observation is a proposal until explicitly adopted. Its original
/// evidence and reference remain readable after the task's scope changes.
public struct LoopDiscovery: Codable, Equatable, Sendable, Identifiable {
  public var id: UUID
  public var text: String
  public var evidence: String
  public var stepID: UUID?
  public var planRevision: Int
  public var scopeVersion: Int
  public var adoptedInVersion: Int?
}

/// An additional acceptance obligation and the planned work assigned to it.
/// Assigning a step or retaining an old pass cannot fulfill it; only a current
/// accepted report with current checks can.
public struct LoopScopeAddition: Codable, Equatable, Sendable, Identifiable {
  public enum Coverage: String, Codable, Equatable, Sendable { case unplanned, unverified, verified }
  public var id: UUID
  public var discoveryID: UUID
  public var requirement: String
  public var acceptance: String
  public var adoptedInVersion: Int
  public var stepID: UUID?
  public var coverage: Coverage
}

public struct LoopScopeState: Codable, Equatable, Sendable {
  public var version: Int = 1
  public var discoveries: [LoopDiscovery] = []
  public var additions: [LoopScopeAddition] = []

  public init() {}
}

public enum LoopScopeMutationError: LocalizedError, Equatable, Sendable {
  case unknownDiscovery, alreadyAdopted, missingAcceptance, notAdopted, alreadyPlanned

  public var errorDescription: String? {
    switch self {
    case .unknownDiscovery: "Discovery not found in this task."
    case .alreadyAdopted: "This discovery is already adopted."
    case .missingAcceptance: "Describe the additional acceptance obligation before adopting this discovery."
    case .notAdopted: "Adopt the discovery before assigning implementation work."
    case .alreadyPlanned: "This discovery already has a planned step."
    }
  }
}

public extension LoopTask {
  /// A new acceptance obligation remains uncovered until its own step has a
  /// current accepted report. Old checks and unrelated steps never count.
  var hasUncoveredScope: Bool {
    scopeProjection?.additions.contains { $0.coverage != .verified } ?? false
  }

  /// The scope as read by every module: coverage is derived from the current
  /// report instead of trusting a stored flag that may outlive its evidence.
  var scopeProjection: LoopScopeState? {
    guard var state = scopeState else { return nil }
    for index in state.additions.indices {
      guard let stepID = state.additions[index].stepID else {
        state.additions[index].coverage = .unplanned
        continue
      }
      state.additions[index].coverage = scopeStepIsVerified(stepID) ? .verified : .unverified
    }
    return state
  }

  func scopeStepIsVerified(_ stepID: UUID) -> Bool {
    guard sharedPlanSteps.contains(where: { $0.id == stepID }),
      let approval = sharedRecord(for: stepID)?.acceptance, approval.limitation.isEmpty
    else { return false }
    return sharedAcceptanceIsCurrent(stepID: stepID) && sharedChecksAreCurrent(stepID: stepID)
  }

  /// Persists the derived coverage at an explicit transition so stored history
  /// does not contradict the live projection while the app is closed.
  mutating func refreshScopeCoverage() {
    guard let projected = scopeProjection else { return }
    scopeState = projected
  }

  func recordingDiscovery(
    _ text: String, evidence: String = "", stepID: UUID? = nil, discoveryID: UUID = UUID()
  ) throws -> LoopTask {
    guard isOpen else { throw LoopContextMutationError.taskClosed }
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty else { throw LoopContextMutationError.emptyText }
    if let stepID, !sharedPlanSteps.contains(where: { $0.id == stepID }) {
      throw LoopContextMutationError.unknownStep(stepID)
    }
    var copy = self
    copy.initializeSharedContext(from: self)
    var state = scopeState ?? LoopScopeState()
    state.discoveries.append(LoopDiscovery(id: discoveryID, text: value, evidence: evidence,
      stepID: stepID, planRevision: activeRevision, scopeVersion: state.version))
    copy.scopeState = state
    copy.invalidateSharedSteps([])
    return copy
  }

  /// Additive expansion only: it preserves existing behavior agreements and
  /// outputs. Changing an existing agreement still uses the revision path.
  func adoptingDiscovery(
    _ discoveryID: UUID, acceptance: String, requirementID: UUID = UUID()
  ) throws -> LoopTask {
    try requireSharedMutation()
    let value = acceptance.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty else { throw LoopScopeMutationError.missingAcceptance }
    guard var state = scopeState,
      let index = state.discoveries.firstIndex(where: { $0.id == discoveryID }) else {
      throw LoopScopeMutationError.unknownDiscovery
    }
    guard state.discoveries[index].adoptedInVersion == nil else { throw LoopScopeMutationError.alreadyAdopted }
    state.version += 1
    state.discoveries[index].adoptedInVersion = state.version
    state.additions.append(LoopScopeAddition(id: requirementID, discoveryID: discoveryID,
      requirement: state.discoveries[index].text, acceptance: value,
      adoptedInVersion: state.version, coverage: .unplanned))
    var copy = self
    copy.initializeSharedContext(from: self)
    copy.scopeState = state
    copy.invalidateSharedSteps([])
    return copy
  }

  /// Append work for an adopted obligation without dispatching an agent,
  /// switching execution, or replacing the existing steps and their reports.
  func appendingScopeStep(
    for discoveryID: UUID, title: String, stepID: UUID = UUID()
  ) throws -> LoopTask {
    try requireSharedMutation()
    let value = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty else { throw LoopContextMutationError.emptyText }
    guard var state = scopeState,
      let index = state.additions.firstIndex(where: { $0.discoveryID == discoveryID }) else {
      throw LoopScopeMutationError.notAdopted
    }
    guard state.additions[index].stepID == nil else { throw LoopScopeMutationError.alreadyPlanned }
    guard !sharedPlanSteps.contains(where: { $0.id == stepID }) else {
      throw LoopContextMutationError.unknownStep(stepID)
    }
    guard var plan = adoptedPlan else { throw LoopContextMutationError.unavailablePlan }
    let step = LoopPlanStep(id: stepID, name: value, relation: .inserted)
    plan.planSteps = sharedPlanSteps + [step]
    plan.steps = plan.planSteps?.map(\.name)
    state.additions[index].stepID = stepID
    state.additions[index].coverage = .unverified
    var copy = self
    copy.initializeSharedContext(from: self)
    copy.scopeState = state
    copy.revisions.append(plan)
    copy.activeRevision = copy.revisions.count - 1
    copy.selectedRevision = copy.activeRevision
    copy.newerPlanUnseen = false
    for var edit in activeDependencyEdits {
      edit.id = UUID(); edit.planRevision = copy.activeRevision
      copy.dependencyEdits.append(edit)
    }
    for var edit in keyEdits where edit.planRevision == activeRevision {
      edit.id = UUID(); edit.planRevision = copy.activeRevision
      copy.keyEdits.append(edit)
    }
    copy.recalculateDependencyImpacts()
    copy.invalidateSharedSteps([stepID])
    return copy
  }
}
