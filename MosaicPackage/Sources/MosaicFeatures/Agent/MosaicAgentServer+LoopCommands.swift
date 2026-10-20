import CryptoKit
import Foundation
import MosaicCore
import MosaicMCP

/// Human command surface. These operations deliberately are not model MCP
/// tools: an agent cannot use this surface to approve its own implementation.
extension MosaicAgentServer {
  public func loopCommandContext(_ taskID: UUID) throws -> JSONValue {
    guard let task = loopTask(taskID) else { throw MCPToolFailure("Task not found.") }
    let context = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(task.sharedContext))
    var result: [String: JSONValue] = ["ok": true, "context": context,
      "expected": .string(try loopCommandToken(task)),
      "run_id": .string(task.runID?.uuidString ?? ""),
      "busy": .bool(task.sourceSessionID.map { loopBusySessions.contains($0) } ?? false)]
    if let entry = ManagedAgentSessionStore.shared.entries[task.sourceTileID] {
      result["session_phase"] = .string(String(describing: entry.phase))
      if let permission = entry.permission {
        result["permission"] = ["id": .string(permission.id.uuidString),
          "title": .string(permission.title), "detail": .string(permission.detail)]
      }
    }
    return .object(result)
  }

  /// Returns an operation identity immediately. Polling distinguishes dispatch
  /// success from an asynchronous error; dispatch success is not model completion.
  public func submitLoopCommand(_ args: JSONValue) throws -> JSONValue {
    let id = try parseUUID(args["command_id"], field: "command_id")
    if let existing = loopCommandOperations[id] {
      guard existing["request"] == args else { throw MCPToolFailure("command_id was already used for a different request.") }
      return ["ok": true, "operation": .string(id.uuidString)]
    }
    let taskID = try parseUUID(args["task"], field: "task")
    guard let task = loopTask(taskID) else { throw MCPToolFailure("Task not found.") }
    try requireLoopCommandVersion(args, task: task)
    guard !loopCommandReservations.contains(taskID) else { throw MCPToolFailure("Another command is being applied to this task. Read its result first.") }
    let actions = ["revise-goal", "revise-step", "refresh", "start", "accept", "next", "finish", "reopen", "ask", "retry", "permission", "discover", "adopt", "append-step"]
    guard let action = args["action"]?.stringValue, actions.contains(action) else {
      throw MCPToolFailure("Unknown action. Use " + actions.joined(separator: ", ") + ".")
    }
    // Retain recent IDs, including failures, so a transport retry cannot dispatch
    // an implementation twice. Reaching the bound requires a new service session.
    guard loopCommandOperations.count < 512 else { throw MCPToolFailure("Command history is full for this service session.") }
    loopCommandReservations.insert(taskID)
    loopCommandOperations[id] = ["state": "queued", "request": args]
    Task { @MainActor [weak self] in
      guard let self else { return }
      defer { self.loopCommandReservations.remove(taskID) }
      self.loopCommandOperations[id] = ["state": "running", "request": args]
      do {
        try await self.performLoopCommand(args, taskID: taskID)
        self.loopCommandOperations[id] = ["state": "succeeded", "request": args,
          "result": try self.loopCommandContext(taskID)]
      } catch {
        self.loopCommandOperations[id] = ["state": "failed", "request": args,
          "error": .string((error as? MCPToolFailure)?.message ?? error.localizedDescription)]
      }
    }
    return ["ok": true, "operation": .string(id.uuidString)]
  }

  public func loopCommandOperation(_ operationID: UUID) throws -> JSONValue {
    guard var operation = loopCommandOperations[operationID]?.objectValue else {
      throw MCPToolFailure("Operation not found in this service session.")
    }
    operation.removeValue(forKey: "request")
    operation["ok"] = .bool(operation["state"]?.stringValue != "failed")
    operation["operation"] = .string(operationID.uuidString)
    return .object(operation)
  }

  private func performLoopCommand(_ args: JSONValue, taskID: UUID) async throws {
    guard var task = loopTask(taskID) else { throw MCPToolFailure("Task not found.") }
    try requireLoopCommandVersion(args, task: task)
    let action = args["action"]?.stringValue ?? ""
    if action == "permission" {
      let permissionID = try parseUUID(args["permission_id"], field: "permission_id")
      guard let allowed = args["allowed"]?.boolValue,
        ManagedAgentSessionStore.shared.entries[task.sourceTileID]?.permission?.id == permissionID,
        let answer = ManagedAgentSessionStore.shared.answerPermission else {
        throw MCPToolFailure("That exact permission is no longer pending. Read the current request.")
      }
      answer(task.sourceTileID, permissionID, allowed)
      return
    }
    if action == "discover" {
      guard let text = args["text"]?.stringValue, !text.isEmpty, text.utf8.count <= 48 * 1024,
        (args["evidence"]?.stringValue ?? "").utf8.count <= 48 * 1024 else {
        throw MCPToolFailure("Supply discovery text and evidence under 48 KB each.")
      }
      let stepID = try args["step"].map { try parseUUID($0, field: "step") }
      try saveLoop(task.recordingDiscovery(text, evidence: args["evidence"]?.stringValue ?? "", stepID: stepID))
      return
    }
    guard !(task.sourceSessionID.map { loopBusySessions.contains($0) } ?? false),
      loopFeedbackTurns[task.sourceTileID] == nil else {
      throw MCPToolFailure("Wait for the original agent turn to finish before changing this task.")
    }
    func text() throws -> String {
      guard let value = args["text"]?.stringValue, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
        value.utf8.count <= 48 * 1024 else { throw MCPToolFailure("Supply non-empty text under 48 KB.") }
      return value
    }
    switch action {
    case "adopt":
      let acceptance = args["acceptance"]?.stringValue ?? ""
      guard acceptance.utf8.count <= 48 * 1024 else { throw MCPToolFailure("Acceptance must be under 48 KB.") }
      try saveLoop(task.adoptingDiscovery(try parseUUID(args["discovery"], field: "discovery"), acceptance: acceptance))
    case "append-step":
      try saveLoop(task.appendingScopeStep(for: try parseUUID(args["discovery"], field: "discovery"), title: try text()))
    case "revise-goal": try saveLoop(task.revisingGoal(try text()))
    case "revise-step":
      try saveLoop(task.revisingStep(try parseUUID(args["step"], field: "step"), text: try text()))
    case "refresh":
      task = try task.preparingRefresh(try parseUUID(args["step"], field: "step"))
      try saveLoop(task)
      try await startLoopAttempt(task, feedback: task.feedback)
    case "start":
      guard task.phase == .planReady, task.repair == nil else { throw MCPToolFailure("Start requires a ready step plan. Use refresh for an existing report.") }
      try await startLoopAttempt(task, feedback: task.feedback)
    case "retry": try await retryLoop(taskID, prompt: try text(), decision: LoopDecisionContext(task))
    case "accept":
      guard let live = LoopGit.liveSnapshot(directory: task.directory),
        live.fingerprint == task.attempts.last?.snapshot.fingerprint else {
        throw MCPToolFailure("Current files differ from this report. Refresh before accepting.")
      }
      let accepted = task.accepting()
      guard accepted != task else { throw MCPToolFailure("This report cannot be accepted. Read its current inputs and verification.") }
      try saveLoop(accepted)
    case "next":
      let next = task.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
      guard next != task else { throw MCPToolFailure("Accept the current fresh report and resolve blockers before opening the next step.") }
      try saveLoop(next)
    case "finish":
      guard !task.hasUncoveredScope else { throw MCPToolFailure("New scope acceptance has not been verified. Old passing checks cannot fulfill it.") }
      guard task.sharedContext.steps.allSatisfy({ $0.acceptanceIsCurrent }) else {
        throw MCPToolFailure("Every step needs a current accepted report before finishing.")
      }
      let completed = task.completing()
      guard completed != task else {
        throw MCPToolFailure("This task cannot be completed. Resolve blockers and accept every current report first.")
      }
      try saveLoop(completed)
    case "reopen": try saveLoop(task.reopening(reason: try text()))
    case "ask":
      let role = LoopTileBinding.Role(rawValue: args["role"]?.stringValue ?? "doc") ?? .doc
      let stepID = args["step"]?.stringValue.flatMap(UUID.init(uuidString:)) ?? task.activeStepID
      let target = task.sharedContext.steps.first { $0.id == stepID }
      guard let target else { throw MCPToolFailure("Step not in adopted plan.") }
      var context = LoopFeedbackContext(task: task, tileID: task.docTileID, role: role)
      context.stepID = stepID
      if role != .doc {
        guard let attempt = target.attempts.last,
          let tile = role == .code ? target.codeTileID : target.verificationTileID else {
          throw MCPToolFailure("This step has no output to discuss yet.")
        }
        context.tileID = tile
        context.attemptID = attempt.id
        context.codeFingerprint = attempt.snapshot.fingerprint
      }
      try await submitLoopFeedback(context, intent: .ask, text: try text())
    default: throw MCPToolFailure("Unknown action.")
    }
  }

  private func requireLoopCommandVersion(_ args: JSONValue, task: LoopTask) throws {
    guard args["expected"]?.stringValue == (try loopCommandToken(task)) else {
      throw MCPToolFailure("Shared task context changed. Read loop.context again before applying this command.")
    }
  }

  private func loopCommandToken(_ task: LoopTask) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    // Bind all facts, including run, acceptance, history and permissions. Merely
    // viewing an older plan or attempt does not invalidate a caller's context.
    var canonical = task
    canonical.selectedRevision = canonical.activeRevision
    canonical.selectedAttempt = canonical.attempts.count - 1
    canonical.newerPlanUnseen = false
    let permission = ManagedAgentSessionStore.shared.entries[task.sourceTileID]?.permission?.id.uuidString ?? ""
    var data = try encoder.encode(canonical)
    data.append(Data(permission.utf8))
    return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }

  /// A compact prompt projection; the status tool also returns complete records.
  func loopSharedAgentContext(_ task: LoopTask) -> JSONValue {
    let c = task.sharedContext
    return ["task_id": .string(c.taskID.uuidString), "context_version": .number(Double(c.version)),
      "goal": .string(c.goal), "understanding": .string(c.understanding), "acceptance": .string(c.acceptance),
      "active_step_id": .string(c.activeStepID.uuidString),
      "scope": (try? JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(c.scope))) ?? .null,
      "completion_count": .number(Double(c.completions.count)),
      "reopen_count": .number(Double(c.reopens.count)),
      "steps": .array(c.steps.map { step in
        ["id": .string(step.id.uuidString), "name": .string(step.name),
          "input_version": .number(Double(step.inputVersion)), "needs_refresh": .bool(step.needsRefresh),
          "accepted_current": .bool(step.acceptanceIsCurrent),
          "summary": .string(step.attempts.last?.groups.map(\.intent).joined(separator: "\n") ?? ""),
          "checks": .array((step.attempts.last?.checks ?? []).map { check in
            ["command": .string(check.command), "verdict": .string(check.verdict),
              "applies_to_current_inputs": .bool(step.checksAreCurrent)]
          })]
      }), "recent_discussion": .array(c.feedbackMessages.suffix(8).map {
        ["step_id": .string($0.context.stepID?.uuidString ?? ""), "text": .string($0.text), "reply": .string($0.reply)]
      })]
  }
}
