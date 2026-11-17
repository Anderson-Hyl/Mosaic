import AppKit
import ComposableArchitecture
import CryptoKit
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCanvas
import MosaicCore
import MosaicMCP
import MosaicPersistence
import Testing

@testable import MosaicFeatures

/// Opt-in canary host for Kiro CLI. It runs the real `KiroTaskRuntime`,
/// `MosaicAgentServer`, `TaskReviewRouter` and `WebSessionStore` against a
/// throwaway project and a temporary database. The owner runs directly on a
/// Mosaic PTY (no tmux: the session-lock bind needs kiro-cli to descend from the
/// tile's shell). It registers the global `mosaic` entry in
/// `~/.kiro/settings/mcp.json`, as the app does. It never touches the running app.
/// Control: write `start`, `resume`, `status`, `screen`, `esc`, `send:<text>` or
/// `quit` to `<dir>/cmd`; events go to `<dir>/events.jsonl`. Run without `KIRO_*`
/// in the environment (a Kiro session's own variables would leak into the owner).
@MainActor
@Suite(.serialized, .dependencies {
  $0.uuid = .incrementing
  $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
  try $0.bootstrapDatabase()
})
struct KiroTaskLiveTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["MOSAIC_KIRO_LIVE_DIR"] != nil))
  func kiroOwnerBindReviewResumeCanary() async throws {
    let environment = ProcessInfo.processInfo.environment
    let directory = URL(fileURLWithPath: try #require(environment["MOSAIC_KIRO_LIVE_DIR"]))
    let project = directory.appendingPathComponent("project")
    let temporary = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path + "/"
    let resolved = directory.resolvingSymlinksInPath().path
    try #require(resolved.hasPrefix(temporary) || resolved.hasPrefix("/tmp/") || resolved.hasPrefix("/private/tmp/"))
    try #require(FileManager.default.fileExists(atPath: project.path))
    let browser = try #require(environment["MOSAIC_KIRO_LIVE_BROWSER"])
    try #require((browser as NSString).isAbsolutePath && FileManager.default.isExecutableFile(atPath: browser))
    let goal = try #require(environment["MOSAIC_KIRO_LIVE_GOAL"])
    let events = KiroLiveEvents(file: directory.appendingPathComponent("events.jsonl"))
    let commandFile = directory.appendingPathComponent("cmd")
    _ = NSApplication.shared
    let terminals = TerminalSessionStore(configuration: .init(
      executable: "/bin/sh", arguments: [],
      workingDirectory: project.path))
    let web = WebSessionStore(dataStore: { .nonPersistent() })
    let support = directory.appendingPathComponent("Support")
    let runtime = KiroTaskRuntime(terminals: terminals, supportDirectory: support)
    let router = TaskReviewRouter()
    let socket = "/tmp/mosaic-kiro-live-" + UUID().uuidString.prefix(8) + ".sock"
    runtime.endpoint = socket
    runtime.browser = browser
    router.enable(endpoint: socket, browser: browser)
    let source = CanvasNode(kind: .terminal, title: "Canary source", frame: .zero)
    let unbound = AgentTileConfiguration(tool: .kiro, workingDirectory: project.path, requiresExplicitResume: true)
    let owner = CanvasNode(kind: .agent, title: "Canary Kiro", frame: CanvasRect(x: 0, y: 0, width: 400, height: 300),
      content: unbound.contentValue)
    let task = MosaicTask(title: "Canary", goal: goal, sourceTileID: source.id, sessionTileID: owner.id,
      createdAt: Date(timeIntervalSince1970: 1_700_000_000))
    defer {
      terminals.closeAll()
      web.closeAll()
      router.disable()
      runtime.removeLaunchFiles()
    }
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
    try await RoomStore.persistCanvas(roomID: snapshot.roomID, viewport: .default, backgroundStyle: .grid, nodes: [source])
    try await TaskStore.createKiro(task, roomID: snapshot.roomID, owner: owner)
    let store = Store(initialState: AppFeature.State(phase: .ready,
      canvas: CanvasFeature.State(nodes: [source, owner]), roomID: snapshot.roomID, tasks: [task])) { AppFeature() }
    let agent = MosaicAgentServer(store: store)
    defer { agent.stop() }
    let dependencies = withEscapedDependencies { $0 }
    agent.bindKiroTask = { taskID, capability, bridgePid in
      try await dependencies.yield {
        guard taskID == task.id else { throw TaskReviewRouter.RouteError.invalidSource }
        let current = store.canvas.nodes[id: task.sessionTileID]
        guard let configuration = current?.agentConfiguration, configuration.tool == .kiro,
          let directory = configuration.workingDirectory
        else { throw TaskSessionError.sessionUnavailable }
        let reference: KiroTaskSessionReference
        do {
          reference = try runtime.bind(task: task, capability: capability, bridgePid: bridgePid)
        } catch {
          events.log("bind-refused", ["bridgePid": String(bridgePid), "error": error.localizedDescription])
          throw error
        }
        if configuration.sessionFile != reference.sessionFile {
          let confirmed = try await TaskStore.bindBridgeSession(tool: .kiro, taskID: taskID,
            sessionID: reference.sessionID, sessionFile: reference.sessionFile, workingDirectory: directory)
          await store.send(.taskSessionConfirmed(ownerID: owner.id, configuration: confirmed)).finish()
        }
        events.log("bound", ["bridgePid": String(bridgePid), "sessionID": reference.sessionID.uuidString.lowercased(),
          "sessionFile": reference.sessionFile])
        return (reference.sessionFile, reference.sessionID)
      }
    }
    agent.prepareTaskReview = { taskID, capability in
      guard taskID == task.id else { throw TaskReviewRouter.RouteError.invalidSource }
      let current = store.canvas.nodes[id: task.sessionTileID]
      try runtime.requireBound(task: task, owner: current, capability: capability)
      return try router.prepare(task: task, owner: current)
    }
    agent.openTaskReview = { id, capability, url in
      guard router.taskID(for: id, capability: capability) == task.id else {
        throw TaskReviewRouter.RouteError.invalidSource
      }
      let current = store.canvas.nodes[id: task.sessionTileID]
      try runtime.requireActive(task: task, owner: current)
      let resolved = try router.resolve(id: id, capability: capability, task: task, owner: current, url: url)
      if let tileID = resolved.tileID { return tileID }
      let tileID = CanvasNodeID()
      store.send(.taskReviewReceived(id: tileID, taskID: task.id))
      let page = try web.openReview(tileID, url: url)
      router.commit(id: id, tileID: tileID, url: url)
      events.log("review-open", [
        "reviewID": id.uuidString, "tileID": tileID.rawValue.uuidString, "url": url.rawValue,
        "persistentStore": String(page.configuration.websiteDataStore.isPersistent),
      ])
      return tileID
    }
    agent.completeCodexReview = { delivery, sessionCapability, reviewCapability in
      try await dependencies.yield {
        guard let current = store.tasks.first(where: { $0.id == delivery.handoff.taskID }) else {
          throw TaskReviewRouter.RouteError.invalidSource
        }
        let ownerNode = store.canvas.nodes[id: current.sessionTileID]
        let receipt = try runtime.requireReviewDelivery(
          task: current, owner: ownerNode, capability: sessionCapability, delivery: delivery)
        let completion = try router.complete(
          handoff: delivery.handoff, capability: reviewCapability, task: current, owner: ownerNode, receipt: receipt)
        await store.send(.taskReviewDelivered(completion)).finish()
        web.close(completion.reviewTileID)
        events.log("delivered", [
          "decision": String(describing: receipt.decision), "mosaicSHA256": receipt.sha256,
          "reportedSHA256": delivery.sha256, "reviewID": delivery.handoff.reviewID.uuidString,
          "planPath": receipt.path, "feedback": receipt.feedback,
        ])
      }
    }
    agent.abandonCodexReview = { taskID, reviewID, sessionCapability, reviewCapability in
      try await dependencies.yield {
        guard taskID == task.id else { throw TaskReviewRouter.RouteError.invalidSource }
        let current = store.canvas.nodes[id: task.sessionTileID]
        try runtime.requireBound(task: task, owner: current, capability: sessionCapability)
        if let tileID = try router.abandon(id: reviewID, capability: reviewCapability, task: task, owner: current) {
          events.log("review-unavailable", [
            "reviewID": reviewID.uuidString, "tileID": tileID.rawValue.uuidString,
            "marked": String(web.markReviewUnavailable(tileID)), "source": "bridge",
          ])
        }
      }
    }
    terminals.onProcessEnded = { id in
      guard id == owner.id else { return }
      for tileID in router.abandonOpenReviews(taskID: task.id, tool: .kiro) {
        events.log("review-unavailable", [
          "tileID": tileID.rawValue.uuidString, "marked": String(web.markReviewUnavailable(tileID)), "source": "owner-exit",
        ])
      }
    }
    let names: Set<String> = [
      "mosaic_provider_task_bind", "mosaic_provider_review_delivered", "mosaic_provider_review_unavailable",
      "mosaic_prepare_task_review", TaskReviewRoute.toolName,
    ]
    let tools = agent.makeTools().filter { names.contains($0.name) }.map { tool in
      var captured = tool
      captured.handler = { arguments in try await dependencies.yield { try await tool.handler(arguments) } }
      return captured
    }
    let server = MCPSocketServer(socketPath: socket, info: .init(name: "Mosaic isolated Kiro canary", version: "1"), tools: tools)
    try server.start()
    defer { server.stop() }
    events.log("ready", ["taskID": task.id.uuidString, "ownerID": owner.id.rawValue.uuidString, "socket": socket])

    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(Int(environment["MOSAIC_KIRO_LIVE_SECONDS"] ?? "") ?? 1800))
    var wasRunning = false
    while clock.now < deadline {
      let running = terminals.isRunning(owner.id)
      if running != wasRunning {
        events.log(running ? "owner-running" : "owner-stopped", [:])
        wasRunning = running
      }
      if let command = try? String(contentsOf: commandFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
        !command.isEmpty
      {
        try? FileManager.default.removeItem(at: commandFile)
        do {
          switch command {
          case "start":
            try runtime.start(task: task, owner: store.canvas.nodes[id: owner.id] ?? owner, recovering: false)
            events.log("started", [:])
          case "resume":
            let current = try #require(store.canvas.nodes[id: owner.id])
            try runtime.start(task: task, owner: current, recovering: true)
            events.log("resumed", ["configuration": String(describing: current.agentConfiguration)])
          case "status":
            events.log("status", [
              "tiles": store.canvas.nodes.map { "\($0.kind)" }.joined(separator: ","),
              "reviewTiles": String(store.canvas.nodes.filter { $0.taskReview != nil }.count),
              "reviewStates": store.canvas.nodes.filter { $0.taskReview != nil }.map {
                "\($0.id.rawValue.uuidString):mayRender=\(web.mayRender($0.id)),status=\(web.status(for: $0.id))"
              }.joined(separator: ";"),
              "sessionID": store.canvas.nodes[id: owner.id]?.agentConfiguration?.sessionID?.uuidString.lowercased() ?? "nil",
              "sessionFile": store.canvas.nodes[id: owner.id]?.agentConfiguration?.sessionFile ?? "nil",
              "ownerRunning": String(terminals.isRunning(owner.id)),
            ])
          case "screen":
            events.log("screen", ["text": String((try? terminals.readScreen(for: owner.id).text)?.suffix(3000) ?? "")])
          case "esc":
            _ = try terminals.sendInput(for: owner.id, text: "\u{1B}", submit: false)
            events.log("sent-esc", [:])
          case let line where line.hasPrefix("send:"):
            _ = try terminals.sendInput(for: owner.id, text: String(line.dropFirst(5)), submit: true)
            events.log("sent", ["text": String(line.dropFirst(5))])
          case "quit":
            events.log("quit", [:])
            return
          default:
            events.log("unknown-command", ["command": command])
          }
        } catch {
          events.log("command-failed", ["command": command, "error": error.localizedDescription])
        }
      }
      try await Task.sleep(for: .milliseconds(200))
    }
    events.log("deadline", [:])
  }
}

@MainActor
private final class KiroLiveEvents {
  let file: URL

  init(file: URL) { self.file = file }

  func log(_ name: String, _ values: [String: String]) {
    var record = values
    record["event"] = name
    record["time"] = ISO8601DateFormatter().string(from: Date())
    guard let data = try? JSONSerialization.data(withJSONObject: record, options: [.sortedKeys]) else { return }
    if let handle = try? FileHandle(forWritingTo: file) {
      handle.seekToEndOfFile()
      handle.write(data + Data("\n".utf8))
      try? handle.close()
    } else {
      try? (data + Data("\n".utf8)).write(to: file)
    }
  }
}
