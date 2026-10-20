import ComposableArchitecture
import DependenciesTestSupport
import Foundation
import MosaicCore
import MosaicMCP
import Testing
@testable import MosaicFeatures

/// Command-level evidence for the "record a discovery, adopt the added
/// acceptance, append work, then verify it" contract. It lives in the existing
/// command suite so the two real-process tests cannot overwrite each other's
/// shared session state. It proves command/state integration, not model quality.
extension LoopCommandFlowTests {
  @Test func scopeCommandsPreserveAcceptedWorkAndKeepFinishBlocked() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("mosaic-scope-flow-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    func run(_ executable: String, _ arguments: [String]) throws -> (Int32, String) {
      let output = root.appendingPathComponent(".process-output")
      FileManager.default.createFile(atPath: output.path, contents: nil)
      let handle = try FileHandle(forWritingTo: output)
      let p = Process()
      p.executableURL = URL(fileURLWithPath: executable)
      p.arguments = arguments; p.currentDirectoryURL = root
      p.environment = ProcessInfo.processInfo.environment.merging(["PYTHONDONTWRITEBYTECODE": "1"]) { _, new in new }
      p.standardOutput = handle; p.standardError = handle
      try p.run(); p.waitUntilExit(); try handle.close()
      let text = try String(contentsOf: output, encoding: .utf8)
      try FileManager.default.removeItem(at: output)
      return (p.terminationStatus, text)
    }
    #expect(try run("/usr/bin/git", ["init", "-q"]).0 == 0)
    try "def can_retry(hours):\n    return 0 <= hours <= 24\n".write(to: root.appendingPathComponent("retry.py"), atomically: true, encoding: .utf8)
    #expect(try run("/usr/bin/git", ["add", "."]).0 == 0)
    #expect(try run("/usr/bin/git", ["-c", "user.name=Loop Test", "-c", "user.email=loop@example.invalid", "-c", "commit.gpgsign=false", "commit", "-qm", "baseline"]).0 == 0)
    var sent = ""
    var runtime = TerminalRuntimeClient.unavailable
    runtime.isRunning = { _ in true }
    runtime.sendLoopInput = { _, _, text, submit in
      sent = text; return .init(byteCount: text.utf8.count, submitted: submit)
    }
    let h = try await LoopFlowTests().harness(runtime: runtime, directory: root.path)
    try h.server.setLoopEnabled(.init(rawValue: h.source), enabled: true)
    _ = try await h.event("user_prompt_submit", prompt: "Retry is available for 0 <= hours < 24. Fix the boundary and add regression tests.", extra: ["cwd": .string(root.path)])
    _ = try await h.call("mosaic_loop_plan", ["task_id": .string(h.task.id.uuidString), "run_id": .string(h.task.runID!.uuidString),
      "understanding": "Strict upper bound", "acceptance": "Implementation and regression checks pass at the current upper bound",
      "steps": ["Correct can_retry to use the goal's strict upper bound", "Add regression coverage for the goal's boundary"]])
    _ = try await h.event("stop")
    let stepIDs = h.task.sharedContext.steps.map(\.id)

    func apply(_ action: String, _ extra: [String: JSONValue] = [:], expected: String? = nil) async throws -> JSONValue {
      let token = try expected ?? #require(h.server.loopCommandContext(h.task.id)["expected"]?.stringValue)
      var args: [String: JSONValue] = ["task": .string(h.task.id.uuidString), "expected": .string(token),
        "command_id": .string(UUID().uuidString), "action": .string(action)]
      args.merge(extra) { _, new in new }
      h.server.loopConnections.bridgeConnected(tileID: h.source, bridgeID: h.bridge, listed: false)
      let receipt = try h.server.submitLoopCommand(.object(args))
      let id = try #require(receipt["operation"]?.stringValue.flatMap(UUID.init(uuidString:)))
      let deadline = Date().addingTimeInterval(8)
      while Date() < deadline {
        let result = try h.server.loopCommandOperation(id)
        if ["succeeded", "failed"].contains(result["state"]?.stringValue ?? "") { return result }
        try await Task.sleep(for: .milliseconds(10))
      }
      throw MCPToolFailure("Command did not finish within the test deadline.")
    }
    func publish(_ label: String, upper: Int, regression: Bool) async throws {
      let request = UUID().uuidString
      _ = try await h.event("user_prompt_submit", prompt: sent, id: request)
      #expect(h.task.phase == .implementing)
      if regression {
        try "from retry import can_retry\nassert can_retry(0)\nassert can_retry(\(upper - 1))\nassert not can_retry(-1)\nassert not can_retry(\(upper))\n".write(to: root.appendingPathComponent("test_retry.py"), atomically: true, encoding: .utf8)
      } else {
        try "def can_retry(hours):\n    return 0 <= hours < \(upper)\n".write(to: root.appendingPathComponent("retry.py"), atomically: true, encoding: .utf8)
      }
      let identity: [String: JSONValue] = ["task_id": .string(h.task.id.uuidString), "run_id": .string(h.task.runID!.uuidString)]
      _ = try await h.call("mosaic_loop_change", .object(identity.merging(["summary": .string(label)]) { _, new in new }))
      let command = regression ? "PYTHONDONTWRITEBYTECODE=1 /usr/bin/python3 test_retry.py" : "PYTHONDONTWRITEBYTECODE=1 /usr/bin/python3 -c 'from retry import can_retry; assert can_retry(\(upper - 1)); assert not can_retry(\(upper))'"
      let evidenceID = UUID().uuidString
      let input: [String: JSONValue] = ["toolName": "run_terminal_command", "toolUseId": .string(evidenceID), "toolInput": ["command": .string(command)]]
      _ = try await h.event("pre_tool_use", id: request, extra: input)
      let executed = try run("/bin/zsh", ["-c", command])
      #expect(executed.0 == 0)
      _ = try await h.event("post_tool_use", id: request, extra: input.merging(["toolResult": ["type": "Bash", "exit_code": .number(Double(executed.0)), "output_for_prompt": .string(executed.1)]]) { _, new in new })
      let explanation = regression
        ? "Regression suite exits 0 at the 24-hour boundary."
        : "Boundary assertions exit 0 at the 24-hour upper bound."
      _ = try await h.call("mosaic_loop_check", .object(identity.merging(["command": .string(command), "evidence_id": .string(evidenceID), "evidence": .string(explanation)]) { _, new in new }))
      _ = try await h.event("stop", id: request)
      #expect(h.task.phase == .awaitingReview)
    }

    #expect(try await apply("start")["state"]?.stringValue == "succeeded")
    try await publish("Fix 24-hour boundary", upper: 24, regression: false)
    #expect(try await apply("accept")["state"]?.stringValue == "succeeded")
    #expect(try await apply("next")["state"]?.stringValue == "succeeded")
    #expect(try await apply("start")["state"]?.stringValue == "succeeded")
    try await publish("Regression coverage at 24 hours", upper: 24, regression: true)
    #expect(try await apply("accept")["state"]?.stringValue == "succeeded")

    let before = h.task.sharedContext
    #expect(before.steps.allSatisfy { $0.acceptanceIsCurrent && $0.checksAreCurrent })

    #expect(try await apply("discover", ["text": .string("Reject the 12-hour boundary"),
      "evidence": .string("retry.py:3 returns true for 12")])["state"]?.stringValue == "succeeded")
    #expect(try await apply("discover", ["text": .string("Add a 12-hour regression case")])["state"]?.stringValue == "succeeded")
    #expect(h.task.scopeState?.discoveries.count == 2)
    #expect(!h.task.hasUncoveredScope)
    #expect(h.task.sharedContext.steps == before.steps)
    let discoveryIDs = try #require(h.task.scopeState?.discoveries.map(\.id))
    #expect(discoveryIDs.count == 2)

    #expect(try await apply("adopt", ["discovery": .string(discoveryIDs[0].uuidString),
      "acceptance": .string("can_retry(12) is false")])["state"]?.stringValue == "succeeded")
    #expect(try await apply("adopt", ["discovery": .string(discoveryIDs[1].uuidString),
      "acceptance": .string("Regression coverage rejects 12 hours")])["state"]?.stringValue == "succeeded")
    #expect(h.task.hasUncoveredScope)
    #expect(h.task.sharedContext.steps.map(\.id) == stepIDs)
    #expect(h.task.sharedContext.steps.map(\.attempts) == before.steps.map(\.attempts))
    #expect(h.task.sharedContext.steps.allSatisfy { $0.acceptanceIsCurrent && $0.checksAreCurrent })

    #expect(try await apply("append-step", ["discovery": .string(discoveryIDs[0].uuidString),
      "text": .string("Honor the 12-hour upper bound")])["state"]?.stringValue == "succeeded")
    #expect(try await apply("append-step", ["discovery": .string(discoveryIDs[1].uuidString),
      "text": .string("Cover the 12-hour boundary in regression tests")])["state"]?.stringValue == "succeeded")
    let after = h.task.sharedContext
    #expect(after.steps.count == 4)
    #expect(Array(after.steps.prefix(2)).map(\.id) == stepIDs)
    #expect(Array(after.steps.prefix(2)).map(\.attempts) == before.steps.map(\.attempts))
    #expect(after.steps[0].acceptanceIsCurrent && after.steps[1].acceptanceIsCurrent)
    #expect(after.steps[2].name == "Honor the 12-hour upper bound")
    #expect(after.steps[3].name == "Cover the 12-hour boundary in regression tests")
    #expect(!after.steps[2].acceptanceIsCurrent && !after.steps[3].acceptanceIsCurrent)
    #expect(!after.steps[2].hasOutput && !after.steps[3].hasOutput)
    #expect(after.scope?.additions.allSatisfy { $0.coverage == .unverified && $0.stepID != nil } == true)
    #expect(h.task.hasUncoveredScope)
    #expect(h.task.activeStepID == stepIDs[1])

    let blocked = try await apply("finish")
    #expect(blocked["state"]?.stringValue == "failed")
    let blockedReason = blocked["error"]?.stringValue ?? ""
    #expect(blockedReason.contains("New scope acceptance"))
    #expect(h.task.phase == .awaitingReview)

    #expect(try await apply("next")["state"]?.stringValue == "succeeded")
    #expect(try await apply("start")["state"]?.stringValue == "succeeded")
    try await publish("Honor the 12-hour upper bound", upper: 12, regression: false)
    #expect(try await apply("accept")["state"]?.stringValue == "succeeded")
    #expect(h.task.hasUncoveredScope)
    #expect(h.task.scopeState?.additions.map(\.coverage) == [.verified, .unverified])

    #expect(try await apply("next")["state"]?.stringValue == "succeeded")
    #expect(try await apply("start")["state"]?.stringValue == "succeeded")
    try await publish("Cover the 12-hour boundary in regression tests", upper: 12, regression: true)
    #expect(try await apply("accept")["state"]?.stringValue == "succeeded")
    #expect(!h.task.hasUncoveredScope)
    #expect(h.task.scopeState?.additions.allSatisfy { $0.coverage == .verified } == true)
    #expect(h.task.sharedContext.steps.allSatisfy { $0.acceptanceIsCurrent && $0.checksAreCurrent })
    #expect(Array(h.task.sharedContext.steps.prefix(2)).map(\.attempts) == before.steps.map(\.attempts))

    #expect(try await apply("finish")["state"]?.stringValue == "succeeded")
    #expect(h.task.phase == .completed)
    let firstCompletion = try #require(h.task.completions.first)
    #expect(h.task.completions.count == 1)

    let closed = try await apply("discover", ["text": .string("A six-hour case was missed")])
    #expect(closed["state"]?.stringValue == "failed")
    let closedReason = closed["error"]?.stringValue ?? ""
    #expect(closedReason.contains("no longer open"))

    #expect(try await apply("reopen", ["text": .string("Found a six-hour boundary case")])["state"]?.stringValue == "succeeded")
    #expect(h.task.phase == .awaitingReview)
    #expect(h.task.completions == [firstCompletion])
    #expect(h.task.reopens.count == 1)
    #expect(h.task.reopens.first?.completionID == firstCompletion.id)
    #expect(h.task.sharedContext.steps.allSatisfy { $0.acceptanceIsCurrent })
    #expect(!h.task.hasUncoveredScope)

    #expect(try await apply("discover", ["text": .string("Handle a six-hour boundary"),
      "evidence": .string("retry.py returns true for 6")])["state"]?.stringValue == "succeeded")
    let eID = try #require(h.task.scopeState?.discoveries.last?.id)
    #expect(try await apply("adopt", ["discovery": .string(eID.uuidString),
      "acceptance": .string("can_retry(6) is false")])["state"]?.stringValue == "succeeded")
    #expect(try await apply("append-step", ["discovery": .string(eID.uuidString),
      "text": .string("Honor the 6-hour upper bound")])["state"]?.stringValue == "succeeded")
    #expect(h.task.hasUncoveredScope)
    let stillBlocked = try await apply("finish")
    #expect(stillBlocked["state"]?.stringValue == "failed")
    let stillBlockedReason = stillBlocked["error"]?.stringValue ?? ""
    #expect(stillBlockedReason.contains("New scope acceptance"))

    #expect(try await apply("next")["state"]?.stringValue == "succeeded")
    #expect(try await apply("start")["state"]?.stringValue == "succeeded")
    let eRequest = UUID().uuidString
    _ = try await h.event("user_prompt_submit", prompt: sent, id: eRequest)
    #expect(h.task.phase == .implementing)
    try "Retry is available for 0 <= hours < 12. Below 6 hours is the new case.\n"
      .write(to: root.appendingPathComponent("boundary_note.txt"), atomically: true, encoding: .utf8)
    let eIdentity: [String: JSONValue] = ["task_id": .string(h.task.id.uuidString), "run_id": .string(h.task.runID!.uuidString)]
    _ = try await h.call("mosaic_loop_change", .object(eIdentity.merging(["summary": .string("Document the strict boundary")]) { _, new in new }))
    let eCommand = "test -s boundary_note.txt"
    let eEvidenceID = UUID().uuidString
    let eInput: [String: JSONValue] = ["toolName": "run_terminal_command", "toolUseId": .string(eEvidenceID), "toolInput": ["command": .string(eCommand)]]
    _ = try await h.event("pre_tool_use", id: eRequest, extra: eInput)
    let eExecuted = try run("/bin/zsh", ["-c", eCommand])
    #expect(eExecuted.0 == 0)
    _ = try await h.event("post_tool_use", id: eRequest, extra: eInput.merging(["toolResult": ["type": "Bash", "exit_code": .number(Double(eExecuted.0)), "output_for_prompt": .string(eExecuted.1)]]) { _, new in new })
    _ = try await h.call("mosaic_loop_check", .object(eIdentity.merging(["command": .string(eCommand), "evidence_id": .string(eEvidenceID), "evidence": .string("Boundary note exists and is non-empty.")]) { _, new in new }))
    _ = try await h.event("stop", id: eRequest)
    #expect(try await apply("accept")["state"]?.stringValue == "succeeded")
    #expect(!h.task.hasUncoveredScope)

    #expect(try await apply("finish")["state"]?.stringValue == "succeeded")
    #expect(h.task.phase == .completed)
    #expect(h.task.completions.count == 2)
    #expect(h.task.completions.first == firstCompletion)
    #expect(h.task.completions.last?.steps.count == 5)
    #expect(h.task.reopens.count == 1)
  }
}
