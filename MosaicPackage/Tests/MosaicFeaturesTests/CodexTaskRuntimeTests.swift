import CryptoKit
import Foundation
import MosaicCanvas
import MosaicCore
import Testing

@testable import MosaicFeatures

@MainActor
@Suite(.serialized)
struct CodexTaskRuntimeTests {
  @MainActor
  private final class Fixture {
    let root: URL
    let project: URL
    let sessionsRoot: URL
    let bridge: URL
    let terminals: TerminalSessionStore
    let runtime: CodexTaskRuntime
    let sessionID = UUID()

    init() throws {
      root = FileManager.default.temporaryDirectory.appendingPathComponent("codex-runtime-" + UUID().uuidString)
      project = root.appendingPathComponent("project")
      sessionsRoot = root.appendingPathComponent("sessions")
      bridge = root.appendingPathComponent("mcp.mjs")
      try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
      try FileManager.default.createDirectory(at: sessionsRoot, withIntermediateDirectories: true)
      try Data("// bridge".utf8).write(to: bridge)
      terminals = TerminalSessionStore(configuration: .init(executable: "/bin/cat", arguments: [], workingDirectory: project.path))
      runtime = CodexTaskRuntime(
        terminals: terminals, supportDirectory: root, bridgeURL: bridge, sessionsRoot: sessionsRoot,
        executable: { _ in "/bin/cat" })
      runtime.endpoint = "/tmp/test-codex-task.sock"
      runtime.browser = "/tmp/test-browser"
    }

    func cleanup() {
      runtime.removeLaunchFiles()
      terminals.closeAll()
      try? FileManager.default.removeItem(at: root)
    }

    func owner(_ configuration: AgentTileConfiguration) -> CanvasNode {
      CanvasNode(kind: .agent, title: "Codex", frame: .zero, content: configuration.contentValue)
    }

    var unbound: AgentTileConfiguration {
      .init(tool: .codex, workingDirectory: project.path, requiresExplicitResume: true)
    }

    func rollout(id: UUID? = nil) throws -> String {
      let id = id ?? sessionID
      let directory = sessionsRoot.appendingPathComponent("2026/11/15")
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let file = directory.appendingPathComponent("rollout-2026-11-15T20-25-07-" + id.uuidString.lowercased() + ".jsonl")
      let header: [String: Any] = ["type": "session_meta", "payload": ["id": id.uuidString.lowercased(), "cwd": project.path]]
      var data = try JSONSerialization.data(withJSONObject: header)
      data.append(0x0A)
      try data.write(to: file)
      return file.path
    }

    func launchPayload() throws -> [String: Any] {
      let directory = root.appendingPathComponent("TaskLaunches")
      let file = try #require(try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        .first { $0.pathExtension == "json" })
      return try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
    }

    func script() throws -> String {
      let directory = root.appendingPathComponent("TaskLaunches")
      let file = try #require(try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        .first { $0.pathExtension == "sh" })
      return try String(contentsOf: file, encoding: .utf8)
    }
  }

  private func hash(_ text: String) -> String {
    SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
  }

  @Test func freshLaunchIsPerLaunchMCPOnlyAndNeverGuessesASession() throws {
    let fixture = try Fixture()
    defer { fixture.cleanup() }
    let owner = fixture.owner(fixture.unbound)
    let task = MosaicTask(title: "T", goal: "G 'quoted'", sourceTileID: owner.id, sessionTileID: owner.id)
    try fixture.runtime.start(task: task, owner: owner, recovering: false)
    let script = try fixture.script()
    #expect(script.contains("mcp_servers.mosaic.command=\"node\""))
    #expect(script.contains("mcp_servers.mosaic.env_vars=[\"MOSAIC_TASK_LAUNCH_FILE\"]"))
    #expect(script.contains("mcp_servers.mosaic.tool_timeout_sec=86400"))
    #expect(script.contains("mosaic_task_bind"))
    #expect(!script.contains("resume"))
    #expect(!script.contains("hooks"))
    #expect(!script.contains("dangerously"))
    let payload = try fixture.launchPayload()
    #expect(payload["sessionID"] is NSNull)
    #expect(payload["taskID"] as? String == task.id.uuidString)
    let mode = try FileManager.default.attributesOfItem(atPath: fixture.root.appendingPathComponent("TaskLaunches")
      .appendingPathComponent(try #require(FileManager.default.contentsOfDirectory(atPath: fixture.root.appendingPathComponent("TaskLaunches").path)
        .first { $0.hasSuffix(".json") })).path)[.posixPermissions] as? Int
    #expect(mode == 0o600)
    #expect(throws: CodexTaskRuntime.RuntimeError.alreadyRunning) {
      try fixture.runtime.start(task: task, owner: owner, recovering: false)
    }
  }

  @Test func freshAndRecoveringLaunchesRefuseTheWrongBindingState() throws {
    let fixture = try Fixture()
    defer { fixture.cleanup() }
    let unbound = fixture.owner(fixture.unbound)
    let task = MosaicTask(title: "T", goal: "G", sourceTileID: unbound.id, sessionTileID: unbound.id)
    // Recovery needs an exact validated id and rollout; an unbound owner has neither.
    #expect(throws: CodexTaskRuntime.RuntimeError.unconfirmed) {
      try fixture.runtime.start(task: task, owner: unbound, recovering: true)
    }
    var bound = fixture.unbound
    bound.sessionID = fixture.sessionID
    bound.sessionFile = try fixture.rollout()
    var boundOwner = unbound
    boundOwner.content = bound.contentValue
    // A bound owner is never started as a fresh conversation.
    #expect(throws: CodexTaskRuntime.RuntimeError.unconfirmed) {
      try fixture.runtime.start(task: task, owner: boundOwner, recovering: false)
    }
    try fixture.runtime.start(task: task, owner: boundOwner, recovering: true)
    let script = try fixture.script()
    #expect(script.contains("resume " + fixture.sessionID.uuidString.lowercased()))
    #expect(script.contains("mcp_servers.mosaic.tool_timeout_sec=86400"))
    #expect(try fixture.launchPayload()["sessionID"] as? String == fixture.sessionID.uuidString.lowercased())
  }

  @Test func bindAdoptsOnlyTheFirstExactIdOfItsOwnLaunch() throws {
    let fixture = try Fixture()
    defer { fixture.cleanup() }
    let owner = fixture.owner(fixture.unbound)
    let task = MosaicTask(title: "T", goal: "G", sourceTileID: owner.id, sessionTileID: owner.id)
    try fixture.runtime.start(task: task, owner: owner, recovering: false)
    let capability = try #require(fixture.launchPayload()["capability"] as? String)
    #expect(throws: CodexTaskRuntime.RuntimeError.unconfirmed) {
      try fixture.runtime.bind(task: task, capability: "wrong", sessionID: fixture.sessionID)
    }
    // No rollout for the id yet: never guessed from the folder.
    _ = try fixture.rollout(id: UUID())
    #expect(throws: CodexTaskRuntime.RuntimeError.unconfirmed) {
      try fixture.runtime.bind(task: task, capability: capability, sessionID: fixture.sessionID)
    }
    let file = try fixture.rollout()
    let reference = try fixture.runtime.bind(task: task, capability: capability, sessionID: fixture.sessionID)
    #expect(reference.sessionFile == file)
    #expect(try fixture.runtime.bind(task: task, capability: capability, sessionID: fixture.sessionID) == reference)
    let other = UUID()
    _ = try fixture.rollout(id: other)
    #expect(throws: CodexTaskRuntime.RuntimeError.conflictingSession) {
      try fixture.runtime.bind(task: task, capability: capability, sessionID: other)
    }
    // The owner must carry the same id and file before a review is prepared.
    #expect(throws: CodexTaskRuntime.RuntimeError.unconfirmed) {
      try fixture.runtime.requireBound(task: task, owner: owner, capability: capability)
    }
    var bound = fixture.unbound
    bound.sessionID = fixture.sessionID
    bound.sessionFile = file
    var boundOwner = owner
    boundOwner.content = bound.contentValue
    try fixture.runtime.requireBound(task: task, owner: boundOwner, capability: capability)
    #expect(throws: CodexTaskRuntime.RuntimeError.unconfirmed) {
      try fixture.runtime.requireBound(task: task, owner: boundOwner, capability: "other")
    }
    let stranger = CanvasNode(kind: .agent, title: "Same config", frame: .zero, content: bound.contentValue)
    #expect(throws: CodexTaskRuntime.RuntimeError.unconfirmed) {
      try fixture.runtime.requireBound(task: task, owner: stranger, capability: capability)
    }
  }

  @Test func approvalEvidenceIsMosaicsOwnHashOfTheExactShownBytes() throws {
    let fixture = try Fixture()
    defer { fixture.cleanup() }
    let owner = fixture.owner(fixture.unbound)
    let task = MosaicTask(title: "T", goal: "G", sourceTileID: owner.id, sessionTileID: owner.id)
    try fixture.runtime.start(task: task, owner: owner, recovering: false)
    let payload = try fixture.launchPayload()
    let capability = try #require(payload["capability"] as? String)
    let planDirectory = URL(fileURLWithPath: try #require(payload["planDirectory"] as? String))
    let file = try fixture.rollout()
    _ = try fixture.runtime.bind(task: task, capability: capability, sessionID: fixture.sessionID)
    var bound = fixture.unbound
    bound.sessionID = fixture.sessionID
    bound.sessionFile = file
    var boundOwner = owner
    boundOwner.content = bound.contentValue
    let text = "# Plan\n\nDo the thing.\n"
    let plan = planDirectory.appendingPathComponent("plan-1.md")
    try Data(text.utf8).write(to: plan)
    func delivery(
      path: String? = nil, sha: String? = nil, decision: TaskReviewDecision = .approved,
      sessionFile: String? = nil, session: UUID? = nil
    ) -> CodexReviewDelivery {
      let sha = sha ?? hash(text)
      return CodexReviewDelivery(
        handoff: TaskReviewHandoff(
          taskID: task.id, reviewID: UUID(), sessionID: session ?? fixture.sessionID,
          sessionFile: sessionFile ?? file, workingDirectory: fixture.project.path, receiptEntryID: "sha256:" + sha),
        decision: decision, planPath: path ?? plan.path, sha256: sha, feedback: decision == .approved ? "" : "Fix it")
    }
    let receipt = try fixture.runtime.requireReviewDelivery(
      task: task, owner: boundOwner, capability: capability, delivery: delivery())
    #expect(receipt.decision == .approved)
    #expect(receipt.reviewedText == text)
    #expect(receipt.sha256 == hash(text))
    #expect(try fixture.runtime.requireReviewDelivery(
      task: task, owner: boundOwner, capability: capability, delivery: delivery(decision: .changesRequested)).feedback == "Fix it")
    #expect(throws: (any Error).self) {
      try fixture.runtime.requireReviewDelivery(task: task, owner: boundOwner, capability: capability, delivery: delivery(sha: hash("other")))
    }
    #expect(throws: (any Error).self) {
      try fixture.runtime.requireReviewDelivery(task: task, owner: boundOwner, capability: capability, delivery: delivery(decision: .staleApproval))
    }
    #expect(throws: (any Error).self) {
      try fixture.runtime.requireReviewDelivery(task: task, owner: boundOwner, capability: "wrong", delivery: delivery())
    }
    #expect(throws: (any Error).self) {
      try fixture.runtime.requireReviewDelivery(task: task, owner: boundOwner, capability: capability, delivery: delivery(session: UUID()))
    }
    #expect(throws: (any Error).self) {
      try fixture.runtime.requireReviewDelivery(task: task, owner: boundOwner, capability: capability, delivery: delivery(sessionFile: file + ".other"))
    }
    let outside = fixture.root.appendingPathComponent("outside.md")
    try Data(text.utf8).write(to: outside)
    #expect(throws: (any Error).self) {
      try fixture.runtime.requireReviewDelivery(task: task, owner: boundOwner, capability: capability, delivery: delivery(path: outside.path))
    }
    // The file changed after the page was shown: the approval is not evidence for the new bytes.
    try Data((text + "edited").utf8).write(to: plan)
    #expect(throws: (any Error).self) {
      try fixture.runtime.requireReviewDelivery(task: task, owner: boundOwner, capability: capability, delivery: delivery())
    }
  }

  @Test func routerAcceptsACodexReceiptAndStillRejectsUnsupportedTools() throws {
    let fixture = try Fixture()
    defer { fixture.cleanup() }
    let file = try fixture.rollout()
    var configuration = fixture.unbound
    configuration.sessionID = fixture.sessionID
    configuration.sessionFile = file
    let owner = fixture.owner(configuration)
    let task = MosaicTask(title: "T", goal: "G", sourceTileID: owner.id, sessionTileID: owner.id)
    let router = TaskReviewRouter()
    router.enable(endpoint: "/tmp/e.sock", browser: "/tmp/b")
    let prepared = try router.prepare(task: task, owner: owner)
    let capability = try #require(prepared.environment[TaskReviewRoute.capabilityEnvironment])
    let url = try #require(PlannotatorReviewURL("http://localhost:4567"))
    let resolved = try router.resolve(id: prepared.id, capability: capability, task: task, owner: owner, url: url)
    #expect(resolved.isNew)
    router.commit(id: prepared.id, tileID: CanvasNodeID(), url: url)
    let text = "# Plan\n"
    let handoff = TaskReviewHandoff(
      taskID: task.id, reviewID: prepared.id, sessionID: fixture.sessionID, sessionFile: file,
      workingDirectory: fixture.project.path, receiptEntryID: "sha256:" + hash(text))
    let receipt = TaskReviewReceipt(
      handoff: handoff, decision: .approved, path: "/tmp/plan.md", sha256: hash(text), reviewedText: text, feedback: "")
    #expect(try router.complete(handoff: handoff, capability: capability, task: task, owner: owner, receipt: receipt).receipt == receipt)

    let claude = CanvasNode(kind: .agent, title: "Claude", frame: .zero,
      content: AgentTileConfiguration(tool: .claude, sessionID: UUID()).contentValue)
    let claudeTask = MosaicTask(title: "C", goal: "G", sourceTileID: claude.id, sessionTileID: claude.id)
    let claudePrepared = try router.prepare(task: claudeTask, owner: claude)
    _ = try router.resolve(
      id: claudePrepared.id, capability: claudePrepared.environment[TaskReviewRoute.capabilityEnvironment]!,
      task: claudeTask, owner: claude, url: url)
    router.commit(id: claudePrepared.id, tileID: CanvasNodeID(), url: url)
    let claudeHandoff = TaskReviewHandoff(
      taskID: claudeTask.id, reviewID: claudePrepared.id, sessionID: claude.agentConfiguration!.sessionID!,
      sessionFile: "/tmp/x", workingDirectory: "/tmp", receiptEntryID: "x")
    let claudeReceipt = TaskReviewReceipt(
      handoff: claudeHandoff, decision: .approved, path: "/tmp/p.md", sha256: hash(text), reviewedText: text, feedback: "")
    #expect(throws: TaskReviewRouter.RouteError.invalidSource) {
      try router.complete(
        handoff: claudeHandoff, capability: claudePrepared.environment[TaskReviewRoute.capabilityEnvironment]!,
        task: claudeTask, owner: claude, receipt: claudeReceipt)
    }
  }

  @Test func routerMarksOpenCodexReviewsEndedWithoutApprovingAndKeepsThemOtherwise() throws {
    let fixture = try Fixture()
    defer { fixture.cleanup() }
    var configuration = fixture.unbound
    configuration.sessionID = fixture.sessionID
    configuration.sessionFile = try fixture.rollout()
    let owner = fixture.owner(configuration)
    let task = MosaicTask(title: "T", goal: "G", sourceTileID: owner.id, sessionTileID: owner.id)
    let router = TaskReviewRouter()
    router.enable(endpoint: "/tmp/e.sock", browser: "/tmp/b")
    let url = try #require(PlannotatorReviewURL("http://localhost:4567"))
    func openReview() throws -> (id: UUID, capability: String, tile: CanvasNodeID) {
      let prepared = try router.prepare(task: task, owner: owner)
      let capability = try #require(prepared.environment[TaskReviewRoute.capabilityEnvironment])
      _ = try router.resolve(id: prepared.id, capability: capability, task: task, owner: owner, url: url)
      let tile = CanvasNodeID()
      router.commit(id: prepared.id, tileID: tile, url: url)
      return (prepared.id, capability, tile)
    }

    // Esc or Plannotator exit without a decision: the bridge reports it once.
    let escaped = try openReview()
    #expect(throws: TaskReviewRouter.RouteError.invalidSource) {
      try router.abandon(id: escaped.id, capability: "wrong", task: task, owner: owner)
    }
    #expect(try router.abandon(id: escaped.id, capability: escaped.capability, task: task, owner: owner) == escaped.tile)
    #expect(try router.abandon(id: escaped.id, capability: escaped.capability, task: task, owner: owner) == nil)

    // A review that was never opened has no tile to mark.
    let unopened = try router.prepare(task: task, owner: owner)
    #expect(try router.abandon(
      id: unopened.id, capability: try #require(unopened.environment[TaskReviewRoute.capabilityEnvironment]),
      task: task, owner: owner) == nil)

    // A delivered review is never marked ended.
    let delivered = try openReview()
    let text = "# Plan\n"
    let handoff = TaskReviewHandoff(
      taskID: task.id, reviewID: delivered.id, sessionID: fixture.sessionID, sessionFile: configuration.sessionFile!,
      workingDirectory: fixture.project.path, receiptEntryID: "sha256:" + hash(text))
    _ = try router.complete(
      handoff: handoff, capability: delivered.capability, task: task, owner: owner,
      receipt: TaskReviewReceipt(handoff: handoff, decision: .approved, path: "/tmp/plan.md",
        sha256: hash(text), reviewedText: text, feedback: ""))
    #expect(try router.abandon(id: delivered.id, capability: delivered.capability, task: task, owner: owner) == nil)

    // Codex exiting: every still-open Codex review of the Task ends, once; Pi and delivered ones do not.
    let open = try openReview()
    #expect(router.abandonOpenReviews(taskID: task.id, tool: .pi).isEmpty)
    #expect(router.abandonOpenReviews(taskID: UUID(), tool: .codex).isEmpty)
    #expect(router.abandonOpenReviews(taskID: task.id, tool: .codex) == [open.tile])
    #expect(router.abandonOpenReviews(taskID: task.id, tool: .codex).isEmpty)
  }

  @Test func ownerProcessEndHookFiresForTheEndedTile() throws {
    let fixture = try Fixture()
    defer { fixture.cleanup() }
    let owner = fixture.owner(fixture.unbound)
    var ended: [CanvasNodeID] = []
    let exiting = TerminalSessionStore(
      configuration: .init(executable: "/usr/bin/true", arguments: [], workingDirectory: fixture.project.path))
    defer { exiting.closeAll() }
    exiting.onProcessEnded = { ended.append($0) }
    _ = exiting.startOrReuse(for: owner.id, workingDirectory: fixture.project.path, startupCommand: nil)
    let deadline = Date().addingTimeInterval(10)
    while exiting.isRunning(owner.id) && Date() < deadline {
      RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }
    #expect(!exiting.isRunning(owner.id))
    _ = exiting.reapFinishedSession(for: owner.id)
    #expect(Set(ended) == [owner.id])
  }

  @Test func tomlStringEscapesPathsForPerLaunchConfig() {
    #expect(CodexTaskRuntime.tomlString("/a b/\"q\"\\c") == "\"/a b/\\\"q\\\"\\\\c\"")
  }
}
