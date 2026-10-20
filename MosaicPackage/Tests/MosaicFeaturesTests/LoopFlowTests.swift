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
      // The adapter would heartbeat in production; tests must keep the lease
      // alive explicitly when they run slowly under parallel load.
      server.loopConnections.bridgeConnected(tileID: source, bridgeID: bridge, listed: false)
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
        "understanding": .string(text), "acceptance": "An empty room shows guidance; hidden once it has content", "steps": ["Implement empty-room guidance", "Verify the non-empty state"]])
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
    let prompt = "A new room is blank; add something that tells the user what is happening"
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
    try await h.plan("Clarify the empty-state behavior first")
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
    _ = try await h.event("user_prompt_submit", prompt: "Add guidance to empty rooms")
    #expect(h.task.phase == .planning)
    let write = try await h.event("pre_tool_use", extra: ["toolName": "search_replace"])
    #expect(write["decision"]?.stringValue == "deny")
    try h.server.setLoopEnabled(source, enabled: false)
    try h.server.setLoopEnabled(source, enabled: false)
    let status = try await h.call("mosaic_loop_status", [:])
    #expect(status["enabled"]?.boolValue == false)
    let read = try await h.event("pre_tool_use", extra: ["toolName": "read_file"])
    #expect(read["decision"]?.stringValue == "deny")
    await #expect(throws: MCPToolFailure.self) { try await h.plan("Output that is no longer valid") }
  }

  @Test func feedbackAppendsPlanAndRejectsLateResults() async throws {
    let h = try await harness()
    h.store.send(.canvas(.loopArmToggled(.init(rawValue: h.source))))
    _ = try await h.event("user_prompt_submit", prompt: "empty room")
    let oldRun = h.task.runID!
    try await h.plan("First revision")
    let oldDecision = LoopDecisionContext(h.task)
    _ = try await h.event("stop")
    _ = try await h.event("user_prompt_submit", prompt: "Only one line of guidance is needed", id: "turn-2")
    _ = try await h.event("stop_cancelled", id: "turn-1")
    #expect(h.task.phase == .planning)
    await #expect(throws: MCPToolFailure.self) {
      _ = try await h.call("mosaic_loop_plan", ["task_id": .string(h.task.id.uuidString), "run_id": .string(oldRun.uuidString),
        "understanding": "Arrived late", "acceptance": "Old acceptance", "steps": ["Old step"]])
    }
    try await h.plan("Second revision")
    do {
      try await h.server.advanceLoop(h.task.id, decision: oldDecision)
      Issue.record("An old plan click must not approve the replacement plan.")
    } catch {
      #expect(error.localizedDescription.contains("The plan or attempt was updated"))
    }
    #expect(h.task.revisions.map(\.understanding) == ["First revision", "Second revision"])
    #expect(h.task.revisions.allSatisfy { $0.goal == "empty room" })
    #expect(h.task.activeRevision == 1)
    h.store.send(.canvas(.loopRevisionSelected(h.task.id, 0)))
    #expect(h.task.adoptedPlan?.understanding == "Second revision")
  }

  @Test func disabledLoopIgnoresPromptAndClosingDoesNotDeleteTask() async throws {
    let h = try await harness()
    _ = try await h.event("user_prompt_submit", prompt: "Plain request")
    #expect(h.store.state.canvas.loopTasks.isEmpty)
    _ = try await h.event("stop")
    h.store.send(.canvas(.loopArmToggled(.init(rawValue: h.source))))
    _ = try await h.event("user_prompt_submit", prompt: "Real request")
    h.store.send(.canvas(.loopArmToggled(.init(rawValue: h.source))))
    #expect(h.task.phase == .stopping)
    await #expect(throws: MCPToolFailure.self) { try await h.plan("a stale plan cannot be adopted") }
    let denied = try await h.event("pre_tool_use", extra: ["toolName": "read_file"])
    #expect(denied["decision"]?.stringValue == "deny")
    _ = try await h.event("stop")
    #expect(h.task.phase == .paused)
    _ = try await h.event("user_prompt_submit", prompt: "Plain follow-up", id: "turn-2")
    #expect(h.task.revisions.first?.goal == "Real request")
    #expect(h.task.phase == .paused)
  }

  @Test func cancelledPlanningCanResumeAndDuplicatePromptDoesNotRestart() async throws {
    let h = try await harness()
    h.store.send(.canvas(.loopArmToggled(.init(rawValue: h.source))))
    _ = try await h.event("user_prompt_submit", prompt: "Goal")
    let run = h.task.runID
    _ = try await h.event("user_prompt_submit", prompt: "Goal")
    #expect(h.task.runID == run)
    _ = try await h.event("stop_cancelled")
    #expect(h.task.phase == .paused)
    _ = try await h.event("user_prompt_submit", prompt: "Keep planning", id: "turn-2")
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
    _ = try await h.event("user_prompt_submit", prompt: "Change state", extra: ["cwd": .string(root.path)])
    try await h.plan("Change before to after")
    _ = try await h.event("stop")
    #expect(sent.isEmpty)
    try await h.server.advanceLoop(h.task.id)
    #expect(!sent.isEmpty)
    _ = try await h.event("user_prompt_submit", prompt: sent, id: "implementation")
    #expect(h.task.phase == .implementing)
    #expect(h.task.attempts.count == 1)
    try "after\n".write(to: root.appendingPathComponent("state.txt"), atomically: true, encoding: .utf8)
    let identity: [String: JSONValue] = ["task_id": .string(h.task.id.uuidString), "run_id": .string(h.task.runID!.uuidString)]
    _ = try await h.call("mosaic_loop_change", .object(identity.merging(["summary": "The state was updated"]) { _, new in new }))
    #expect(h.task.groups.flatMap(\.files).contains { $0.patch.contains("+after") })
    let command = "test -f state.txt"
    let input: [String: JSONValue] = ["toolName": "run_terminal_command", "toolUseId": "evidence-1", "toolInput": ["command": .string(command)]]
    _ = try await h.event("pre_tool_use", id: "", extra: input)
    _ = try await h.event("post_tool_use", id: "", extra: input.merging(["toolResult": ["type": "Bash", "exit_code": 0, "output_for_prompt": ""]]) { _, new in new })
    _ = try await h.call("mosaic_loop_check", .object(identity.merging(["command": .string(command), "evidence_id": "evidence-1", "evidence": "The file exists"]) { _, new in new }))
    #expect(h.task.checks.last?.exitCode == 0)
    _ = try await h.event("stop", id: "implementation")
    #expect(h.task.phase == .awaitingReview)
    let oldSnapshot = h.task.snapshot
    try await h.server.retryLoop(h.task.id, prompt: "Adjust once more")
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
    _ = try await h.event("user_prompt_submit", prompt: "Add clear start guidance to an empty room.", extra: ["cwd": .string(root.path)])
    let planned = try await h.call("mosaic_loop_plan", [
      "task_id": .string(h.task.id.uuidString), "run_id": .string(h.task.runID!.uuidString),
      "understanding": .string("A plain empty room needs its own display condition."),
      "acceptance": .string("An empty room shows the guidance; hidden after a create."),
      "steps": [.string("Wire up the empty canvas state"), .string("Check create and hide")],
      "observation_gap": .string("guidance hiding after a create still to observe"),
    ])
    #expect(planned["judgment"] == nil)
    #expect(h.task.adoptedPlan?.observationGap == "guidance hiding after a create still to observe")
    #expect(h.task.adoptedPlan?.stepTitle == "Wire up the empty canvas state")
    _ = try await h.event("stop")
    #expect(h.task.phase == .planReady)
    #expect(LoopStepProjection.current(h.task) == nil)
    try await h.server.advanceLoop(h.task.id)
    #expect(sent.hasPrefix("Mosaic: the user started this step."))
    _ = try await h.event("user_prompt_submit", prompt: sent, id: "implementation")
    try "after\n".write(to: root.appendingPathComponent("state.txt"), atomically: true, encoding: .utf8)
    let identity: [String: JSONValue] = [
      "task_id": .string(h.task.id.uuidString), "run_id": .string(h.task.runID!.uuidString),
    ]
    let changed = try await h.call("mosaic_loop_change", .object(identity.merging(["summary": .string("Wire up the empty-state refresh.")]) { _, new in new }))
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
      "command": .string(command), "evidence_id": "evidence-gap", "evidence": .string("The file exists"),
    ]) { _, new in new }))
    #expect(checked["judgment"] == nil)
    #expect(h.task.phase == .implementing)
    _ = try await h.event("stop", id: "implementation")
    let step = try #require(LoopStepProjection.current(h.task))
    #expect(step.judgment == "human observation still open")
    #expect(step.headline == "Step 1 / 2 · human observation still open")
    #expect(step.planVersion == 1)
    #expect(step.attemptNumber == 1)
    #expect(step.decision == .limitedAccept(limitation: "guidance hiding after a create still to observe"))
    let status = try await h.call("mosaic_loop_status", [:])
    #expect(status["task"]?["judgment"]?.stringValue == step.judgment)
    #expect(status["task"]?["headline"]?.stringValue == step.headline)
    #expect(status["task"]?["plan_version"]?.numberValue == 1)
    #expect(status["task"]?["code_version"]?.stringValue == step.codeVersion)
    #expect(status["task"]?["limitation"]?.stringValue == "guidance hiding after a create still to observe")
    #expect(status["task"]?["next"]?.stringValue?.contains(step.headline) == true)
    #expect(status["task"]?["next"]?.stringValue?.contains("do not start the next step") == true)
    let surfaces = [
      LoopPresentation.doc(h.task), LoopPresentation.code(h.task), LoopPresentation.verification(h.task, live: nil),
    ]
    #expect(surfaces[0].contains { $0.text == step.headline })
    #expect(surfaces[1].contains { $0.text == step.judgment })
    #expect(surfaces[1].contains { $0.text == "Behavior check: test -f state.txt" })
    #expect(surfaces[1].contains { $0.text == "Verdict" })
    #expect(h.store.state.canvas.nodes.contains { $0.kind == .loopCode })
    #expect(!h.store.state.canvas.nodes.contains { $0.kind == .loopVerification })
    #expect(surfaces[2].contains { $0.text == step.judgment })
    #expect(surfaces[2].contains { $0.text == "Change: Wire up the empty-state refresh." })
    let identityLine = "Attempt 1 · plan v1 · \(step.codeVersion)"
    for surface in surfaces {
      #expect(surface.contains { $0.text == identityLine })
      #expect(surface.contains { $0.text == "Limit: guidance hiding after a create still to observe" })
    }
    let attempts = h.task.attempts.count
    h.store.send(.canvas(.loopObservationRecorded(h.task.id, planRevision: h.task.activeRevision, "The guidance is still there after a create.")))
    #expect(h.task.phase == .awaitingReview)
    #expect(h.task.acceptance == nil)
    #expect(h.task.attempts.count == attempts)
    #expect(LoopStepProjection.current(h.task)?.judgment == "human observation still open")
    h.store.send(.canvas(.loopLimitedAccept(h.task.id, planRevision: h.task.activeRevision)))
    let accepted = try #require(h.task.acceptance)
    #expect(accepted.attemptID == h.task.attempts.last?.id)
    #expect(accepted.planRevision == h.task.activeRevision)
    #expect(accepted.codeFingerprint == h.task.snapshot.fingerprint)
    #expect(accepted.limitation == "guidance hiding after a create still to observe")
    #expect(h.task.phase == .awaitingReview)
    #expect(h.task.attempts.count == attempts)
    let after = try await h.call("mosaic_loop_status", [:])
    #expect(after["task"]?["judgment"]?.stringValue == "Accepted")
    #expect(after["task"]?["headline"]?.stringValue == "Step 1 / 2 · Accepted")
    #expect(after["task"]?["next"]?.stringValue?.contains("do not start the next step") == true)
    h.store.send(.canvas(.loopLimitedAccept(h.task.id, planRevision: h.task.activeRevision)))
    #expect(h.task.acceptance == accepted)
  }

  @Test func missingForegroundSessionCannotClaimToHaveStopped() async throws {
    let h = try await harness()
    try h.server.toggleLoop(.init(rawValue: h.source))
    _ = try await h.event("user_prompt_submit", prompt: "Goal")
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
    _ = try await h.event("user_prompt_submit", prompt: "Goal")
    try h.server.toggleLoop(id)
    _ = try await h.event("stop_cancelled")
    _ = try await h.event("user_prompt_submit", prompt: "Plain request", id: "ordinary")
    let ordinaryWrite = try await h.event("pre_tool_use", id: "", extra: ["toolName": "search_replace"])
    #expect(ordinaryWrite["decision"] == nil)
    try h.server.toggleLoop(id)
    let stillOrdinary = try await h.event("pre_tool_use", id: "", extra: ["toolName": "run_terminal_command"])
    #expect(stillOrdinary["decision"] == nil)
    #expect(h.task.phase == .paused)
    _ = try await h.event("stop", id: "ordinary")
    _ = try await h.event("user_prompt_submit", prompt: "New controlled request", id: "controlled")
    #expect(h.task.phase == .planning)
    let controlledWrite = try await h.event("pre_tool_use", id: "", extra: ["toolName": "search_replace"])
    #expect(controlledWrite["decision"]?.stringValue == "deny")
  }

  @Test func stopRequestWithoutAcknowledgmentExpiresToUnknown() async throws {
    var runtime = TerminalRuntimeClient.unavailable
    runtime.sendLoopInput = { _, _, text, submit in .init(byteCount: text.utf8.count, submitted: submit) }
    let h = try await harness(runtime: runtime)
    try h.server.toggleLoop(.init(rawValue: h.source))
    _ = try await h.event("user_prompt_submit", prompt: "Goal")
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
    let response = try await h.event("user_prompt_submit", prompt: "Do not implement directly")
    #expect(response["decision"]?.stringValue == "block")
    #expect(h.store.state.canvas.loopTasks.isEmpty)
    _ = try await h.call("mosaic_loop_transport", ["state": "listed"])
    #expect(h.server.loopConnections.isReady(tileID: h.source))
    _ = try await h.event("user_prompt_submit", prompt: "Do not implement directly")
    #expect(h.task.phase == .planning)
  }

  @Test func quickOffOnNeverRevivesOldRun() async throws {
    let h = try await harness()
    let id = CanvasNodeID(rawValue: h.source)
    try h.server.toggleLoop(id)
    _ = try await h.event("user_prompt_submit", prompt: "Goal")
    h.store.send(.canvas(.loopArmToggled(id)))
    h.store.send(.canvas(.loopArmToggled(id)))
    let newPrompt = try await h.event("user_prompt_submit", prompt: "Do not send it automatically", id: "turn-2")
    #expect(newPrompt["decision"]?.stringValue == "block")
    let write = try await h.event("pre_tool_use", extra: ["toolName": "search_replace"])
    #expect(write["decision"]?.stringValue == "deny")
    await #expect(throws: MCPToolFailure.self) { try await h.plan("Old revision") }
    _ = try await h.event("stop_cancelled")
    #expect(h.task.phase == .paused)
    _ = try await h.event("user_prompt_submit", prompt: "Replan", id: "turn-2")
    #expect(h.task.phase == .planning)
    _ = try await h.event("stop_cancelled", id: "turn-1")
    #expect(h.task.phase == .planning)
  }

  @Test func disconnectRevokesRunAndReconnectDoesNotResume() async throws {
    let h = try await harness()
    try h.server.toggleLoop(.init(rawValue: h.source))
    _ = try await h.event("user_prompt_submit", prompt: "Goal")
    h.server.checkLoopConnections(now: Date().addingTimeInterval(20))
    #expect(h.task.phase == .executionUnknown)
    await #expect(throws: MCPToolFailure.self) { try await h.plan("Old output from the lost connection") }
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
    _ = try await h.event("user_prompt_submit", prompt: "Goal")
    let missing = try await h.event("pre_tool_use", extra: ["toolName": "read_file", "toolUseId": ""])
    #expect(missing["decision"]?.stringValue == "deny")
    let first = try await h.event("pre_tool_use", extra: ["toolName": "read_file", "toolUseId": "once"])
    #expect(first["decision"] == nil)
    let repeated = try await h.event("pre_tool_use", extra: ["toolName": "read_file", "toolUseId": "once"])
    #expect(repeated["decision"]?.stringValue == "deny")
    try await h.plan("First revision")
    _ = try await h.event("stop")
    _ = try await h.event("user_prompt_submit", prompt: "Second revision", id: "turn-2")
    let run = h.task.runID
    let old = try await h.event("user_prompt_submit", prompt: "Goal")
    #expect(old["decision"]?.stringValue == "block")
    #expect(h.task.runID == run)
  }

  @Test func reportingAProblemStopsTheTaskAndKeepsItInTheRecord() async throws {
    let h = try await harness()
    let snapshot = LoopSnapshot.make(head: "abc", status: "", diff: "")
    let roomID = try #require(h.store.state.roomID)
    var task = LoopTask(
      id: UUID(), roomID: roomID, sourceTileID: h.source, directory: "/tmp",
      revisions: [LoopRevision(
        goal: "Read the room", understanding: "Two steps", acceptance: "Both read clearly",
        stepTitle: "One", steps: ["One", "Two"]
      )],
      snapshot: snapshot, groups: [], checks: [],
      docTileID: UUID(), codeTileID: UUID(), verificationTileID: UUID()
    )
    task.phase = .awaitingReview
    h.store.send(.canvas(.loopTaskUpdated(task)))
    try h.server.reportLoopIssue(task.id, stepID: task.id, text: "The first step is wrong.")
    let reported = try #require(h.store.state.canvas.loopTasks.first { $0.id == task.id })
    #expect(reported.phase == .paused)
    #expect(reported.issues.count == 1)
    let second = LoopStepProjection.rows(reported)[1].id
    #expect(reported.blockingIssue(affecting: second) != nil)
    try h.server.deferLoopIssue(task.id, issueID: reported.issues[0].id)
    let deferred = try #require(h.store.state.canvas.loopTasks.first { $0.id == task.id })
    #expect(deferred.issues[0].status == .deferred)
    #expect(deferred.unresolvedIssues.isEmpty)
  }

}
