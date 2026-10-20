import ComposableArchitecture
import DependenciesTestSupport
import Foundation
import MosaicCore
import MosaicMCP
import Testing
@testable import MosaicFeatures

/// Real task service + git capture + OS test process. The adapter events are a
/// deterministic peer, so this proves command/state integration, not model quality.
// Live UUIDs keep this real-process suite from colliding with other suites
// that share the process-wide managed-session store.
@Suite(.serialized, .dependencies {
  $0.uuid = UUIDGenerator { UUID() }
  $0.date.now = Date(timeIntervalSince1970: 0)
  try $0.bootstrapDatabase()
})
@MainActor
struct LoopCommandFlowTests {
  @Test func twoStepsReviseGoalThenRefreshEachWithoutBorrowingOldEvidence() async throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("mosaic-command-flow-\(UUID())")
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
    try "user's unrelated work\n".write(to: root.appendingPathComponent("unrelated.txt"), atomically: true, encoding: .utf8)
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
      #expect(sent.contains("Latest shared task context"))
      if regression {
        try "from retry import can_retry\nassert can_retry(0)\nassert can_retry(\(upper - 1))\nassert not can_retry(-1)\nassert not can_retry(\(upper))\n".write(to: root.appendingPathComponent("test_retry.py"), atomically: true, encoding: .utf8)
      } else {
        try "def can_retry(hours):\n    return 0 <= hours < \(upper)\n".write(to: root.appendingPathComponent("retry.py"), atomically: true, encoding: .utf8)
      }
      let identity: [String: JSONValue] = ["task_id": .string(h.task.id.uuidString), "run_id": .string(h.task.runID!.uuidString)]
      _ = try await h.call("mosaic_loop_change", .object(identity.merging(["summary": .string(label)]) { _, new in new }))
      #expect(h.task.attempts.last?.checks.isEmpty == true)
      let command = regression ? "PYTHONDONTWRITEBYTECODE=1 /usr/bin/python3 test_retry.py" : "PYTHONDONTWRITEBYTECODE=1 /usr/bin/python3 -c 'from retry import can_retry; assert can_retry(\(upper - 1)); assert not can_retry(\(upper))'"
      let evidenceID = UUID().uuidString
      let input: [String: JSONValue] = ["toolName": "run_terminal_command", "toolUseId": .string(evidenceID), "toolInput": ["command": .string(command)]]
      _ = try await h.event("pre_tool_use", id: request, extra: input)
      let executed = try run("/bin/zsh", ["-c", command])
      #expect(executed.0 == 0)
      _ = try await h.event("post_tool_use", id: request, extra: input.merging(["toolResult": ["type": "Bash", "exit_code": .number(Double(executed.0)), "output_for_prompt": .string(executed.1)]]) { _, new in new })
      let explanation = regression
        ? "Regression suite exits 0 at the boundary."
        : "Boundary assertions exit 0 at the configured upper bound."
      _ = try await h.call("mosaic_loop_check", .object(identity.merging(["command": .string(command), "evidence_id": .string(evidenceID), "evidence": .string(explanation)]) { _, new in new }))
      _ = try await h.event("stop", id: request)
      #expect(h.task.phase == .awaitingReview)
      #expect(h.task.attempts.last?.checks.last?.exitCode == Int(executed.0))
      #expect(h.task.sharedContext.steps.first { $0.id == h.task.activeStepID }?.checksAreCurrent == true)
    }

    #expect(try await apply("start")["state"]?.stringValue == "succeeded")
    try await publish("Fix 24-hour boundary", upper: 24, regression: false)
    #expect(try await apply("accept")["state"]?.stringValue == "succeeded")
    #expect(try await apply("next")["state"]?.stringValue == "succeeded")
    #expect(try await apply("start")["state"]?.stringValue == "succeeded")
    try await publish("Regression coverage at 24 hours", upper: 24, regression: true)
    #expect(try await apply("accept")["state"]?.stringValue == "succeeded")
    let oldContext = h.task.sharedContext
    let oldToken = try #require(h.server.loopCommandContext(h.task.id)["expected"]?.stringValue)
    #expect(try await apply("revise-goal", ["text": "Retry is now available for 0 <= hours < 12. Preserve all other behavior."])["state"]?.stringValue == "succeeded")
    #expect(h.task.sharedContext.steps.map(\.id) == stepIDs)
    #expect(h.task.sharedContext.steps.allSatisfy { $0.needsRefresh && !$0.checksAreCurrent && !$0.acceptanceIsCurrent })
    #expect(h.task.sharedContext.steps.map(\.attempts) == oldContext.steps.map(\.attempts))
    #expect(h.task.activeStepID == stepIDs[1])
    #expect(try await apply("refresh", ["step": .string(stepIDs[1].uuidString)])["state"]?.stringValue == "failed")
    #expect(throws: MCPToolFailure.self) {
      try h.server.submitLoopCommand(["task": .string(h.task.id.uuidString), "command_id": .string(UUID().uuidString), "action": "accept", "expected": .string(oldToken)])
    }
    #expect(try await apply("refresh", ["step": .string(stepIDs[0].uuidString)])["state"]?.stringValue == "succeeded")
    #expect(sent.contains("hours < 12"))
    try await publish("Refresh implementation at 12 hours", upper: 12, regression: false)
    #expect(try run("/usr/bin/python3", ["test_retry.py"]).0 != 0) // Old downstream coverage really no longer applies.
    #expect(try await apply("accept")["state"]?.stringValue == "succeeded")
    #expect(h.task.sharedContext.steps[1].needsRefresh)
    #expect(try await apply("refresh", ["step": .string(stepIDs[1].uuidString)])["state"]?.stringValue == "succeeded")
    try await publish("Refresh regression at 12 hours", upper: 12, regression: true)
    #expect(try await apply("accept")["state"]?.stringValue == "succeeded")
    #expect(h.task.sharedContext.steps.allSatisfy { $0.isCurrent && $0.acceptanceIsCurrent && $0.checksAreCurrent })
    #expect(h.task.sharedContext.steps.map(\.codeTileID) == oldContext.steps.map(\.codeTileID))
    #expect(h.task.sharedContext.steps.allSatisfy { $0.attempts.count == 2 })
    #expect(try String(contentsOf: root.appendingPathComponent("unrelated.txt"), encoding: .utf8) == "user's unrelated work\n")
    #expect(try await apply("finish")["state"]?.stringValue == "succeeded")
    #expect(h.task.phase == .completed)
  }
}
