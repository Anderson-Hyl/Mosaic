import CryptoKit
import Foundation
import MosaicCanvas
import MosaicCore
import Testing

@testable import MosaicFeatures

@MainActor
@Suite(.serialized)
struct PiTaskRuntimeTests {
  @Test func nativeProjectDirectoryMatchesTheOSCanonicalPath() throws {
    let temporary = FileManager.default.temporaryDirectory
    let path = try PiTaskRuntime.projectDirectory(temporary.path)
    #expect(!path.isEmpty)
    #expect(try PiTaskRuntime.projectDirectory(path) == path)
    #expect(throws: (any Error).self) { try PiTaskRuntime.projectDirectory("relative-folder") }
  }

  @Test func nativeHandshakeUsesCanonicalDirectoryPathsAndPinsTheSession() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let terminals = TerminalSessionStore(configuration: .init(executable: "/bin/cat", arguments: [], workingDirectory: directory.path))
    defer { terminals.closeAll() }
    let runtime = PiTaskRuntime(terminals: terminals, supportDirectory: directory, executable: { _ in "/bin/cat" })
    runtime.endpoint = "/tmp/test-task.sock"
    runtime.browser = "/tmp/test-browser"
    let id = UUID()
    var configuration = AgentTileConfiguration(tool: .pi, sessionID: id,
      workingDirectory: directory.path, requiresExplicitResume: true)
    var owner = CanvasNode(kind: .agent, title: "Test", frame: .zero, content: configuration.contentValue)
    let task = MosaicTask(title: "Test", goal: "No model", sourceTileID: owner.id, sessionTileID: owner.id)
    try runtime.start(task: task, owner: owner, recovering: false)
    let launchDirectory = directory.appendingPathComponent("TaskLaunches")
    let file = try #require(FileManager.default.contentsOfDirectory(at: launchDirectory, includingPropertiesForKeys: nil).first)
    let payload = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
    let capability = try #require(payload["capability"] as? String)
    let sessionDirectory = try #require(payload["sessionDirectory"] as? String)
    let sessionFile = sessionDirectory + "/native.jsonl"
    try runtime.confirm(task: task, capability: capability, sessionID: id, sessionFile: sessionFile,
      directory: directory.path, durable: false)
    #expect(throws: (any Error).self) {
      try runtime.requireConfirmed(task: task, owner: owner, capability: capability)
    }
    let header: [String: Any] = ["type": "session", "id": id.uuidString, "cwd": directory.path]
    var data = try JSONSerialization.data(withJSONObject: header)
    data.append(0x0A)
    try data.write(to: URL(fileURLWithPath: sessionFile))
    try runtime.confirm(task: task, capability: capability, sessionID: id, sessionFile: sessionFile,
      directory: directory.path, durable: true)
    configuration.sessionFile = sessionFile
    owner.content = configuration.contentValue
    try runtime.requireConfirmed(task: task, owner: owner, capability: capability)
    let handoff = TaskReviewHandoff(taskID: task.id, reviewID: UUID(), sessionID: id,
      sessionFile: sessionFile, workingDirectory: directory.path, receiptEntryID: "native-receipt")
    #expect(throws: TaskReviewReceiptError.unconfirmed) {
      try runtime.requireReviewHandoff(task: task, owner: owner, capability: capability, handoff: handoff)
    }
    let text = "# Reviewed plan\n"
    let hash = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    let entry: [String: Any] = [
      "type": "custom_message", "id": handoff.receiptEntryID,
      "customType": TaskReviewReceipt.messageType, "display": true,
      "details": [
        "taskID": task.id.uuidString, "reviewID": handoff.reviewID.uuidString,
        "sessionID": id.uuidString, "path": directory.appendingPathComponent("plan.md").path,
        "sha256": hash, "reviewedText": text, "approved": true, "feedback": "",
      ],
    ]
    data.append(try JSONSerialization.data(withJSONObject: entry))
    data.append(0x0A)
    try data.write(to: URL(fileURLWithPath: sessionFile))
    let receipt = try runtime.requireReviewHandoff(task: task, owner: owner, capability: capability, handoff: handoff)
    #expect(receipt.decision == .approved)
    #expect(receipt.sha256 == hash)
    #expect(throws: (any Error).self) {
      try runtime.requireReviewHandoff(task: task, owner: owner, capability: "wrong-grant", handoff: handoff)
    }
    let otherOwner = CanvasNode(kind: .agent, title: "Same configuration, wrong owner", frame: .zero,
      content: owner.content)
    #expect(throws: (any Error).self) {
      try runtime.requireReviewHandoff(task: task, owner: otherOwner, capability: capability, handoff: handoff)
    }
    #expect(throws: (any Error).self) {
      try runtime.start(task: task, owner: owner, recovering: true)
    }
    #expect(throws: (any Error).self) {
      try runtime.confirm(task: task, capability: capability, sessionID: UUID(), sessionFile: sessionFile,
        directory: directory.path, durable: true)
    }
    runtime.removeLaunchFiles()
  }
}
