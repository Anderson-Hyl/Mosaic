import CryptoKit
import Foundation

public struct LoopTileBinding: Equatable, Sendable, Codable {
  public enum Role: String, Equatable, Sendable, Codable {
    case doc
    case code
    case verification
  }

  public var taskID: UUID
  public var role: Role
  /// Doc tiles only. Folding hides the step's Code and Verification tiles.
  /// It lives on the tile, so canvas undo can put the branch back.
  public var collapsed: Bool
  public var pinned: Bool
  public var readingStepID: UUID?

  public init(
    taskID: UUID, role: Role, collapsed: Bool = false, pinned: Bool = false, readingStepID: UUID? = nil
  ) {
    self.taskID = taskID
    self.role = role
    self.collapsed = collapsed
    self.pinned = pinned
    self.readingStepID = readingStepID
  }

  private enum CodingKeys: String, CodingKey {
    case taskID, role, collapsed, pinned, readingStepID
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      taskID: try container.decode(UUID.self, forKey: .taskID),
      role: try container.decode(Role.self, forKey: .role),
      collapsed: try container.decodeIfPresent(Bool.self, forKey: .collapsed) ?? false,
      pinned: try container.decodeIfPresent(Bool.self, forKey: .pinned) ?? false,
      readingStepID: try container.decodeIfPresent(UUID.self, forKey: .readingStepID)
    )
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(taskID, forKey: .taskID)
    try container.encode(role, forKey: .role)
    try container.encode(collapsed, forKey: .collapsed)
    try container.encode(pinned, forKey: .pinned)
    try container.encodeIfPresent(readingStepID, forKey: .readingStepID)
  }

  public static func parse(content: String) -> LoopTileBinding? {
    let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let data = trimmed.data(using: .utf8),
      let binding = try? JSONDecoder().decode(LoopTileBinding.self, from: data)
    else { return nil }
    return binding
  }

  public var contentValue: String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    guard let data = try? encoder.encode(self) else { return "" }
    return String(decoding: data, as: UTF8.self)
  }
}

public struct LoopSnapshot: Equatable, Sendable, Codable {
  public var head: String
  public var fingerprint: String
  public var dirty: Bool
  public var label: String

  public init(head: String, fingerprint: String, dirty: Bool, label: String) {
    self.head = head
    self.fingerprint = fingerprint
    self.dirty = dirty
    self.label = label
  }

  public static func make(head: String, status: String, diff: String) -> LoopSnapshot {
    let dirty = !status.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    let fingerprint = LoopSnapshot.fingerprint(head: head, status: status, diff: diff)
    let short = head.isEmpty ? "No commit" : String(head.prefix(7))
    let label = dirty ? "\(short) · uncommitted changes" : short
    return LoopSnapshot(head: head, fingerprint: fingerprint, dirty: dirty, label: label)
  }

  public static func fingerprint(head: String, status: String, diff: String) -> String {
    let digest = SHA256.hash(data: Data("\(head)\n\(status)\n\(diff)".utf8))
    return digest.map { String(format: "%02x", $0) }.joined().prefix(12).description
  }
}

public enum LoopDependencyPolicy: String, Codable, Equatable, Sendable {
  /// No dependency record was supplied; later steps are treated as serial
  /// dependents. This is an explicit assumption, not proof.
  case serialAssumption
  /// The plan supplied dependencies. Steps without an edge are independent.
  case explicit
}

public struct LoopRevision: Equatable, Sendable, Codable {
  public var goal: String
  public var understanding: String
  public var acceptance: String
  public var stepTitle: String
  /// Optional human title for the plan page. Falls back to `stepTitle` when
  /// the producer does not supply one.
  public var title: String?
  public var steps: [String]?
  public var observationGap: String?
  public var observationGapStepID: UUID?
  public var planSteps: [LoopPlanStep]?
  public var removedSteps: [LoopPlanStep]?
  public var dependencyPolicy: LoopDependencyPolicy

  public init(
    goal: String, understanding: String, acceptance: String, stepTitle: String,
    title: String? = nil, steps: [String]? = nil,
    observationGap: String? = nil, observationGapStepID: UUID? = nil,
    planSteps: [LoopPlanStep]? = nil, removedSteps: [LoopPlanStep]? = nil,
    dependencyPolicy: LoopDependencyPolicy = .serialAssumption
  ) {
    self.goal = goal
    self.understanding = understanding
    self.acceptance = acceptance
    self.stepTitle = stepTitle
    let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
    self.title = trimmedTitle?.isEmpty == false ? trimmedTitle : nil
    self.steps = steps
    let gap = observationGap?.trimmingCharacters(in: .whitespacesAndNewlines)
    self.observationGap = gap?.isEmpty == false ? gap : nil
    self.observationGapStepID = self.observationGap == nil ? nil : observationGapStepID
    self.planSteps = planSteps
    self.removedSteps = removedSteps
    self.dependencyPolicy = dependencyPolicy
  }

  private enum CodingKeys: String, CodingKey {
    case goal, understanding, acceptance, stepTitle, title, steps, observationGap, observationGapStepID
    case planSteps, removedSteps, dependencyPolicy
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      goal: try container.decode(String.self, forKey: .goal),
      understanding: try container.decode(String.self, forKey: .understanding),
      acceptance: try container.decode(String.self, forKey: .acceptance),
      stepTitle: try container.decode(String.self, forKey: .stepTitle),
      title: try container.decodeIfPresent(String.self, forKey: .title),
      steps: try container.decodeIfPresent([String].self, forKey: .steps),
      observationGap: try container.decodeIfPresent(String.self, forKey: .observationGap),
      observationGapStepID: try container.decodeIfPresent(UUID.self, forKey: .observationGapStepID),
      planSteps: try container.decodeIfPresent([LoopPlanStep].self, forKey: .planSteps),
      removedSteps: try container.decodeIfPresent([LoopPlanStep].self, forKey: .removedSteps),
      dependencyPolicy: try container.decodeIfPresent(
        LoopDependencyPolicy.self, forKey: .dependencyPolicy
      ) ?? .serialAssumption
    )
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(goal, forKey: .goal)
    try container.encode(understanding, forKey: .understanding)
    try container.encode(acceptance, forKey: .acceptance)
    try container.encode(stepTitle, forKey: .stepTitle)
    try container.encodeIfPresent(title, forKey: .title)
    try container.encodeIfPresent(steps, forKey: .steps)
    try container.encodeIfPresent(observationGap, forKey: .observationGap)
    try container.encodeIfPresent(observationGapStepID, forKey: .observationGapStepID)
    try container.encodeIfPresent(planSteps, forKey: .planSteps)
    try container.encodeIfPresent(removedSteps, forKey: .removedSteps)
    try container.encode(dependencyPolicy, forKey: .dependencyPolicy)
  }
}

public struct LoopDiffFile: Equatable, Sendable, Codable {
  public var path: String
  public var patch: String
  public var noise: Bool

  public init(path: String, patch: String, noise: Bool) {
    self.path = path
    self.patch = patch
    self.noise = noise
  }
}

public struct LoopDiffGroup: Equatable, Sendable, Codable {
  public var title: String
  public var intent: String
  public var files: [LoopDiffFile]

  public init(title: String, intent: String, files: [LoopDiffFile]) {
    self.title = title
    self.intent = intent
    self.files = files
  }
}

public struct LoopObservationNote: Equatable, Sendable {
  public var name: String
  public var verdict: String

  public init(name: String, verdict: String) {
    self.name = name
    self.verdict = verdict
  }
}

public enum LoopCheckArrival: String, Equatable, Sendable, Codable {
  case recorded
  case closed
  case later
}

public struct LoopCheck: Equatable, Sendable, Codable {
  public var name: String
  public var command: String
  public var exitCode: Int?
  public var evidence: String
  public var verdict: String
  public var snapshot: LoopSnapshot?
  public var arrival: LoopCheckArrival

  public init(
    name: String, command: String, exitCode: Int?, evidence: String, verdict: String,
    snapshot: LoopSnapshot? = nil, arrival: LoopCheckArrival = .recorded
  ) {
    self.name = name
    self.command = command
    self.exitCode = exitCode
    self.evidence = evidence
    self.verdict = verdict
    self.snapshot = snapshot
    self.arrival = arrival
  }

  private enum CodingKeys: String, CodingKey {
    case name, command, exitCode, evidence, verdict, snapshot, arrival
  }

  /// A verdict is persisted data. The app's copy is English, and records
  /// written while it was still Chinese have to keep reading the same way: a
  /// passed check is a passed check, not an unrecognized word.
  static func legacyVerdict(_ raw: String) -> String {
    switch raw {
    case "通过": "Passed"
    case "失败": "Failed"
    case "结果未知": "Result unknown"
    case "未执行": "Not run"
    case "已观察": "Observed"
    case "仍待观察": "Still to observe"
    case "已采集": "Collected"
    case "未采集": "Not collected"
    case "待重做": "Redo pending"
    default: raw
    }
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    name = try container.decode(String.self, forKey: .name)
    command = try container.decode(String.self, forKey: .command)
    exitCode = try container.decodeIfPresent(Int.self, forKey: .exitCode)
    evidence = try container.decode(String.self, forKey: .evidence)
    verdict = LoopCheck.legacyVerdict(try container.decode(String.self, forKey: .verdict))
    snapshot = try container.decodeIfPresent(LoopSnapshot.self, forKey: .snapshot)
    arrival = try container.decodeIfPresent(LoopCheckArrival.self, forKey: .arrival) ?? .recorded
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(name, forKey: .name)
    try container.encode(command, forKey: .command)
    try container.encodeIfPresent(exitCode, forKey: .exitCode)
    try container.encode(evidence, forKey: .evidence)
    try container.encode(verdict, forKey: .verdict)
    try container.encodeIfPresent(snapshot, forKey: .snapshot)
    try container.encode(arrival, forKey: .arrival)
  }
}

public enum LoopAttemptOutcome: String, Equatable, Sendable, Codable {
  case recorded
  case rejected
  case waiting
  /// A stopped scoped attempt. Its files and evidence remain historical facts.
  case cancelled
}

public struct LoopAttempt: Equatable, Sendable, Codable, Identifiable {
  public var id: UUID
  public var prompt: String
  public var snapshot: LoopSnapshot
  public var groups: [LoopDiffGroup]
  public var checks: [LoopCheck]
  public var outcome: LoopAttemptOutcome
  public var observation: String?
  public var planRevision: Int
  /// Set on an attempt that exists to repair a reported problem.
  public var repairIssueID: UUID?

  public init(
    id: UUID,
    prompt: String = "",
    snapshot: LoopSnapshot,
    groups: [LoopDiffGroup],
    checks: [LoopCheck],
    outcome: LoopAttemptOutcome,
    observation: String? = nil,
    planRevision: Int = 0,
    repairIssueID: UUID? = nil
  ) {
    self.id = id
    self.prompt = prompt
    self.snapshot = snapshot
    self.groups = groups
    self.checks = checks
    self.outcome = outcome
    self.observation = observation
    self.planRevision = planRevision
    self.repairIssueID = repairIssueID
  }

  private enum CodingKeys: String, CodingKey {
    case id, prompt, snapshot, groups, checks, outcome, observation, planRevision, repairIssueID
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      id: try container.decode(UUID.self, forKey: .id),
      prompt: try container.decodeIfPresent(String.self, forKey: .prompt) ?? "",
      snapshot: try container.decode(LoopSnapshot.self, forKey: .snapshot),
      groups: try container.decode([LoopDiffGroup].self, forKey: .groups),
      checks: try container.decode([LoopCheck].self, forKey: .checks),
      outcome: try container.decode(LoopAttemptOutcome.self, forKey: .outcome),
      observation: try container.decodeIfPresent(String.self, forKey: .observation),
      planRevision: try container.decodeIfPresent(Int.self, forKey: .planRevision) ?? 0,
      repairIssueID: try container.decodeIfPresent(UUID.self, forKey: .repairIssueID)
    )
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(id, forKey: .id)
    try container.encode(prompt, forKey: .prompt)
    try container.encode(snapshot, forKey: .snapshot)
    try container.encode(groups, forKey: .groups)
    try container.encode(checks, forKey: .checks)
    try container.encode(outcome, forKey: .outcome)
    try container.encodeIfPresent(observation, forKey: .observation)
    try container.encode(planRevision, forKey: .planRevision)
    try container.encodeIfPresent(repairIssueID, forKey: .repairIssueID)
  }
}

public struct LoopKeptStep: Equatable, Sendable, Codable {
  public var stepID: UUID
  public var attempts: [LoopAttempt]
  public var selectedAttempt: Int
  public var showsChange: Bool
  public var showsVerification: Bool
  public var acceptance: LoopStepAcceptance?
  public var codeTileID: UUID
  public var verificationTileID: UUID

  public init(
    stepID: UUID, attempts: [LoopAttempt], selectedAttempt: Int, showsChange: Bool, showsVerification: Bool,
    acceptance: LoopStepAcceptance?, codeTileID: UUID, verificationTileID: UUID
  ) {
    self.stepID = stepID
    self.attempts = attempts
    self.selectedAttempt = selectedAttempt
    self.showsChange = showsChange
    self.showsVerification = showsVerification
    self.acceptance = acceptance
    self.codeTileID = codeTileID
    self.verificationTileID = verificationTileID
  }
}

public struct LoopOutputTarget: Equatable, Sendable {
  public var stepID: UUID
  public var codeTileID: UUID
  public var verificationTileID: UUID
  public var showsChange: Bool
  public var showsVerification: Bool
}

public struct LoopTask: Equatable, Sendable, Codable, Identifiable {
  public var id: UUID
  public var phase: LoopPhase = .legacy
  public var activeRevision: Int = 0
  public var sourceSessionID: String?
  public var promptID: String?
  public var feedback: String = ""
  public var failure: String?
  public var baselineTree: String?
  public var runID: UUID?
  public var roomID: UUID
  public var sourceTileID: UUID
  public var directory: String
  public var revisions: [LoopRevision]
  public var selectedRevision: Int
  public var attempts: [LoopAttempt]
  public var selectedAttempt: Int
  public var abandoned: Bool
  public var abandonPrompt: String
  /// Change and Verification stay absent until the agent actually records them.
  public var showsChange: Bool
  public var showsVerification: Bool
  /// A record arrived after the switch was turned off. The goal stays open.
  public var recordedWhileClosed: Bool
  /// A plan was published while the reader was still on an older revision.
  public var newerPlanUnseen: Bool = false
  public var docTileID: UUID
  public var codeTileID: UUID
  public var verificationTileID: UUID
  public var acceptance: LoopStepAcceptance?
  public var recordReuse: LoopRecordReuse?
  public var pointerStepID: UUID?
  public var keptSteps: [LoopKeptStep] = []
  /// User-reported problems and their current applicability. History stays
  /// here; the step's own accepted report is never rewritten by an issue.
  public var issues: [LoopIssue] = []
  /// A scoped repair or recheck that temporarily moves the live pointer back
  /// to an earlier step. The step that was live is kept in the context.
  public var repair: LoopRepair?
  /// Steps whose old evidence no longer covers the current code after a repair.
  public var recheckStepIDs: [UUID] = []

  /// User corrections to dependency edges. Each edit names the plan revision
  /// it belongs to, so a new plan never inherits one silently.
  public var dependencyEdits: [LoopDependencyEdit] = []
  /// User reading markers. Like dependency corrections, they are scoped to a
  /// plan revision and never change execution.
  public var keyEdits: [LoopKeyEdit] = []
  public var feedbackMessages: [LoopFeedbackMessage] = []
  /// Shared task inputs and the versions consumed by each report. Tile and
  /// conversation views project this record instead of owning private copies.
  public var contextState: LoopSharedContextState?
  public var scopeState: LoopScopeState?
  /// Completed rounds of the same evolving topic. Reopening does not erase
  /// what was accepted and verified at that time.
  public var completions: [LoopCompletionRecord] = []
  /// Explicit user decisions that reopened a completed round.
  public var reopens: [LoopReopenRecord] = []

  public var activeStepID: UUID { pointerStepID ?? id }

  public var canOpenNextStep: Bool {
    guard repair == nil, let next = nextPlacedStepID() else { return false }
    return acceptedLiveAttempt && !recheckStepIDs.contains(next)
      && blockingIssue(onStep: next) == nil && blockingIssue(affecting: next) == nil
  }

  public init(
    id: UUID,
    roomID: UUID,
    sourceTileID: UUID,
    directory: String,
    revisions: [LoopRevision],
    selectedRevision: Int = 0,
    snapshot: LoopSnapshot,
    groups: [LoopDiffGroup],
    checks: [LoopCheck],
    docTileID: UUID,
    codeTileID: UUID,
    verificationTileID: UUID
  ) {
    self.id = id
    self.roomID = roomID
    self.sourceTileID = sourceTileID
    self.directory = directory
    self.revisions = revisions
    self.selectedRevision = selectedRevision
    self.attempts = [
      LoopAttempt(
        id: id, snapshot: snapshot, groups: groups, checks: checks, outcome: .recorded
      ),
    ]
    self.selectedAttempt = 0
    self.abandoned = false
    self.abandonPrompt = ""
    self.showsChange = false
    self.showsVerification = false
    self.recordedWhileClosed = false
    self.newerPlanUnseen = false
    self.docTileID = docTileID
    self.codeTileID = codeTileID
    self.verificationTileID = verificationTileID
    self.acceptance = nil
    self.recordReuse = nil
    self.pointerStepID = nil
    self.keptSteps = []
  }

  public func openingNextStep(codeTileID: UUID, verificationTileID: UUID, attemptID: UUID) -> LoopTask {
    guard repair == nil, let nextID = nextPlacedStepID(), acceptedLiveAttempt, let latest = attempts.last,
      !recheckStepIDs.contains(nextID), blockingIssue(onStep: nextID) == nil,
      blockingIssue(affecting: nextID) == nil
    else { return self }
    var copy = self
    copy.keptSteps.removeAll { $0.stepID == activeStepID }
    copy.keptSteps.append(LoopKeptStep(
      stepID: activeStepID,
      attempts: attempts,
      selectedAttempt: selectedAttempt,
      showsChange: showsChange,
      showsVerification: showsVerification,
      acceptance: acceptance,
      codeTileID: self.codeTileID,
      verificationTileID: self.verificationTileID
    ))
    if let index = copy.keptSteps.firstIndex(where: { $0.stepID == nextID }) {
      let next = copy.keptSteps.remove(at: index)
      copy.installSharedStep(next)
      copy.phase = .planReady
      copy.failure = nil
      copy.recordReuse = nil
      copy.runID = nil
      copy.promptID = nil
      return copy
    }
    copy.pointerStepID = nextID
    copy.acceptance = nil
    copy.recordReuse = nil
    copy.showsChange = false
    copy.showsVerification = false
    copy.phase = .planReady
    copy.failure = nil
    copy.codeTileID = codeTileID
    copy.verificationTileID = verificationTileID
    copy.attempts = [
      LoopAttempt(
        id: attemptID, snapshot: latest.snapshot, groups: [], checks: [], outcome: .recorded,
        planRevision: activeRevision
      ),
    ]
    copy.selectedAttempt = 0
    return copy
  }

  public func keptStep(forTile tileID: UUID) -> LoopKeptStep? {
    if let kept = keptSteps.first(where: { $0.codeTileID == tileID || $0.verificationTileID == tileID }) {
      return kept
    }
    guard let suspended = repair?.suspendedStep,
      suspended.codeTileID == tileID || suspended.verificationTileID == tileID
    else { return nil }
    return suspended
  }

  public func showing(_ kept: LoopKeptStep) -> LoopTask {
    var copy = self
    copy.attempts = kept.attempts
    copy.selectedAttempt = kept.attempts.indices.contains(kept.selectedAttempt) ? kept.selectedAttempt : 0
    copy.showsChange = kept.showsChange
    copy.showsVerification = kept.showsVerification
    copy.acceptance = kept.acceptance
    copy.pointerStepID = kept.stepID
    copy.phase = .awaitingReview
    copy.keptSteps = []
    return copy
  }

  public var outputTargets: [LoopOutputTarget] {
    var targets = keptSteps.filter { $0.showsChange || $0.showsVerification }.map {
      LoopOutputTarget(
        stepID: $0.stepID, codeTileID: $0.codeTileID, verificationTileID: $0.verificationTileID,
        showsChange: $0.showsChange, showsVerification: $0.showsVerification
      )
    }
    if showsChange || showsVerification || repair?.stepID == activeStepID {
      targets.append(LoopOutputTarget(
        stepID: activeStepID, codeTileID: codeTileID, verificationTileID: verificationTileID,
        showsChange: showsChange, showsVerification: showsVerification
      ))
    }
    if let suspended = repair?.suspendedStep,
      suspended.showsChange || suspended.showsVerification,
      !targets.contains(where: { $0.stepID == suspended.stepID }) {
      targets.append(LoopOutputTarget(
        stepID: suspended.stepID, codeTileID: suspended.codeTileID,
        verificationTileID: suspended.verificationTileID,
        showsChange: suspended.showsChange, showsVerification: suspended.showsVerification
      ))
    }
    return targets
  }

  private var acceptedLiveAttempt: Bool {
    guard phase == .awaitingReview, !abandoned, let acceptance,
      selectedRevision == activeRevision,
      sharedAcceptanceIsCurrent(stepID: activeStepID),
      let latest = attempts.last, latest.outcome == .recorded
    else { return false }
    return acceptance.attemptID == latest.id && acceptance.codeFingerprint == latest.snapshot.fingerprint
  }

  private func nextPlacedStepID() -> UUID? {
    let placed = LoopStepProjection.rows(self).filter(\.placed)
    guard let index = placed.firstIndex(where: \.isPointer), placed.index(after: index) < placed.endIndex else {
      return nil
    }
    let next = placed[placed.index(after: index)]
    return next.id
  }

  public var revision: LoopRevision? {
    guard revisions.indices.contains(selectedRevision) else { return revisions.first }
    return revisions[selectedRevision]
  }

  public var attempt: LoopAttempt {
    if attempts.indices.contains(selectedAttempt) { return attempts[selectedAttempt] }
    return attempts[0]
  }

  public var snapshot: LoopSnapshot { attempt.snapshot }
  public var groups: [LoopDiffGroup] { attempt.groups }
  public var checks: [LoopCheck] { attempt.checks }

  public func selectingRevision(_ index: Int) -> LoopTask {
    guard revisions.indices.contains(index) else { return self }
    var copy = self
    copy.selectedRevision = index
    if index == copy.activeRevision { copy.newerPlanUnseen = false }
    return copy
  }

  public func stayingOnRevision(_ index: Int) -> LoopTask {
    guard revisions.indices.contains(index), index != activeRevision else { return self }
    var copy = self
    copy.selectedRevision = index
    copy.newerPlanUnseen = true
    return copy
  }

  public func selectingAttempt(_ index: Int) -> LoopTask {
    guard attempts.indices.contains(index) else { return self }
    var copy = self
    copy.selectedAttempt = index
    return copy
  }

  /// The latest try was wrong. Keep its diff, and aim this same step at a new
  /// try that has not edited anything yet. A second note before any edit
  /// replaces the waiting prompt instead of stacking empty tries.
  public func aimingRetry(prompt: String, id: UUID) -> LoopTask {
    guard !abandoned, !attempts.isEmpty else { return self }
    let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return self }
    var copy = self
    let latest = copy.attempts.count - 1
    if copy.attempts[latest].outcome == .waiting {
      copy.attempts[latest].prompt = trimmed
      copy.selectedAttempt = latest
      return copy
    }
    if copy.attempts[latest].outcome != .cancelled {
      copy.attempts[latest].outcome = .rejected
    }
    let base = copy.attempts[latest].snapshot
    copy.attempts.append(
      LoopAttempt(
        id: id,
        prompt: trimmed,
        snapshot: base,
        groups: [],
        checks: LoopCopy.waitingChecks(),
        outcome: .waiting,
        planRevision: activeRevision
      )
    )
    copy.selectedAttempt = copy.attempts.count - 1
    copy.initializeSharedContext(from: self)
    let inputVersion = copy.requiredSharedInputVersion(copy.activeStepID)
    copy.contextState?.attemptInputVersions[id.uuidString] = inputVersion
    return copy
  }

  public func abandoning(prompt: String) -> LoopTask {
    guard !abandoned else { return self }
    let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return self }
    var copy = self
    copy.abandoned = true
    copy.abandonPrompt = trimmed
    return copy
  }

  public func restoring() -> LoopTask {
    guard abandoned else { return self }
    var copy = self
    copy.abandoned = false
    return copy
  }

  public func writingPlan(
    understanding: String, acceptance: String, stepTitle: String, steps: [String]? = nil,
    observationGap: String? = nil, dependencies: [[Int]]? = nil,
    keySteps: [Int]? = nil, keyReason: String? = nil
  ) -> LoopTask {
    var copy = self
    let names = (steps ?? [stepTitle]).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    let policy: LoopDependencyPolicy = dependencies == nil ? .serialAssumption : .explicit
    var adopted = adoptedSteps(named: names.isEmpty ? [stepTitle] : names, dependencies: dependencies)
    if let keySteps {
      let ids = adopted.current.map(\.id)
      let marked = Set(keySteps.compactMap { number -> UUID? in
        guard number >= 1, number <= ids.count else { return nil }
        return ids[number - 1]
      })
      let reason = keyReason?.trimmingCharacters(in: .whitespacesAndNewlines)
      adopted.current = adopted.current.map { step in
        var step = step
        step.isKey = marked.contains(step.id)
        step.keyReason = step.isKey ? (reason?.isEmpty == false ? reason : nil) : nil
        return step
      }
    }
    let hasReport = showsChange || showsVerification
    let live = adopted.current.first { $0.id == activeStepID }
      ?? adopted.removed.first { $0.id == activeStepID }
    let title = live?.name ?? (hasReport ? stepTitle : (names.first ?? stepTitle))
    let trimmedGap = observationGap?.trimmingCharacters(in: .whitespacesAndNewlines)
    let gap = trimmedGap?.isEmpty == false ? trimmedGap : nil
    let revision = LoopRevision(
      goal: adoptedPlan?.goal ?? revisions.first?.goal ?? "",
      understanding: understanding.trimmingCharacters(in: .whitespacesAndNewlines),
      acceptance: acceptance.trimmingCharacters(in: .whitespacesAndNewlines),
      stepTitle: title.trimmingCharacters(in: .whitespacesAndNewlines), steps: names,
      observationGap: gap,
      observationGapStepID: gap == nil ? nil : activeStepID,
      planSteps: adopted.current,
      removedSteps: adopted.removed.isEmpty ? nil : adopted.removed,
      dependencyPolicy: policy
    )
    // The first entry is only the user's request; once published, plans append.
    if phase == .planning && revisions.count == 1 && revisions[0].understanding == "No understanding written yet." {
      copy.revisions[0] = revision
    } else {
      copy.revisions.append(revision)
    }
    let readingCurrent = copy.selectedRevision == copy.activeRevision
    copy.activeRevision = copy.revisions.count - 1
    copy.initializeSharedContext(from: self)
    copy.invalidateSharedSteps(copy.sharedPlanSteps.map(\.id))
    // A plan revision can move or insert steps after a reported problem. The
    // report keeps its words and original plan version; the impact list is
    // recomputed against the plan that is actually adopted now. Corrections
    // from the previous revision are inactive, so this follows the new plan.
    copy.recalculateDependencyImpacts()
    copy.recheckStepIDs.removeAll { id in !adopted.current.contains { $0.id == id } }
    if readingCurrent {
      copy.selectedRevision = copy.activeRevision
      copy.newerPlanUnseen = false
    } else {
      copy.newerPlanUnseen = true
    }
    if showsChange || showsVerification {
      copy.phase = .paused
      copy.failure = "Plan adopted; the loop stays paused. The unused implementation permit was revoked. The current step is still “\(copy.revision?.stepTitle ?? title)”."
    } else {
      copy.phase = .planReady
      copy.failure = nil
    }
    return copy
  }

  private func adoptedSteps(
    named names: [String], dependencies: [[Int]]? = nil
  ) -> (current: [LoopPlanStep], removed: [LoopPlanStep]) {
    let previous = adoptedPlan?.planSteps ?? synthesizedPlanSteps(from: adoptedPlan)
    var used: Set<UUID> = []
    var current: [LoopPlanStep] = []
    for name in names {
      if let existing = previous.first(where: { $0.name == name && !used.contains($0.id) }) {
        used.insert(existing.id)
        current.append(LoopPlanStep(
          id: existing.id, name: name, relation: .carried,
          isKey: existing.isKey, keyReason: existing.keyReason
        ))
      } else if previous.isEmpty, current.isEmpty {
        current.append(LoopPlanStep(id: id, name: name, relation: .carried))
      } else {
        current.append(LoopPlanStep(id: UUID(), name: name, relation: previous.isEmpty ? .carried : .inserted))
      }
    }
    let removed = previous.enumerated().compactMap { index, step -> LoopPlanStep? in
      guard !used.contains(step.id) else { return nil }
      return LoopPlanStep(id: step.id, name: step.name, relation: .removed, formerNumber: index + 1)
    }
    if let dependencies {
      let ids = current.map(\.id)
      current = current.enumerated().map { index, step in
        var step = step
        var seen: Set<UUID> = []
        step.dependsOn = (index < dependencies.count ? dependencies[index] : []).compactMap { number in
          // Dependencies point only at earlier steps; invalid references are
          // dropped rather than silently reordered.
          guard number >= 1, number <= ids.count, number - 1 < index else { return nil }
          let id = ids[number - 1]
          return seen.insert(id).inserted ? id : nil
        }
        return step
      }
    }
    return (current, removed)
  }

  func synthesizedPlanSteps(from revision: LoopRevision?) -> [LoopPlanStep] {
    guard let revision, revision.understanding != "No understanding written yet." else { return [] }
    let names = (revision.steps ?? [revision.stepTitle]).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    return names.enumerated().map { index, name in
      LoopPlanStep(id: LoopStepIdentity.id(taskID: id, index: index), name: name, relation: .carried)
    }
  }

  public func recordingChange(
    groups: [LoopDiffGroup], snapshot: LoopSnapshot, whileClosed: Bool
  ) -> LoopTask {
    guard !attempts.isEmpty else { return self }
    var copy = self
    copy = copy.stampingAttemptContext(copy.attempts.last!.id)
    let index = copy.attempts.count - 1
    if copy.attempts[index].snapshot.fingerprint != snapshot.fingerprint,
      !copy.attempts[index].checks.isEmpty {
      // A new captured tree is a new report; keep the old report intact.
      copy.attempts.append(LoopAttempt(
        id: UUID(), prompt: copy.feedback, snapshot: snapshot, groups: groups, checks: [],
        outcome: .recorded, planRevision: copy.activeRevision,
        repairIssueID: copy.attempts[index].repairIssueID
      ))
      copy.selectedAttempt = copy.attempts.count - 1
      copy.showsChange = true
      copy.recordedWhileClosed = copy.recordedWhileClosed || whileClosed
      copy.copySharedAttemptStamp(from: attempts[index].id, to: copy.attempts.last!.id)
      copy.invalidateSharedStepsAfter(activeStepID)
      return copy
    }
    copy.attempts[index].groups = groups
    copy.attempts[index].snapshot = snapshot
    if copy.attempts[index].outcome == .waiting {
      copy.attempts[index].outcome = .recorded
    }
    copy.showsChange = true
    if whileClosed { copy.recordedWhileClosed = true }
    if attempts[index].snapshot != snapshot || attempts[index].groups != groups {
      copy.invalidateSharedStepsAfter(activeStepID)
    }
    return copy
  }

  public func recordingCheck(
    command: String, exitCode: Int?, evidence: String, verdict: String, whileClosed: Bool,
    attemptID: UUID? = nil, attachSnapshot: Bool = true
  ) -> LoopTask {
    guard let target = checkTarget(attemptID: attemptID) else { return self }
    var copy = self
    if case let .live(index) = target, index == copy.attempts.count - 1 {
      copy = copy.stampingAttemptContext(copy.attempts[index].id)
    }
    let latestLive: Bool
    let snapshot: LoopSnapshot
    switch target {
    case let .live(index):
      latestLive = index == copy.attempts.count - 1
      snapshot = copy.attempts[index].snapshot
    case let .kept(step, attempt):
      latestLive = false
      snapshot = copy.keptSteps[step].attempts[attempt].snapshot
    }
    let check = LoopCheck(
      name: "Behavior check", command: command, exitCode: exitCode, evidence: evidence, verdict: verdict,
      snapshot: attachSnapshot ? snapshot : nil,
      arrival: whileClosed ? .closed : (latestLive ? .recorded : .later)
    )
    switch target {
    case let .live(index):
      copy.attempts[index].checks.append(check)
      if latestLive {
        copy.showsVerification = true
        if copy.attempts[index].outcome == .waiting {
          copy.attempts[index].outcome = .recorded
        }
        copy.invalidateSharedStepsAfter(activeStepID)
      }
    case let .kept(step, attempt):
      copy.keptSteps[step].attempts[attempt].checks.append(check)
      copy.keptSteps[step].showsVerification = true
    }
    if whileClosed { copy.recordedWhileClosed = true }
    return copy
  }

  private enum CheckTarget {
    case live(Int)
    case kept(step: Int, attempt: Int)
  }

  private func checkTarget(attemptID: UUID?) -> CheckTarget? {
    if let attemptID {
      if let index = attempts.firstIndex(where: { $0.id == attemptID }) { return .live(index) }
      for step in keptSteps.indices {
        if let attempt = keptSteps[step].attempts.firstIndex(where: { $0.id == attemptID }) {
          return .kept(step: step, attempt: attempt)
        }
      }
      return nil
    }
    guard let index = attempts.indices.last else { return nil }
    return .live(index)
  }

  public func recordingInvestigation(intent: String, notes: [LoopObservationNote]) -> LoopTask {
    guard !showsChange, !attempts.isEmpty else { return self }
    let index = attempts.count - 1
    guard attempts[index].groups.allSatisfy({ $0.files.isEmpty }) else { return self }
    let stored = notes.compactMap { note -> LoopCheck? in
      let name = note.name.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !name.isEmpty, note.verdict == "Observed" || note.verdict == "Still to observe" else { return nil }
      return LoopCheck(name: name, command: "", exitCode: nil, evidence: "", verdict: note.verdict)
    }
    guard !stored.isEmpty else { return self }
    var copy = self
    copy = copy.stampingAttemptContext(copy.attempts[index].id)
    let trimmed = intent.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmed.isEmpty {
      copy.attempts[index].groups = [LoopDiffGroup(title: "Investigation", intent: trimmed, files: [])]
    }
    copy.attempts[index].checks.append(contentsOf: stored)
    if copy.attempts[index].outcome == .waiting {
      copy.attempts[index].outcome = .recorded
    }
    copy.showsVerification = true
    return copy
  }

  func readsAsInvestigation(_ attempt: LoopAttempt) -> Bool {
    !showsChange
      && attempt.groups.allSatisfy { $0.files.isEmpty }
      && !attempt.checks.isEmpty
      && attempt.checks.allSatisfy { $0.exitCode == nil && ($0.verdict == "Observed" || $0.verdict == "Still to observe") }
  }

  func observationStillOpen(_ attempt: LoopAttempt) -> Bool {
    readsAsInvestigation(attempt) && attempt.checks.contains { $0.verdict != "Observed" }
  }

  /// Saves one observation on the current attempt. Does not accept the report or open another step.
  public func recordingObservation(_ text: String) -> LoopTask {
    guard let step = LoopStepProjection.current(self), case .limitedAccept = step.decision else { return self }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, !attempts.isEmpty else { return self }
    var copy = self
    copy.attempts[copy.attempts.count - 1].observation = trimmed
    return copy
  }

  public func accepting() -> LoopTask {
    guard contextIsCurrent(stepID: activeStepID),
      let step = LoopStepProjection.current(self), case .accept = step.decision,
      let latest = attempts.indices.last
    else { return self }
    var copy = self
    let attempt = copy.attempts[latest]
    copy.acceptance = LoopStepAcceptance(
      attemptID: attempt.id,
      planRevision: copy.activeRevision,
      codeFingerprint: attempt.snapshot.fingerprint,
      limitation: ""
    )
    copy.stampSharedAcceptance(attempt.id)
    copy.refreshScopeCoverage()
    return copy.repair == nil ? copy : copy.finishingRepair(accepted: true)
  }

  /// Accepts the current step report with its named limit and leaves the phase where it is.
  public func acceptingLimited() -> LoopTask {
    guard contextIsCurrent(stepID: activeStepID), let step = LoopStepProjection.current(self),
      case let .limitedAccept(limitation) = step.decision,
      let latest = attempts.indices.last
    else { return self }
    var copy = self
    let attempt = copy.attempts[latest]
    copy.acceptance = LoopStepAcceptance(
      attemptID: attempt.id,
      planRevision: copy.activeRevision,
      codeFingerprint: attempt.snapshot.fingerprint,
      limitation: limitation
    )
    copy.stampSharedAcceptance(attempt.id)
    copy.refreshScopeCoverage()
    return copy.repair == nil ? copy : copy.finishingRepair(accepted: true)
  }

  public func reusingRecord() -> LoopTask {
    guard let step = LoopStepProjection.current(self), step.judgment == LoopStepProjection.recheck,
      let latest = attempts.indices.last
    else { return self }
    var copy = self
    let attempt = copy.attempts[latest]
    copy.recordReuse = LoopRecordReuse(
      attemptID: attempt.id,
      recordPlanRevision: attempt.planRevision,
      adoptedPlanRevision: copy.activeRevision
    )
    copy.reuseSharedAttemptStamp(attempt.id)
    return copy
  }

  /// Reopens only the review boundary. A paused report from an older plan
  /// first needs an explicit record-reuse decision; no execution permit is
  /// restored by either action.
  public var canResumeReview: Bool {
    guard phase == .paused, !abandoned, repair == nil,
      selectedRevision == activeRevision,
      selectedAttempt == attempts.count - 1,
      let attempt = attempts.last, attempt.outcome == .recorded,
      showsChange || showsVerification,
      blockingIssue(onStep: activeStepID) == nil,
      blockingIssue(affecting: activeStepID) == nil,
      !recheckStepIDs.contains(activeStepID),
      let step = LoopStepProjection.current(self),
      ![LoopStepProjection.removed, LoopStepProjection.removedAccepted,
        LoopStepProjection.recheck].contains(step.judgment)
    else { return false }
    if attempt.planRevision != activeRevision {
      guard let reuse = recordReuse, reuse.attemptID == attempt.id,
        reuse.recordPlanRevision == attempt.planRevision,
        reuse.adoptedPlanRevision == activeRevision
      else { return false }
    }
    return true
  }

  /// An explicit implementation choice after replanning or pausing. The
  /// server still captures the current code and creates a new empty attempt;
  /// this does not revive the old attempt or its execution permission.
  public var canStartRevisedStep: Bool {
    guard phase == .paused, !abandoned, repair == nil,
      selectedRevision == activeRevision,
      selectedAttempt == attempts.count - 1,
      let attempt = attempts.last,
      showsChange || showsVerification,
      blockingIssue(onStep: activeStepID) == nil,
      blockingIssue(affecting: activeStepID) == nil,
      !recheckStepIDs.contains(activeStepID),
      LoopStepProjection.rows(self).contains(where: { $0.id == activeStepID && $0.placed })
    else { return false }
    let alreadyAccepted = acceptance?.planRevision == activeRevision
      && acceptance?.attemptID == attempt.id
      && acceptance?.codeFingerprint == attempt.snapshot.fingerprint
    return !alreadyAccepted
  }

  /// The caller captures the live tree immediately before committing this
  /// decision. Changed code requires a new attempt or recheck, never borrowed
  /// checks from the paused report.
  public func resumingReview(live: LoopSnapshot) -> LoopTask {
    guard canResumeReview, live.fingerprint == attempts.last?.snapshot.fingerprint
    else { return self }
    var copy = self
    copy.phase = .awaitingReview
    copy.runID = nil
    copy.promptID = nil
    copy.failure = nil
    return copy
  }

  private enum CodingKeys: String, CodingKey {
    case phase, activeRevision, sourceSessionID, promptID, feedback, failure, baselineTree, runID
    case id, roomID, sourceTileID, directory, revisions, selectedRevision
    case attempts, selectedAttempt, abandoned, abandonPrompt
    case showsChange, showsVerification, recordedWhileClosed, newerPlanUnseen
    case snapshot, groups, checks
    case docTileID, codeTileID, verificationTileID, acceptance, recordReuse
    case pointerStepID, keptSteps, issues, repair, recheckStepIDs, dependencyEdits
    case keyEdits, feedbackMessages, contextState, scopeState, completions, reopens
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    phase = try container.decodeIfPresent(LoopPhase.self, forKey: .phase) ?? .legacy
    activeRevision = try container.decodeIfPresent(Int.self, forKey: .activeRevision) ?? 0
    sourceSessionID = try container.decodeIfPresent(String.self, forKey: .sourceSessionID)
    promptID = try container.decodeIfPresent(String.self, forKey: .promptID)
    feedback = try container.decodeIfPresent(String.self, forKey: .feedback) ?? ""
    failure = try container.decodeIfPresent(String.self, forKey: .failure)
    baselineTree = try container.decodeIfPresent(String.self, forKey: .baselineTree)
    runID = try container.decodeIfPresent(UUID.self, forKey: .runID)
    id = try container.decode(UUID.self, forKey: .id)
    roomID = try container.decode(UUID.self, forKey: .roomID)
    sourceTileID = try container.decode(UUID.self, forKey: .sourceTileID)
    directory = try container.decode(String.self, forKey: .directory)
    revisions = try container.decode([LoopRevision].self, forKey: .revisions)
    selectedRevision = try container.decode(Int.self, forKey: .selectedRevision)
    docTileID = try container.decode(UUID.self, forKey: .docTileID)
    codeTileID = try container.decode(UUID.self, forKey: .codeTileID)
    verificationTileID = try container.decode(UUID.self, forKey: .verificationTileID)
    if let stored = try container.decodeIfPresent([LoopAttempt].self, forKey: .attempts),
      !stored.isEmpty
    {
      attempts = stored
      let index = try container.decodeIfPresent(Int.self, forKey: .selectedAttempt) ?? 0
      selectedAttempt = stored.indices.contains(index) ? index : 0
    } else {
      let snapshot = try container.decode(LoopSnapshot.self, forKey: .snapshot)
      let groups = try container.decode([LoopDiffGroup].self, forKey: .groups)
      let checks = try container.decode([LoopCheck].self, forKey: .checks)
      attempts = [
        LoopAttempt(
          id: id, snapshot: snapshot, groups: groups, checks: checks, outcome: .recorded
        ),
      ]
      selectedAttempt = 0
    }
    abandoned = try container.decodeIfPresent(Bool.self, forKey: .abandoned) ?? false
    abandonPrompt = try container.decodeIfPresent(String.self, forKey: .abandonPrompt) ?? ""
    showsChange = try container.decodeIfPresent(Bool.self, forKey: .showsChange)
      ?? attempts.contains { !$0.groups.isEmpty }
    showsVerification = try container.decodeIfPresent(Bool.self, forKey: .showsVerification)
      ?? attempts.contains { !$0.checks.isEmpty }
    recordedWhileClosed = try container.decodeIfPresent(Bool.self, forKey: .recordedWhileClosed) ?? false
    newerPlanUnseen = try container.decodeIfPresent(Bool.self, forKey: .newerPlanUnseen) ?? false
    acceptance = try container.decodeIfPresent(LoopStepAcceptance.self, forKey: .acceptance)
    recordReuse = try container.decodeIfPresent(LoopRecordReuse.self, forKey: .recordReuse)
    pointerStepID = try container.decodeIfPresent(UUID.self, forKey: .pointerStepID)
    keptSteps = try container.decodeIfPresent([LoopKeptStep].self, forKey: .keptSteps) ?? []
    issues = try container.decodeIfPresent([LoopIssue].self, forKey: .issues) ?? []
    repair = try container.decodeIfPresent(LoopRepair.self, forKey: .repair)
    recheckStepIDs = try container.decodeIfPresent([UUID].self, forKey: .recheckStepIDs) ?? []
    dependencyEdits = try container.decodeIfPresent(
      [LoopDependencyEdit].self, forKey: .dependencyEdits
    ) ?? []
    keyEdits = try container.decodeIfPresent([LoopKeyEdit].self, forKey: .keyEdits) ?? []
    feedbackMessages = try container.decodeIfPresent([LoopFeedbackMessage].self, forKey: .feedbackMessages) ?? []
    contextState = try container.decodeIfPresent(LoopSharedContextState.self, forKey: .contextState)
    scopeState = try container.decodeIfPresent(LoopScopeState.self, forKey: .scopeState)
    completions = try container.decodeIfPresent([LoopCompletionRecord].self, forKey: .completions) ?? []
    reopens = try container.decodeIfPresent([LoopReopenRecord].self, forKey: .reopens) ?? []
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(phase, forKey: .phase)
    try container.encode(activeRevision, forKey: .activeRevision)
    try container.encodeIfPresent(sourceSessionID, forKey: .sourceSessionID)
    try container.encodeIfPresent(promptID, forKey: .promptID)
    try container.encode(feedback, forKey: .feedback)
    try container.encodeIfPresent(failure, forKey: .failure)
    try container.encodeIfPresent(baselineTree, forKey: .baselineTree)
    try container.encodeIfPresent(runID, forKey: .runID)
    try container.encode(id, forKey: .id)
    try container.encode(roomID, forKey: .roomID)
    try container.encode(sourceTileID, forKey: .sourceTileID)
    try container.encode(directory, forKey: .directory)
    try container.encode(revisions, forKey: .revisions)
    try container.encode(selectedRevision, forKey: .selectedRevision)
    try container.encode(attempts, forKey: .attempts)
    try container.encode(selectedAttempt, forKey: .selectedAttempt)
    try container.encode(abandoned, forKey: .abandoned)
    try container.encode(abandonPrompt, forKey: .abandonPrompt)
    try container.encode(showsChange, forKey: .showsChange)
    try container.encode(showsVerification, forKey: .showsVerification)
    try container.encode(recordedWhileClosed, forKey: .recordedWhileClosed)
    try container.encode(newerPlanUnseen, forKey: .newerPlanUnseen)
    try container.encode(docTileID, forKey: .docTileID)
    try container.encode(codeTileID, forKey: .codeTileID)
    try container.encode(verificationTileID, forKey: .verificationTileID)
    try container.encodeIfPresent(acceptance, forKey: .acceptance)
    try container.encodeIfPresent(recordReuse, forKey: .recordReuse)
    try container.encodeIfPresent(pointerStepID, forKey: .pointerStepID)
    if !keptSteps.isEmpty {
      try container.encode(keptSteps, forKey: .keptSteps)
    }
    if !issues.isEmpty {
      try container.encode(issues, forKey: .issues)
    }
    if let repair {
      try container.encode(repair, forKey: .repair)
    }
    if !recheckStepIDs.isEmpty {
      try container.encode(recheckStepIDs, forKey: .recheckStepIDs)
    }
    if !dependencyEdits.isEmpty {
      try container.encode(dependencyEdits, forKey: .dependencyEdits)
    }
    if !keyEdits.isEmpty {
      try container.encode(keyEdits, forKey: .keyEdits)
    }
    if !feedbackMessages.isEmpty {
      try container.encode(feedbackMessages, forKey: .feedbackMessages)
    }
    try container.encodeIfPresent(contextState, forKey: .contextState)
    try container.encodeIfPresent(scopeState, forKey: .scopeState)
    if !completions.isEmpty {
      try container.encode(completions, forKey: .completions)
    }
    if !reopens.isEmpty {
      try container.encode(reopens, forKey: .reopens)
    }
  }
}

public struct LoopCurrency: Equatable, Sendable {
  public var matches: Bool
  public var historical: String
  public var currentLine: String

  public init(matches: Bool, historical: String, currentLine: String) {
    self.matches = matches
    self.currentLine = currentLine
    self.historical = historical
  }

  /// The recorded verdict stays attached to its snapshot. A moved tree
  /// changes only the current-tree line.
  public static func judge(
    recorded: LoopSnapshot, live: LoopSnapshot?, verdict: String
  ) -> LoopCurrency {
    let historical = "\(verdict) · \(recorded.label)"
    guard let live else {
      return LoopCurrency(
        matches: false,
        historical: historical,
        currentLine: "The current tree cannot be read. The verdict above still belongs only to \(recorded.label)."
      )
    }
    if live.fingerprint == recorded.fingerprint {
      return LoopCurrency(
        matches: true,
        historical: historical,
        currentLine: "Matches this snapshot."
      )
    }
    return LoopCurrency(
      matches: false,
      historical: historical,
      currentLine: "Changed. The verdict above belongs only to \(recorded.label), not to the current code."
    )
  }
}

public struct LoopBlock: Equatable, Sendable {
  public enum Tone: Equatable, Sendable {
    case title
    case body
    /// User words shown exactly as written, without Markdown interpretation.
    case raw
    case path
    case addition
    case deletion
    case meta
    case historical
    case current
    case step
    /// A compact Doc's hero sentence. Rendered with the reading serif.
    case goal
  }

  public var tone: Tone
  public var text: String

  public init(_ tone: Tone, _ text: String) {
    self.tone = tone
    self.text = text
  }
}

public enum LoopReadingFocus: Equatable, Sendable {
  case overview
  case change
  case verification
}

public struct LoopZoneLayout: Equatable, Sendable {
  /// Reading width where both zones sit side by side. A narrower card stacks them.
  public static let sideBySideMinimum: CGFloat = 720

  public var header: [LoopBlock]
  public var change: [LoopBlock]
  public var verification: [LoopBlock]

  public var hasPair: Bool { !change.isEmpty && !verification.isEmpty }

  public init(header: [LoopBlock], change: [LoopBlock], verification: [LoopBlock]) {
    self.header = header
    self.change = change
    self.verification = verification
  }

  public static func split(_ blocks: [LoopBlock]) -> LoopZoneLayout {
    guard let changeAt = blocks.firstIndex(where: { $0.tone == .title && $0.text == "Change" }),
      let verifyAt = blocks.firstIndex(where: { $0.tone == .title && $0.text == "Verification" }),
      changeAt < verifyAt
    else {
      return LoopZoneLayout(header: blocks, change: [], verification: [])
    }
    return LoopZoneLayout(
      header: Array(blocks[..<changeAt]),
      change: Array(blocks[changeAt..<verifyAt]),
      verification: Array(blocks[verifyAt...])
    )
  }

  public func blocks(focus: LoopReadingFocus) -> [LoopBlock] {
    guard hasPair else { return header }
    switch focus {
    case .overview: return header + change + verification
    case .change: return header + change
    case .verification: return header + verification
    }
  }

  public func usesColumns(width: CGFloat, focus: LoopReadingFocus = .overview) -> Bool {
    hasPair && focus == .overview && width >= Self.sideBySideMinimum
  }
}

public enum LoopPresentation {
  public static func doc(_ task: LoopTask, display: LoopDisplay = .plain) -> [LoopBlock] {
    guard let revision = task.revision else { return [] }
    let unpublished = task.phase == .planning && revision.understanding == "No understanding written yet."
    let scopedName = task.repair.flatMap { repair in
      LoopStepProjection.rows(task).first { $0.id == repair.stepID }?.name
    }
    let statusDetail: String
    if let repair = task.repair, let scopedName {
      statusDetail = repair.kind == .recheck
        ? "Rechecking “\(scopedName)” on the current code. No file edits are expected."
        : "Repairing “\(scopedName)” on the current code. Accepted steps are not redone."
    } else {
      statusDetail = task.failure ?? task.phase.detail
    }
    var blocks = [
      LoopBlock(.title, task.phase.title),
      LoopBlock(.body, statusDetail),
    ]
    if task.phase == .planning {
      blocks.append(LoopBlock(
        .meta, unpublished
          ? "This is a draft; implementation cannot start yet."
          : "Planning. Below is still the previous complete plan; implementation cannot start yet."
      ))
    }
    blocks.append(contentsOf: sharedJudgment(task, positioned: true, display: display))
    if let repair = task.repair {
      if repair.kind == .recheck {
        blocks.append(LoopBlock(.title, "Recheck context"))
        blocks.append(LoopBlock(.meta, "The step that was live is kept and will return after this recheck."))
      } else {
        blocks.append(LoopBlock(.title, "Repair context"))
        if let issueID = repair.issueID,
          let issue = task.issues.first(where: { $0.id == issueID }) {
          blocks.append(LoopBlock(.body, "Reported problem: \(issue.text)"))
        }
        blocks.append(LoopBlock(.meta, "The step that was live is kept and will return after this repair."))
        let conflicts = task.repairConflictStepIDs.compactMap { id in
          LoopStepProjection.rows(task).first { $0.id == id }?.name
        }
        if !conflicts.isEmpty {
          blocks.append(LoopBlock(
            .meta,
            "File overlap with \(conflicts.map { "“\($0)”" }.joined(separator: ", ")). Review both diffs before accepting; this is a warning, not a merge."
          ))
        }
      }
    }
    if let scope = LoopStepScope.notice(task), task.failure == nil, task.phase == .implementing {
      if let index = blocks.firstIndex(where: { $0.text == task.phase.detail }) {
        blocks[index] = LoopBlock(.body, scope)
      }
    }
    if let scope = LoopStepScope.notice(task), task.phase == .planReady {
      blocks.append(LoopBlock(.meta, scope))
    }
    for line in Self.readingNotes(task, display: display) {
      blocks.append(LoopBlock(.meta, line))
    }
    if display.folded {
      blocks.append(LoopBlock(.meta, "Output folded away · the record is still in the complete plan"))
    }
    if task.attempts.count > 1, task.selectedAttempt < task.attempts.count - 1 {
      blocks.append(LoopBlock(
        .meta, "Viewing attempt \(task.selectedAttempt + 1). The current attempt is \(task.attempts.count)."
      ))
    }
    if task.newerPlanUnseen {
      blocks.append(LoopBlock(.meta, "A newer version is available."))
    }
    if task.selectedRevision != task.activeRevision, task.revisions.indices.contains(task.activeRevision) {
      blocks.append(LoopBlock(
        .meta,
        "Viewing plan v\(task.selectedRevision + 1). The adopted plan is v\(task.activeRevision + 1). This page cannot approve anything; decisions stay bound to the adopted plan."
      ))
    }
    blocks.append(contentsOf: [
      LoopBlock(.title, "Goal"),
      LoopBlock(.raw, revision.goal),
    ])
    if !unpublished {
      blocks.append(contentsOf: [
        LoopBlock(.title, "Understanding"),
        LoopBlock(.body, revision.understanding),
        LoopBlock(.title, "Acceptance"),
        LoopBlock(.body, revision.acceptance),
        LoopBlock(.title, "Plan steps"),
      ])
      blocks.append(contentsOf: Self.planLines(task, display: display))
      blocks.append(LoopBlock(.meta, "Plan \(task.selectedRevision + 1) / \(task.revisions.count)"))
      blocks.append(contentsOf: Self.dependencyLines(task))
    }
    blocks.append(contentsOf: Self.issueBlocks(task))
    blocks.append(contentsOf: Self.recheckBlocks(task))
    let arrivals = Self.lateArrivalLines(task)
    if !arrivals.isEmpty {
      blocks.append(contentsOf: arrivals.map { LoopBlock(.meta, $0) })
    } else if task.recordedWhileClosed {
      blocks.append(LoopBlock(.meta, "One record arrived after the loop was closed."))
    }
    if task.abandoned {
      blocks.insert(LoopBlock(.body, "The code was not rolled back."), at: 0)
      blocks.insert(LoopBlock(.raw, task.abandonPrompt), at: 0)
      blocks.insert(LoopBlock(.title, "Plan abandoned"), at: 0)
    } else if let waiting = task.attempts.last, waiting.outcome == .waiting {
      blocks.append(LoopBlock(.title, "The current goal is still this step"))
      blocks.append(LoopBlock(.body, waiting.prompt))
    }
    blocks.append(contentsOf: [
      LoopBlock(.title, "Source"),
      LoopBlock(.path, task.directory),
      LoopBlock(.meta, "Bound when this Doc was created. A later cd in the terminal does not change it."),
    ])
    return blocks
  }

  /// The 560-wide Doc tile. It keeps the first screen to the Goal, status,
  /// acceptance, and checks; the native step spine owns the plan.
  public static func compactDoc(
    _ task: LoopTask, display: LoopDisplay = .plain
  ) -> [LoopBlock] {
    guard let revision = task.revision else { return [] }
    var blocks: [LoopBlock] = [
      LoopBlock(.meta, "Goal"),
      LoopBlock(.goal, revision.goal),
    ]
    let step = LoopStepProjection.current(task) ?? LoopStepProjection.reading(task)
    var status: String
    if let step, !step.visibleJudgment.isEmpty {
      status = step.visibleJudgment.prefix(1).uppercased() + step.visibleJudgment.dropFirst()
    } else {
      status = task.phase.title
    }
    status += " · Plan v\(task.selectedRevision + 1) · Attempt \(task.selectedAttempt + 1)"
    blocks.append(LoopBlock(.meta, status))
    if task.phase != .planning {
      blocks.append(LoopBlock(.title, "Acceptance"))
      blocks.append(LoopBlock(.body, revision.acceptance))
    }
    if !task.checks.isEmpty {
      let passed = task.checks.filter { $0.verdict == "Passed" }.count
      blocks.append(LoopBlock(.title, "Checks"))
      blocks.append(LoopBlock(.meta, "\(passed) passed" + (passed == task.checks.count ? "" : " · \(task.checks.count - passed) not passed")))
      for check in task.checks.prefix(2) {
        let mark = check.verdict == "Passed" ? "✓" : (check.verdict == "Failed" ? "✕" : "•")
        blocks.append(LoopBlock(.meta, "\(mark) \(check.name) · \(check.verdict)"))
      }
    }
    if let issue = task.unresolvedIssues.first {
      blocks.append(LoopBlock(.title, "Problem"))
      blocks.append(LoopBlock(.body, issue.text))
    }
    switch task.phase {
    case .planReady:
      blocks.append(LoopBlock(.meta, "Start this step from the tile action."))
    case .implementing:
      blocks.append(LoopBlock(.meta, "Implementation is running in the original session."))
    case .awaitingReview, .paused:
      blocks.append(LoopBlock(.meta, "Accepting stops at this step; the next step does not start."))
    case .planning:
      blocks.append(LoopBlock(.meta, task.feedback.isEmpty ? "Planning in the original session." : task.feedback))
    case .stopping:
      blocks.append(LoopBlock(.meta, "Waiting for the stop receipt. Existing changes are kept."))
    case .executionUnknown:
      blocks.append(LoopBlock(.meta, "Confirm the original terminal; this tile will not continue on its own."))
    case .legacy, .completed:
      break
    }
    for note in Self.readingNotes(task, display: display) {
      blocks.append(LoopBlock(.meta, note))
    }
    return blocks
  }

  /// Compact Code tile: intent, diff scale, and checks. The full diff lives in
  /// the maximized reading surface.
  public static func compactCode(_ task: LoopTask) -> [LoopBlock] {
    guard let attempt = task.attempts.indices.contains(task.selectedAttempt)
      ? task.attempts[task.selectedAttempt] : task.attempts.last
    else { return [] }
    var blocks: [LoopBlock] = [LoopBlock(.meta, "Code")]
    let intent = attempt.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
    if !intent.isEmpty {
      blocks.append(LoopBlock(.title, "Intent"))
      blocks.append(LoopBlock(.body, intent))
    }
    let files = attempt.groups.flatMap(\.files)
    let additions = files.reduce(0) { total, file in
      total + file.patch.split(separator: "\n").filter {
        $0.hasPrefix("+") && !$0.hasPrefix("+++")
      }.count
    }
    let deletions = files.reduce(0) { total, file in
      total + file.patch.split(separator: "\n").filter {
        $0.hasPrefix("-") && !$0.hasPrefix("---")
      }.count
    }
    var change = "\(files.count) file\(files.count == 1 ? "" : "s")"
    if additions + deletions > 0 { change += " · +\(additions) −\(deletions)" }
    change += " · \(attempt.snapshot.label)"
    blocks.append(LoopBlock(.meta, change))
    if !files.isEmpty {
      blocks.append(LoopBlock(.title, "Files"))
      for file in files.prefix(3) {
        blocks.append(LoopBlock(.path, file.path))
      }
      if files.count > 3 {
        blocks.append(LoopBlock(.meta, "+\(files.count - 3) more"))
      }
      if let file = files.first(where: { !$0.patch.isEmpty }) {
        blocks.append(LoopBlock(.title, "Diff preview"))
        for line in file.patch.split(separator: "\n", omittingEmptySubsequences: false).prefix(8) {
          let text = String(line)
          if text.hasPrefix("+") && !text.hasPrefix("+++") {
            blocks.append(LoopBlock(.addition, text))
          } else if text.hasPrefix("-") && !text.hasPrefix("---") {
            blocks.append(LoopBlock(.deletion, text))
          } else {
            blocks.append(LoopBlock(.meta, text))
          }
        }
      }
    }
    appendCompactChecks(task, to: &blocks)
    blocks.append(LoopBlock(.meta, "Open this tile for the full diff."))
    return blocks
  }

  /// Compact Verification tile: acceptance and recorded checks.
  public static func compactVerification(_ task: LoopTask) -> [LoopBlock] {
    guard let revision = task.revision else { return [] }
    var blocks: [LoopBlock] = [LoopBlock(.meta, "Verification")]
    blocks.append(LoopBlock(.title, "Acceptance"))
    blocks.append(LoopBlock(.body, revision.acceptance))
    appendCompactChecks(task, to: &blocks)
    if task.checks.isEmpty {
      blocks.append(LoopBlock(.meta, "No checks recorded yet."))
    } else {
      blocks.append(LoopBlock(.meta, "Open this tile for commands, exit codes and evidence."))
    }
    return blocks
  }

  private static func appendCompactChecks(_ task: LoopTask, to blocks: inout [LoopBlock]) {
    guard !task.checks.isEmpty else { return }
    let passed = task.checks.filter { $0.verdict == "Passed" }.count
    blocks.append(LoopBlock(.title, "Checks"))
    blocks.append(LoopBlock(
      .meta, "\(passed) passed" + (passed == task.checks.count ? "" : " · \(task.checks.count - passed) not passed")
    ))
    for check in task.checks.prefix(2) {
      let mark = check.verdict == "Passed" ? "✓" : (check.verdict == "Failed" ? "✕" : "•")
      blocks.append(LoopBlock(.meta, "\(mark) \(check.name) · \(check.verdict)"))
      if !check.command.isEmpty {
        blocks.append(LoopBlock(.meta, check.command))
      }
    }
  }

  public static func code(_ task: LoopTask, live: LoopSnapshot? = nil, display: LoopDisplay = .plain) -> [LoopBlock] {
    var blocks: [LoopBlock] = sharedJudgment(task, positioned: false, display: display)
    if task.abandoned {
      blocks.append(LoopBlock(.title, "Plan abandoned"))
      blocks.append(LoopBlock(.body, "The code was not rolled back."))
    }
    if task.attempts.count > 1 {
      blocks.append(
        LoopBlock(.meta, "Attempt \(task.selectedAttempt + 1) / \(task.attempts.count)")
      )
    }
    let attempt = task.attempt
    if attempt.repairIssueID != nil {
      blocks.append(LoopBlock(.meta, "Repair attempt for a reported problem. Earlier accepted steps are unchanged."))
    }
    let acceptedThisAttempt = task.acceptance?.attemptID == attempt.id
      && task.acceptance?.codeFingerprint == attempt.snapshot.fingerprint
    if attempt.outcome == .rejected, !acceptedThisAttempt {
      blocks.append(LoopBlock(.meta, "This attempt was rejected."))
    }
    if attempt.outcome == .waiting {
      blocks.append(LoopBlock(.title, "Redo pending"))
      blocks.append(LoopBlock(.body, attempt.prompt))
      blocks.append(LoopBlock(.body, "The code has not been changed for this note yet. The previous diff is in the earlier attempt."))
      return blocks
    }
    if let evidence = investigationEvidence(task) {
      blocks.append(contentsOf: evidence)
      return blocks
    }
    blocks.append(
      LoopBlock(.meta, "Snapshot \(attempt.snapshot.label). Later edits in the working tree do not change this version.")
    )
    let showingChange = task.showsChange || attempt.groups.contains { !$0.files.isEmpty }
    if showingChange {
      blocks.append(LoopBlock(.title, "Change"))
      blocks.append(contentsOf: changeBody(attempt))
    } else if attempt.groups.isEmpty, !task.showsVerification {
      blocks.append(LoopBlock(.body, "This version has no diff to show."))
    }
    let verification = verificationZone(task, live: live)
    if !verification.isEmpty, showingChange || task.showsVerification {
      blocks.append(LoopBlock(.title, "Verification"))
      blocks.append(contentsOf: verification)
    }
    blocks.append(contentsOf: lateArrivalBlocks(task))
    return blocks
  }

  static func changeBody(_ attempt: LoopAttempt) -> [LoopBlock] {
    if attempt.groups.isEmpty {
      return [LoopBlock(.body, "This version has no diff to show.")]
    }
    var blocks: [LoopBlock] = []
    for group in attempt.groups {
      blocks.append(LoopBlock(.title, group.title))
      blocks.append(LoopBlock(.body, group.intent))
      for file in group.files {
        blocks.append(LoopBlock(.path, file.path))
        for line in file.patch.split(separator: "\n", omittingEmptySubsequences: false) {
          let text = String(line)
          if text.hasPrefix("+") {
            blocks.append(LoopBlock(.addition, text))
          } else if text.hasPrefix("-") {
            blocks.append(LoopBlock(.deletion, text))
          } else {
            blocks.append(LoopBlock(.meta, text))
          }
        }
      }
    }
    return blocks
  }

  public static func verification(_ task: LoopTask, live: LoopSnapshot?, display: LoopDisplay = .plain) -> [LoopBlock] {
    var blocks = sharedJudgment(task, positioned: false, display: display)
    if let evidence = investigationEvidence(task) {
      blocks.append(contentsOf: evidence)
      return blocks
    }
    blocks.append(contentsOf: reportedChange(task))
    if task.checks.filter(isShownCheck).isEmpty, task.showsChange || !task.groups.isEmpty {
      blocks.append(LoopBlock(.body, "No check result for this attempt yet."))
    } else {
      blocks.append(contentsOf: verificationDetail(task, live: live))
    }
    blocks.append(contentsOf: applicabilityBlocks(task))
    blocks.append(contentsOf: lateArrivalBlocks(task))
    return blocks
  }

  static func verificationZone(_ task: LoopTask, live: LoopSnapshot?) -> [LoopBlock] {
    let attemptHasChange = task.showsChange || !task.groups.isEmpty
    let results = task.checks.filter(isShownCheck)
    var blocks: [LoopBlock]
    if results.isEmpty {
      blocks = attemptHasChange ? [LoopBlock(.body, "No check result for this attempt yet.")] : []
    } else if task.showsVerification {
      blocks = verificationDetail(task, live: live)
    } else {
      blocks = reportedChecks(task)
    }
    if !blocks.isEmpty {
      blocks.append(contentsOf: applicabilityBlocks(task))
    }
    return blocks
  }

  static func investigationEvidence(_ task: LoopTask) -> [LoopBlock]? {
    let attempt = task.attempt
    guard task.readsAsInvestigation(attempt) else { return nil }
    var blocks = [LoopBlock(.title, "Investigation evidence")]
    if let intent = attempt.groups.map(\.intent).map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }).first(where: { !$0.isEmpty }) {
      blocks.append(LoopBlock(.body, intent))
    }
    for check in attempt.checks {
      blocks.append(LoopBlock(.body, "\(check.name): \(check.verdict)"))
    }
    blocks.append(LoopBlock(.body, "This investigation changed no files. Only existing evidence is shown; no empty change column is left behind."))
    return blocks
  }

  static func lateArrivalLines(_ task: LoopTask) -> [String] {
    let rows = activeRows(task)
    let paused = task.phase == .paused
    var lines: [String] = []
    let keptSteps = task.keptSteps + (task.repair?.suspendedStep.map { [$0] } ?? [])
    for kept in keptSteps {
      let name = rows.first { $0.id == kept.stepID }?.name
      for (offset, attempt) in kept.attempts.enumerated() {
        for check in attempt.checks {
          if let line = lateArrivalLine(
            check: check, attemptNumber: offset + 1, stepName: name, stillCurrent: false, paused: paused
          ) {
            lines.append(line)
          }
        }
      }
    }
    let last = task.attempts.count - 1
    for (offset, attempt) in task.attempts.enumerated() {
      for check in attempt.checks {
        if let line = lateArrivalLine(
          check: check, attemptNumber: offset + 1, stepName: nil, stillCurrent: offset == last, paused: paused
        ) {
          lines.append(line)
        }
      }
    }
    return lines
  }

  static func lateArrivalBlocks(_ task: LoopTask) -> [LoopBlock] {
    let paused = task.phase == .paused
    let stillCurrent = task.selectedAttempt == task.attempts.count - 1
    return task.attempt.checks.compactMap {
      lateArrivalLine(
        check: $0, attemptNumber: task.selectedAttempt + 1, stepName: nil, stillCurrent: stillCurrent, paused: paused
      )
    }.map { LoopBlock(.meta, $0) }
  }

  static func lateArrivalLine(
    check: LoopCheck, attemptNumber: Int, stepName: String?, stillCurrent: Bool, paused: Bool
  ) -> String? {
    guard check.arrival != .recorded else { return nil }
    let label = check.command.isEmpty ? check.name : check.command
    let owner = stepName.map { "attempt \(attemptNumber) of “\($0)”" } ?? "attempt \(attemptNumber)"
    switch check.arrival {
    case .recorded:
      return nil
    case .closed:
      var text = "Check \(label) returned after the loop closed; owner \(owner)"
      if paused { text += ", goal still paused" }
      text += "."
      if !stillCurrent { text += " The current attempt does not change." }
      return text
    case .later:
      return "Check \(label) arrived late; owner \(owner). The current attempt does not change."
    }
  }

  static func applicabilityBlocks(_ task: LoopTask) -> [LoopBlock] {
    applicabilityLines(task).map { LoopBlock(.meta, $0) }
  }

  static func applicabilityLines(_ task: LoopTask) -> [String] {
    guard task.attempts.count > 1, task.selectedAttempt == task.attempts.count - 1,
      let latest = task.attempts.last
    else { return [] }
    var lines: [String] = []
    for (offset, earlier) in task.attempts.dropLast().enumerated() {
      guard earlier.snapshot.fingerprint != latest.snapshot.fingerprint else { continue }
      let recorded = earlier.checks.filter(isRecordedResult)
      guard !recorded.isEmpty else { continue }
      let summary = recorded.map { checkSummary($0) }.joined(separator: ", ")
      var text = "Attempt \(offset + 1) against \(earlier.snapshot.label): \(summary)"
      if earlierObservationStillOpen(task, attempt: earlier, checks: recorded) {
        text += ", \(LoopStepProjection.observationOpen)"
      }
      text += ". That record is not evidence that \(latest.snapshot.label) passed."
      lines.append(text)
    }
    return lines
  }

  static func checkSummary(_ check: LoopCheck) -> String {
    let evidence = check.evidence.trimmingCharacters(in: .whitespacesAndNewlines)
    if check.verdict == "Passed", !evidence.isEmpty, !evidence.contains("\n") {
      return "\(check.name) \(evidence)"
    }
    return "\(check.name) · \(check.verdict)"
  }

  static func earlierObservationStillOpen(
    _ task: LoopTask, attempt: LoopAttempt, checks: [LoopCheck]
  ) -> Bool {
    guard task.acceptance?.attemptID != attempt.id else { return false }
    guard checks.contains(where: { $0.exitCode == 0 && $0.verdict == "Passed" }),
      !checks.contains(where: { $0.verdict == "Failed" || ($0.exitCode != nil && $0.exitCode != 0) })
    else { return false }
    let revision = task.revisions.indices.contains(attempt.planRevision)
      ? task.revisions[attempt.planRevision] : task.adoptedPlan
    guard let revision else { return false }
    let gap = revision.observationGap?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard !gap.isEmpty else { return false }
    let owner = revision.observationGapStepID ?? task.id
    return task.activeStepID == owner
  }

  static func isRecordedResult(_ check: LoopCheck) -> Bool {
    check.exitCode != nil || check.verdict == "Passed" || check.verdict == "Failed"
  }

  static func isInterrupted(_ check: LoopCheck) -> Bool {
    check.verdict == "Result unknown" && check.exitCode == nil
  }

  static func isShownCheck(_ check: LoopCheck) -> Bool {
    isRecordedResult(check) || isInterrupted(check)
  }

  static func verificationDetail(_ task: LoopTask, live: LoopSnapshot?) -> [LoopBlock] {
    let shown = task.checks.filter(isShownCheck)
    let verdict = shown.isEmpty ? "Unverified" :
      (shown.allSatisfy { $0.exitCode == 0 && $0.verdict == "Passed" } ? "recorded checks passed" :
        (shown.allSatisfy(isInterrupted) ? "Result unknown" : "a check failed or did not finish"))
    let currency = LoopCurrency.judge(recorded: task.snapshot, live: live, verdict: verdict)
    var blocks = [
      LoopBlock(.title, "Acceptance"),
      LoopBlock(.body, task.revision?.acceptance ?? ""),
      LoopBlock(.title, "Checks run"),
    ]
    for check in task.checks {
      blocks.append(LoopBlock(.body, "\(check.name): \(check.command)"))
      let exit = check.exitCode.map { "Exit code \($0)" } ?? "No exit code"
      let status = check.verdict == "Result unknown" ? "\(exit). Result unknown. \(check.evidence)" : "\(exit). \(check.evidence)"
      blocks.append(LoopBlock(.meta, status))
    }
    blocks.append(LoopBlock(.title, "Verdict"))
    blocks.append(LoopBlock(.historical, currency.historical))
    blocks.append(LoopBlock(.title, "Current tree"))
    blocks.append(LoopBlock(.current, currency.currentLine))
    if let step = LoopStepProjection.reading(task), let limitation = step.limitation, !step.isHistory {
      blocks.append(LoopBlock(.body, "Gap: \(limitation)"))
    }
    if let acceptance = task.acceptance, acceptance.attemptID == task.attempt.id,
      acceptance.codeFingerprint == task.snapshot.fingerprint {
      let text = acceptance.planRevision == task.activeRevision
        ? "The user accepted this result."
        : "The user accepted this attempt under plan v\(acceptance.planRevision + 1). The adopted plan v\(task.activeRevision + 1) needs a new acceptance."
      blocks.append(LoopBlock(.meta, text))
    }
    return blocks
  }

  static func sharedJudgment(_ task: LoopTask, positioned: Bool, display: LoopDisplay = .plain) -> [LoopBlock] {
    let raw = positioned ? LoopStepProjection.current(task) : LoopStepProjection.reading(task)
    guard let step = raw?.marked(display) else { return [] }
    var blocks: [LoopBlock] = []
    if !positioned {
      blocks.append(LoopBlock(.title, step.name))
    }
    blocks.append(LoopBlock(.title, positioned ? step.headline : step.visibleJudgment))
    blocks.append(LoopBlock(
      .meta, "Attempt \(step.attemptNumber) · plan v\(step.planVersion) · \(step.codeVersion)"
    ))
    if task.attempt.outcome == .cancelled {
      blocks.append(LoopBlock(.meta, "This attempt was cancelled without accepting it. Its changes were not rolled back; its checks remain historical evidence."))
    }
    if step.isHistory {
      blocks.append(LoopBlock(
        .meta, "Viewing attempt \(step.attemptNumber). The current attempt is \(step.liveAttemptNumber). This page does not change the current attempt."
      ))
    }
    if step.judgment == LoopStepProjection.recheck {
      blocks.append(LoopBlock(.body, "Reusing the record only checks it; it does not restore permission to write code."))
    }
    if !step.isHistory, let reuse = task.recordReuse, reuse.adoptedPlanRevision == task.activeRevision,
      reuse.attemptID == task.attempts.last?.id, task.phase == .paused {
      blocks.append(LoopBlock(.body, "The record was reused. Permission to write code was not restored."))
    }
    if let limitation = step.limitation {
      blocks.append(LoopBlock(.body, "Limit: \(limitation)"))
    }
    if let issue = step.issue {
      blocks.append(LoopBlock(.body, "Reported problem: \(issue.text)"))
    }
    if let dependency = step.dependencyIssue {
      let rows = LoopStepProjection.rows(task)
      let upstream = rows.first { $0.id == dependency.stepID }?.name ?? "an earlier step"
      blocks.append(LoopBlock(.body, "Dependency needs review: “\(upstream)” has a reported problem."))
    }
    if let line = decisionLine(step) {
      blocks.append(LoopBlock(.body, line))
    }
    if let observation = step.observation, !observation.isEmpty {
      blocks.append(LoopBlock(.meta, "Observation: \(observation)"))
    }
    return blocks
  }

  static func decisionLine(_ step: LoopStepProjection) -> String? {
    let report = "the step report for attempt \(step.attemptNumber), plan v\(step.planVersion), \(step.codeVersion)"
    switch step.decision {
    case .limitedAccept:
      return "Accept with limit \(report). Accepting stops at this step and does not start the next one."
    case .accept:
      return "Accept \(report). Accepting stops at this step and does not start the next one."
    case nil:
      return nil
    }
  }

  static func readingNotes(_ task: LoopTask, display: LoopDisplay) -> [String] {
    let rows = LoopStepProjection.rows(task, display: display)
    guard let readingStepID = display.readingStepID,
      let reading = rows.first(where: { $0.id == readingStepID }),
      let pointer = rows.first(where: \.isPointer)
    else { return [] }
    guard reading.id != pointer.id || !reading.hasOutput else { return [] }
    var lines: [String] = []
    if !reading.hasOutput {
      lines.append("Reading “\(reading.name)”. This step has no output yet.")
    } else if reading.id != pointer.id {
      lines.append("Reading “\(reading.name)”.")
    }
    if reading.id != pointer.id {
      lines.append("Execution is still on “\(pointer.name)”.")
    }
    return lines
  }

  static func planLines(_ task: LoopTask, display: LoopDisplay) -> [LoopBlock] {
    let rows = LoopStepProjection.rows(task, display: display)
    if rows.isEmpty, let revision = task.revision {
      return [LoopBlock(.body, planBody(revision))]
    }
    var blocks: [LoopBlock] = []
    var announcedRemoval = false
    for row in rows {
      if !row.placed, !announcedRemoval {
        blocks.append(LoopBlock(.step, "Removed from the current plan"))
        announcedRemoval = true
      }
      blocks.append(LoopBlock(.step, row.line))
      if row.isKey, let reason = row.keyReason {
        blocks.append(LoopBlock(.meta, "Key: \(reason)"))
      }
    }
    if rows.contains(where: { $0.placed && !$0.hasOutput }) {
      blocks.append(LoopBlock(.step, "Steps that have not started have no output."))
    }
    return blocks
  }

  /// Current-context sections (problems, rechecks, late arrivals) describe the
  /// adopted plan even while an older page is being read.
  private static func activeRows(_ task: LoopTask) -> [LoopStepRow] {
    var active = task
    active.selectedRevision = task.activeRevision
    return LoopStepProjection.rows(active)
  }

  static func dependencyLines(_ task: LoopTask) -> [LoopBlock] {
    guard let revision = task.revision else { return [] }
    let rows = LoopStepProjection.rows(task).filter(\.placed)
    let names = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.name) })
    let edges = task.dependencyEdges(
      for: revision, planRevision: task.selectedRevision
    )
    let edited = edges.filter { $0.source == .userCorrection }

    let older = task.selectedRevision == task.activeRevision
      ? olderDependencyEditBlocks(task) : []
    if revision.dependencyPolicy == .serialAssumption && edited.isEmpty {
      return [LoopBlock(
        .meta,
        "No explicit dependencies were recorded. Later steps are treated as serial dependents of earlier steps; this is an assumption."
      )] + older
    }

    if edited.isEmpty {
      let recorded = edges.compactMap { edge -> String? in
        let upstream = edge.dependsOn.compactMap { names[$0] }
        guard !upstream.isEmpty else { return nil }
        return "“\(names[edge.stepID] ?? "A step")” depends on \(upstream.map { "“\($0)”" }.joined(separator: ", "))."
      }
      if recorded.isEmpty {
        return [LoopBlock(.meta, "Dependencies were recorded: no step depends on another.")] + older
      }
      return [LoopBlock(.meta, "Dependencies were recorded.")]
        + recorded.map { LoopBlock(.body, $0) } + older
    }

    var blocks: [LoopBlock] = []
    let correctionCount = "You corrected \(edited.count) step\(edited.count == 1 ? "" : "s") on plan v\(task.selectedRevision + 1)."
    blocks.append(LoopBlock(
      .meta,
      revision.dependencyPolicy == .serialAssumption
        ? "The plan used the serial assumption. \(correctionCount)"
        : "Dependencies were recorded. \(correctionCount)"
    ))
    for edge in edges
    where edge.source == .userCorrection || revision.dependencyPolicy == .explicit {
      let upstream = edge.dependsOn.compactMap { names[$0] }
      let name = names[edge.stepID] ?? "A step"
      if upstream.isEmpty {
        if edge.source == .userCorrection {
          blocks.append(LoopBlock(.body, "“\(name)” is independent (you corrected this)."))
        }
      } else {
        let line = "“\(name)” depends on \(upstream.map { "“\($0)”" }.joined(separator: ", "))."
        blocks.append(LoopBlock(
          .body, edge.source == .userCorrection ? line + " You corrected this." : line
        ))
      }
      if edge.source == .userCorrection,
        let rationale = task.dependencyEdit(
          for: edge.stepID, planRevision: task.selectedRevision
        )?.rationale {
        blocks.append(LoopBlock(.meta, "Reason: \(rationale)"))
      }
    }
    if edges.contains(where: { $0.source == .serialAssumption && !$0.dependsOn.isEmpty }) {
      blocks.append(LoopBlock(.meta, "Other steps still follow the serial assumption."))
    }
    return blocks + older
  }

  private static func olderDependencyEditBlocks(_ task: LoopTask) -> [LoopBlock] {
    guard task.dependencyEdits.contains(where: { $0.planRevision != task.activeRevision })
    else { return [] }
    return [LoopBlock(
      .meta,
      "Dependency corrections from earlier plan versions are kept but do not apply to plan v\(task.activeRevision + 1). Review them if they still matter."
    )]
  }

  static func issueBlocks(_ task: LoopTask) -> [LoopBlock] {
    guard !task.issues.isEmpty else { return [] }
    let rows = activeRows(task)
    var blocks = [LoopBlock(.title, "Problems")]
    for issue in task.issues {
      let owner = rows.first { $0.id == issue.stepID }?.name ?? "A step removed from the plan"
      blocks.append(LoopBlock(.raw, issue.text))
      let affected = issue.affectedStepIDs.compactMap { id in rows.first { $0.id == id }?.name }
      var line = "“\(owner)” · \(issue.status.title)"
      if !affected.isEmpty {
        line += " · affects \(affected.joined(separator: ", "))"
      } else if issue.status.blocksAdvance {
        line += " · no later step is affected"
      }
      blocks.append(LoopBlock(.meta, line))
      if issue.status.blocksAdvance,
        task.effectiveAffectedSteps(for: issue.stepID).usesUserCorrection {
        blocks.append(LoopBlock(.meta, "Impact recalculated after your correction."))
      }
    }
    if task.issues.contains(where: { $0.assumedSerialDependency && $0.status.blocksAdvance }) {
      blocks.append(LoopBlock(
        .meta,
        "Impact follows the serial assumption shown under Plan steps; it is not proof that the affected work is independent."
      ))
    }
    if let deferred = task.issues.last(where: { $0.status == .deferred }) {
      blocks.append(LoopBlock(.meta, "Continuing with a known problem: \(deferred.text) It is not resolved."))
    }
    return blocks
  }

  static func recheckBlocks(_ task: LoopTask) -> [LoopBlock] {
    guard !task.recheckStepIDs.isEmpty else { return [] }
    let rows = activeRows(task)
    var blocks = [LoopBlock(.title, "Recheck pending")]
    for stepID in task.recheckStepIDs {
      let name = rows.first { $0.id == stepID }?.name ?? "A step"
      blocks.append(LoopBlock(.body, "“\(name)” was recorded before the repair. Its old evidence does not cover the current code."))
    }
    blocks.append(LoopBlock(.meta, "Recheck the affected steps before accepting or opening them again."))
    return blocks
  }

  static func planBody(_ revision: LoopRevision) -> String {
    guard let steps = revision.planSteps, !steps.isEmpty else {
      return (revision.steps ?? [revision.stepTitle]).enumerated()
        .map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
    }
    var lines = steps.enumerated().map { index, step in
      step.relation == .inserted ? "\(index + 1). \(step.name) · Not started · added in this revision" : "\(index + 1). \(step.name)"
    }
    if let removed = revision.removedSteps, !removed.isEmpty {
      lines.append("Removed from the current plan")
      for step in removed {
        let number = step.formerNumber.map { "was \($0)" } ?? "was"
        lines.append("\(number). \(step.name)")
      }
    }
    return lines.joined(separator: "\n")
  }

  static func reportedChecks(_ task: LoopTask) -> [LoopBlock] {
    guard LoopStepProjection.reading(task) != nil, !task.attempt.checks.isEmpty else { return [] }
    return [LoopBlock(.title, "Checks")] + task.attempt.checks.map { LoopBlock(.body, "\($0.name) · \($0.verdict)") }
  }

  static func reportedChange(_ task: LoopTask) -> [LoopBlock] {
    guard LoopStepProjection.reading(task) != nil else { return [] }
    let intent = task.attempt.groups.first?.intent.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard !intent.isEmpty else { return [] }
    return [LoopBlock(.body, "Change: \(intent)")]
  }
}

public enum LoopDiffGrouping {
  public static let noiseExtensions: Set<String> = [
    "png", "jpg", "jpeg", "mp4", "mov", "wav", "mp3", "lock", "pbxproj",
  ]

  public static func isNoise(_ path: String) -> Bool {
    let ext = (path as NSString).pathExtension.lowercased()
    if noiseExtensions.contains(ext) { return true }
    return path.contains(".xcassets/") || path.contains("node_modules/")
  }

  public static func groupKey(_ path: String) -> String {
    let parts = path.split(separator: "/").map(String.init)
    if parts.count >= 3, parts[0] == "MosaicPackage", parts[1] == "Sources" {
      return parts[2]
    }
    if parts.count >= 3, parts[0] == "MosaicPackage", parts[1] == "Tests" {
      return "\(parts[2]) tests"
    }
    return parts.first ?? path
  }

  public static func groups(from diff: String, untracked: [LoopDiffFile] = []) -> [LoopDiffGroup] {
    var files = parse(diff) + untracked
    files = files.map { file in
      var copy = file
      copy.noise = isNoise(file.path)
      return copy
    }
    let noise = files.filter(\.noise)
    let reading = files.filter { !$0.noise }
    var grouped: [String: [LoopDiffFile]] = [:]
    var order: [String] = []
    for file in reading {
      let key = groupKey(file.path)
      if grouped[key] == nil { order.append(key) }
      grouped[key, default: []].append(file)
    }
    var result = order.map { key in
      let members = grouped[key] ?? []
      return LoopDiffGroup(title: key, intent: intent(for: members), files: members)
    }
    if !noise.isEmpty {
      result.append(
        LoopDiffGroup(
          title: "Generated files and media",
          intent: "\(noise.count) files are collected here and left out of the reading.",
          files: noise
        )
      )
    }
    return result
  }

  public static func parse(_ diff: String) -> [LoopDiffFile] {
    guard !diff.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return [] }
    var files: [LoopDiffFile] = []
    var path = ""
    var lines: [String] = []
    func flush() {
      guard !path.isEmpty else { return }
      files.append(LoopDiffFile(path: path, patch: lines.joined(separator: "\n"), noise: false))
    }
    for line in diff.split(separator: "\n", omittingEmptySubsequences: false) {
      let text = String(line)
      if text.hasPrefix("diff --git ") {
        flush()
        path = pathFromGitHeader(text)
        lines = []
      } else if !path.isEmpty {
        lines.append(text)
      }
    }
    flush()
    return files
  }

  static func pathFromGitHeader(_ line: String) -> String {
    let rest = String(line.dropFirst("diff --git ".count))
    guard let token = gitPathTokens(rest).last else { return "" }
    let path = stripGitSidePrefix(unquoteGitPath(token))
    return path
  }

  static func gitPathTokens(_ text: String) -> [String] {
    var tokens: [String] = []
    var current = ""
    var quoted = false
    var escaped = false
    for character in text {
      if escaped {
        current.append(character)
        escaped = false
        continue
      }
      if character == "\\" && quoted {
        escaped = true
        current.append(character)
        continue
      }
      if character == "\"" {
        quoted.toggle()
        current.append(character)
        continue
      }
      if character == " " && !quoted {
        if !current.isEmpty {
          tokens.append(current)
          current = ""
        }
        continue
      }
      current.append(character)
    }
    if !current.isEmpty { tokens.append(current) }
    return tokens
  }

  static func unquoteGitPath(_ token: String) -> String {
    guard token.count >= 2, token.hasPrefix("\""), token.hasSuffix("\"") else { return token }
    let inner = token.dropFirst().dropLast()
    var text = ""
    var bytes: [UInt8] = []
    func flushBytes() {
      guard !bytes.isEmpty else { return }
      text += String(decoding: bytes, as: UTF8.self)
      bytes.removeAll()
    }
    var index = inner.startIndex
    while index < inner.endIndex {
      if inner[index] == "\\" {
        let digitStart = inner.index(after: index)
        var digits = ""
        var cursor = digitStart
        while cursor < inner.endIndex, digits.count < 3, ("0"..."7").contains(inner[cursor]) {
          digits.append(inner[cursor])
          cursor = inner.index(after: cursor)
        }
        if let value = UInt8(digits, radix: 8), !digits.isEmpty {
          bytes.append(value)
          index = cursor
          continue
        }
      }
      flushBytes()
      text.append(inner[index])
      index = inner.index(after: index)
    }
    flushBytes()
    return text
  }

  static func stripGitSidePrefix(_ path: String) -> String {
    if path.hasPrefix("b/") || path.hasPrefix("a/") { return String(path.dropFirst(2)) }
    return path
  }

  static func intent(for files: [LoopDiffFile]) -> String {
    let names = files.map { ($0.path as NSString).lastPathComponent }
    guard let first = names.first else { return "No files" }
    if names.count == 1 { return "Changed \(first)." }
    return "Changed \(first) and \(names.count) files in total."
  }

  static func capped(_ patch: String, lines limit: Int) -> String {
    let rows = patch.split(separator: "\n", omittingEmptySubsequences: false)
    guard rows.count > limit else { return patch }
    return rows.prefix(limit).joined(separator: "\n") + "\n…"
  }
}

public struct LoopWire: Equatable, Sendable {
  public var from: CanvasPoint
  public var to: CanvasPoint
  public var label: String?
  public var stepID: UUID?

  public init(from: CanvasPoint, to: CanvasPoint, label: String? = nil, stepID: UUID? = nil) {
    self.from = from
    self.to = to
    self.label = label
    self.stepID = stepID
  }
}

public enum LoopStepLayout {
  public static let rowHeight = 28.0

  public struct Mark: Equatable, Sendable {
    public var row: LoopStepRow?
    public var text: String
  }

  public static func marks(for rows: [LoopStepRow]) -> [Mark] {
    var marks: [Mark] = []
    var announcedRemoval = false
    for row in rows {
      if !row.placed, !announcedRemoval {
        marks.append(Mark(row: nil, text: "Removed from the current plan"))
        announcedRemoval = true
      }
      marks.append(Mark(row: row, text: row.line))
    }
    return marks
  }

  public static func port(doc: CanvasRect, rowsOrigin: Double, index: Int) -> CanvasPoint {
    CanvasPoint(
      x: doc.maxX,
      y: doc.minY + rowsOrigin + (Double(index) + 0.5) * rowHeight
    )
  }
}

public enum LoopTree {
  public static func collapsedDocIDs(in nodes: [CanvasNode]) -> Set<UUID> {
    Set(nodes.compactMap { node in
      guard node.kind == .loopDoc, let binding = LoopTileBinding.parse(content: node.content),
        binding.collapsed
      else { return nil }
      return binding.taskID
    })
  }

  public static func hiddenNodeIDs(tasks: [LoopTask], nodes: [CanvasNode]) -> Set<CanvasNodeID> {
    let folded = collapsedDocIDs(in: nodes)
    var hidden: [CanvasNodeID] = []
    for task in tasks {
      for target in task.outputTargets {
        if folded.contains(task.id) {
          hidden.append(CanvasNodeID(rawValue: target.codeTileID))
          hidden.append(CanvasNodeID(rawValue: target.verificationTileID))
        } else if target.showsChange && target.showsVerification {
          hidden.append(CanvasNodeID(rawValue: target.verificationTileID))
        }
      }
    }
    return Set(hidden)
  }

  public static func wires(
    tasks: [LoopTask], nodes: [CanvasNode], rowsOrigin: Double = 0
  ) -> [LoopWire] {
    let byID = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id.rawValue, $0) })
    let hidden = hiddenNodeIDs(tasks: tasks, nodes: nodes)
    var wires: [LoopWire] = []
    for task in tasks {
      guard let doc = byID[task.docTileID] else { continue }
      if let source = byID[task.sourceTileID] {
        wires.append(LoopWire(from: port(.trailing, source.frame), to: port(.leading, doc.frame)))
      }
      let marks = LoopStepLayout.marks(for: LoopStepProjection.rows(task))
      let targets = task.outputTargets
      if targets.isEmpty {
        for childID in [task.codeTileID, task.verificationTileID] {
          guard !hidden.contains(CanvasNodeID(rawValue: childID)), let child = byID[childID] else { continue }
          wires.append(LoopWire(
            from: port(.trailing, doc.frame), to: port(.leading, child.frame),
            label: childID == task.codeTileID ? task.revision?.stepTitle : nil
          ))
        }
      }
      for target in targets {
        let childID = target.showsChange ? target.codeTileID : target.verificationTileID
        guard !hidden.contains(CanvasNodeID(rawValue: childID)), let child = byID[childID] else { continue }
        let mark = marks.enumerated().first { $0.element.row?.id == target.stepID }
        let from = mark.map {
          LoopStepLayout.port(doc: doc.frame, rowsOrigin: rowsOrigin, index: $0.offset)
        } ?? port(.trailing, doc.frame)
        wires.append(LoopWire(
          from: from,
          to: port(.leading, child.frame),
          label: mark?.element.row?.name ?? task.revision?.stepTitle,
          stepID: target.stepID
        ))
      }
    }
    return wires
  }

  public enum Edge { case leading, trailing }

  public static func port(_ edge: Edge, _ frame: CanvasRect) -> CanvasPoint {
    switch edge {
    case .leading:
      CanvasPoint(x: frame.minX, y: frame.midY)
    case .trailing:
      CanvasPoint(x: frame.maxX, y: frame.midY)
    }
  }
}

public enum LoopCopy {
  public static func revisions(directory: String, fromLastCommit: Bool) -> [LoopRevision] {
    let reading = fromLastCommit
      ? "The working tree is clean, so Code shows the latest commit for layout reference."
      : "Code shows the working-tree diff captured when this step was created, including staged edits."
    return [
      LoopRevision(
        goal: "Read the changes in this checkout clearly.",
        understanding: "First see what this step changed and which snapshot the verdict belongs to. \(reading)",
        acceptance: "You can name the files the change lands in and confirm the verdict was not rewritten by later edits.",
        stepTitle: "Read this step's diff"
      ),
      LoopRevision(
        goal: "Only confirm that this step reads correctly; do not continue further.",
        understanding: "The directory is fixed at \(directory). \(reading)",
        acceptance: "Doc, Code, and Verification all point at the same snapshot; the current tree is shown separately.",
        stepTitle: "Read this step's diff"
      ),
    ]
  }

  public static func checks(snapshot: LoopSnapshot, fromLastCommit: Bool) -> [LoopCheck] {
    let evidence = fromLastCommit
      ? "The working tree has no uncommitted diff, so the reading uses the latest commit."
      : "The diff was captured from git diff HEAD and untracked text when the branch was created."
    return [
      LoopCheck(
        name: "Collect",
        command: "git diff HEAD",
        exitCode: 0,
        evidence: evidence,
        verdict: "Collected"
      ),
      LoopCheck(
        name: "Behavior check",
        command: "Not specified yet",
        exitCode: nil,
        evidence: "No behavior check has run for this step yet.",
        verdict: "Not run"
      ),
    ]
  }

  public static func waitingChecks() -> [LoopCheck] {
    [
      LoopCheck(
        name: "Collect",
        command: "git diff HEAD",
        exitCode: nil,
        evidence: "The code has not been changed for this note yet.",
        verdict: "Redo pending"
      ),
      LoopCheck(
        name: "Behavior check",
        command: "Not specified yet",
        exitCode: nil,
        evidence: "No behavior check has run for this step yet.",
        verdict: "Not run"
      ),
    ]
  }
}

public enum LoopBegin: Equatable, Sendable {
  case off
  case alreadyOpen(UUID)
  case start(String)
}

public enum LoopGate {
  /// The switch decides the next request. It does not invent a goal from history.
  public static func begin(armed: Bool, openTask: LoopTask?, goal: String) -> LoopBegin {
    guard armed else { return .off }
    if let openTask, openTask.isOpen { return .alreadyOpen(openTask.id) }
    let trimmed = goal.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return .off }
    return .start(trimmed)
  }
}

public enum LoopArmStore {
  public static func load() -> Set<UUID> {
    guard let data = try? Data(contentsOf: fileURL()),
      let raw = try? JSONDecoder().decode([String].self, from: data)
    else { return [] }
    return Set(raw.compactMap(UUID.init(uuidString:)))
  }

  public static func save(_ ids: Set<UUID>) {
    let raw = ids.map(\.uuidString).sorted()
    guard let data = try? JSONEncoder().encode(raw) else { return }
    try? data.write(to: fileURL(), options: .atomic)
  }

  static func fileURL() -> URL {
    (try? MosaicSupport.directory())?
      .appendingPathComponent("loop-arms.json")
      ?? URL(fileURLWithPath: "/tmp/loop-arms.json")
  }
}

public extension CanvasNodeKind {
  var isLoop: Bool {
    self == .loopDoc || self == .loopCode || self == .loopVerification
  }

  static var agentCreatable: [CanvasNodeKind] {
    allCases.filter { !$0.isLoop }
  }
}
