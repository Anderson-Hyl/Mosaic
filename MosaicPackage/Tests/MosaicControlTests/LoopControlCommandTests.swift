import Foundation
import MosaicCore
import Testing

@testable import MosaicControl

@MainActor
@Suite(.serialized)
struct LoopControlCommandTests {
  @Test func contextAndOperationQueriesReachTheServiceWithTheirIdentity() throws {
    let task = UUID(), operation = UUID()
    let previous = ControlCommand.loopDriver
    defer { ControlCommand.loopDriver = previous }
    var driver = makeDriver()
    driver.context = { id in
      #expect(id == task)
      return ["ok": true, "expected": "context-v3", "task": id.uuidString]
    }
    driver.operation = { id in
      #expect(id == operation)
      return ["ok": true, "operation": id.uuidString, "status": "running"]
    }
    ControlCommand.loopDriver = driver

    let context = try run("loop.context", ["task": task.uuidString])
    #expect(context["expected"] as? String == "context-v3")
    let result = try run("loop.operation", ["operation": operation.uuidString])
    #expect(result["status"] as? String == "running")
    let invalid = try run("loop.operation", ["operation": "invalid"])
    #expect(invalid["ok"] as? Bool == false)
    #expect(invalid["error"] as? String == "operation is not a UUID")
  }

  @Test func commandPreservesTheObservedContextAndPermissionIdentity() throws {
    let task = UUID(), permission = UUID(), operation = UUID()
    let previous = ControlCommand.loopDriver
    defer { ControlCommand.loopDriver = previous }
    var received: [String: Any] = [:]
    var driver = makeDriver()
    driver.submitCommand = { arguments in
      received = arguments
      return ["ok": true, "operation": operation.uuidString, "status": "queued"]
    }
    ControlCommand.loopDriver = driver

    let result = try run("loop.command", [
      "action": "permission", "task": task.uuidString,
      "expected": "context-v2", "permission_id": permission.uuidString, "allow": true,
    ])
    #expect(received["expected"] as? String == "context-v2")
    #expect(received["permission_id"] as? String == permission.uuidString)
    #expect(received["allow"] as? Bool == true)
    #expect(result["operation"] as? String == operation.uuidString)
    #expect(result["status"] as? String == "queued")
  }

  @Test func commandErrorsAreReturnedWithoutReportingASuccessfulSchedule() throws {
    let previous = ControlCommand.loopDriver
    defer { ControlCommand.loopDriver = previous }
    var driver = makeDriver()
    var submissions = 0
    driver.submitCommand = { _ in
      submissions += 1
      return ["ok": false, "error": "The expected context is stale."]
    }
    ControlCommand.loopDriver = driver

    let missingAction = try run("loop.command", ["task": UUID().uuidString])
    #expect(missingAction["ok"] as? Bool == false)
    #expect(submissions == 0)
    let stale = try run("loop.command", ["action": "refresh", "expected": "old"])
    #expect(stale["ok"] as? Bool == false)
    #expect(stale["error"] as? String == "The expected context is stale.")
    #expect(stale["scheduled"] == nil)
    #expect(submissions == 1)
  }

  @Test func newCommandsAreDiscoverableAndOlderDriverDefaultsFailExplicitly() throws {
    let previous = ControlCommand.loopDriver
    defer { ControlCommand.loopDriver = previous }
    ControlCommand.loopDriver = makeDriver()

    let ping = try run("ping")
    let commands = try #require(ping["commands"] as? [String])
    #expect(commands.contains("loop.context"))
    #expect(commands.contains("loop.command"))
    #expect(commands.contains("loop.operation"))
    let unavailable = try run("loop.context", ["task": UUID().uuidString])
    #expect(unavailable["ok"] as? Bool == false)
    #expect((unavailable["error"] as? String)?.contains("unavailable") == true)
  }

  private func run(_ command: String, _ arguments: [String: Any] = [:]) throws -> [String: Any] {
    let request = try JSONSerialization.data(withJSONObject: [
      "command": command, "arguments": arguments,
    ])
    return try #require(JSONSerialization.jsonObject(with: ControlCommand.run(request)) as? [String: Any])
  }

  private func makeDriver() -> ControlCommand.LoopDriver {
    ControlCommand.LoopDriver(
      setArmed: { _, enabled in enabled },
      advance: { _ in nil }, select: { _, _ in nil }, retry: { _, _ in nil },
      reportIssue: { _, _, _ in nil }, deferIssue: { _, _ in nil },
      startRepair: { _, _ in nil }, startRecheck: { _, _ in nil },
      cancelRepair: { _ in nil }, setDependencies: { _, _, _, _ in nil },
      resetDependencies: { _, _ in nil }, setKey: { _, _, _, _ in nil },
      history: { _ in [] }, seedDemo: { _ in nil }, tasks: { [] }, sessions: { [] },
      decisionError: { "" }, rendered: { _ in [:] }, answerPermission: { _, _ in false }
    )
  }
}
