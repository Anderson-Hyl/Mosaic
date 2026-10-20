import ComposableArchitecture
import Foundation
import MosaicCore
import MosaicMCP
import MosaicPersistence

struct LoopCommandEvidence {
  var taskID: UUID
  var runID: UUID?
  var command: String
  var exitCode: Int?
  var output: String
  var snapshot: LoopSnapshot?
}

struct LoopToolDispatch {
  var taskID: UUID
  var runID: UUID?
  var promptID: String?
  var tool: String
}

extension MosaicAgentServer {
  func loopTask(_ id: UUID) -> LoopTask? {
    if let task = store.state.canvas.loopTasks.first(where: { $0.id == id }) { return task }
    @Dependency(\.context) var context
    return context == .live ? try? LoopTaskStore.loadAll().first { $0.id == id } : nil
  }

  func saveLoop(_ task: LoopTask) throws {
    @Dependency(\.context) var context
    if context == .live {
      // Do not grant execution when saving the task failed.
      try LoopTaskStore.save(task)
    }
    if store.state.roomID == task.roomID { store.send(.canvas(.loopTaskUpdated(task))) }
  }

  func activeLoop(session: String) -> LoopTask? {
    if let id = loopSessions[session], let task = loopTask(id), task.isOpen { return task }
    if let task = store.state.canvas.loopTasks.last(where: { $0.sourceSessionID == session && $0.isOpen }) { return task }
    @Dependency(\.context) var context
    return context == .live ? try? LoopTaskStore.loadAll().last { $0.sourceSessionID == session && $0.isOpen } : nil
  }

  func checkedLoop(_ arguments: JSONValue, phase: LoopPhase) throws -> LoopTask {
    let id = try parseUUID(arguments["task_id"], field: "task_id")
    if let task = loopTask(id), loopFeedbackTurns[task.sourceTileID]?.intent == .ask {
      throw MCPToolFailure("This is a read-only page discussion. It cannot publish a plan, change, or check.")
    }
    guard let task = loopTask(id), task.phase == phase, task.isOpen,
      store.state.canvas.loopArmed.contains(task.sourceTileID),
      (try? checkedLoopOrigin(arguments)) == task.sourceTileID,
      loopConnections.isReady(tileID: task.sourceTileID, sessionID: task.sourceSessionID),
      let run = arguments["run_id"]?.stringValue, run == task.runID?.uuidString
    else { throw MCPToolFailure("The task phase or run_id changed. Read the latest Task loop hook context; do not overwrite an older run.") }
    return task
  }

  func loopInstructions(_ task: LoopTask) -> String {
    loopPhaseInstructions(task) + "\nLatest shared task context (all modules):\n" + loopSharedAgentContext(task).encodedString()
  }

  private func loopPhaseInstructions(_ task: LoopTask) -> String {
    let identity = "task_id=\(task.id.uuidString), run_id=\(task.runID?.uuidString ?? "")"
    if let repair = task.repair {
      let step = LoopStepScope.name(task)
      if repair.kind == .recheck {
        return """
          Mosaic Task loop is ON (recheck). \(identity). Recheck ONLY “\(step)” on the current code in \(task.directory).
          Do not edit files, create rooms or tiles, redo accepted steps, or start another step. Run the checks that prove this step's behavior. In a controlled session use mosaic_loop_run_check with task_id, run_id, a new UUID check_id, the exact command and its purpose; otherwise record a real evidence_id through mosaic_loop_check. If no verifiable evidence exists, record Result unknown or Not run and explain why. Then STOP for the user to review; a passed check is not acceptance.
          """
      }
      let issue = repair.issueID.flatMap { id in task.issues.first { $0.id == id } }?.text ?? task.feedback
      let checkInstructions = managedAgents?.owns(task.sourceTileID) == true
        ? "Use mosaic_loop_run_check with task_id, run_id, a new UUID check_id, the exact command and its purpose. Mosaic asks the user to approve the command, runs it and records its actual evidence. Reuse the same check_id if retrying the same request."
        : "Run the relevant checks. If the adapter supplies a Mosaic evidence_id, record the check through mosaic_loop_check with that evidence_id and what it proves."
      return """
        Mosaic Task loop is ON (repair). \(identity). Repair ONLY the reported problem on “\(step)”: \(issue)
        Latest review feedback for this repair attempt: \(task.feedback)
        Work in \(task.directory). Do not redo accepted steps, start a later step, commit, or create rooms to demonstrate the fix. After implementation, inspect the actual diff, then call mosaic_loop_change with task_id, run_id and a summary including your review findings. \(checkInstructions) If no verifiable evidence exists, record verdict Result unknown and explain the missing evidence. Then STOP for the user to inspect; do not proceed to another step.
        """
    }
    if task.phase == .planning {
      return """
        Mosaic Task loop is ON. \(identity). The real goal is: \(task.adoptedPlan?.goal ?? task.revisions.last?.goal ?? "").
        Plan for the checkout this task is bound to, and read enough of it to plan honestly: if it does not look like the project the user describes, say so in the plan rather than editing anything outside it. This turn is PLANNING ONLY. Use the available read-only inspection tools. Do not edit files, run shell commands, spawn agents, or create rooms/tiles.
        Publish a complete plan with mosaic_loop_plan on the Mosaic loop MCP server: task_id, run_id, understanding, acceptance, steps (ordered strings). Optionally include depends_on aligned with steps: each row lists 1-based earlier step numbers this step depends on; omit it only if you cannot state the dependencies, in which case Mosaic assumes later steps depend on earlier ones. Optionally include key_steps (1-based step numbers that a reviewer should read first) and key_reason; Key is a reading marker, not a gate. If automatic checks can pass while a person still needs to look, include observation_gap for that remaining gap; omit it when the step has none. Then STOP and wait for the user to press Start this step in the Doc tile. Do not start implementation in this turn.
        Latest feedback: \(task.feedback)
        """
    }
    if task.phase == .implementing {
      let checkInstructions = managedAgents?.owns(task.sourceTileID) == true
        ? "Use mosaic_loop_run_check with task_id, run_id, a new UUID check_id, the exact command and its purpose. Mosaic asks the user to approve the command, runs it and records its actual evidence. Reuse the same check_id if retrying the same request. Do not also record that check through mosaic_loop_check."
        : "Run the relevant checks. If the adapter supplies a Mosaic evidence_id, record the check through mosaic_loop_check with that evidence_id and what it proves."
      return """
        Mosaic Task loop: \(identity). Work in \(task.directory). \(LoopStepScope.agentSentence(task))
        Acceptance: \(task.adoptedPlan?.acceptance ?? ""). Feedback: \(task.feedback).
        After implementation, inspect the actual diff, then call mosaic_loop_change with task_id, run_id and a summary including your review findings. \(checkInstructions) If no verifiable evidence exists, record verdict Result unknown and explain the missing evidence; never infer a pass from tool completion alone. If a check cannot run, record verdict Not run and the reason. Do not claim unrun checks passed. Then stop for the user to inspect; do not proceed to another step, commit, or create rooms to demonstrate the feature.
        """
    }
    if let step = LoopStepProjection.current(task) {
      let limit = step.limitation.map { "Limit: \($0). " } ?? ""
      return """
        Mosaic Task loop \(identity). \(step.headline). \(limit)Attempt \(step.attemptNumber), plan v\(step.planVersion), code version \(step.codeVersion).
        Stop this turn. Do not modify files and do not start the next step. A passed check is not acceptance.
        """
    }
    return "Mosaic Task loop \(identity): \(task.phase.title). Stop this turn. The user will start implementation from the Doc tile; do not modify files."
  }

  func loopStatusTool() -> MCPTool {
    MCPTool(name: "mosaic_loop_status", description: "Read the Task loop connection, enabled intent, current phase and permitted next action for this bound agent session. This never starts or resumes execution.",
      inputSchema: objectSchema(properties: [:], required: [])) { @MainActor [weak self] arguments in
      guard let self else { throw MCPToolFailure("Mosaic closed.") }
      let source = try self.checkedLoopOrigin(arguments)
      var result: [String: JSONValue] = [
        "connected": .bool(self.loopConnections.isReady(tileID: source)),
        "enabled": .bool(self.store.state.canvas.loopArmed.contains(source)),
        "protocol_version": .number(Double(LoopConnectionState.protocolVersion))
      ]
      if let session = self.loopConnections.bindings[source]?.sessionID,
        let task = self.activeLoop(session: session) { result["task"] = self.loopResult(task) }
      return .object(result)
    }
  }

  func loopBeginTool() -> MCPTool {
    MCPTool(name: "mosaic_loop_begin", description: "Return the goal created from the user's actual Task loop request. Compatibility alias; use mosaic_loop_status to read context. Only the session adapter can bind a new user request.",
      inputSchema: objectSchema(properties: ["goal": stringProperty("Original user request."), "source_tile_id": stringProperty("Source tile UUID.")], required: ["goal"])) { @MainActor [weak self] arguments in
      guard let self else { throw MCPToolFailure("Mosaic closed.") }
      let source = try self.checkedLoopOrigin(arguments)
      guard let task = self.store.state.canvas.loopTasks.last(where: { $0.sourceTileID == source && $0.isOpen }) else {
        throw MCPToolFailure("No hooked request has started. Wait for the tile to show a ready connection, enable Task loop, then submit the request normally.")
      }
      return self.loopResult(task)
    }
  }

  func loopResult(_ task: LoopTask) -> JSONValue {
    var fields: [String: JSONValue] = [
      "task_id": .string(task.id.uuidString), "run_id": .string(task.runID?.uuidString ?? ""),
      "phase": .string(task.phase.rawValue), "next": .string(loopInstructions(task)),
      "context": (try? JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(task.sharedContext))) ?? .null,
    ]
    if let step = LoopStepProjection.current(task) {
      fields["judgment"] = .string(step.judgment)
      fields["headline"] = .string(step.headline)
      fields["attempt"] = .number(Double(step.attemptNumber))
      fields["plan_version"] = .number(Double(step.planVersion))
      fields["code_version"] = .string(step.codeVersion)
      if let limitation = step.limitation { fields["limitation"] = .string(limitation) }
    }
    return .object(fields)
  }

  func loopPlanTool() -> MCPTool {
    MCPTool(name: "mosaic_loop_plan", description: "Publish the complete plan for the current planning turn. Include depends_on when earlier-step dependencies are known; omit it to use the serial assumption. The Doc updates; implementation remains blocked until the user starts it.",
      inputSchema: objectSchema(properties: ["task_id": stringProperty("From hook context."), "run_id": stringProperty("From hook context."),
        "understanding": stringProperty("Goal, scope, assumptions and exclusions."), "acceptance": stringProperty("Observable acceptance conditions and intended checks."),
        "steps": .object(["type": "array", "items": ["type": "string"], "minItems": 1]),
        "depends_on": .object([
          "type": "array",
          "items": .object(["type": "array", "items": ["type": "integer"]]),
          "description": "Optional array aligned with steps. Each row lists 1-based earlier step numbers this step depends on. Omit to use the serial assumption.",
        ]),
        "key_steps": .object([
          "type": "array",
          "items": ["type": "integer"],
          "description": "Optional 1-based step numbers that a reviewer should read first. A reading marker, not a gate.",
        ]),
        "key_reason": stringProperty("Optional shared reason for the plan's Key steps. Omit when it is obvious from the step names."),
        "observation_gap": stringProperty("Human observation still required after automatic checks pass. Omit when this step has no such gap.")],
        required: ["task_id", "run_id", "understanding", "acceptance", "steps"])) { @MainActor [weak self] arguments in
      guard let self else { throw MCPToolFailure("Mosaic closed.") }
      let task = try self.checkedLoop(arguments, phase: .planning)
      let understanding = try requireNonEmpty(arguments["understanding"], field: "understanding")
      let acceptance = try requireNonEmpty(arguments["acceptance"], field: "acceptance")
      let steps = arguments["steps"]?.arrayValue?.compactMap(\.stringValue).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? []
      guard !steps.isEmpty else { throw MCPToolFailure("At least one concrete step is required.") }
      let dependencies: [[Int]]?
      if let rawRows = arguments["depends_on"]?.arrayValue {
        guard rawRows.count == steps.count else {
          throw MCPToolFailure("depends_on must be aligned with steps; omit it to use the serial assumption.")
        }
        dependencies = try rawRows.map { row in
          guard let values = row.arrayValue else {
            throw MCPToolFailure("Each depends_on row must be an array of earlier step numbers.")
          }
          return try values.map { value in
            guard let number = value.numberValue, number >= 0,
              number == number.rounded(), number <= Double(Int.max)
            else { throw MCPToolFailure("depends_on entries must be whole step numbers.") }
            return Int(number)
          }
        }
      } else {
        dependencies = nil
      }
      let keySteps: [Int]?
      if let rawKeys = arguments["key_steps"]?.arrayValue {
        keySteps = try rawKeys.map { value in
          guard let number = value.numberValue, number >= 1,
            number == number.rounded(), number <= Double(steps.count)
          else {
            throw MCPToolFailure("key_steps entries must be 1-based step numbers in this plan.")
          }
          return Int(number)
        }
      } else {
        keySteps = nil
      }
      let updated = task.writingPlan(
        understanding: understanding, acceptance: acceptance, stepTitle: steps[0], steps: steps,
        observationGap: arguments["observation_gap"]?.stringValue, dependencies: dependencies,
        keySteps: keySteps, keyReason: arguments["key_reason"]?.stringValue
      )
      try self.saveLoop(updated)
      return self.loopResult(updated)
    }
  }

  func loopChangeTool() -> MCPTool {
    MCPTool(name: "mosaic_loop_change", description: "Capture this step's real diff against its starting tree. Include intent and code-review findings in summary.",
      inputSchema: objectSchema(properties: ["task_id": stringProperty("From hook context."), "run_id": stringProperty("From hook context."),
        "summary": stringProperty("Behavior changed, review findings, unresolved concerns.")], required: ["task_id", "run_id", "summary"])) { @MainActor [weak self] arguments in
      guard let self else { throw MCPToolFailure("Mosaic closed.") }
      let task = try self.checkedLoop(arguments, phase: .implementing)
      guard task.repair?.kind != .recheck else {
        throw MCPToolFailure("This is a recheck. Do not record a code change; record the real checks and stop.")
      }
      let summary = try requireNonEmpty(arguments["summary"], field: "summary")
      let capture = try await Task.detached { try LoopGit.capture(directory: task.directory, baselineTree: task.baselineTree) }.value
      var current = try self.checkedLoop(arguments, phase: .implementing)
      var groups = capture.groups
      if groups.isEmpty { groups = [LoopDiffGroup(title: "This step's record", intent: summary, files: [])] }
      else { groups[0].intent = summary }
      current = current.recordingChange(groups: groups, snapshot: capture.snapshot,
        whileClosed: !self.store.state.canvas.loopArmed.contains(task.sourceTileID))
      try self.saveLoop(current)
      return self.loopResult(current)
    }
  }

  func loopCheckTool() -> MCPTool {
    MCPTool(name: "mosaic_loop_check", description: "Record a check using evidence_id from a real shell tool result. Without verifiable evidence, only Not run or Result unknown can be recorded; never a pass. Exit codes come from the tool event.",
      inputSchema: objectSchema(properties: ["task_id": stringProperty("From hook context."), "run_id": stringProperty("From hook context."),
        "evidence_id": stringProperty("From the shell result hook."), "command": stringProperty("Command, or intended check if not run."),
        "evidence": stringProperty("Behavior this check proves, or why execution/evidence is unavailable."), "verdict": stringProperty("Use Not run if not run, or Result unknown if no verifiable evidence_id exists.")], required: ["task_id", "run_id", "command", "evidence"])) { @MainActor [weak self] arguments in
      guard let self else { throw MCPToolFailure("Mosaic closed.") }
      var task = try self.checkedLoop(arguments, phase: .implementing)
      let explanation = try requireNonEmpty(arguments["evidence"], field: "evidence")
      let command = try requireNonEmpty(arguments["command"], field: "command")
      if let id = arguments["evidence_id"]?.stringValue {
        guard let evidence = self.loopEvidence[id], evidence.taskID == task.id, evidence.runID == task.runID,
          evidence.command == command, let snapshot = evidence.snapshot,
          snapshot.fingerprint == task.attempts.last?.snapshot.fingerprint,
          task.showsChange || task.repair?.kind == .recheck else {
          throw MCPToolFailure("Evidence does not match this captured code. Record the change, run the check on that tree, then record its evidence_id.")
        }
        task = task.recordingCheck(command: command, exitCode: evidence.exitCode,
          evidence: explanation + "\n" + evidence.output,
          verdict: evidence.exitCode == nil ? "Result unknown" : evidence.exitCode == 0 ? "Passed" : "Failed", whileClosed: !self.store.state.canvas.loopArmed.contains(task.sourceTileID))
      } else {
        guard let verdict = arguments["verdict"]?.stringValue, ["Not run", "Result unknown"].contains(verdict) else { throw MCPToolFailure("A passed check needs actual tool evidence.") }
        task = task.recordingCheck(command: command, exitCode: nil, evidence: explanation, verdict: verdict, whileClosed: false)
      }
      try self.saveLoop(task)
      return self.loopResult(task)
    }
  }

  public func advanceLoop(_ id: UUID, decision: LoopDecisionContext? = nil) async throws {
    guard var task = loopTask(id) else { throw MCPToolFailure("Target not found.") }
    guard decision == nil || decision == LoopDecisionContext(task) else { throw MCPToolFailure("The plan or attempt was updated. Read the current version, then confirm.") }
    guard task.repair == nil else {
      throw MCPToolFailure("This is a repair context. Accept the repair report or finish the repair before ending the round.")
    }
    guard task.blockingIssue(onStep: task.activeStepID) == nil,
      task.blockingIssue(affecting: task.activeStepID) == nil
    else { throw MCPToolFailure("A problem is reported on this step or a step it depends on. Address it, or choose Continue with problem first.") }
    guard loopConnections.isReady(tileID: task.sourceTileID, sessionID: task.sourceSessionID) else { throw MCPToolFailure("The original session is not connected, or the connection is gone.") }
    if task.phase == .paused {
      guard let session = task.sourceSessionID, !loopBusySessions.contains(session),
        loopFeedbackTurns[task.sourceTileID] == nil else {
        throw MCPToolFailure("Wait for the original agent to finish its reply before resuming this report.")
      }
      guard store.state.canvas.loopArmed.contains(task.sourceTileID) else {
        throw MCPToolFailure("Turn on Task loop before resuming this task.")
      }
      if task.canResumeReview {
        guard let live = LoopGit.liveSnapshot(directory: task.directory) else {
          throw MCPToolFailure("The current code could not be read. The task stays paused.")
        }
        let resumed = task.resumingReview(live: live)
        guard resumed.phase == .awaitingReview else {
          throw MCPToolFailure("The code changed since this report. Use Refine or Rewrite on the current output to create a fresh attempt; the existing checks cannot approve these changes.")
        }
        try saveLoop(resumed)
        return
      }
      guard task.canStartRevisedStep else {
        throw MCPToolFailure("Review the adopted plan, resolve its blockers, and select the latest attempt before continuing.")
      }
      try await startLoopAttempt(task, feedback: task.feedback)
      return
    }
    if task.phase == .awaitingReview {
      task.phase = .completed
      try saveLoop(task)
      return
    }
    guard task.phase == .planReady, store.state.canvas.loopArmed.contains(task.sourceTileID) else {
      throw MCPToolFailure("Turn on Task loop and wait for the complete plan.")
    }
    try await startLoopAttempt(task, feedback: task.feedback)
  }

  /// Records a user-reported problem. It never dispatches work; if the
  /// reported step is before the current one, the task stops where it is.
  public func reportLoopIssue(_ id: UUID, stepID: UUID, text: String) throws {
    guard let task = loopTask(id), task.isOpen else {
      throw MCPToolFailure("This task is no longer open, so the problem was not recorded.")
    }
    guard task.repair == nil else {
      throw MCPToolFailure("Finish the current repair or recheck before reporting another problem.")
    }
    let updated = task.reportingIssue(text, onStep: stepID)
    guard updated != task else {
      throw MCPToolFailure("Write what is wrong, or this problem is already on the step.")
    }
    if updated.phase == .paused, task.phase != .paused {
      cancelLoopChecks(source: task.sourceTileID)
    }
    try saveLoop(updated)
  }

  /// The user chose to continue with a known problem. The record stays; it is
  /// not marked resolved and no old implementation permit returns.
  public func deferLoopIssue(_ id: UUID, issueID: UUID) throws {
    guard let task = loopTask(id), task.isOpen else {
      throw MCPToolFailure("This task is no longer open.")
    }
    guard task.repair == nil else {
      throw MCPToolFailure("Finish the current repair or recheck before changing a problem decision.")
    }
    let updated = task.deferringIssue(issueID)
    guard updated != task else { throw MCPToolFailure("That problem is no longer waiting for a decision.") }
    try saveLoop(updated)
  }

  /// A user correction to the adopted plan's dependency edges. It never
  /// dispatches work or restores an implementation permit.
  public func setLoopDependencies(
    _ id: UUID, stepID: UUID, dependsOn: [UUID], rationale: String
  ) throws {
    guard let task = loopTask(id), task.isOpen else {
      throw MCPToolFailure("This task is no longer open.")
    }
    if let reason = task.dependencyEditBlockReason { throw MCPToolFailure(reason) }
    let updated = task.editingDependencies(
      stepID: stepID, dependsOn: dependsOn, rationale: rationale
    )
    guard updated != task else {
      throw MCPToolFailure(
        "Only earlier steps can be upstream dependencies, and a reason is required."
      )
    }
    try saveLoop(updated)
  }

  /// Marks or clears a reading marker on one step. The marker is metadata:
  /// it never dispatches work or changes acceptance.
  public func setLoopKey(
    _ id: UUID, stepID: UUID, isKey: Bool, rationale: String
  ) throws {
    guard let task = loopTask(id), task.isOpen else {
      throw MCPToolFailure("This task is no longer open.")
    }
    if let reason = task.keyEditBlockReason { throw MCPToolFailure(reason) }
    let updated = task.settingKey(stepID: stepID, isKey: isKey, rationale: rationale)
    guard updated != task else {
      throw MCPToolFailure(
        isKey
          ? "Choose a step in the adopted plan and add a reason."
          : "That step is not in the adopted plan."
      )
    }
    try saveLoop(updated)
  }

  /// Returns one step to the plan's recorded edge, or to the serial predecessor.
  public func resetLoopDependencies(_ id: UUID, stepID: UUID) throws {
    guard let task = loopTask(id), task.isOpen else {
      throw MCPToolFailure("This task is no longer open.")
    }
    if let reason = task.dependencyEditBlockReason { throw MCPToolFailure(reason) }
    let updated = task.resettingDependencies(stepID: stepID)
    guard updated != task else {
      throw MCPToolFailure("There is no active dependency correction on this step.")
    }
    try saveLoop(updated)
  }

  /// Opens a scoped repair context on the reported step. The live pointer
  /// moves there, but later records and tiles stay where they are.
  public func startLoopRepair(_ id: UUID, issueID: UUID) async throws {
    guard let original = loopTask(id), original.isOpen, original.repair == nil,
      original.canStartRepair,
      original.issues.contains(where: {
        $0.id == issueID && ($0.status == .reported || $0.status == .repairNeeded)
      })
    else { throw MCPToolFailure("This problem cannot start a repair from the current state.") }
    guard let session = original.sourceSessionID, !loopBusySessions.contains(session),
      store.state.canvas.loopArmed.contains(original.sourceTileID),
      loopConnections.isReady(tileID: original.sourceTileID, sessionID: session),
      managedAgents?.owns(original.sourceTileID) == true
        || terminalRuntime.isRunning(CanvasNodeID(rawValue: original.sourceTileID))
    else { throw MCPToolFailure("Wait for the original agent to finish and keep that session connected.") }
    let baseline = try await Task.detached {
      try LoopGit.checkpoint(directory: original.directory)
    }.value
    guard let latest = loopTask(id), latest.repair == nil, latest.canStartRepair,
      latest.activeStepID == original.activeStepID, latest.phase == original.phase,
      latest.issues.contains(where: {
        $0.id == issueID && ($0.status == .reported || $0.status == .repairNeeded)
      }),
      store.state.canvas.loopArmed.contains(latest.sourceTileID),
      loopConnections.isReady(tileID: latest.sourceTileID, sessionID: session),
      !loopBusySessions.contains(session)
    else { throw MCPToolFailure("The task or its problem changed. Read it again before starting the repair.") }
    let snapshot = LoopGit.liveSnapshot(directory: latest.directory) ?? latest.snapshot
    let runID = UUID()
    var task = latest.startingRepair(issueID: issueID, attemptID: runID, snapshot: snapshot)
    guard task.repair != nil else { throw MCPToolFailure("The repair context could not be opened.") }
    task.baselineTree = baseline
    task.runID = runID
    loopEvidence = loopEvidence.filter { $0.value.taskID != task.id }
    let text = "Mosaic: the user started this step.\n" + loopInstructions(task) + loopFeedbackReplyInstructions(sourceID: task.sourceTileID)
    try dispatchLoopStart(task, text: text)
  }

  /// Rechecks an affected step against the current code. It never edits files;
  /// accepting the recheck clears the step's stale-evidence flag.
  public func startLoopRecheck(_ id: UUID, stepID: UUID) async throws {
    guard let original = loopTask(id), original.isOpen, original.repair == nil,
      original.recheckStepIDs.contains(stepID), original.selectedRevision == original.activeRevision,
      [.planReady, .paused, .awaitingReview].contains(original.phase)
    else { throw MCPToolFailure("This step is not waiting for a recheck from the current state.") }
    guard let session = original.sourceSessionID, !loopBusySessions.contains(session),
      store.state.canvas.loopArmed.contains(original.sourceTileID),
      loopConnections.isReady(tileID: original.sourceTileID, sessionID: session),
      managedAgents?.owns(original.sourceTileID) == true
        || terminalRuntime.isRunning(CanvasNodeID(rawValue: original.sourceTileID))
    else { throw MCPToolFailure("Wait for the original agent to finish and keep that session connected.") }
    let baseline = try await Task.detached {
      try LoopGit.checkpoint(directory: original.directory)
    }.value
    guard let latest = loopTask(id), latest.repair == nil,
      latest.recheckStepIDs.contains(stepID), latest.phase == original.phase,
      latest.activeStepID == original.activeStepID,
      store.state.canvas.loopArmed.contains(latest.sourceTileID),
      loopConnections.isReady(tileID: latest.sourceTileID, sessionID: session),
      !loopBusySessions.contains(session)
    else { throw MCPToolFailure("The task changed. Read it again before starting the recheck.") }
    let snapshot = LoopGit.liveSnapshot(directory: latest.directory) ?? latest.snapshot
    let runID = UUID()
    var task = latest.startingRecheck(stepID: stepID, attemptID: runID, snapshot: snapshot)
    guard task.repair != nil else { throw MCPToolFailure("The recheck context could not be opened.") }
    task.baselineTree = baseline
    task.runID = runID
    loopEvidence = loopEvidence.filter { $0.value.taskID != task.id }
    let text = "Mosaic: the user started this step.\n" + loopInstructions(task) + loopFeedbackReplyInstructions(sourceID: task.sourceTileID)
    try dispatchLoopStart(task, text: text)
  }

  func dispatchLoopStart(_ task: LoopTask, text: String) throws {
    guard let session = task.sourceSessionID else { throw MCPToolFailure("The original session is missing.") }
    loopPendingStarts[task.id] = text
    if var turn = loopFeedbackTurns[task.sourceTileID], turn.taskID == task.id,
      turn.intent != .ask, turn.requestID == nil {
      turn.text = text
      loopFeedbackTurns[task.sourceTileID] = turn
      loopBusySessions.insert(session)
    }
    try saveLoop(task)
    do {
      if managedAgents?.owns(task.sourceTileID) == true {
        try managedAgents?.enqueue(task.sourceTileID, text: text)
      } else {
        _ = try terminalRuntime.sendLoopInput(
          CanvasNodeID(rawValue: task.sourceTileID), session, text, true
        )
      }
    } catch {
      loopPendingStarts[task.id] = nil
      var paused = task
      paused.pause("Could not send to the original session: \(error.localizedDescription)")
      try saveLoop(paused)
      throw error
    }
  }

  public func retryLoop(_ id: UUID, prompt: String, decision: LoopDecisionContext? = nil) async throws {
    guard let task = loopTask(id), task.phase == .awaitingReview || task.canStartRevisedStep,
      !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw MCPToolFailure("Write what this step needs to fix first.") }
    guard decision == nil || decision == LoopDecisionContext(task) else { throw MCPToolFailure("The attempt was updated. Read the current version, then redo.") }
    if let repair = task.repair {
      guard repair.kind == .repair else {
        throw MCPToolFailure("This is a read-only recheck. Report the problem and start a repair before changing its code.")
      }
      try await retryLoopRepair(task, feedback: prompt)
      return
    }
    guard task.blockingIssue(onStep: task.activeStepID) == nil,
      task.blockingIssue(affecting: task.activeStepID) == nil
    else { throw MCPToolFailure("A problem is reported on this step or a step it depends on. Address it, or choose Continue with problem first.") }
    guard task.acceptance?.attemptID != task.attempts.last?.id || task.acceptance?.planRevision != task.activeRevision else {
      throw MCPToolFailure("This report was accepted. Report a problem and start a repair before changing its code.")
    }
    guard store.state.canvas.loopArmed.contains(task.sourceTileID) else { throw MCPToolFailure("Turn on Task loop first.") }
    try await startLoopAttempt(task, feedback: prompt)
  }

  func startLoopAttempt(_ original: LoopTask, feedback: String) async throws {
    guard original.blockingIssue(onStep: original.activeStepID) == nil,
      original.blockingIssue(affecting: original.activeStepID) == nil
    else { throw MCPToolFailure("A problem is reported on this step or a step it depends on. Address it, or choose Continue with problem first.") }
    guard let session = original.sourceSessionID, !loopBusySessions.contains(session),
      loopConnections.isReady(tileID: original.sourceTileID, sessionID: session),
      (managedAgents?.owns(original.sourceTileID) == true || terminalRuntime.isRunning(CanvasNodeID(rawValue: original.sourceTileID))) else {
      throw MCPToolFailure("Wait for the original agent to finish its reply and keep that session open.")
    }
    let baseline = try await Task.detached { try LoopGit.checkpoint(directory: original.directory) }.value
    guard let latest = loopTask(original.id), latest.runID == original.runID,
      latest.phase == original.phase, latest.activeStepID == original.activeStepID,
      latest.activeRevision == original.activeRevision, latest.acceptance == original.acceptance,
      latest.repair == original.repair,
      latest.attempts.last?.id == original.attempts.last?.id,
      latest.attempts.last?.snapshot.fingerprint == original.attempts.last?.snapshot.fingerprint,
      latest.blockingIssue(onStep: latest.activeStepID) == nil,
      latest.blockingIssue(affecting: latest.activeStepID) == nil,
      store.state.canvas.loopArmed.contains(original.sourceTileID),
      loopConnections.isReady(tileID: original.sourceTileID, sessionID: session),
      !loopBusySessions.contains(session),
      latest.phase == .planReady || latest.phase == .awaitingReview || latest.canStartRevisedStep else { throw MCPToolFailure("The plan or report changed while preparing this attempt. Read it again before starting.") }
    var task = latest
    task.baselineTree = baseline
    task.runID = UUID()
    task.phase = .implementing
    task.failure = nil
    task.feedback = feedback
    task.showsChange = false
    task.showsVerification = false
    let startingSnapshot = LoopGit.liveSnapshot(directory: task.directory) ?? task.snapshot
    if task.attempts.count == 1, task.attempts[0].groups.isEmpty, task.attempts[0].checks.isEmpty {
      task.attempts.removeAll()
    }
    task.attempts.append(LoopAttempt(
      id: task.runID!, prompt: feedback, snapshot: startingSnapshot, groups: [], checks: [], outcome: .waiting,
      planRevision: task.activeRevision
    ))
    task.selectedAttempt = task.attempts.count - 1
    task = task.stampingAttemptContext(task.attempts.last!.id)
    loopEvidence = loopEvidence.filter { $0.value.taskID != task.id }
    let text = "Mosaic: the user started this step.\n" + loopInstructions(task) + loopFeedbackReplyInstructions(sourceID: task.sourceTileID)
    loopPendingStarts[task.id] = text
    if var turn = loopFeedbackTurns[task.sourceTileID], turn.taskID == task.id,
      turn.intent != .ask, turn.requestID == nil {
      turn.text = text
      loopFeedbackTurns[task.sourceTileID] = turn
      loopBusySessions.insert(session)
    }
    try saveLoop(task)
    do {
      if managedAgents?.owns(task.sourceTileID) == true { try managedAgents?.enqueue(task.sourceTileID, text: text) }
      else { _ = try terminalRuntime.sendLoopInput(CanvasNodeID(rawValue: task.sourceTileID), session, text, true) }
    }
    catch {
      loopPendingStarts[task.id] = nil
      task.pause("Could not send to the original session: \(error.localizedDescription)")
      try saveLoop(task)
      throw error
    }
  }

  func loopEventTool() -> MCPTool {
    MCPTool(name: "mosaic_loop_event", description: "Internal Grok lifecycle adapter. Do not call this from the model.",
      inputSchema: objectSchema(properties: ["event": .object(["type": "object"]), "source_tile_id": stringProperty("Runtime source.")], required: ["event"])) { @MainActor [weak self] args in
      guard let self else { throw MCPToolFailure("Mosaic closed.") }
      return try await self.receiveLoopEvent(args)
    }
  }

  /// The origin is supplied by the adapter, not by a model-visible field.
  func checkedLoopOrigin(_ args: JSONValue, requireBridge: Bool = true) throws -> UUID {
    guard args["protocol_version"]?.numberValue == Double(LoopConnectionState.protocolVersion),
      let tile = args["source_tile_id"]?.stringValue.flatMap(UUID.init(uuidString:)),
      let launch = args["launch_id"]?.stringValue.flatMap(UUID.init(uuidString:)),
      let instance = args["instance_id"]?.stringValue.flatMap(UUID.init(uuidString:)),
      loopConnections.matches(tileID: tile, launchID: launch, instanceID: instance) else {
      throw MCPToolFailure("This adapter is not bound to the current Mosaic tile launch.")
    }
    if requireBridge {
      guard let bridge = args["bridge_id"]?.stringValue.flatMap(UUID.init(uuidString:)),
        loopConnections.bindings[tile]?.bridgeID == bridge else {
        throw MCPToolFailure("The MCP connection was replaced. Reconnect the source session.")
      }
    }
    return tile
  }

  func loopTransportTool() -> MCPTool {
    MCPTool(name: "mosaic_loop_transport", description: "Internal adapter handshake, not a model tool.",
      inputSchema: objectSchema(properties: [:], required: [])) { @MainActor [weak self] args in
      guard let self else { throw MCPToolFailure("Mosaic closed.") }
      let tile = try self.checkedLoopOrigin(args, requireBridge: false)
      let bridge = try parseUUID(args["bridge_id"], field: "bridge_id")
      switch args["state"]?.stringValue {
      case "listed": self.loopConnections.bridgeConnected(tileID: tile, bridgeID: bridge, listed: true)
      case "heartbeat":
        guard self.loopConnections.bindings[tile]?.bridgeID == bridge else { throw MCPToolFailure("Stale bridge.") }
        self.loopConnections.bridgeConnected(tileID: tile, bridgeID: bridge, listed: false)
      case "closed": self.loopConnections.bridgeClosed(tileID: tile, bridgeID: bridge)
      default: throw MCPToolFailure("Unknown bridge state.")
      }
      self.checkLoopConnections()
      return ["connected": .bool(self.loopConnections.isReady(tileID: tile))]
    }
  }

  public func toggleLoop(_ source: CanvasNodeID) throws {
    try setLoopEnabled(source, enabled: !store.state.canvas.loopArmed.contains(source.rawValue))
  }

  public func setLoopEnabled(_ source: CanvasNodeID, enabled: Bool) throws {
    guard let node = store.state.canvas.nodes[id: source], node.kind == .terminal || node.kind == .agent else {
      throw MCPToolFailure("The source tile no longer exists, so the Loop switch had no effect.")
    }
    let wasOn = store.state.canvas.loopArmed.contains(source.rawValue)
    guard !enabled || loopConnections.isReady(tileID: source.rawValue) else {
      throw MCPToolFailure("Loop is not connected, so this is still a plain session. After the plugin finishes registering, connect in a new Grok tile.")
    }
    if enabled, ManagedAgentConfiguration.parse(node.content) != nil,
      ManagedAgentSessionStore.shared.entries[source.rawValue]?.loopAvailable != true {
      throw MCPToolFailure("This session has not confirmed Loop phase control, so the switch had no effect.")
    }
    // A delayed view or repeated click must never reverse an already applied
    // enable request. Success acknowledges the authoritative reducer state.
    guard enabled != wasOn else { return }
    store.send(.canvas(.loopArmToggled(source)))
    guard store.state.canvas.loopArmed.contains(source.rawValue) == enabled else {
      throw MCPToolFailure("The Loop state could not be updated. Try again.")
    }
    guard wasOn else { return }
    cancelLoopChecks(source: source.rawValue)
    if let turn = loopFeedbackTurns[source.rawValue], turn.intent == .ask {
      revokeLoopFeedback(sourceID: source.rawValue)
      if managedAgents?.owns(source.rawValue) == true { managedAgents?.stop(source.rawValue) }
      else { _ = try? terminalRuntime.sendLoopInput(source, turn.sessionID, "\u{03}", false) }
    }
    for task in store.state.canvas.loopTasks where task.sourceTileID == source.rawValue && task.isOpen {
      loopPendingStarts[task.id] = nil
      if task.phase == .stopping {
        loopStopRequests[task.id] = Date()
        // Ctrl+C requests cancellation from this Grok TUI; it does not kill
        // the terminal. Only its matching completion hook confirms a stop.
        do {
          guard let session = task.sourceSessionID else { throw MCPToolFailure("Missing session.") }
          if managedAgents?.owns(source.rawValue) == true { managedAgents?.stop(source.rawValue) }
          else { _ = try terminalRuntime.sendLoopInput(source, session, "\u{03}", false) }
        }
        catch {
          var unknown = task
          unknown.phase = .executionUnknown
          unknown.failure = "The stop request was not delivered. Interrupt in the original terminal; existing records are kept."
          try saveLoop(unknown)
        }
      }
    }
  }

  func checkLoopConnections(now: Date = Date()) {
    _ = loopConnections.expire(now: now)
    managedAgents?.refreshConnections()
    for (source, turn) in loopFeedbackTurns where !loopConnections.isReady(tileID: source, sessionID: turn.sessionID, now: now) {
      revokeLoopFeedback(sourceID: source)
    }
    var tasks = store.state.canvas.loopTasks
    @Dependency(\.context) var context
    if context == .live, let archived = try? LoopTaskStore.loadAll() {
      let loaded = Set(tasks.map(\.id))
      tasks += archived.filter { !loaded.contains($0.id) }
    }
    for var task in tasks where [.planning, .implementing, .stopping].contains(task.phase) {
      let stopTimedOut = task.phase == .stopping && loopStopRequests[task.id].map { now.timeIntervalSince($0) >= 10 } == true
      guard stopTimedOut || !loopConnections.isReady(tileID: task.sourceTileID, sessionID: task.sourceSessionID, now: now) else { continue }
      cancelLoopChecks(source: task.sourceTileID)
      task.phase = .executionUnknown
      task.failure = stopTimedOut ? "No stop receipt arrived, so the execution state is unknown. Confirm in the original terminal; nothing continues on its own." : "The session connection is gone, so the execution state is unknown. Interrupt in the original terminal; reconnecting does not continue on its own."
      loopPendingStarts[task.id] = nil
      try? saveLoop(task)
    }
  }

  func receiveLoopEvent(_ args: JSONValue) async throws -> JSONValue {
    let sourceID = try checkedLoopOrigin(args, requireBridge: false)
    return try await receiveAgentEvent(sourceID: sourceID, event: GrokLoopAdapter.decode(args["event"] ?? [:]))
  }

  func receiveAgentEvent(sourceID: UUID, event: LoopAgentEvent) async throws -> JSONValue {
    let session = event.sessionID.lowercased()
    guard !session.isEmpty, !event.isSubagent else { return [:] }
    let kind = event.kind
    let promptID = event.requestID
    if kind == .sessionStarted {
      if !loopConnections.sessionStarted(tileID: sourceID, sessionID: session, directory: event.directory) {
        checkLoopConnections()
        return ["decision": "deny", "reason": "This terminal session changed. Reconnect Loop in a new tile."]
      }
      return [:]
    }
    guard loopConnections.bindings[sourceID]?.sessionID == session else {
      return ["decision": kind == .userRequest ? "block" : "deny", "reason": "Mosaic did not confirm this session launch. Reconnect in a new tile."]
    }
    if kind == .sessionEnded {
      loopConnections.sessionEnded(tileID: sourceID, sessionID: session)
    }
    // Page discussions have their own request identity. They never call
    // beginPlanning and never borrow the live step's implementation permit.
    if let turn = loopFeedbackTurns[sourceID], turn.sessionID == session {
      if kind == .userRequest {
        guard !promptID.isEmpty, event.text == turn.text,
          turn.requestID == nil || turn.requestID == promptID, !turn.revoked else {
          return ["decision": "block", "reason": "The page discussion is still active or was withdrawn. Wait for its stop receipt before sending another request."]
        }
        loopFeedbackTurns[sourceID]?.requestID = promptID
        if turn.intent == .ask {
          loopSeenPrompts.insert(session + ":" + promptID)
          loopBusySessions.insert(session)
          return [:]
        }
        // Release only the pending reservation. A duplicate hook for the
        // same request must retain the already-running turn's busy marker.
        if turn.requestID == nil { loopBusySessions.remove(session) }
      } else if turn.intent == .ask {
        let matching = promptID.isEmpty || promptID == turn.requestID
        guard matching else {
          return kind == .beforeOperation ? ["decision": "deny", "reason": "This operation belongs to a different discussion request."] : [:]
        }
        if [.turnFinished, .turnCancelled, .turnFailed, .sessionEnded].contains(kind) {
          if kind == .turnFinished, ["channel_closed", "shutdown"].contains(event.finishReason) { return [:] }
          finishLoopFeedback(sourceID: sourceID, failed: kind != .turnFinished)
          loopBusySessions.remove(session)
          return [:]
        }
        if kind == .beforeOperation {
          guard isLoopDiscussion(sourceID: sourceID, requestID: turn.requestID),
            [.read, .status, .reply].contains(event.operation) else {
            return ["decision": "deny", "reason": "This is a read-only page discussion. Do not edit, execute commands, publish plans, record changes or checks, or switch tools to bypass this restriction."]
          }
          return ["hookSpecificOutput": ["hookEventName": "PreToolUse", "additionalContext": "Answer this page discussion only. Use mosaic_loop_reply to record the answer, then stop; do not change execution or the plan."]]
        }
        return [:]
      }
    }
    if kind == .userRequest, event.text.hasPrefix("Mosaic: discuss this page only.") {
      return ["decision": "block", "reason": "This discussion was withdrawn or belongs to an earlier request. Send it again explicitly from the page."]
    }
    if kind == .userRequest, event.text.hasPrefix("Mosaic: the user requested plan refinement."),
      loopFeedbackTurns[sourceID]?.text != event.text {
      return ["decision": "block", "reason": "This plan refinement was withdrawn or belongs to an earlier request. Send it again explicitly from the page."]
    }
    var task = activeLoop(session: session)
    let armed = store.state.canvas.loopArmed.contains(sourceID)
    if kind == .userRequest {
      let key = session + ":" + promptID
      let text = event.text
      guard !promptID.isEmpty else { return ["decision": "block", "reason": "The request has no turn identity, so Loop did not start."] }
      if loopSeenPrompts.contains(key) {
        return task?.promptID == promptID ? [:] : ["decision": "block", "reason": "This request was already handled. Submit it again explicitly."]
      }
      if let task, [.stopping, .executionUnknown].contains(task.phase) {
        return ["decision": "block", "reason": "The original turn has not confirmed it stopped. This input was not sent; interrupt in the terminal and check the state first."]
      }
      if text.hasPrefix("Mosaic: the user started this step."),
        !(armed && task?.phase == .implementing && task.map { loopPendingStarts[$0.id] == text } == true) {
        return ["decision": "block", "reason": "This start command is no longer valid. Read the plan again, then start."]
      }
      guard armed else {
        loopOrdinaryPrompts[session] = promptID
        loopBusySessions.insert(session)
        return [:]
      }
      guard loopConnections.isReady(tileID: sourceID, sessionID: session) else {
        return ["decision": "block", "reason": "Loop is not connected: this session needs both its hooks and its MCP tools ready. This input was not sent."]
      }
      guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        return ["decision": "block", "reason": "Mosaic did not receive the complete request text. Submit it again."]
      }
      guard !loopBusySessions.contains(session) else {
        return ["decision": "block", "reason": "The original turn is still running. Interrupt first, wait for the stop receipt, then send."]
      }
      if var current = task, current.phase == .implementing, loopPendingStarts[current.id] == text {
        loopPendingStarts[current.id] = nil
        current.promptID = promptID
        try saveLoop(current)
        task = current
      } else if var current = task {
        loopPendingStarts[current.id] = nil
        current.beginPlanning(session: session, prompt: promptID, text: text)
        try saveLoop(current)
        task = current
      } else {
        let source = store.state.canvas.nodes[id: CanvasNodeID(rawValue: sourceID)]
        let roomID = source != nil ? store.state.roomID : try await RoomStore.tiles(ids: [sourceID]).first?.roomID
        guard let roomID, store.state.canvas.loopArmed.contains(sourceID),
          loopConnections.isReady(tileID: sourceID, sessionID: session) else {
          return ["decision": "block", "reason": "The source tile or connection changed."]
        }
        let directory = loopConnections.bindings[sourceID]?.directory ?? ""
        guard !directory.isEmpty else { return ["decision": "block", "reason": "The project directory is not confirmed yet."] }
        var created = LoopTask(id: UUID(), roomID: roomID, sourceTileID: sourceID, directory: directory,
          revisions: [LoopRevision(goal: text, understanding: "No understanding written yet.", acceptance: "No acceptance written yet.", stepTitle: "No steps yet")],
          snapshot: .make(head: "", status: "", diff: ""), groups: [], checks: [],
          docTileID: UUID(), codeTileID: UUID(), verificationTileID: UUID())
        created.beginPlanning(session: session, prompt: promptID, text: text)
        try saveLoop(created)
        task = created
      }
      if let task { loopSessions[session] = task.id }
      loopOrdinaryPrompts[session] = nil
      loopSeenPrompts.insert(key)
      loopBusySessions.insert(session)
      // Grok ignores context from an allowing UserPromptSubmit response.
      // The first tool gate (or Stop) delivers the planning instructions.
      return [:]
    }
    // Enabling Loop mid-turn only affects the next submitted request. After
    // disabling and acknowledging a controlled turn, ordinary turns are free
    // of its retired tool policy.
    if let ordinaryPrompt = loopOrdinaryPrompts[session] {
      if [.turnFinished, .turnCancelled, .turnFailed, .sessionEnded].contains(kind),
        promptID.isEmpty || promptID == ordinaryPrompt {
        loopOrdinaryPrompts[session] = nil
        loopBusySessions.remove(session)
      }
      return [:]
    }
    guard var current = task, current.sourceTileID == sourceID else { return [:] }
    if !promptID.isEmpty && current.promptID != promptID {
      return kind == .beforeOperation ? ["decision": "deny", "reason": "The earlier turn no longer holds an implementation permit."] : [:]
    }
    let tool = event.operationName
    let toolID = event.operationID
    let dispatchKey = session + ":" + toolID
    if kind == .beforeOperation {
      if event.operation == .status { return [:] }
      if event.operation == .reply {
        guard isActiveLoopFeedback(sourceID: sourceID, requestID: current.promptID) else {
          return ["decision": "deny", "reason": "No current page-feedback request can receive this reply."]
        }
        return [:]
      }
      guard armed, loopConnections.isReady(tileID: sourceID, sessionID: session),
        loopBusySessions.contains(session), current.phase == .planning || current.phase == .implementing else {
        return ["decision": "deny", "reason": "Mosaic revoked the implementation permit for this round. Stop the current turn and wait for the user to check; do not retry or switch tools."]
      }
      let recheck = current.repair?.kind == .recheck
      let allowed = event.operation == .read || (current.phase == .planning
        ? event.operation == .plan
        : recheck ? [.record, .command].contains(event.operation)
          : [.record, .edit, .command].contains(event.operation))
      guard allowed else { return ["decision": "deny", "reason": .string(loopInstructions(current))] }
      guard !toolID.isEmpty else { return ["decision": "deny", "reason": "The tool call has no execution identity, so it cannot belong to the current turn."] }
      if let old = loopDispatches[dispatchKey] {
        guard old.runID == current.runID else { return ["decision": "deny", "reason": "A tool from an earlier turn cannot be dispatched again."] }
        return ["decision": "deny", "reason": "This tool call was already dispatched; it does not run twice."]
      }
      if event.operation == .command {
        let directory = current.directory
        let before = await Task.detached { LoopGit.liveSnapshot(directory: directory) }.value
        guard let latest = loopTask(current.id), latest.phase == .implementing, latest.runID == current.runID,
          store.state.canvas.loopArmed.contains(sourceID), loopConnections.isReady(tileID: sourceID, sessionID: session) else {
          return ["decision": "deny", "reason": "The implementation permit was revoked while the baseline was being checked."]
        }
        loopBeforeCommands[dispatchKey] = before
      }
      loopDispatches[dispatchKey] = LoopToolDispatch(taskID: current.id, runID: current.runID, promptID: current.promptID, tool: tool)
      return ["hookSpecificOutput": ["hookEventName": "PreToolUse", "additionalContext": .string(loopInstructions(current))]]
    }
    if kind == .operationFinished || kind == .operationFailed {
      guard let dispatched = loopDispatches[dispatchKey], dispatched.taskID == current.id,
        dispatched.runID == current.runID, dispatched.tool == tool else { return [:] }
      guard event.operation == .command, kind == .operationFinished else { return [:] }
      let directory = current.directory
      let snapshot = await Task.detached { LoopGit.liveSnapshot(directory: directory) }.value
      guard let latest = loopTask(current.id), latest.runID == dispatched.runID else { return [:] }
      loopEvidence[toolID] = LoopCommandEvidence(taskID: current.id, runID: dispatched.runID,
        command: event.command, exitCode: event.exitCode,
        output: String(event.output.prefix(8000)), snapshot: loopBeforeCommands.removeValue(forKey: dispatchKey) == snapshot ? snapshot : nil)
      return ["hookSpecificOutput": ["hookEventName": "PostToolUse", "additionalContext": .string("Mosaic check evidence_id=\(toolID). Only a completed command on an unchanged tree qualifies. If Loop stopped, stop now; this result cannot resume execution.")]]
    }
    if kind == .turnFinished, ["channel_closed", "shutdown"].contains(event.finishReason) { return [:] }
    guard [.turnFinished, .turnCancelled, .turnFailed, .sessionEnded].contains(kind) else { return [:] }
    // A shutdown without a prompt ID still belongs to this binding. A late
    // turn-end carrying a different prompt ID was rejected above.
    if [.stopping, .executionUnknown].contains(current.phase) || !armed {
      current.pause("The original turn stopped. Existing changes and evidence are kept; turning Loop on again does not continue on its own.")
      try saveLoop(current)
      loopBusySessions.remove(session)
      loopPendingStarts[current.id] = nil
      loopStopRequests[current.id] = nil
      captureInterruptedChange(current)
      finishLoopFeedback(sourceID: sourceID, failed: true)
      return ["continue": false, "stopReason": "Loop stopped."]
    }
    if kind == .turnFinished {
      let recheck = current.repair?.kind == .recheck
      if current.phase == .planning
        || (current.phase == .implementing && ((!recheck && !current.showsChange) || !current.showsVerification)) {
        if event.retryingStop {
          current.pause("This round published no complete result. Add feedback in the original session, then retry.")
          try saveLoop(current)
          loopBusySessions.remove(session)
          finishLoopFeedback(sourceID: sourceID, failed: true)
          return ["continue": false, "stopReason": "Task loop is waiting for the full output."]
        }
        return ["decision": "block", "reason": .string(loopInstructions(current))]
      }
      if current.phase == .implementing { current.phase = .awaitingReview; try saveLoop(current) }
    } else if current.phase == .planning || current.phase == .implementing {
      current.pause(kind == .turnFailed ? "The agent failed this round; existing content is kept." : "The session was interrupted; existing content is kept.")
      try saveLoop(current)
      captureInterruptedChange(current)
    }
    loopBusySessions.remove(session)
    finishLoopFeedback(sourceID: sourceID, failed: kind != .turnFinished)
    return [:]
  }

  private func captureInterruptedChange(_ task: LoopTask) {
    guard let baseline = task.baselineTree, task.attempts.last?.id == task.runID else { return }
    Task { @MainActor [weak self] in
      guard let capture = try? await Task.detached(operation: {
        try LoopGit.capture(directory: task.directory, baselineTree: baseline)
      }).value, let self, let current = self.loopTask(task.id),
        current.runID == task.runID, current.phase == .paused,
        !capture.groups.isEmpty || current.showsChange else { return }
      let updated = current.recordingChange(groups: capture.groups, snapshot: capture.snapshot, whileClosed: true)
      try? self.saveLoop(updated)
    }
  }
}
