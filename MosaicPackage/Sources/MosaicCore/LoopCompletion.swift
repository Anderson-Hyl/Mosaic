import Foundation

/// One step's accepted state at the moment the topic was completed.
public struct LoopCompletedStep: Codable, Equatable, Sendable, Identifiable {
  public var id: UUID
  public var name: String
  public var acceptance: LoopStepAcceptance?

  public init(id: UUID, name: String, acceptance: LoopStepAcceptance?) {
    self.id = id
    self.name = name
    self.acceptance = acceptance
  }
}

/// A completed round. The record is self-contained so a later reopen can keep
/// what was accepted and verified without borrowing the current task state.
public struct LoopCompletionRecord: Codable, Equatable, Sendable, Identifiable {
  public var id: UUID
  public var goal: String
  public var acceptance: String
  public var planRevision: Int
  public var scopeVersion: Int
  public var scope: LoopScopeState?
  public var steps: [LoopCompletedStep]

  public init(
    id: UUID, goal: String, acceptance: String, planRevision: Int, scopeVersion: Int,
    scope: LoopScopeState?, steps: [LoopCompletedStep]
  ) {
    self.id = id
    self.goal = goal
    self.acceptance = acceptance
    self.planRevision = planRevision
    self.scopeVersion = scopeVersion
    self.scope = scope
    self.steps = steps
  }

  func hasSameContent(as other: LoopCompletionRecord) -> Bool {
    goal == other.goal && acceptance == other.acceptance
      && planRevision == other.planRevision && scopeVersion == other.scopeVersion
      && scope == other.scope && steps == other.steps
  }
}

/// Reopening is an explicit user decision. It records the reason and the
/// completion it follows, and never dispatches an agent by itself.
public struct LoopReopenRecord: Codable, Equatable, Sendable, Identifiable {
  public var id: UUID
  public var reason: String
  public var completionID: UUID?

  public init(id: UUID, reason: String, completionID: UUID?) {
    self.id = id
    self.reason = reason
    self.completionID = completionID
  }
}

public enum LoopReopenError: LocalizedError, Equatable, Sendable {
  case notCompleted, emptyReason

  public var errorDescription: String? {
    switch self {
    case .notCompleted: "Only a completed task can be reopened."
    case .emptyReason: "Describe what was discovered after completion before reopening."
    }
  }
}

public extension LoopTask {
  /// Completes the current round only when every step has a current accepted
  /// report and no adopted scope obligation remains uncovered. Repeating a
  /// completion with identical content does not append a duplicate record.
  func completing(completionID: UUID = UUID()) -> LoopTask {
    guard isOpen, repair == nil, adoptedPlan != nil else { return self }
    let context = sharedContext
    guard !context.steps.isEmpty, !hasUncoveredScope,
      context.steps.allSatisfy({ $0.acceptanceIsCurrent })
    else { return self }
    let record = LoopCompletionRecord(
      id: completionID, goal: context.goal, acceptance: context.acceptance,
      planRevision: activeRevision, scopeVersion: context.scope?.version ?? 0,
      scope: context.scope,
      steps: context.steps.map {
        LoopCompletedStep(id: $0.id, name: $0.name, acceptance: $0.acceptance)
      }
    )
    var copy = self
    if !copy.completions.contains(where: { $0.hasSameContent(as: record) }) {
      copy.completions.append(record)
    }
    copy.phase = .completed
    copy.runID = nil
    copy.promptID = nil
    copy.failure = nil
    copy.recordReuse = nil
    return copy
  }

  /// Reopens the same evolving topic for a newly discovered obligation. The
  /// last round's accepted reports, completions and reopen history are kept.
  func reopening(reason: String, reopenID: UUID = UUID()) throws -> LoopTask {
    guard phase == .completed, !abandoned else { throw LoopReopenError.notCompleted }
    let value = reason.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty else { throw LoopReopenError.emptyReason }
    var copy = self
    copy.reopens.append(LoopReopenRecord(
      id: reopenID, reason: value, completionID: copy.completions.last?.id
    ))
    copy.phase = .awaitingReview
    copy.failure = nil
    copy.feedback = ""
    copy.runID = nil
    copy.promptID = nil
    copy.recordReuse = nil
    copy.newerPlanUnseen = false
    copy.selectedRevision = copy.activeRevision
    copy.selectedAttempt = copy.attempts.count - 1
    return copy
  }
}
