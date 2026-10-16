import Foundation
import MosaicCore
import MosaicMCP

struct LoopHostedCheck {
  let sourceID: UUID
  let taskID: UUID
  let runID: UUID?
  let command: String
  let purpose: String
  let process: LoopCheckProcess
  let result: Task<JSONValue, Error>
  var finished = false
}

extension MosaicAgentServer {
  func cancelLoopChecks(source: UUID) {
    for check in loopHostedChecks.values where check.sourceID == source && !check.finished { check.process.cancel() }
    managedAgents?.revokePendingPermission(source)
  }

  func loopRunCheckTool() -> MCPTool {
    MCPTool(name: "mosaic_loop_run_check",
      description: "In a Mosaic-managed session, ask the user to approve an exact check command, run it in this task's directory and record real output/exit status against the captured code. Requires an approved implementation step and mosaic_loop_change first. Reuse check_id for retries; never submit the same evidence again through mosaic_loop_check.",
      inputSchema: objectSchema(properties: [
        "task_id": stringProperty("Current task UUID."), "run_id": stringProperty("Current run UUID."),
        "check_id": stringProperty("A new UUID for this check; reuse unchanged on transport retry."),
        "command": stringProperty("Exact foreground zsh command. No detached/background work."),
        "purpose": stringProperty("Behavior this command is intended to verify.")
      ], required: ["task_id", "run_id", "check_id", "command", "purpose"])) { @MainActor [weak self] args in
        guard let self else { throw MCPToolFailure("Mosaic 已关闭。") }
        return try await self.runLoopCheck(args)
      }
  }

  private func runLoopCheck(_ args: JSONValue) async throws -> JSONValue {
    let task = try checkedLoop(args, phase: .implementing)
    let id = try parseUUID(args["check_id"], field: "check_id")
    let command = try requireNonEmpty(args["command"], field: "command")
    let purpose = try requireNonEmpty(args["purpose"], field: "purpose")
    guard command.utf8.count <= 16_000, purpose.utf8.count <= 4000,
      !command.contains("\0"), !purpose.contains("\0") else { throw MCPToolFailure("检查命令或说明过长或包含无效字符。") }
    if let existing = loopHostedChecks[id] {
      guard existing.taskID == task.id, existing.runID == task.runID,
        existing.command == command, existing.purpose == purpose else {
        throw MCPToolFailure("check_id 已用于另一个检查；不能改变原请求。")
      }
      return try await existing.result.value
    }
    guard task.showsChange, task.attempts.last?.id == task.runID,
      let coordinator = managedAgents, coordinator.owns(task.sourceTileID),
      !loopHostedChecks.values.contains(where: { $0.sourceID == task.sourceTileID && !$0.finished }) else {
      throw MCPToolFailure("请在受控会话中先记录本步骤的 Code，并等待上一个检查结束。")
    }
    // Keep IDs for the whole run, including failures and refusals. A rejected
    // ID cannot silently become a fresh execution on retry.
    if loopHostedChecks.count >= 128 {
      let old = loopHostedChecks.filter {
        guard $0.value.finished else { return false }
        let task = loopTask($0.value.taskID)
        return task?.isOpen != true || task?.runID != $0.value.runID
      }.keys
      for key in old { loopHostedChecks[key] = nil }
      guard loopHostedChecks.count < 128 else { throw MCPToolFailure("检查记录已达本次会话上限，请结束本轮后再继续。") }
    }
    let process = LoopCheckProcess()
    let result = Task { @MainActor [weak self] () throws -> JSONValue in
      guard let self else { throw MCPToolFailure("Mosaic 已关闭。") }
      defer { self.loopHostedChecks[id]?.finished = true }
      guard let environment = await coordinator.approveLoopCheck(task, command: command, purpose: purpose) else {
        throw MCPToolFailure("检查未获批准，或原步骤的执行许可已撤回。")
      }
      let before = await Task.detached { LoopGit.liveSnapshot(directory: task.directory) }.value
      let current = try self.checkedLoop(args, phase: .implementing)
      guard let before, before == task.attempts.last?.snapshot,
        current.attempts.last?.snapshot == before else {
        throw MCPToolFailure("批准期间代码已变化，请重新记录 Code，再提交新的检查。")
      }
      let execution = try await process.run(command: command, directory: task.directory, environment: environment)
      let after = await Task.detached { LoopGit.liveSnapshot(directory: task.directory) }.value
      let stable = after == before
      var exitCode = stable ? execution.exitCode : nil
      var reason = execution.interruption ?? (stable ? nil : "检查期间代码发生变化，结果不能证明当前 Code。")
      let evidence = purpose + "\n" + execution.output + (reason.map { "\nMosaic：" + $0 } ?? "")
      var verdict = exitCode.map { $0 == 0 ? "通过" : "失败" } ?? "结果未知"
      var recorded = false
      if let latest = self.loopTask(task.id), let runID = task.runID,
        let owner = latest.attempts.first(where: { $0.id == runID })
          ?? latest.keptSteps.flatMap(\.attempts).first(where: { $0.id == runID }) {
        let matches = stable && owner.snapshot == before
        let withdrawn = !self.store.state.canvas.loopArmed.contains(task.sourceTileID)
          || latest.phase != .implementing || !self.loopConnections.isReady(tileID: task.sourceTileID)
        let updated = latest.recordingCheck(command: command, exitCode: matches ? exitCode : nil,
          evidence: evidence, verdict: matches ? verdict : "结果未知", whileClosed: withdrawn,
          attemptID: runID, attachSnapshot: matches)
        if updated != latest {
          if !matches {
            exitCode = nil; verdict = "结果未知"
            reason = reason ?? "Code 记录已变化，检查只属于原代码版本。"
          }
          try self.saveLoop(updated)
          recorded = true
        }
      }
      return ["check_id": .string(id.uuidString), "recorded": .bool(recorded),
        "command": .string(command), "verdict": .string(verdict),
        "exit_code": exitCode.map { .number(Double($0)) } ?? .null,
        "output": .string(execution.output), "reason": reason.map(JSONValue.string) ?? .null,
        "output_truncated": .bool(execution.truncated),
        "next": .string(recorded ? "Check recorded for the original attempt only. Stop and wait for the user; this does not approve another step."
          : "The original attempt is no longer current. Result was not applied. Stop; this does not approve another step.")]
    }
    loopHostedChecks[id] = .init(sourceID: task.sourceTileID, taskID: task.id, runID: task.runID,
      command: command, purpose: purpose, process: process, result: result)
    return try await result.value
  }
}
