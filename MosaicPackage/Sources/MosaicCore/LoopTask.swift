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
    let short = head.isEmpty ? "无提交" : String(head.prefix(7))
    let label = dirty ? "\(short) · 有未提交改动" : short
    return LoopSnapshot(head: head, fingerprint: fingerprint, dirty: dirty, label: label)
  }

  public static func fingerprint(head: String, status: String, diff: String) -> String {
    let digest = SHA256.hash(data: Data("\(head)\n\(status)\n\(diff)".utf8))
    return digest.map { String(format: "%02x", $0) }.joined().prefix(12).description
  }
}

public struct LoopRevision: Equatable, Sendable, Codable {
  public var goal: String
  public var understanding: String
  public var acceptance: String
  public var stepTitle: String
  public var steps: [String]?
  public var observationGap: String?
  public var observationGapStepID: UUID?
  public var planSteps: [LoopPlanStep]?
  public var removedSteps: [LoopPlanStep]?

  public init(
    goal: String, understanding: String, acceptance: String, stepTitle: String, steps: [String]? = nil,
    observationGap: String? = nil, observationGapStepID: UUID? = nil,
    planSteps: [LoopPlanStep]? = nil, removedSteps: [LoopPlanStep]? = nil
  ) {
    self.goal = goal
    self.understanding = understanding
    self.acceptance = acceptance
    self.stepTitle = stepTitle
    self.steps = steps
    let gap = observationGap?.trimmingCharacters(in: .whitespacesAndNewlines)
    self.observationGap = gap?.isEmpty == false ? gap : nil
    self.observationGapStepID = self.observationGap == nil ? nil : observationGapStepID
    self.planSteps = planSteps
    self.removedSteps = removedSteps
  }

  private enum CodingKeys: String, CodingKey {
    case goal, understanding, acceptance, stepTitle, steps, observationGap, observationGapStepID
    case planSteps, removedSteps
  }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    self.init(
      goal: try container.decode(String.self, forKey: .goal),
      understanding: try container.decode(String.self, forKey: .understanding),
      acceptance: try container.decode(String.self, forKey: .acceptance),
      stepTitle: try container.decode(String.self, forKey: .stepTitle),
      steps: try container.decodeIfPresent([String].self, forKey: .steps),
      observationGap: try container.decodeIfPresent(String.self, forKey: .observationGap),
      observationGapStepID: try container.decodeIfPresent(UUID.self, forKey: .observationGapStepID),
      planSteps: try container.decodeIfPresent([LoopPlanStep].self, forKey: .planSteps),
      removedSteps: try container.decodeIfPresent([LoopPlanStep].self, forKey: .removedSteps)
    )
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(goal, forKey: .goal)
    try container.encode(understanding, forKey: .understanding)
    try container.encode(acceptance, forKey: .acceptance)
    try container.encode(stepTitle, forKey: .stepTitle)
    try container.encodeIfPresent(steps, forKey: .steps)
    try container.encodeIfPresent(observationGap, forKey: .observationGap)
    try container.encodeIfPresent(observationGapStepID, forKey: .observationGapStepID)
    try container.encodeIfPresent(planSteps, forKey: .planSteps)
    try container.encodeIfPresent(removedSteps, forKey: .removedSteps)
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

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    name = try container.decode(String.self, forKey: .name)
    command = try container.decode(String.self, forKey: .command)
    exitCode = try container.decodeIfPresent(Int.self, forKey: .exitCode)
    evidence = try container.decode(String.self, forKey: .evidence)
    verdict = try container.decode(String.self, forKey: .verdict)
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

  public init(
    id: UUID,
    prompt: String = "",
    snapshot: LoopSnapshot,
    groups: [LoopDiffGroup],
    checks: [LoopCheck],
    outcome: LoopAttemptOutcome,
    observation: String? = nil,
    planRevision: Int = 0
  ) {
    self.id = id
    self.prompt = prompt
    self.snapshot = snapshot
    self.groups = groups
    self.checks = checks
    self.outcome = outcome
    self.observation = observation
    self.planRevision = planRevision
  }

  private enum CodingKeys: String, CodingKey {
    case id, prompt, snapshot, groups, checks, outcome, observation, planRevision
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
      planRevision: try container.decodeIfPresent(Int.self, forKey: .planRevision) ?? 0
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

  public var activeStepID: UUID { pointerStepID ?? id }

  public var canOpenNextStep: Bool {
    nextPlacedStepID() != nil && acceptedLiveAttempt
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
    guard let nextID = nextPlacedStepID(), acceptedLiveAttempt, let latest = attempts.last else { return self }
    var copy = self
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
    keptSteps.first { $0.codeTileID == tileID || $0.verificationTileID == tileID }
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
    if showsChange || showsVerification {
      targets.append(LoopOutputTarget(
        stepID: activeStepID, codeTileID: codeTileID, verificationTileID: verificationTileID,
        showsChange: showsChange, showsVerification: showsVerification
      ))
    }
    return targets
  }

  private var acceptedLiveAttempt: Bool {
    guard phase == .awaitingReview, !abandoned, let acceptance, let latest = attempts.last else { return false }
    return acceptance.attemptID == latest.id && acceptance.codeFingerprint == latest.snapshot.fingerprint
  }

  private func nextPlacedStepID() -> UUID? {
    let placed = LoopStepProjection.rows(self).filter(\.placed)
    guard let index = placed.firstIndex(where: \.isPointer), placed.index(after: index) < placed.endIndex else {
      return nil
    }
    let next = placed[placed.index(after: index)]
    guard !keptSteps.contains(where: { $0.stepID == next.id }) else { return nil }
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
    copy.attempts[latest].outcome = .rejected
    let base = copy.attempts[latest].snapshot
    copy.attempts.append(
      LoopAttempt(
        id: id,
        prompt: trimmed,
        snapshot: base,
        groups: [],
        checks: LoopCopy.waitingChecks(),
        outcome: .waiting
      )
    )
    copy.selectedAttempt = copy.attempts.count - 1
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
    observationGap: String? = nil
  ) -> LoopTask {
    var copy = self
    let names = (steps ?? [stepTitle]).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    let adopted = adoptedSteps(named: names.isEmpty ? [stepTitle] : names)
    let hasReport = showsChange || showsVerification
    let live = adopted.current.first { $0.id == activeStepID }
      ?? adopted.removed.first { $0.id == activeStepID }
    let title = live?.name ?? (hasReport ? stepTitle : (names.first ?? stepTitle))
    let trimmedGap = observationGap?.trimmingCharacters(in: .whitespacesAndNewlines)
    let gap = trimmedGap?.isEmpty == false ? trimmedGap : nil
    let revision = LoopRevision(
      goal: revisions.first?.goal ?? "",
      understanding: understanding.trimmingCharacters(in: .whitespacesAndNewlines),
      acceptance: acceptance.trimmingCharacters(in: .whitespacesAndNewlines),
      stepTitle: title.trimmingCharacters(in: .whitespacesAndNewlines), steps: names,
      observationGap: gap,
      observationGapStepID: gap == nil ? nil : activeStepID,
      planSteps: adopted.current,
      removedSteps: adopted.removed.isEmpty ? nil : adopted.removed
    )
    // The first entry is only the user's request; once published, plans append.
    if phase == .planning && revisions.count == 1 && revisions[0].understanding == "尚未写下理解。" {
      copy.revisions[0] = revision
    } else {
      copy.revisions.append(revision)
    }
    let readingCurrent = copy.selectedRevision == copy.activeRevision
    copy.activeRevision = copy.revisions.count - 1
    if readingCurrent {
      copy.selectedRevision = copy.activeRevision
      copy.newerPlanUnseen = false
    } else {
      copy.newerPlanUnseen = true
    }
    if showsChange || showsVerification {
      copy.phase = .paused
      copy.failure = "计划已采用，保持暂停。尚未用完的实施许可已撤销。当前步骤仍是「\(copy.revision?.stepTitle ?? title)」。"
    } else {
      copy.phase = .planReady
      copy.failure = nil
    }
    return copy
  }

  private func adoptedSteps(named names: [String]) -> (current: [LoopPlanStep], removed: [LoopPlanStep]) {
    let previous = adoptedPlan?.planSteps ?? synthesizedPlanSteps(from: adoptedPlan)
    var used: Set<UUID> = []
    var current: [LoopPlanStep] = []
    for name in names {
      if let existing = previous.first(where: { $0.name == name && !used.contains($0.id) }) {
        used.insert(existing.id)
        current.append(LoopPlanStep(id: existing.id, name: name, relation: .carried))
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
    return (current, removed)
  }

  private func synthesizedPlanSteps(from revision: LoopRevision?) -> [LoopPlanStep] {
    guard let revision, revision.understanding != "尚未写下理解。" else { return [] }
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
    let index = copy.attempts.count - 1
    if copy.attempts[index].snapshot.fingerprint != snapshot.fingerprint,
      !copy.attempts[index].checks.isEmpty {
      // A new captured tree is a new report; keep the old report intact.
      copy.attempts.append(LoopAttempt(id: UUID(), prompt: copy.feedback, snapshot: snapshot,
        groups: groups, checks: [], outcome: .recorded, planRevision: copy.activeRevision))
      copy.selectedAttempt = copy.attempts.count - 1
      copy.showsChange = true
      copy.recordedWhileClosed = copy.recordedWhileClosed || whileClosed
      return copy
    }
    copy.attempts[index].groups = groups
    copy.attempts[index].snapshot = snapshot
    if copy.attempts[index].outcome == .waiting {
      copy.attempts[index].outcome = .recorded
    }
    copy.showsChange = true
    if whileClosed { copy.recordedWhileClosed = true }
    return copy
  }

  public func recordingCheck(
    command: String, exitCode: Int?, evidence: String, verdict: String, whileClosed: Bool,
    attemptID: UUID? = nil, attachSnapshot: Bool = true
  ) -> LoopTask {
    guard let target = checkTarget(attemptID: attemptID) else { return self }
    var copy = self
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
      name: "行为验证", command: command, exitCode: exitCode, evidence: evidence, verdict: verdict,
      snapshot: attachSnapshot ? snapshot : nil,
      arrival: whileClosed ? .closed : (latestLive ? .recorded : .later)
    )
    switch target {
    case let .live(index):
      copy.attempts[index].checks.append(check)
      if latestLive { copy.showsVerification = true }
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
      guard !name.isEmpty, note.verdict == "已观察" || note.verdict == "仍待观察" else { return nil }
      return LoopCheck(name: name, command: "", exitCode: nil, evidence: "", verdict: note.verdict)
    }
    guard !stored.isEmpty else { return self }
    var copy = self
    let trimmed = intent.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmed.isEmpty {
      copy.attempts[index].groups = [LoopDiffGroup(title: "调查", intent: trimmed, files: [])]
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
      && attempt.checks.allSatisfy { $0.exitCode == nil && ($0.verdict == "已观察" || $0.verdict == "仍待观察") }
  }

  func observationStillOpen(_ attempt: LoopAttempt) -> Bool {
    readsAsInvestigation(attempt) && attempt.checks.contains { $0.verdict != "已观察" }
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
    guard let step = LoopStepProjection.current(self), case .accept = step.decision,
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
    return copy
  }

  /// Accepts the current step report with its named limit and leaves the phase where it is.
  public func acceptingLimited() -> LoopTask {
    guard let step = LoopStepProjection.current(self),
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
    return copy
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
    return copy
  }

  private enum CodingKeys: String, CodingKey {
    case phase, activeRevision, sourceSessionID, promptID, feedback, failure, baselineTree, runID
    case id, roomID, sourceTileID, directory, revisions, selectedRevision
    case attempts, selectedAttempt, abandoned, abandonPrompt
    case showsChange, showsVerification, recordedWhileClosed, newerPlanUnseen
    case snapshot, groups, checks
    case docTileID, codeTileID, verificationTileID, acceptance, recordReuse
    case pointerStepID, keptSteps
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
        currentLine: "读不到当前树。上面的结论仍只属于 \(recorded.label)。"
      )
    }
    if live.fingerprint == recorded.fingerprint {
      return LoopCurrency(
        matches: true,
        historical: historical,
        currentLine: "与这份快照一致。"
      )
    }
    return LoopCurrency(
      matches: false,
      historical: historical,
      currentLine: "已不同。上面的结论只属于 \(recorded.label)，不是当前代码的结果。"
    )
  }
}

public struct LoopBlock: Equatable, Sendable {
  public enum Tone: Equatable, Sendable {
    case title
    case body
    case path
    case addition
    case deletion
    case meta
    case historical
    case current
    case step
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
    guard let changeAt = blocks.firstIndex(where: { $0.tone == .title && $0.text == "改动" }),
      let verifyAt = blocks.firstIndex(where: { $0.tone == .title && $0.text == "验证" }),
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
    let unpublished = task.phase == .planning && revision.understanding == "尚未写下理解。"
    var blocks = [
      LoopBlock(.title, task.phase.title),
      LoopBlock(.body, task.failure ?? task.phase.detail),
    ]
    if task.phase == .planning {
      blocks.append(LoopBlock(
        .meta, unpublished
          ? "这是草稿，还不能开始。"
          : "正在规划。下面仍是上一份完整计划，还不能开始。"
      ))
    }
    blocks.append(contentsOf: sharedJudgment(task, positioned: true, display: display))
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
      blocks.append(LoopBlock(.meta, "产出已收起 · 记录仍在完整计划中"))
    }
    if task.attempts.count > 1, task.selectedAttempt < task.attempts.count - 1 {
      blocks.append(LoopBlock(
        .meta, "正在查看尝试 \(task.selectedAttempt + 1)。当前尝试是 \(task.attempts.count)。"
      ))
    }
    if task.newerPlanUnseen {
      blocks.append(LoopBlock(.meta, "新版本可看。"))
    }
    if task.selectedRevision != task.activeRevision, task.revisions.indices.contains(task.activeRevision) {
      blocks.append(LoopBlock(
        .meta,
        "正在查看计划 v\(task.selectedRevision + 1)。当前采用计划 v\(task.activeRevision + 1)。这一页不能批准，决定仍绑定当前采用的计划。"
      ))
    }
    blocks.append(contentsOf: [
      LoopBlock(.title, "目录"),
      LoopBlock(.path, task.directory),
      LoopBlock(.meta, "绑定在长出这张 Doc 时。终端里之后的 cd 不会改它。"),
      LoopBlock(.title, "目标"),
      LoopBlock(.body, revision.goal),
    ])
    if !unpublished {
      blocks.append(contentsOf: [
        LoopBlock(.title, "理解"),
        LoopBlock(.body, revision.understanding),
        LoopBlock(.title, "验收"),
        LoopBlock(.body, revision.acceptance),
        LoopBlock(.title, "计划步骤"),
      ])
      blocks.append(contentsOf: Self.planLines(task, display: display))
      blocks.append(LoopBlock(.meta, "计划 \(task.selectedRevision + 1) / \(task.revisions.count)"))
    }
    let arrivals = Self.lateArrivalLines(task)
    if !arrivals.isEmpty {
      blocks.append(contentsOf: arrivals.map { LoopBlock(.meta, $0) })
    } else if task.recordedWhileClosed {
      blocks.append(LoopBlock(.meta, "有一次记入发生在循环关闭之后。"))
    }
    if task.abandoned {
      blocks.insert(LoopBlock(.body, "代码没有退回。"), at: 0)
      blocks.insert(LoopBlock(.body, task.abandonPrompt), at: 0)
      blocks.insert(LoopBlock(.title, "方案已放弃"), at: 0)
    } else if let waiting = task.attempts.last, waiting.outcome == .waiting {
      blocks.append(LoopBlock(.title, "当前目标仍是这一步"))
      blocks.append(LoopBlock(.body, waiting.prompt))
    }
    return blocks
  }

  public static func code(_ task: LoopTask, live: LoopSnapshot? = nil, display: LoopDisplay = .plain) -> [LoopBlock] {
    var blocks: [LoopBlock] = sharedJudgment(task, positioned: false, display: display)
    if task.abandoned {
      blocks.append(LoopBlock(.title, "方案已放弃"))
      blocks.append(LoopBlock(.body, "代码没有退回。"))
    }
    if task.attempts.count > 1 {
      blocks.append(
        LoopBlock(.meta, "尝试 \(task.selectedAttempt + 1) / \(task.attempts.count)")
      )
    }
    let attempt = task.attempt
    let acceptedThisAttempt = task.acceptance?.attemptID == attempt.id
      && task.acceptance?.codeFingerprint == attempt.snapshot.fingerprint
    if attempt.outcome == .rejected, !acceptedThisAttempt {
      blocks.append(LoopBlock(.meta, "这次尝试已被拒绝。"))
    }
    if attempt.outcome == .waiting {
      blocks.append(LoopBlock(.title, "待重做"))
      blocks.append(LoopBlock(.body, attempt.prompt))
      blocks.append(LoopBlock(.body, "还没有按这条意见改代码。上一份差异在前一次尝试里。"))
      return blocks
    }
    if let evidence = investigationEvidence(task) {
      blocks.append(contentsOf: evidence)
      return blocks
    }
    blocks.append(
      LoopBlock(.meta, "快照 \(attempt.snapshot.label)。工作区再改，这里仍是这一版。")
    )
    let showingChange = task.showsChange || attempt.groups.contains { !$0.files.isEmpty }
    if showingChange {
      blocks.append(LoopBlock(.title, "改动"))
      blocks.append(contentsOf: changeBody(attempt))
    } else if attempt.groups.isEmpty, !task.showsVerification {
      blocks.append(LoopBlock(.body, "这一版没有可显示的差异。"))
    }
    let verification = verificationZone(task, live: live)
    if !verification.isEmpty, showingChange || task.showsVerification {
      blocks.append(LoopBlock(.title, "验证"))
      blocks.append(contentsOf: verification)
    }
    blocks.append(contentsOf: lateArrivalBlocks(task))
    return blocks
  }

  static func changeBody(_ attempt: LoopAttempt) -> [LoopBlock] {
    if attempt.groups.isEmpty {
      return [LoopBlock(.body, "这一版没有可显示的差异。")]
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
      blocks.append(LoopBlock(.body, "这一次还没有检查结果。"))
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
      blocks = attemptHasChange ? [LoopBlock(.body, "这一次还没有检查结果。")] : []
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
    var blocks = [LoopBlock(.title, "调查证据")]
    if let intent = attempt.groups.map(\.intent).map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }).first(where: { !$0.isEmpty }) {
      blocks.append(LoopBlock(.body, intent))
    }
    for check in attempt.checks {
      blocks.append(LoopBlock(.body, "\(check.name)：\(check.verdict)"))
    }
    blocks.append(LoopBlock(.body, "本次调查没有文件改动。只展示已有证据，不留空的改动栏。"))
    return blocks
  }

  static func lateArrivalLines(_ task: LoopTask) -> [String] {
    let rows = LoopStepProjection.rows(task)
    let paused = task.phase == .paused
    var lines: [String] = []
    for kept in task.keptSteps {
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
    let owner = stepName.map { "「\($0)」的尝试 \(attemptNumber)" } ?? "尝试 \(attemptNumber)"
    switch check.arrival {
    case .recorded:
      return nil
    case .closed:
      var text = "检查 \(label) 在关闭后返回；归属\(owner)"
      if paused { text += "，目标仍暂停" }
      text += "。"
      if !stillCurrent { text += "不切换当前尝试。" }
      return text
    case .later:
      return "检查 \(label) 晚到；归属\(owner)。不切换当前尝试。"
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
      let summary = recorded.map { checkSummary($0) }.joined(separator: "，")
      var text = "尝试 \(offset + 1) 对 \(earlier.snapshot.label)：\(summary)"
      if earlierObservationStillOpen(task, attempt: earlier, checks: recorded) {
        text += "，\(LoopStepProjection.observationOpen)"
      }
      text += "。那份记录不作为 \(latest.snapshot.label) 的通过证据。"
      lines.append(text)
    }
    return lines
  }

  static func checkSummary(_ check: LoopCheck) -> String {
    let evidence = check.evidence.trimmingCharacters(in: .whitespacesAndNewlines)
    if check.verdict == "通过", !evidence.isEmpty, !evidence.contains("\n") {
      return "\(check.name) \(evidence)"
    }
    return "\(check.name) · \(check.verdict)"
  }

  static func earlierObservationStillOpen(
    _ task: LoopTask, attempt: LoopAttempt, checks: [LoopCheck]
  ) -> Bool {
    guard task.acceptance?.attemptID != attempt.id else { return false }
    guard checks.contains(where: { $0.exitCode == 0 && $0.verdict == "通过" }),
      !checks.contains(where: { $0.verdict == "失败" || ($0.exitCode != nil && $0.exitCode != 0) })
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
    check.exitCode != nil || check.verdict == "通过" || check.verdict == "失败"
  }

  static func isInterrupted(_ check: LoopCheck) -> Bool {
    check.verdict == "结果未知" && check.exitCode == nil
  }

  static func isShownCheck(_ check: LoopCheck) -> Bool {
    isRecordedResult(check) || isInterrupted(check)
  }

  static func verificationDetail(_ task: LoopTask, live: LoopSnapshot?) -> [LoopBlock] {
    let shown = task.checks.filter(isShownCheck)
    let verdict = shown.isEmpty ? "未验证" :
      (shown.allSatisfy { $0.exitCode == 0 && $0.verdict == "通过" } ? "已记录检查通过" :
        (shown.allSatisfy(isInterrupted) ? "结果未知" : "有失败或未完成的检查"))
    let currency = LoopCurrency.judge(recorded: task.snapshot, live: live, verdict: verdict)
    var blocks = [
      LoopBlock(.title, "验收条件"),
      LoopBlock(.body, task.revision?.acceptance ?? ""),
      LoopBlock(.title, "实际检查"),
    ]
    for check in task.checks {
      blocks.append(LoopBlock(.body, "\(check.name)：\(check.command)"))
      let exit = check.exitCode.map { "退出码 \($0)" } ?? "没有退出码"
      let status = check.verdict == "结果未知" ? "\(exit)。结果未知。\(check.evidence)" : "\(exit)。\(check.evidence)"
      blocks.append(LoopBlock(.meta, status))
    }
    blocks.append(LoopBlock(.title, "结论"))
    blocks.append(LoopBlock(.historical, currency.historical))
    blocks.append(LoopBlock(.title, "当前树"))
    blocks.append(LoopBlock(.current, currency.currentLine))
    if let step = LoopStepProjection.reading(task), let limitation = step.limitation, !step.isHistory {
      blocks.append(LoopBlock(.body, "缺口：\(limitation)"))
    }
    if let acceptance = task.acceptance, acceptance.attemptID == task.attempt.id,
      acceptance.codeFingerprint == task.snapshot.fingerprint {
      blocks.append(LoopBlock(.meta, "结果已由用户接受。"))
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
      .meta, "尝试 \(step.attemptNumber) · 计划 v\(step.planVersion) · \(step.codeVersion)"
    ))
    if step.isHistory {
      blocks.append(LoopBlock(
        .meta, "正在查看尝试 \(step.attemptNumber)。当前尝试是 \(step.liveAttemptNumber)。此页不改变当前尝试。"
      ))
    }
    if step.judgment == LoopStepProjection.recheck {
      blocks.append(LoopBlock(.body, "沿用记录只是核对，不恢复写代码的许可。"))
    }
    if !step.isHistory, let reuse = task.recordReuse, reuse.adoptedPlanRevision == task.activeRevision,
      reuse.attemptID == task.attempts.last?.id, task.phase == .paused {
      blocks.append(LoopBlock(.body, "记录已沿用。写代码的许可没有恢复。"))
    }
    if let limitation = step.limitation {
      blocks.append(LoopBlock(.body, "限制：\(limitation)"))
    }
    if let line = decisionLine(step) {
      blocks.append(LoopBlock(.body, line))
    }
    if let observation = step.observation, !observation.isEmpty {
      blocks.append(LoopBlock(.meta, "观察：\(observation)"))
    }
    return blocks
  }

  static func decisionLine(_ step: LoopStepProjection) -> String? {
    let report = "尝试 \(step.attemptNumber)、计划 v\(step.planVersion)、\(step.codeVersion) 的步骤报告"
    switch step.decision {
    case .limitedAccept:
      return "带限制接受\(report)。接受后停在这一步，不开始下一步。"
    case .accept:
      return "接受\(report)。接受后停在这一步，不开始下一步。"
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
      lines.append("正在阅读「\(reading.name)」。这一步还没有产出。")
    } else if reading.id != pointer.id {
      lines.append("正在阅读「\(reading.name)」。")
    }
    if reading.id != pointer.id {
      lines.append("执行仍停在「\(pointer.name)」。")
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
        blocks.append(LoopBlock(.step, "已移出当前计划"))
        announcedRemoval = true
      }
      blocks.append(LoopBlock(.step, row.line))
    }
    if rows.contains(where: { $0.placed && !$0.hasOutput }) {
      blocks.append(LoopBlock(.step, "未开始的步骤没有产出。"))
    }
    return blocks
  }

  static func planBody(_ revision: LoopRevision) -> String {
    guard let steps = revision.planSteps, !steps.isEmpty else {
      return (revision.steps ?? [revision.stepTitle]).enumerated()
        .map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
    }
    var lines = steps.enumerated().map { index, step in
      step.relation == .inserted ? "\(index + 1). \(step.name) · 未开始 · 本版新增" : "\(index + 1). \(step.name)"
    }
    if let removed = revision.removedSteps, !removed.isEmpty {
      lines.append("已移出当前计划")
      for step in removed {
        let number = step.formerNumber.map { "原 \($0)" } ?? "原"
        lines.append("\(number). \(step.name)")
      }
    }
    return lines.joined(separator: "\n")
  }

  static func reportedChecks(_ task: LoopTask) -> [LoopBlock] {
    guard LoopStepProjection.reading(task) != nil, !task.attempt.checks.isEmpty else { return [] }
    return [LoopBlock(.title, "检查")] + task.attempt.checks.map { LoopBlock(.body, "\($0.name) · \($0.verdict)") }
  }

  static func reportedChange(_ task: LoopTask) -> [LoopBlock] {
    guard LoopStepProjection.reading(task) != nil else { return [] }
    let intent = task.attempt.groups.first?.intent.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard !intent.isEmpty else { return [] }
    return [LoopBlock(.body, "改动：\(intent)")]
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
      return "\(parts[2]) 测试"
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
          title: "生成文件和媒体",
          intent: "\(noise.count) 个文件收在这里，不参与阅读。",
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
    guard let first = names.first else { return "没有文件" }
    if names.count == 1 { return "改动在 \(first)。" }
    return "改动在 \(first) 等 \(names.count) 个文件。"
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
        marks.append(Mark(row: nil, text: "已移出当前计划"))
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
      ? "工作区是干净的，Code 上放的是最近一次提交，用来看版式。"
      : "Code 上是长出这一步时采集的工作区差异，包含暂存修改。"
    return [
      LoopRevision(
        goal: "把这次检出里的改动读清楚。",
        understanding: "先看这一步改了什么、结论属于哪一次快照。\(reading)",
        acceptance: "能指出改动落在哪些文件，并且验证结论没有被后来的修改改写。",
        stepTitle: "读这一步的差异"
      ),
      LoopRevision(
        goal: "只确认这一步的阅读是否成立，不继续往下做。",
        understanding: "目录固定为 \(directory)。\(reading)",
        acceptance: "Doc、Code、Verification 都指向同一次快照，当前树另行显示。",
        stepTitle: "读这一步的差异"
      ),
    ]
  }

  public static func checks(snapshot: LoopSnapshot, fromLastCommit: Bool) -> [LoopCheck] {
    let evidence = fromLastCommit
      ? "工作区没有未提交差异，阅读用的是最近一次提交。"
      : "差异在长出分支时从 git diff HEAD 和未跟踪文本采集。"
    return [
      LoopCheck(
        name: "采集",
        command: "git diff HEAD",
        exitCode: 0,
        evidence: evidence,
        verdict: "已采集"
      ),
      LoopCheck(
        name: "行为验证",
        command: "尚未指定",
        exitCode: nil,
        evidence: "这一步还没有跑行为检查。",
        verdict: "未执行"
      ),
    ]
  }

  public static func waitingChecks() -> [LoopCheck] {
    [
      LoopCheck(
        name: "采集",
        command: "git diff HEAD",
        exitCode: nil,
        evidence: "还没有按这条意见改代码。",
        verdict: "待重做"
      ),
      LoopCheck(
        name: "行为验证",
        command: "尚未指定",
        exitCode: nil,
        evidence: "这一步还没有跑行为检查。",
        verdict: "未执行"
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
