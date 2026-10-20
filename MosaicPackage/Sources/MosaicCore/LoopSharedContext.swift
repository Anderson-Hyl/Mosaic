import Foundation

/// Persisted provenance for the whole task. A newer task version does not
/// invalidate an earlier step unless that step's required input version changes.
public struct LoopSharedContextState: Codable, Equatable, Sendable {
  public var version: Int
  public var stepInputVersions: [String: Int]
  public var attemptInputVersions: [String: Int]
  public var acceptanceInputVersions: [String: Int]

  public init(
    version: Int = 0, stepInputVersions: [String: Int] = [:],
    attemptInputVersions: [String: Int] = [:], acceptanceInputVersions: [String: Int] = [:]
  ) {
    self.version = version
    self.stepInputVersions = stepInputVersions
    self.attemptInputVersions = attemptInputVersions
    self.acceptanceInputVersions = acceptanceInputVersions
  }

  private enum CodingKeys: String, CodingKey {
    case version, stepInputVersions, attemptInputVersions, acceptanceInputVersions
  }

  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    version = try values.decode(Int.self, forKey: .version)
    stepInputVersions = try values.decode([String: Int].self, forKey: .stepInputVersions)
    attemptInputVersions = try values.decode([String: Int].self, forKey: .attemptInputVersions)
    acceptanceInputVersions = try values.decodeIfPresent([String: Int].self, forKey: .acceptanceInputVersions) ?? [:]
  }
}

/// The same latest context is supplied whether the caller entered through the
/// goal, an old step, its code, or its verification tile. Reading selection is
/// deliberately absent: asking for this projection cannot move execution.
public struct LoopTaskContext: Codable, Equatable, Sendable {
  public var taskID: UUID
  public var roomID: UUID
  public var sourceTileID: UUID
  public var sourceSessionID: String?
  public var docTileID: UUID
  public var directory: String
  public var version: Int
  public var planRevision: Int
  public var phase: LoopPhase
  public var activeStepID: UUID
  public var goal: String
  public var understanding: String
  public var acceptance: String
  public var steps: [LoopSharedStepContext]
  public var issues: [LoopIssue]
  public var feedbackMessages: [LoopFeedbackMessage]
  public var scope: LoopScopeState?
  public var completions: [LoopCompletionRecord]
  public var reopens: [LoopReopenRecord]
}

public struct LoopSharedStepContext: Codable, Equatable, Sendable {
  public var id: UUID
  public var number: Int
  public var name: String
  public var dependsOn: [UUID]
  public var codeTileID: UUID?
  public var verificationTileID: UUID?
  public var inputVersion: Int
  public var consumedInputVersion: Int?
  public var isCurrent: Bool
  public var needsRefresh: Bool
  public var hasOutput: Bool
  public var attempts: [LoopAttempt]
  /// Historical approval is retained separately from its applicability now.
  public var acceptance: LoopStepAcceptance?
  public var acceptanceIsCurrent: Bool
  public var checksAreCurrent: Bool
}

public enum LoopContextMutationError: LocalizedError, Equatable, Sendable {
  case emptyText
  case unavailablePlan
  case unknownStep(UUID)
  case taskClosed
  case busy(LoopPhase)
  case repairInProgress
  case staleUpstream(UUID)

  public var errorDescription: String? {
    switch self {
    case .emptyText: "Provide non-empty replacement text."
    case .unavailablePlan: "Publish a complete plan before changing its shared context."
    case let .unknownStep(id): "The adopted plan does not contain step \(id.uuidString)."
    case .taskClosed: "This task is no longer open."
    case let .busy(phase): "Stop or finish the current \(phase.title.lowercased()) turn first."
    case .repairInProgress: "Finish or cancel the repair or recheck first."
    case let .staleUpstream(id): "Refresh the earlier step \(id.uuidString) before consuming its output."
    }
  }
}

public extension LoopTask {
  var sharedContext: LoopTaskContext {
    let steps = sharedPlanSteps.enumerated().map { index, step in
      let record = sharedRecord(for: step.id)
      let latest = record?.attempts.last
      let current = contextIsCurrent(stepID: step.id)
      let hasOutput = record.map { $0.showsChange || $0.showsVerification } ?? false
      let approval = record?.acceptance
      return LoopSharedStepContext(
        id: step.id, number: index + 1, name: step.name,
        dependsOn: effectiveDependsOn(step.id), codeTileID: record?.codeTileID,
        verificationTileID: record?.verificationTileID,
        inputVersion: requiredSharedInputVersion(step.id),
        consumedInputVersion: latest.flatMap { consumedSharedInputVersion($0) },
        isCurrent: current, needsRefresh: hasOutput && !current, hasOutput: hasOutput,
        attempts: record?.attempts ?? [], acceptance: approval,
        acceptanceIsCurrent: sharedAcceptanceIsCurrent(stepID: step.id),
        checksAreCurrent: sharedChecksAreCurrent(stepID: step.id)
      )
    }
    return LoopTaskContext(
      taskID: id, roomID: roomID, sourceTileID: sourceTileID,
      sourceSessionID: sourceSessionID, docTileID: docTileID, directory: directory,
      version: contextState?.version ?? 0, planRevision: activeRevision,
      phase: phase, activeStepID: activeStepID, goal: adoptedPlan?.goal ?? "",
      understanding: adoptedPlan?.understanding ?? "", acceptance: adoptedPlan?.acceptance ?? "",
      steps: steps, issues: issues, feedbackMessages: feedbackMessages, scope: scopeProjection,
      completions: completions, reopens: reopens
    )
  }

  /// Replaces the current goal while retaining stable steps, output records,
  /// conversation references, and every older plan revision.
  func revisingGoal(_ text: String) throws -> LoopTask {
    try requireSharedMutation()
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty else { throw LoopContextMutationError.emptyText }
    guard var plan = adoptedPlan else { throw LoopContextMutationError.unavailablePlan }
    guard plan.goal != value else { return self }
    plan.planSteps = sharedPlanSteps
    plan.goal = value
    var copy = appendingSharedRevision(plan)
    copy.invalidateSharedSteps(copy.sharedPlanSteps.map(\.id))
    return copy
  }

  /// A focused edit names a stable step, rather than matching its previous
  /// prose. The conservative first policy refreshes that step and every later one.
  func revisingStep(_ stepID: UUID, text: String) throws -> LoopTask {
    try requireSharedMutation()
    let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty else { throw LoopContextMutationError.emptyText }
    guard var plan = adoptedPlan else { throw LoopContextMutationError.unavailablePlan }
    var steps = sharedPlanSteps
    guard let index = steps.firstIndex(where: { $0.id == stepID }) else {
      throw LoopContextMutationError.unknownStep(stepID)
    }
    guard steps[index].name != value else { return self }
    steps[index].name = value
    plan.planSteps = steps
    plan.steps = steps.map(\.name)
    if stepID == activeStepID { plan.stepTitle = value }
    var copy = appendingSharedRevision(plan)
    copy.invalidateSharedSteps(Array(steps[index...].map(\.id)))
    return copy
  }

  /// An explicit execution navigation action. It preserves all reports and
  /// tile identities, and grants no implementation permission by itself.
  func preparingRefresh(_ stepID: UUID) throws -> LoopTask {
    try requireSharedMutation()
    let steps = sharedPlanSteps
    guard let index = steps.firstIndex(where: { $0.id == stepID }) else {
      throw LoopContextMutationError.unknownStep(stepID)
    }
    for upstream in steps.prefix(index) {
      if let record = sharedRecord(for: upstream.id),
        record.showsChange || record.showsVerification,
        !contextIsCurrent(stepID: upstream.id) {
        throw LoopContextMutationError.staleUpstream(upstream.id)
      }
    }
    var copy = self
    copy.initializeSharedContext(from: self)
    if stepID != activeStepID {
      let baseline = attempts.last?.snapshot ?? snapshot
      let current = sharedActiveRecord
      copy.keptSteps.removeAll { $0.stepID == activeStepID }
      copy.keptSteps.append(current)
      if let position = copy.keptSteps.firstIndex(where: { $0.stepID == stepID }) {
        copy.installSharedStep(copy.keptSteps.remove(at: position))
      } else {
        copy.installSharedStep(LoopKeptStep(
          stepID: stepID,
          attempts: [LoopAttempt(id: UUID(), snapshot: baseline, groups: [], checks: [],
            outcome: .recorded, planRevision: activeRevision)],
          selectedAttempt: 0, showsChange: false, showsVerification: false,
          acceptance: nil, codeTileID: UUID(), verificationTileID: UUID()
        ))
      }
    }
    copy.selectedRevision = copy.activeRevision
    copy.selectedAttempt = copy.attempts.count - 1
    copy.newerPlanUnseen = false
    copy.phase = .planReady
    copy.runID = nil
    copy.promptID = nil
    copy.recordReuse = nil
    copy.feedback = "Refresh only this step using the latest shared task context: \(steps[index].name). Preserve unrelated and later work."
    copy.failure = nil
    return copy
  }

  /// Current applicability is independent of historical checks and approval.
  func contextIsCurrent(stepID: UUID) -> Bool {
    let repairing = repair?.stepID == stepID
    guard sharedPlanSteps.contains(where: { $0.id == stepID }),
      let record = sharedRecord(for: stepID), let latest = record.attempts.last,
      latest.outcome != .cancelled, latest.outcome != .rejected,
      repairing || !recheckStepIDs.contains(stepID),
      repairing || (blockingIssue(onStep: stepID) == nil && blockingIssue(affecting: stepID) == nil)
    else { return false }
    if let contextState {
      return contextState.attemptInputVersions[latest.id.uuidString]
        == requiredSharedInputVersion(stepID)
    }
    if latest.planRevision == activeRevision { return true }
    return stepID == activeStepID && recordReuse?.attemptID == latest.id
      && recordReuse?.recordPlanRevision == latest.planRevision
      && recordReuse?.adoptedPlanRevision == activeRevision
  }

  /// Call when a new empty attempt starts, before dispatch. Existing reports
  /// cannot be stamped again to borrow their checks under changed inputs.
  func stampingAttemptContext(_ attemptID: UUID) -> LoopTask {
    guard let attempt = attempts.last, attempt.id == attemptID,
      attempt.groups.isEmpty, attempt.checks.isEmpty,
      attempt.outcome != .cancelled, attempt.outcome != .rejected,
      contextState?.attemptInputVersions[attemptID.uuidString] == nil
    else { return self }
    var copy = self
    copy.initializeSharedContext(from: self)
    copy.contextState?.attemptInputVersions[attemptID.uuidString] = requiredSharedInputVersion(activeStepID)
    copy.refreshScopeCoverage()
    return copy
  }
}

extension LoopTask {
  var sharedPlanSteps: [LoopPlanStep] {
    if let steps = adoptedPlan?.planSteps, !steps.isEmpty { return steps }
    return synthesizedPlanSteps(from: adoptedPlan)
  }

  var sharedActiveRecord: LoopKeptStep {
    LoopKeptStep(stepID: activeStepID, attempts: attempts, selectedAttempt: selectedAttempt,
      showsChange: showsChange, showsVerification: showsVerification, acceptance: acceptance,
      codeTileID: codeTileID, verificationTileID: verificationTileID)
  }

  func sharedRecord(for stepID: UUID) -> LoopKeptStep? {
    if stepID == activeStepID { return sharedActiveRecord }
    return keptSteps.first { $0.stepID == stepID }
      ?? repair?.suspendedStep.flatMap { $0.stepID == stepID ? $0 : nil }
  }

  func requiredSharedInputVersion(_ stepID: UUID) -> Int {
    contextState?.stepInputVersions[stepID.uuidString] ?? 0
  }

  func consumedSharedInputVersion(_ attempt: LoopAttempt) -> Int? {
    if let contextState { return contextState.attemptInputVersions[attempt.id.uuidString] }
    return attempt.planRevision == activeRevision ? 0 : nil
  }

  func sharedChecksAreCurrent(stepID: UUID) -> Bool {
    guard contextIsCurrent(stepID: stepID), let record = sharedRecord(for: stepID),
      let latest = record.attempts.last, !latest.checks.isEmpty
    else { return false }
    return latest.checks.allSatisfy { $0.snapshot?.fingerprint == latest.snapshot.fingerprint }
  }

  func sharedAcceptanceIsCurrent(stepID: UUID) -> Bool {
    guard contextIsCurrent(stepID: stepID), let record = sharedRecord(for: stepID),
      let approval = record.acceptance, let latest = record.attempts.last,
      approval.attemptID == latest.id, approval.codeFingerprint == latest.snapshot.fingerprint
    else { return false }
    guard let contextState else { return approval.planRevision == activeRevision }
    return contextState.acceptanceInputVersions[approval.attemptID.uuidString]
      == requiredSharedInputVersion(stepID)
  }

  mutating func initializeSharedContext(from original: LoopTask) {
    guard contextState == nil else { return }
    var state = LoopSharedContextState()
    for step in original.sharedPlanSteps {
      state.stepInputVersions[step.id.uuidString] = 0
      for attempt in original.sharedRecord(for: step.id)?.attempts ?? [] {
        // Reports already stale under the old plan must not become current
        // merely because the first shared-context operation initializes them.
        state.attemptInputVersions[attempt.id.uuidString] = attempt.planRevision == original.activeRevision ? 0 : -1
      }
      if let approval = original.sharedRecord(for: step.id)?.acceptance {
        state.acceptanceInputVersions[approval.attemptID.uuidString] = approval.planRevision == original.activeRevision ? 0 : -1
      }
    }
    contextState = state
  }

  mutating func invalidateSharedSteps(_ stepIDs: [UUID]) {
    guard contextState != nil else { return }
    contextState!.version += 1
    let version = contextState!.version
    for stepID in stepIDs { contextState!.stepInputVersions[stepID.uuidString] = version }
    refreshScopeCoverage()
  }

  mutating func invalidateSharedStepsAfter(_ stepID: UUID) {
    let steps = sharedPlanSteps
    guard let index = steps.firstIndex(where: { $0.id == stepID }) else { return }
    invalidateSharedSteps(Array(steps.dropFirst(index + 1).map(\.id)))
  }

  mutating func copySharedAttemptStamp(from previous: UUID, to next: UUID) {
    guard let version = contextState?.attemptInputVersions[previous.uuidString] else { return }
    contextState?.attemptInputVersions[next.uuidString] = version
  }

  mutating func reuseSharedAttemptStamp(_ attemptID: UUID) {
    guard contextState != nil else { return }
    let version = requiredSharedInputVersion(activeStepID)
    contextState?.attemptInputVersions[attemptID.uuidString] = version
  }

  mutating func stampSharedAcceptance(_ attemptID: UUID) {
    guard contextState != nil else { return }
    let version = requiredSharedInputVersion(activeStepID)
    contextState?.acceptanceInputVersions[attemptID.uuidString] = version
  }

  mutating func installSharedStep(_ record: LoopKeptStep) {
    pointerStepID = record.stepID
    attempts = record.attempts
    selectedAttempt = record.attempts.indices.contains(record.selectedAttempt) ? record.selectedAttempt : 0
    showsChange = record.showsChange
    showsVerification = record.showsVerification
    acceptance = record.acceptance
    codeTileID = record.codeTileID
    verificationTileID = record.verificationTileID
  }

  func requireSharedMutation() throws {
    guard isOpen else { throw LoopContextMutationError.taskClosed }
    guard repair == nil else { throw LoopContextMutationError.repairInProgress }
    guard [.planReady, .awaitingReview, .paused].contains(phase) else {
      throw LoopContextMutationError.busy(phase)
    }
    guard adoptedPlan != nil, !sharedPlanSteps.isEmpty else {
      throw LoopContextMutationError.unavailablePlan
    }
  }

  private func appendingSharedRevision(_ plan: LoopRevision) -> LoopTask {
    var copy = self
    copy.initializeSharedContext(from: self)
    copy.revisions.append(plan)
    copy.activeRevision = copy.revisions.count - 1
    copy.selectedRevision = copy.activeRevision
    copy.newerPlanUnseen = false
    // A focused text edit preserves topology and reading markers. This is
    // distinct from adopting a newly generated complete plan.
    for var edit in activeDependencyEdits {
      edit.id = UUID(); edit.planRevision = copy.activeRevision
      copy.dependencyEdits.append(edit)
    }
    for var edit in keyEdits where edit.planRevision == activeRevision {
      edit.id = UUID(); edit.planRevision = copy.activeRevision
      copy.keyEdits.append(edit)
    }
    copy.recalculateDependencyImpacts()
    copy.phase = .paused
    copy.runID = nil
    copy.promptID = nil
    copy.recordReuse = nil
    copy.failure = "Shared task inputs changed. Existing reports remain history until explicitly refreshed."
    return copy
  }
}
