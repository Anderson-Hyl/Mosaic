import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import IdentifiedCollections
import MosaicCore
import MosaicMCP
import MosaicPersistence
import Testing
@testable import MosaicFeatures

@Suite(.dependencies {
  $0.uuid = .incrementing
  $0.date.now = Date(timeIntervalSince1970: 0)
  try $0.bootstrapDatabase()
})
@MainActor
struct LoopFlowTests {
  @MainActor struct Harness {
    let store: StoreOf<AppFeature>
    let server: MosaicAgentServer
    let source: UUID
    let session: String
    let launch: UUID
    let bridge: UUID

    func event(_ name: String, prompt: String = "", id: String = "turn-1", extra: [String: JSONValue] = [:]) async throws -> JSONValue {
      var event: [String: JSONValue] = ["hookEventName": .string(name), "sessionId": .string(session),
        "promptId": .string(id), "prompt": .string(prompt), "cwd": "/tmp", "toolUseId": .string(UUID().uuidString)]
      event.merge(extra) { _, new in new }
      return try await call("mosaic_loop_event", ["event": .object(event), "source_tile_id": .string(source.uuidString)])
    }
    func call(_ name: String, _ args: JSONValue) async throws -> JSONValue {
      let tool = try #require(server.makeTools().first { $0.name == name })
      var arguments = args.objectValue ?? [:]
      arguments["source_tile_id"] = .string(source.uuidString)
      arguments["launch_id"] = .string(launch.uuidString)
      arguments["instance_id"] = .string(server.loopConnections.instanceID.uuidString)
      arguments["protocol_version"] = .number(Double(LoopConnectionState.protocolVersion))
      arguments["bridge_id"] = .string(bridge.uuidString)
      return try await tool.handler(.object(arguments))
    }
    var task: LoopTask { store.state.canvas.loopTasks.last! }
    func plan(_ text: String) async throws {
      _ = try await call("mosaic_loop_plan", ["task_id": .string(task.id.uuidString), "run_id": .string(task.runID!.uuidString),
        "understanding": .string(text), "acceptance": "空房间显示提示，有内容时隐藏", "steps": ["实现空房间提示", "验证非空状态"]])
    }
  }

  func harness(runtime: TerminalRuntimeClient = .unavailable, directory: String = "/tmp", ready: Bool = true) async throws -> Harness {
    let snapshot = try await RoomStore.seedDemoRoom()
    let id = UUID(), session = UUID()
    let source = CanvasNode(id: .init(rawValue: id), kind: .agent, title: "Grok", frame: .zero,
      content: AgentTileConfiguration(tool: .grok, sessionID: session, workingDirectory: directory).contentValue)
    let store = Store(initialState: AppFeature.State(phase: .ready,
      canvas: CanvasFeature.State(nodes: IdentifiedArray(uniqueElements: [source])), roomID: snapshot.roomID)) { AppFeature() }
    let connections = LoopConnectionState()
    let launch = connections.register(tileID: id)
    let h = Harness(store: store, server: MosaicAgentServer(store: store, terminalRuntime: runtime, loopConnections: connections),
      source: id, session: session.uuidString.lowercased(), launch: launch, bridge: UUID())
    _ = try await h.event("session_start", extra: ["cwd": .string(directory)])
    if ready { _ = try await h.call("mosaic_loop_transport", ["state": "listed"]) }
    return h
  }

  @Test func ordinaryPromptCreatesGoalAndPlanCannotWrite() async throws {
    let h = try await harness()
    let initial = try await h.call("mosaic_loop_status", [:])
    #expect(initial["connected"]?.boolValue == true)
    #expect(initial["enabled"]?.boolValue == false)
    #expect(initial["task"] == nil)
    try h.server.setLoopEnabled(.init(rawValue: h.source), enabled: true)
    // A stale view may repeat the same enable request. It must not toggle off.
    try h.server.setLoopEnabled(.init(rawValue: h.source), enabled: true)
    let armed = try await h.call("mosaic_loop_status", [:])
    #expect(armed["enabled"]?.boolValue == true)
    #expect(h.store.state.canvas.loopTasks.isEmpty)
    let prompt = "新建 room 后是空白的，请增加一些内容告知用户正在发生什么"
    _ = try await h.event("user_prompt_submit", prompt: prompt)
    #expect(h.task.revisions.first?.goal == prompt)
    #expect(h.task.phase == .planning)
    let planning = try await h.call("mosaic_loop_status", [:])
    #expect(planning["task"]?["phase"]?.stringValue == "planning")
    #expect(h.store.state.canvas.nodes.filter { $0.kind.isLoop }.map(\.kind) == [.loopDoc])
    let denied = try await h.event("pre_tool_use", extra: ["toolName": "search_replace"])
    #expect(denied["decision"]?.stringValue == "deny")
    let read = try await h.event("pre_tool_use", extra: ["toolName": "read_file"])
    #expect(read["decision"] == nil)
    try await h.plan("先明确空状态行为")
    _ = try await h.event("stop")
    #expect(h.task.phase == .planReady)
    #expect(!h.task.showsChange && !h.task.showsVerification)
    let shell = try await h.event("pre_tool_use", extra: ["toolName": "run_terminal_command"])
    #expect(shell["decision"]?.stringValue == "deny")
  }

  @Test func enableRequiresBothLiveChannelsAndDisableRevokesTheActualPolicy() async throws {
    let h = try await harness(ready: false)
    let source = CanvasNodeID(rawValue: h.source)
    #expect(throws: MCPToolFailure.self) { try h.server.setLoopEnabled(source, enabled: true) }
    #expect(!h.store.state.canvas.loopArmed.contains(h.source))
    _ = try await h.call("mosaic_loop_transport", ["state": "listed"])
    try h.server.setLoopEnabled(source, enabled: true)
    _ = try await h.event("user_prompt_submit", prompt: "给空房间增加提示")
    #expect(h.task.phase == .planning)
    let write = try await h.event("pre_tool_use", extra: ["toolName": "search_replace"])
    #expect(write["decision"]?.stringValue == "deny")
    try h.server.setLoopEnabled(source, enabled: false)
    try h.server.setLoopEnabled(source, enabled: false)
    let status = try await h.call("mosaic_loop_status", [:])
    #expect(status["enabled"]?.boolValue == false)
    let read = try await h.event("pre_tool_use", extra: ["toolName": "read_file"])
    #expect(read["decision"]?.stringValue == "deny")
    await #expect(throws: MCPToolFailure.self) { try await h.plan("已失效的产出") }
  }

  @Test func feedbackAppendsPlanAndRejectsLateResults() async throws {
    let h = try await harness()
    h.store.send(.canvas(.loopArmToggled(.init(rawValue: h.source))))
    _ = try await h.event("user_prompt_submit", prompt: "空房间")
    let oldRun = h.task.runID!
    try await h.plan("第一版")
    let oldDecision = LoopDecisionContext(h.task)
    _ = try await h.event("stop")
    _ = try await h.event("user_prompt_submit", prompt: "只需要一句提示", id: "turn-2")
    _ = try await h.event("stop_cancelled", id: "turn-1")
    #expect(h.task.phase == .planning)
    await #expect(throws: MCPToolFailure.self) {
      _ = try await h.call("mosaic_loop_plan", ["task_id": .string(h.task.id.uuidString), "run_id": .string(oldRun.uuidString),
        "understanding": "晚到", "acceptance": "旧验收", "steps": ["旧步骤"]])
    }
    try await h.plan("第二版")
    do {
      try await h.server.advanceLoop(h.task.id, decision: oldDecision)
      Issue.record("An old plan click must not approve the replacement plan.")
    } catch {
      #expect(error.localizedDescription.contains("计划或尝试已更新"))
    }
    #expect(h.task.revisions.map(\.understanding) == ["第一版", "第二版"])
    #expect(h.task.revisions.allSatisfy { $0.goal == "空房间" })
    #expect(h.task.activeRevision == 1)
    h.store.send(.canvas(.loopRevisionSelected(h.task.id, 0)))
    #expect(h.task.adoptedPlan?.understanding == "第二版")
  }

  @Test func disabledLoopIgnoresPromptAndClosingDoesNotDeleteTask() async throws {
    let h = try await harness()
    _ = try await h.event("user_prompt_submit", prompt: "普通请求")
    #expect(h.store.state.canvas.loopTasks.isEmpty)
    _ = try await h.event("stop")
    h.store.send(.canvas(.loopArmToggled(.init(rawValue: h.source))))
    _ = try await h.event("user_prompt_submit", prompt: "真实请求")
    h.store.send(.canvas(.loopArmToggled(.init(rawValue: h.source))))
    #expect(h.task.phase == .stopping)
    await #expect(throws: MCPToolFailure.self) { try await h.plan("过期计划不能采用") }
    let denied = try await h.event("pre_tool_use", extra: ["toolName": "read_file"])
    #expect(denied["decision"]?.stringValue == "deny")
    _ = try await h.event("stop")
    #expect(h.task.phase == .paused)
    _ = try await h.event("user_prompt_submit", prompt: "普通跟进", id: "turn-2")
    #expect(h.task.revisions.first?.goal == "真实请求")
    #expect(h.task.phase == .paused)
  }

  @Test func cancelledPlanningCanResumeAndDuplicatePromptDoesNotRestart() async throws {
    let h = try await harness()
    h.store.send(.canvas(.loopArmToggled(.init(rawValue: h.source))))
    _ = try await h.event("user_prompt_submit", prompt: "目标")
    let run = h.task.runID
    _ = try await h.event("user_prompt_submit", prompt: "目标")
    #expect(h.task.runID == run)
    _ = try await h.event("stop_cancelled")
    #expect(h.task.phase == .paused)
    _ = try await h.event("user_prompt_submit", prompt: "继续规划", id: "turn-2")
    #expect(h.task.phase == .planning)
    #expect(h.store.state.canvas.loopTasks.count == 1)
  }
  @Test func implementationRequiresStartAndExecutedEvidence() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("mosaic-loop-flow-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    func git(_ arguments: [String]) throws {
      let process = Process()
      process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
      process.arguments = ["-C", root.path] + arguments
      process.standardOutput = FileHandle.nullDevice
      process.standardError = FileHandle.nullDevice
      try process.run(); process.waitUntilExit()
      #expect(process.terminationStatus == 0)
    }
    try git(["init", "-q"])
    try "before\n".write(to: root.appendingPathComponent("state.txt"), atomically: true, encoding: .utf8)
    try git(["add", "."])
    try git(["-c", "user.name=LoopTest", "-c", "user.email=test@example.invalid", "-c", "commit.gpgsign=false", "commit", "-qm", "baseline"])
    var sent = ""
    var runtime = TerminalRuntimeClient.unavailable
    runtime.isRunning = { _ in true }
    runtime.sendLoopInput = { _, _, text, submit in
      sent = text
      return .init(byteCount: text.utf8.count, submitted: submit)
    }
    let h = try await harness(runtime: runtime, directory: root.path)
    h.store.send(.canvas(.loopArmToggled(.init(rawValue: h.source))))
    _ = try await h.event("user_prompt_submit", prompt: "改变状态", extra: ["cwd": .string(root.path)])
    try await h.plan("将 before 改为 after")
    _ = try await h.event("stop")
    #expect(sent.isEmpty)
    try await h.server.advanceLoop(h.task.id)
    #expect(!sent.isEmpty)
    _ = try await h.event("user_prompt_submit", prompt: sent, id: "implementation")
    #expect(h.task.phase == .implementing)
    #expect(h.task.attempts.count == 1)
    try "after\n".write(to: root.appendingPathComponent("state.txt"), atomically: true, encoding: .utf8)
    let identity: [String: JSONValue] = ["task_id": .string(h.task.id.uuidString), "run_id": .string(h.task.runID!.uuidString)]
    _ = try await h.call("mosaic_loop_change", .object(identity.merging(["summary": "状态已更新"]) { _, new in new }))
    #expect(h.task.groups.flatMap(\.files).contains { $0.patch.contains("+after") })
    let command = "test -f state.txt"
    let input: [String: JSONValue] = ["toolName": "run_terminal_command", "toolUseId": "evidence-1", "toolInput": ["command": .string(command)]]
    _ = try await h.event("pre_tool_use", id: "", extra: input)
    _ = try await h.event("post_tool_use", id: "", extra: input.merging(["toolResult": ["type": "Bash", "exit_code": 0, "output_for_prompt": ""]]) { _, new in new })
    _ = try await h.call("mosaic_loop_check", .object(identity.merging(["command": .string(command), "evidence_id": "evidence-1", "evidence": "文件存在"]) { _, new in new }))
    #expect(h.task.checks.last?.exitCode == 0)
    _ = try await h.event("stop", id: "implementation")
    #expect(h.task.phase == .awaitingReview)
    let oldSnapshot = h.task.snapshot
    try await h.server.retryLoop(h.task.id, prompt: "再调整一次")
    #expect(h.task.attempts.count == 2)
    #expect(h.task.attempts[0].snapshot == oldSnapshot)
    #expect(h.task.attempts[0].checks.count == 1)
    #expect(h.task.attempts[1].checks.isEmpty)
    let delayedStart = sent
    try h.server.toggleLoop(.init(rawValue: h.source))
    #expect(sent == "\u{03}")
    #expect(h.task.phase == .stopping)
    _ = try await h.event("stop_cancelled", id: "implementation")
    #expect(h.task.phase == .paused)
    let rejected = try await h.event("user_prompt_submit", prompt: delayedStart, id: "late-start")
    #expect(rejected["decision"]?.stringValue == "block")
    try h.server.toggleLoop(.init(rawValue: h.source))
    let stillRejected = try await h.event("user_prompt_submit", prompt: delayedStart, id: "late-start")
    #expect(stillRejected["decision"]?.stringValue == "block")
    #expect(h.task.phase == .paused)
  }

  @Test func emptyRoomResponsesShareTheJudgmentAfterTheTurnStops() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("mosaic-loop-gap-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    func git(_ arguments: [String]) throws {
      let process = Process()
      process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
      process.arguments = ["-C", root.path] + arguments
      process.standardOutput = FileHandle.nullDevice
      process.standardError = FileHandle.nullDevice
      try process.run()
      process.waitUntilExit()
      #expect(process.terminationStatus == 0)
    }
    try git(["init", "-q"])
    try "before\n".write(to: root.appendingPathComponent("state.txt"), atomically: true, encoding: .utf8)
    try git(["add", "."])
    try git(["-c", "user.name=LoopTest", "-c", "user.email=test@example.invalid", "-c", "commit.gpgsign=false", "commit", "-qm", "baseline"])
    var sent = ""
    var runtime = TerminalRuntimeClient.unavailable
    runtime.isRunning = { _ in true }
    runtime.sendLoopInput = { _, _, text, submit in
      sent = text
      return .init(byteCount: text.utf8.count, submitted: submit)
    }
    let h = try await harness(runtime: runtime, directory: root.path)
    h.store.send(.canvas(.loopArmToggled(.init(rawValue: h.source))))
    _ = try await h.event("user_prompt_submit", prompt: "为空房间增加清楚的开始引导。", extra: ["cwd": .string(root.path)])
    let planned = try await h.call("mosaic_loop_plan", [
      "task_id": .string(h.task.id.uuidString), "run_id": .string(h.task.runID!.uuidString),
      "understanding": .string("普通空房间需要自己的显示条件。"),
      "acceptance": .string("空房间显示引导，创建后隐藏。"),
      "steps": [.string("接入画布空态"), .string("核对创建与隐藏")],
      "observation_gap": .string("创建后隐藏引导仍待观察"),
    ])
    #expect(planned["judgment"] == nil)
    #expect(h.task.adoptedPlan?.observationGap == "创建后隐藏引导仍待观察")
    #expect(h.task.adoptedPlan?.stepTitle == "接入画布空态")
    _ = try await h.event("stop")
    #expect(h.task.phase == .planReady)
    #expect(LoopStepProjection.current(h.task) == nil)
    try await h.server.advanceLoop(h.task.id)
    #expect(sent.hasPrefix("Mosaic：用户已开始这一步。"))
    _ = try await h.event("user_prompt_submit", prompt: sent, id: "implementation")
    try "after\n".write(to: root.appendingPathComponent("state.txt"), atomically: true, encoding: .utf8)
    let identity: [String: JSONValue] = [
      "task_id": .string(h.task.id.uuidString), "run_id": .string(h.task.runID!.uuidString),
    ]
    let changed = try await h.call("mosaic_loop_change", .object(identity.merging(["summary": .string("接入空态刷新。")]) { _, new in new }))
    #expect(changed["judgment"] == nil)
    let command = "test -f state.txt"
    let input: [String: JSONValue] = [
      "toolName": "run_terminal_command", "toolUseId": "evidence-gap", "toolInput": ["command": .string(command)],
    ]
    _ = try await h.event("pre_tool_use", id: "", extra: input)
    _ = try await h.event("post_tool_use", id: "", extra: input.merging([
      "toolResult": ["type": "Bash", "exit_code": 0, "output_for_prompt": ""],
    ]) { _, new in new })
    let checked = try await h.call("mosaic_loop_check", .object(identity.merging([
      "command": .string(command), "evidence_id": "evidence-gap", "evidence": .string("文件存在"),
    ]) { _, new in new }))
    #expect(checked["judgment"] == nil)
    #expect(h.task.phase == .implementing)
    _ = try await h.event("stop", id: "implementation")
    let step = try #require(LoopStepProjection.current(h.task))
    #expect(step.judgment == "人工观察未完成")
    #expect(step.headline == "第 1 / 2 步 · 人工观察未完成")
    #expect(step.planVersion == 1)
    #expect(step.attemptNumber == 1)
    #expect(step.decision == .limitedAccept(limitation: "创建后隐藏引导仍待观察"))
    let status = try await h.call("mosaic_loop_status", [:])
    #expect(status["task"]?["judgment"]?.stringValue == step.judgment)
    #expect(status["task"]?["headline"]?.stringValue == step.headline)
    #expect(status["task"]?["plan_version"]?.numberValue == 1)
    #expect(status["task"]?["code_version"]?.stringValue == step.codeVersion)
    #expect(status["task"]?["limitation"]?.stringValue == "创建后隐藏引导仍待观察")
    #expect(status["task"]?["next"]?.stringValue?.contains(step.headline) == true)
    #expect(status["task"]?["next"]?.stringValue?.contains("do not start the next step") == true)
    let surfaces = [
      LoopPresentation.doc(h.task), LoopPresentation.code(h.task), LoopPresentation.verification(h.task, live: nil),
    ]
    #expect(surfaces[0].contains { $0.text == step.headline })
    #expect(surfaces[1].contains { $0.text == step.judgment })
    #expect(surfaces[1].contains { $0.text == "行为验证：test -f state.txt" })
    #expect(surfaces[1].contains { $0.text == "结论" })
    #expect(h.store.state.canvas.nodes.contains { $0.kind == .loopCode })
    #expect(!h.store.state.canvas.nodes.contains { $0.kind == .loopVerification })
    #expect(surfaces[2].contains { $0.text == step.judgment })
    #expect(surfaces[2].contains { $0.text == "改动：接入空态刷新。" })
    let identityLine = "尝试 1 · 计划 v1 · \(step.codeVersion)"
    for surface in surfaces {
      #expect(surface.contains { $0.text == identityLine })
      #expect(surface.contains { $0.text == "限制：创建后隐藏引导仍待观察" })
    }
    let attempts = h.task.attempts.count
    h.store.send(.canvas(.loopObservationRecorded(h.task.id, planRevision: h.task.activeRevision, "创建后引导还在。")))
    #expect(h.task.phase == .awaitingReview)
    #expect(h.task.acceptance == nil)
    #expect(h.task.attempts.count == attempts)
    #expect(LoopStepProjection.current(h.task)?.judgment == "人工观察未完成")
    h.store.send(.canvas(.loopLimitedAccept(h.task.id, planRevision: h.task.activeRevision)))
    let accepted = try #require(h.task.acceptance)
    #expect(accepted.attemptID == h.task.attempts.last?.id)
    #expect(accepted.planRevision == h.task.activeRevision)
    #expect(accepted.codeFingerprint == h.task.snapshot.fingerprint)
    #expect(accepted.limitation == "创建后隐藏引导仍待观察")
    #expect(h.task.phase == .awaitingReview)
    #expect(h.task.attempts.count == attempts)
    let after = try await h.call("mosaic_loop_status", [:])
    #expect(after["task"]?["judgment"]?.stringValue == "已接受")
    #expect(after["task"]?["headline"]?.stringValue == "第 1 / 2 步 · 已接受")
    #expect(after["task"]?["next"]?.stringValue?.contains("do not start the next step") == true)
    h.store.send(.canvas(.loopLimitedAccept(h.task.id, planRevision: h.task.activeRevision)))
    #expect(h.task.acceptance == accepted)
  }

  @Test func missingForegroundSessionCannotClaimToHaveStopped() async throws {
    let h = try await harness()
    try h.server.toggleLoop(.init(rawValue: h.source))
    _ = try await h.event("user_prompt_submit", prompt: "目标")
    try h.server.toggleLoop(.init(rawValue: h.source))
    #expect(h.task.phase == .executionUnknown)
    #expect(!h.store.state.canvas.loopArmed.contains(h.source))
    _ = try await h.event("stop_cancelled")
    #expect(h.task.phase == .paused)
  }

  @Test func offReturnsToOrdinaryConversationAndOnWaitsForNextTurn() async throws {
    let h = try await harness()
    let id = CanvasNodeID(rawValue: h.source)
    try h.server.toggleLoop(id)
    _ = try await h.event("user_prompt_submit", prompt: "目标")
    try h.server.toggleLoop(id)
    _ = try await h.event("stop_cancelled")
    _ = try await h.event("user_prompt_submit", prompt: "普通请求", id: "ordinary")
    let ordinaryWrite = try await h.event("pre_tool_use", id: "", extra: ["toolName": "search_replace"])
    #expect(ordinaryWrite["decision"] == nil)
    try h.server.toggleLoop(id)
    let stillOrdinary = try await h.event("pre_tool_use", id: "", extra: ["toolName": "run_terminal_command"])
    #expect(stillOrdinary["decision"] == nil)
    #expect(h.task.phase == .paused)
    _ = try await h.event("stop", id: "ordinary")
    _ = try await h.event("user_prompt_submit", prompt: "新的受控请求", id: "controlled")
    #expect(h.task.phase == .planning)
    let controlledWrite = try await h.event("pre_tool_use", id: "", extra: ["toolName": "search_replace"])
    #expect(controlledWrite["decision"]?.stringValue == "deny")
  }

  @Test func stopRequestWithoutAcknowledgmentExpiresToUnknown() async throws {
    var runtime = TerminalRuntimeClient.unavailable
    runtime.sendLoopInput = { _, _, text, submit in .init(byteCount: text.utf8.count, submitted: submit) }
    let h = try await harness(runtime: runtime)
    try h.server.toggleLoop(.init(rawValue: h.source))
    _ = try await h.event("user_prompt_submit", prompt: "目标")
    try h.server.toggleLoop(.init(rawValue: h.source))
    #expect(h.task.phase == .stopping)
    let now = Date().addingTimeInterval(11)
    h.server.loopConnections.bridgeConnected(tileID: h.source, bridgeID: h.bridge, listed: false, now: now)
    h.server.checkLoopConnections(now: now)
    #expect(h.task.phase == .executionUnknown)
    _ = try await h.event("stop_cancelled")
    #expect(h.task.phase == .paused)
  }

  @Test func hookAloneDoesNotEnableLoopOrCreateGoal() async throws {
    let h = try await harness(ready: false)
    #expect(!h.server.loopConnections.isReady(tileID: h.source))
    #expect(throws: MCPToolFailure.self) { try h.server.toggleLoop(.init(rawValue: h.source)) }
    // Even an old persisted ON intent must fail closed at the input boundary.
    h.store.send(.canvas(.loopArmToggled(.init(rawValue: h.source))))
    let response = try await h.event("user_prompt_submit", prompt: "不要直接实施")
    #expect(response["decision"]?.stringValue == "block")
    #expect(h.store.state.canvas.loopTasks.isEmpty)
    _ = try await h.call("mosaic_loop_transport", ["state": "listed"])
    #expect(h.server.loopConnections.isReady(tileID: h.source))
    _ = try await h.event("user_prompt_submit", prompt: "不要直接实施")
    #expect(h.task.phase == .planning)
  }

  @Test func quickOffOnNeverRevivesOldRun() async throws {
    let h = try await harness()
    let id = CanvasNodeID(rawValue: h.source)
    try h.server.toggleLoop(id)
    _ = try await h.event("user_prompt_submit", prompt: "目标")
    h.store.send(.canvas(.loopArmToggled(id)))
    h.store.send(.canvas(.loopArmToggled(id)))
    let newPrompt = try await h.event("user_prompt_submit", prompt: "不要自动发出去", id: "turn-2")
    #expect(newPrompt["decision"]?.stringValue == "block")
    let write = try await h.event("pre_tool_use", extra: ["toolName": "search_replace"])
    #expect(write["decision"]?.stringValue == "deny")
    await #expect(throws: MCPToolFailure.self) { try await h.plan("旧版") }
    _ = try await h.event("stop_cancelled")
    #expect(h.task.phase == .paused)
    _ = try await h.event("user_prompt_submit", prompt: "重新规划", id: "turn-2")
    #expect(h.task.phase == .planning)
    _ = try await h.event("stop_cancelled", id: "turn-1")
    #expect(h.task.phase == .planning)
  }

  @Test func disconnectRevokesRunAndReconnectDoesNotResume() async throws {
    let h = try await harness()
    try h.server.toggleLoop(.init(rawValue: h.source))
    _ = try await h.event("user_prompt_submit", prompt: "目标")
    h.server.checkLoopConnections(now: Date().addingTimeInterval(20))
    #expect(h.task.phase == .executionUnknown)
    await #expect(throws: MCPToolFailure.self) { try await h.plan("连接失效后的旧输出") }
    _ = try await h.call("mosaic_loop_transport", ["state": "listed"])
    #expect(h.server.loopConnections.isReady(tileID: h.source))
    #expect(h.task.phase == .executionUnknown)
    _ = try await h.event("stop_cancelled")
    #expect(h.task.phase == .paused)
  }

  @Test func otherInstanceAndOldTerminalLaunchCannotBind() async throws {
    let h = try await harness()
    let tool = try #require(h.server.makeTools().first { $0.name == "mosaic_loop_event" })
    await #expect(throws: MCPToolFailure.self) {
      _ = try await tool.handler(["source_tile_id": .string(h.source.uuidString), "launch_id": .string(h.launch.uuidString),
        "instance_id": .string(UUID().uuidString), "protocol_version": .number(Double(LoopConnectionState.protocolVersion)),
        "event": ["hookEventName": "session_start", "sessionId": "other"]])
    }
    h.server.loopConnections.register(tileID: h.source)
    await #expect(throws: MCPToolFailure.self) { _ = try await h.event("session_start") }
  }

  @Test func toolEventsNeedDispatchIdentityAndOldPromptCannotRestart() async throws {
    let h = try await harness()
    try h.server.toggleLoop(.init(rawValue: h.source))
    _ = try await h.event("user_prompt_submit", prompt: "目标")
    let missing = try await h.event("pre_tool_use", extra: ["toolName": "read_file", "toolUseId": ""])
    #expect(missing["decision"]?.stringValue == "deny")
    let first = try await h.event("pre_tool_use", extra: ["toolName": "read_file", "toolUseId": "once"])
    #expect(first["decision"] == nil)
    let repeated = try await h.event("pre_tool_use", extra: ["toolName": "read_file", "toolUseId": "once"])
    #expect(repeated["decision"]?.stringValue == "deny")
    try await h.plan("第一版")
    _ = try await h.event("stop")
    _ = try await h.event("user_prompt_submit", prompt: "第二版", id: "turn-2")
    let run = h.task.runID
    let old = try await h.event("user_prompt_submit", prompt: "目标")
    #expect(old["decision"]?.stringValue == "block")
    #expect(h.task.runID == run)
  }

}
