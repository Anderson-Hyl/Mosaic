import Foundation
import MosaicCore
import MosaicMCP

/// A single in-flight conversation in the original session. It grants no
/// implementation authority; the normal plan/run guards still own edits.
struct LoopFeedbackTurn {
  var taskID: UUID
  var messageID: UUID
  var sessionID: String
  var text: String
  var intent: LoopFeedbackIntent
  var requestID: String?
  var revoked = false
}

extension MosaicAgentServer {
  public func submitLoopFeedback(
    _ context: LoopFeedbackContext, intent: LoopFeedbackIntent, text: String
  ) async throws {
    let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty, text.utf8.count <= 48 * 1024 else {
      throw MCPToolFailure("Write a question or a focused instruction under 48 KB.")
    }
    guard var task = loopTask(context.taskID), validLoopFeedbackContext(context, task: task) else {
      throw MCPToolFailure("This page or code version changed. Read the page again before sending.")
    }
    guard let session = task.sourceSessionID,
      loopConnections.isReady(tileID: task.sourceTileID, sessionID: session),
      store.state.canvas.loopArmed.contains(task.sourceTileID) else {
      throw MCPToolFailure("Connect the original agent session and turn on Task Loop before sending.")
    }
    guard !loopBusySessions.contains(session), loopFeedbackTurns[task.sourceTileID] == nil,
      ![.planning, .implementing, .stopping, .executionUnknown].contains(task.phase) else {
      throw MCPToolFailure("The original agent is still working. Your draft is kept; wait for its reply, then send again.")
    }
    guard managedAgents?.owns(task.sourceTileID) == true
      || terminalRuntime.isRunning(CanvasNodeID(rawValue: task.sourceTileID)) else {
      throw MCPToolFailure("The original agent session is no longer running. Your draft is kept.")
    }
    if intent != .ask {
      if context.role == .doc, task.repair != nil {
        throw MCPToolFailure("A repair or recheck is active. Refine the current repair's Code or Verification page; finish that scope before revising the goal or plan.")
      }
      guard task.isOpen else { throw MCPToolFailure("This task has ended. Start a new task to change its implementation.") }
      guard context.viewedRevision == task.activeRevision, context.stepID == task.activeStepID,
        context.role == .doc || context.attemptID == task.attempts.last?.id else {
        throw MCPToolFailure("This is a historical step or attempt. Report a problem on that step and choose Start repair; this message was not sent to the current step.")
      }
      if context.role != .doc {
        guard task.phase == .awaitingReview || task.canStartRevisedStep,
          task.acceptance?.attemptID != task.attempts.last?.id || task.acceptance?.planRevision != task.activeRevision,
          context.codeFingerprint == task.attempts.last?.snapshot.fingerprint else {
          throw MCPToolFailure("This code is no longer the current unaccepted report. Report a problem and start a repair to change accepted code.")
        }
      }
    }
    let message = LoopFeedbackMessage(context: context, intent: intent, text: text)
    task.feedbackMessages.append(message)
    try saveLoop(task)
    do {
      if intent == .ask {
        let page = context.role == .doc ? "plan v\(context.viewedRevision + 1)" : "\(context.role.rawValue), attempt \(context.attemptID?.uuidString ?? "unknown"), code \(context.codeFingerprint ?? "unknown")"
        let prompt = """
          Mosaic: discuss this page only. feedback_id=\(message.id.uuidString)
          The user is reading \(page), step_id=\(context.stepID?.uuidString ?? "unknown"), task_id=\(task.id.uuidString).
          This is a READ-ONLY discussion in the original agent session. Answer the question using this page and read-only file inspection. Do not change the plan, edit files, execute commands, run checks, spawn agents, or start/resume a step. All implementation permits remain unchanged.
          Return the answer using mosaic_loop_reply with feedback_id and text, then stop. Mosaic also captures this turn's agent message when the adapter supports it.
          Page evidence (captured version; may be abbreviated):
          \(loopFeedbackPageEvidence(context, task: task))
          Latest shared task context (the quoted page above retains its original version):
          \(loopSharedAgentContext(task).encodedString())
          Question: \(text)
          """
        loopFeedbackTurns[task.sourceTileID] = .init(taskID: task.id, messageID: message.id,
          sessionID: session, text: prompt, intent: intent)
        loopBusySessions.insert(session)
        try dispatchLoopFeedback(task, text: prompt)
      } else if context.role == .doc {
        let prompt = """
          Mosaic: the user requested plan refinement. feedback_id=\(message.id.uuidString)
          Revise only the task's understanding, acceptance and plan to address the following feedback. Publish the complete replacement plan using mosaic_loop_plan, then STOP for review. Do not implement any step or execute commands.
          \(intent == .rewrite ? "Reconsider and rewrite the plan within the original feature requirements." : "Make the smallest plan adjustment that addresses the feedback; preserve the rest.")
          Feedback: \(text)
          After publishing the revised plan, call mosaic_loop_reply with feedback_id=\(message.id.uuidString) and a brief explanation of the refinement, then STOP. This reply does not authorize implementation.
          """
        loopFeedbackTurns[task.sourceTileID] = .init(taskID: task.id, messageID: message.id,
          sessionID: session, text: prompt, intent: intent)
        loopBusySessions.insert(session)
        try dispatchLoopFeedback(task, text: prompt)
      } else {
        // Reserve this composer message before checkpointing yields. Another
        // tile must not append work or lose its history during this attempt.
        loopFeedbackTurns[task.sourceTileID] = .init(taskID: task.id, messageID: message.id,
          sessionID: session, text: "", intent: intent)
        let instruction = intent == .rewrite
          ? "Rewrite the implementation of this step to address the following review. Keep the original goal and accepted earlier steps. Preserve unrelated work."
          : "Make a targeted correction to this step's current implementation. Preserve working behavior and unrelated changes; do not redo the whole step."
        try await retryLoop(task.id, prompt: instruction + "\nReview feedback: " + text,
          decision: LoopDecisionContext(task))
      }
    } catch {
      loopFeedbackTurns[task.sourceTileID] = nil
      loopBusySessions.remove(session)
      updateLoopFeedback(taskID: task.id, messageID: message.id) {
        $0.status = .failed; $0.reply = error.localizedDescription
      }
      throw error
    }
  }

  /// A repair can need several human review rounds. Retrying it preserves
  /// the original suspended step and issue; it never opens ordinary execution.
  func retryLoopRepair(_ original: LoopTask, feedback: String) async throws {
    guard let repair = original.repair, repair.kind == .repair,
      repair.stepID == original.activeStepID, original.phase == .awaitingReview,
      original.selectedRevision == original.activeRevision,
      original.acceptance?.attemptID != original.attempts.last?.id,
      let issueID = repair.issueID,
      original.issues.contains(where: { $0.id == issueID && $0.status == .repairNeeded }),
      let session = original.sourceSessionID, !loopBusySessions.contains(session),
      store.state.canvas.loopArmed.contains(original.sourceTileID),
      loopConnections.isReady(tileID: original.sourceTileID, sessionID: session),
      managedAgents?.owns(original.sourceTileID) == true
        || terminalRuntime.isRunning(CanvasNodeID(rawValue: original.sourceTileID)) else {
      throw MCPToolFailure("Read the current repair report and wait for the original agent to finish before refining it.")
    }
    let baseline = try await Task.detached { try LoopGit.checkpoint(directory: original.directory) }.value
    guard var task = loopTask(original.id), task.phase == .awaitingReview,
      task.runID == original.runID, task.repair == original.repair,
      task.activeRevision == original.activeRevision, task.acceptance == original.acceptance,
      task.activeStepID == original.activeStepID,
      task.attempts.last?.id == original.attempts.last?.id,
      task.attempts.last?.snapshot.fingerprint == original.attempts.last?.snapshot.fingerprint,
      !loopBusySessions.contains(session), store.state.canvas.loopArmed.contains(task.sourceTileID),
      loopConnections.isReady(tileID: task.sourceTileID, sessionID: session) else {
      throw MCPToolFailure("The repair report changed while preparing the new attempt. Read it again before sending.")
    }
    let runID = UUID()
    task.attempts.append(LoopAttempt(id: runID, prompt: feedback,
      snapshot: LoopGit.liveSnapshot(directory: task.directory) ?? task.snapshot,
      groups: [], checks: [], outcome: .waiting, planRevision: task.activeRevision,
      repairIssueID: issueID))
    task.selectedAttempt = task.attempts.count - 1
    task.repair?.attemptID = runID
    task.baselineTree = baseline
    task.runID = runID
    task.promptID = nil
    task.phase = .implementing
    task.feedback = feedback
    task.failure = nil
    task.showsChange = false
    task.showsVerification = false
    task.recordReuse = nil
    loopEvidence = loopEvidence.filter { $0.value.taskID != task.id }
    let text = "Mosaic: the user started this step.\n" + loopInstructions(task)
      + loopFeedbackReplyInstructions(sourceID: task.sourceTileID)
    try dispatchLoopStart(task, text: text)
  }

  private func loopFeedbackPageEvidence(_ context: LoopFeedbackContext, task: LoopTask) -> String {
    let revision = task.revisions[context.viewedRevision]
    var evidence = "Goal: \(revision.goal)\nUnderstanding: \(revision.understanding)\nAcceptance: \(revision.acceptance)"
    if context.role == .doc {
      evidence += "\nSteps: " + (revision.steps ?? [revision.stepTitle]).joined(separator: "\n")
    } else {
      let attempts = task.keptStep(forTile: context.tileID)?.attempts ?? task.attempts
      if let attempt = attempts.first(where: { $0.id == context.attemptID }) {
        for group in attempt.groups {
          evidence += "\n\(group.title): \(group.intent)"
          for file in group.files { evidence += "\n\(file.path)\n\(file.patch)" }
        }
        if context.role == .verification {
          for check in attempt.checks {
            evidence += "\n\(check.name): \(check.verdict)\n\(check.command)\n\(check.evidence)"
          }
        }
      }
    }
    let limit = 12 * 1024
    guard evidence.utf8.count > limit else { return evidence }
    var prefix = String(decoding: Data(evidence.utf8).prefix(limit), as: UTF8.self)
    if prefix.last == "\u{fffd}" { prefix.removeLast() }
    return prefix + "\n[Page evidence abbreviated; discuss the captured version, and distinguish current files from it.]"
  }

  private func dispatchLoopFeedback(_ task: LoopTask, text: String) throws {
    if managedAgents?.owns(task.sourceTileID) == true { try managedAgents?.enqueue(task.sourceTileID, text: text) }
    else if let session = task.sourceSessionID {
      _ = try terminalRuntime.sendLoopInput(CanvasNodeID(rawValue: task.sourceTileID), session, text, true)
    } else { throw MCPToolFailure("The original session is missing.") }
  }

  func validLoopFeedbackContext(_ context: LoopFeedbackContext, task: LoopTask) -> Bool {
    guard task.revisions.indices.contains(context.viewedRevision), let stepID = context.stepID else { return false }
    let steps = task.revisions[context.viewedRevision].planSteps ?? []
    guard stepID == task.id || steps.contains(where: { $0.id == stepID })
      || task.keptSteps.contains(where: { $0.stepID == stepID }) else { return false }
    if context.role == .doc { return context.tileID == task.docTileID && context.attemptID == nil }
    let attempt: LoopAttempt?
    if let kept = task.keptStep(forTile: context.tileID) {
      guard kept.stepID == stepID,
        context.tileID == (context.role == .code ? kept.codeTileID : kept.verificationTileID) else { return false }
      attempt = kept.attempts.first { $0.id == context.attemptID }
    } else {
      guard stepID == task.activeStepID,
        context.tileID == (context.role == .code ? task.codeTileID : task.verificationTileID) else { return false }
      attempt = task.attempts.first { $0.id == context.attemptID }
    }
    return attempt != nil && attempt?.snapshot.fingerprint == context.codeFingerprint
  }

  func updateLoopFeedback(taskID: UUID, messageID: UUID, _ update: (inout LoopFeedbackMessage) -> Void) {
    guard var task = loopTask(taskID), let index = task.feedbackMessages.firstIndex(where: { $0.id == messageID }) else { return }
    update(&task.feedbackMessages[index])
    try? saveLoop(task)
  }

  func appendLoopFeedbackReply(sourceID: UUID, requestID: String?, text: String) {
    guard let turn = loopFeedbackTurns[sourceID], !turn.revoked,
      let requestID, turn.requestID == requestID else { return }
    updateLoopFeedback(taskID: turn.taskID, messageID: turn.messageID) {
      // The dedicated reply tool may already have supplied the complete answer.
      if $0.status != .answered { $0.reply += String(text.prefix(64 * 1024 - min($0.reply.utf8.count, 64 * 1024))) }
    }
  }

  func finishLoopFeedback(sourceID: UUID, failed: Bool = false) {
    guard let turn = loopFeedbackTurns.removeValue(forKey: sourceID) else { return }
    loopBusySessions.remove(turn.sessionID)
    updateLoopFeedback(taskID: turn.taskID, messageID: turn.messageID) {
      if failed || turn.revoked {
        $0.status = .failed
        if $0.reply.isEmpty { $0.reply = "The discussion stopped before a complete reply arrived. Send again when the original session is ready." }
      } else if !$0.reply.isEmpty { $0.status = .answered }
      // No invented answer: terminal adapters without a reply retain an
      // explicit awaitingReply state and the original agent has the message.
    }
  }

  func revokeLoopFeedback(sourceID: UUID) {
    guard let turn = loopFeedbackTurns[sourceID] else { return }
    loopFeedbackTurns[sourceID]?.revoked = true
    updateLoopFeedback(taskID: turn.taskID, messageID: turn.messageID) {
      $0.status = .failed
      if $0.reply.isEmpty { $0.reply = "The session stopped or disconnected before a complete reply arrived." }
    }
  }

  func isActiveLoopFeedback(sourceID: UUID, requestID: String?) -> Bool {
    guard let turn = loopFeedbackTurns[sourceID], !turn.revoked,
      let requestID, turn.requestID == requestID else { return false }
    return store.state.canvas.loopArmed.contains(sourceID)
      && loopConnections.isReady(tileID: sourceID, sessionID: turn.sessionID)
  }

  func isLoopDiscussion(sourceID: UUID, requestID: String?) -> Bool {
    loopFeedbackTurns[sourceID]?.intent == .ask
      && isActiveLoopFeedback(sourceID: sourceID, requestID: requestID)
  }

  func loopFeedbackReplyInstructions(sourceID: UUID) -> String {
    guard let turn = loopFeedbackTurns[sourceID], !turn.revoked else { return "" }
    return "\nAfter publishing this step's change and checks, call mosaic_loop_reply with feedback_id=\(turn.messageID.uuidString) and a brief explanation of how the review feedback was addressed, then STOP. This reply does not accept the step or authorize more work."
  }

  func loopReplyTool() -> MCPTool {
    MCPTool(name: "mosaic_loop_reply", description: "Answer the user's current page-feedback request. This records text only and grants no execution permit.",
      inputSchema: objectSchema(properties: ["feedback_id": stringProperty("From the page discussion prompt."),
        "text": stringProperty("The complete answer to the user's question.")], required: ["feedback_id", "text"])) { @MainActor [weak self] arguments in
      guard let self else { throw MCPToolFailure("Mosaic closed.") }
      let source = try self.checkedLoopOrigin(arguments)
      let id = try parseUUID(arguments["feedback_id"], field: "feedback_id")
      guard let turn = self.loopFeedbackTurns[source], turn.messageID == id,
        self.isActiveLoopFeedback(sourceID: source, requestID: turn.requestID) else {
        throw MCPToolFailure("This discussion no longer belongs to the active request.")
      }
      let text = try requireNonEmpty(arguments["text"], field: "text")
      guard text.utf8.count <= 64 * 1024 else { throw MCPToolFailure("Keep the reply under 64 KB.") }
      guard var task = self.loopTask(turn.taskID),
        let index = task.feedbackMessages.firstIndex(where: { $0.id == id }) else {
        throw MCPToolFailure("The page discussion record is no longer available.")
      }
      task.feedbackMessages[index].reply = text
      task.feedbackMessages[index].status = .answered
      try self.saveLoop(task)
      return ["recorded": true]
    }
  }
}
