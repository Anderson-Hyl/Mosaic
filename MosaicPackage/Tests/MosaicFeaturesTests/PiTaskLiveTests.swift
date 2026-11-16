import AppKit
import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCanvas
import MosaicCore
import MosaicMCP
import MosaicPersistence
import Testing

@testable import MosaicFeatures

@MainActor
@Suite(.serialized, .dependencies {
  $0.uuid = .incrementing
  $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
  try $0.bootstrapDatabase()
})
struct PiTaskLiveTests {
  @Test(.enabled(if: ProcessInfo.processInfo.environment["MOSAIC_PI_LIVE_PROJECT"] != nil))
  func nativePiPlanReviewLoop() async throws {
    let environment = ProcessInfo.processInfo.environment
    let path = try #require(environment["MOSAIC_PI_LIVE_PROJECT"])
    let project = URL(fileURLWithPath: try PiTaskRuntime.projectDirectory(path))
    let temporary = try PiTaskRuntime.projectDirectory(FileManager.default.temporaryDirectory.path) + "/"
    #expect((path as NSString).isAbsolutePath)
    try #require(project.path.hasPrefix(temporary) || project.path.hasPrefix("/private/tmp/"))
    try #require(project.path != URL(fileURLWithPath: #filePath).deletingLastPathComponent().path)
    let browser = try #require(environment["MOSAIC_PI_LIVE_BROWSER"])
    try #require((browser as NSString).isAbsolutePath && FileManager.default.isExecutableFile(atPath: browser))
    let goal = try #require(environment["MOSAIC_PI_LIVE_GOAL"])
    try #require(!goal.isEmpty)
    let result = project.appendingPathComponent("result.txt")
    try #require(!FileManager.default.fileExists(atPath: result.path))
    try #require(FileManager.default.fileExists(atPath: project.appendingPathComponent("AGENTS.md").path))
    let support = project.appendingPathComponent("NativeSupport")
    try #require(!FileManager.default.fileExists(atPath: support.path))
    _ = NSApplication.shared
    let terminals = TerminalSessionStore(configuration: .init(workingDirectory: project.path))
    let web = WebSessionStore(dataStore: { .nonPersistent() })
    let runtime = PiTaskRuntime(terminals: terminals, supportDirectory: support)
    let router = TaskReviewRouter()
    let socket = "/tmp/mosaic-pi-live-" + UUID().uuidString + ".sock"
    runtime.endpoint = socket
    runtime.browser = browser
    router.enable(endpoint: socket, browser: browser)
    let source = CanvasNode(kind: .terminal, title: "Live source", frame: .zero)
    let sessionID = UUID()
    let configuration = AgentTileConfiguration(tool: .pi, sessionID: sessionID,
      workingDirectory: project.path, requiresExplicitResume: true)
    let owner = CanvasNode(kind: .agent, title: "Live Pi", frame: CanvasRect(x: 0, y: 0, width: 400, height: 300),
      content: configuration.contentValue)
    let task = MosaicTask(title: "Isolated native live test", goal: goal, sourceTileID: source.id, sessionTileID: owner.id, createdAt: Date(timeIntervalSince1970: 1_700_000_000))
    let receipt = PiTaskLiveReceipt(file: project.appendingPathComponent("receipt.json"), values: [
      "status": "starting", "taskID": task.id.uuidString, "sessionID": sessionID.uuidString,
      "ownerID": owner.id.rawValue.uuidString, "socketPath": socket,
      "sessionDirectory": support.appendingPathComponent("PiTaskSessions/" + sessionID.uuidString.lowercased()).path,
    ])
    try receipt.save()
    defer {
      try? terminals.readScreen(for: owner.id).text.write(to: project.appendingPathComponent("screen.txt"), atomically: true, encoding: .utf8)
      terminals.closeAll()
      web.closeAll()
      router.disable()
      runtime.removeLaunchFiles()
    }
    do {
      let snapshot = try await RoomStore.loadOrCreateActiveRoom()
      try await RoomStore.persistCanvas(roomID: snapshot.roomID, viewport: .default,
        backgroundStyle: .grid, nodes: [source])
      try await TaskStore.createPi(task, roomID: snapshot.roomID, owner: owner)
      let store = Store(initialState: AppFeature.State(phase: .ready,
        canvas: CanvasFeature.State(nodes: [source, owner]), roomID: snapshot.roomID, tasks: [task])) { AppFeature() }
      let agent = MosaicAgentServer(store: store)
      defer { agent.stop() }
      let dependencies = withEscapedDependencies { $0 }
      agent.confirmTaskSession = { taskID, capability, actualID, file, directory, durable in
        try await dependencies.yield {
          guard taskID == task.id else { throw TaskReviewRouter.RouteError.invalidSource }
          let current = try TaskSessionBinding.configuration(for: store.canvas.nodes[id: task.sessionTileID])
          guard current.tool == .pi, current.sessionID == actualID, current.workingDirectory == directory,
            current.sessionFile == nil || current.sessionFile == file
          else { throw TaskSessionError.sessionUnavailable }
          try runtime.confirm(task: task, capability: capability, sessionID: actualID,
            sessionFile: file, directory: directory, durable: durable)
          if durable {
            let confirmed = try await TaskStore.confirmSession(taskID: taskID, sessionID: actualID,
              sessionFile: file, workingDirectory: directory)
            await store.send(.taskSessionConfirmed(ownerID: owner.id, configuration: confirmed)).finish()
          }
          receipt.values["sessionFile"] = file
          receipt.values["status"] = durable ? "durable" : "acknowledged"
          try receipt.save()
        }
      }
      agent.prepareTaskReview = { taskID, capability in
        guard taskID == task.id else { throw TaskReviewRouter.RouteError.invalidSource }
        let current = store.canvas.nodes[id: task.sessionTileID]
        try runtime.requireConfirmed(task: task, owner: current, capability: capability)
        return try router.prepare(task: task, owner: current)
      }
      agent.openTaskReview = { id, capability, url in
        guard router.taskID(for: id, capability: capability) == task.id else {
          throw TaskReviewRouter.RouteError.invalidSource
        }
        let current = store.canvas.nodes[id: task.sessionTileID]
        try runtime.requireActive(task: task, owner: current)
        let resolved = try router.resolve(id: id, capability: capability, task: task, owner: current, url: url)
        if let tileID = resolved.tileID {
          guard store.canvas.nodes[id: tileID]?.taskReview?.taskID == task.id else {
            throw TaskReviewRouter.RouteError.invalidSource
          }
          return tileID
        }
        let tileID = CanvasNodeID()
        store.send(.taskReviewReceived(id: tileID, taskID: task.id))
        guard store.canvas.nodes[id: tileID]?.taskReview?.taskID == task.id else {
          throw TaskReviewRouter.RouteError.invalidSource
        }
        let page = try web.openReview(tileID, url: url)
        #expect(!page.configuration.websiteDataStore.isPersistent)
        #expect(web.homepage(for: tileID) == nil)
        router.commit(id: id, tileID: tileID, url: url)
        var reviews = receipt.values["reviews"] as? [[String: String]] ?? []
        reviews.append(["reviewID": id.uuidString, "tileID": tileID.rawValue.uuidString, "url": url.rawValue])
        receipt.values["reviews"] = reviews
        receipt.values["firstReviewURL"] = receipt.values["firstReviewURL"] ?? url.rawValue
        receipt.values["currentReviewURL"] = url.rawValue
        receipt.values["reviewID"] = id.uuidString
        receipt.values["status"] = "review-open"
        try receipt.save()
        return tileID
      }
      let names: Set<String> = ["mosaic_task_session_ready", "mosaic_prepare_task_review", TaskReviewRoute.toolName]
      let tools = agent.makeTools().filter { names.contains($0.name) }.map { tool in
        var captured = tool
        captured.handler = { arguments in try await dependencies.yield { try await tool.handler(arguments) } }
        return captured
      }
      let server = MCPSocketServer(socketPath: socket, info: .init(name: "Mosaic isolated live test", version: "1"), tools: tools)
      try server.start()
      defer { server.stop() }
      try runtime.start(task: task, owner: owner, recovering: false)
      let clock = ContinuousClock()
      let deadline = clock.now.advanced(by: .seconds(180))
      while !FileManager.default.fileExists(atPath: result.path), clock.now < deadline {
        try #require(terminals.isRunning(owner.id), "The isolated Pi process exited; inspect screen.txt and receipt.json.")
        try await Task.sleep(for: .milliseconds(100))
      }
      try #require(FileManager.default.fileExists(atPath: result.path), "Live review timed out; inspect receipt.json and screen.txt.")
      #expect(try String(contentsOf: result, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) == "MAPLE-731 v2")
      let file = try #require(store.canvas.nodes[id: owner.id]?.agentConfiguration?.sessionFile)
      _ = try PiTaskSessionReference(sessionID: sessionID, sessionFile: file, workingDirectory: project.path)
      let records = try String(contentsOfFile: file, encoding: .utf8).split(separator: "\n").compactMap {
        try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]
      }
      let custom = records.filter { $0["type"] as? String == "custom_message" }
      try #require(custom.contains { $0["customType"] as? String == "mosaic-task-ask" })
      let decisions = custom.filter { $0["customType"] as? String == "mosaic-task-review" }
        .compactMap { $0["details"] as? [String: Any] }
      try #require(decisions.contains { $0["approved"] as? Bool == false })
      try #require(decisions.contains { $0["approved"] as? Bool == true })
      try #require((receipt.values["reviews"] as? [[String: String]])?.count == 2)
      #expect(try await TaskStore.load(id: task.id) == task)
      #expect(store.canvas.nodes[id: source.id] == source)
      receipt.values["status"] = "completed"
      try receipt.save()
    } catch {
      receipt.values["status"] = "failed"
      receipt.values["error"] = error.localizedDescription
      try? receipt.save()
      throw error
    }
  }

  @Test(.enabled(if: ProcessInfo.processInfo.environment["MOSAIC_PI_RECOVERY_PROJECT"] != nil))
  func nativePiReconnectsExactSessionWithoutNewTurn() async throws {
    let environment = ProcessInfo.processInfo.environment
    let project = URL(fileURLWithPath: try PiTaskRuntime.projectDirectory(
      #require(environment["MOSAIC_PI_RECOVERY_PROJECT"])))
    let temporary = try PiTaskRuntime.projectDirectory(FileManager.default.temporaryDirectory.path) + "/"
    try #require(project.path.hasPrefix(temporary) || project.path.hasPrefix("/private/tmp/"))
    let browser = try #require(environment["MOSAIC_PI_LIVE_BROWSER"])
    try #require((browser as NSString).isAbsolutePath && FileManager.default.isExecutableFile(atPath: browser))
    let receiptFile = project.appendingPathComponent("receipt.json")
    let values = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: receiptFile)) as? [String: Any])
    try #require(values["status"] as? String == "completed")
    let sessionID = try #require((values["sessionID"] as? String).flatMap(UUID.init(uuidString:)))
    let taskID = try #require((values["taskID"] as? String).flatMap(UUID.init(uuidString:)))
    let ownerID = try #require((values["ownerID"] as? String).flatMap(UUID.init(uuidString:)))
    let file = try #require(values["sessionFile"] as? String)
    _ = try PiTaskSessionReference(sessionID: sessionID, sessionFile: file, workingDirectory: project.path)
    let transcript = try Data(contentsOf: URL(fileURLWithPath: file))
    let receipt = PiTaskLiveReceipt(file: receiptFile, values: values)
    receipt.values["recovered"] = false
    receipt.values["recoveryStatus"] = "starting"
    try receipt.save()
    _ = NSApplication.shared
    let terminals = TerminalSessionStore(configuration: .init(workingDirectory: project.path))
    let runtime = PiTaskRuntime(terminals: terminals, supportDirectory: project.appendingPathComponent("NativeSupport"))
    let router = TaskReviewRouter()
    let socket = "/tmp/mosaic-pi-recover-" + UUID().uuidString + ".sock"
    runtime.endpoint = socket
    runtime.browser = browser
    router.enable(endpoint: socket, browser: browser)
    let configuration = AgentTileConfiguration(tool: .pi, sessionID: sessionID, workingDirectory: project.path,
      requiresExplicitResume: true, sessionFile: file)
    let source = CanvasNode(kind: .terminal, title: "Recovery source", frame: .zero)
    let owner = CanvasNode(id: CanvasNodeID(rawValue: ownerID), kind: .agent, title: "Recovered Pi", frame: .zero,
      content: configuration.contentValue)
    let task = MosaicTask(id: taskID, title: "Isolated recovery test", goal: "", sourceTileID: source.id,
      sessionTileID: owner.id, createdAt: Date(timeIntervalSince1970: 1_700_000_000))
    defer {
      try? terminals.readScreen(for: owner.id).text.write(to: project.appendingPathComponent("recovery-screen.txt"), atomically: true, encoding: .utf8)
      terminals.closeAll()
      router.disable()
      runtime.removeLaunchFiles()
    }
    do {
      let snapshot = try await RoomStore.loadOrCreateActiveRoom()
      try await RoomStore.persistCanvas(roomID: snapshot.roomID, viewport: .default,
        backgroundStyle: .grid, nodes: [source, owner])
      try await TaskStore.create(task, expectedConfiguration: configuration)
      let store = Store(initialState: AppFeature.State(phase: .ready,
        canvas: CanvasFeature.State(nodes: [source, owner]), roomID: snapshot.roomID, tasks: [task])) { AppFeature() }
      let agent = MosaicAgentServer(store: store)
      defer { agent.stop() }
      let dependencies = withEscapedDependencies { $0 }
      agent.confirmTaskSession = { actualTaskID, capability, actualID, actualFile, directory, durable in
        try await dependencies.yield {
          guard actualTaskID == taskID, actualID == sessionID, actualFile == file, directory == project.path,
            store.canvas.nodes[id: owner.id]?.agentConfiguration == configuration
          else { throw TaskSessionError.sessionUnavailable }
          try runtime.confirm(task: task, capability: capability, sessionID: actualID,
            sessionFile: actualFile, directory: directory, durable: durable)
          if durable {
            let confirmed = try await TaskStore.confirmSession(taskID: taskID, sessionID: actualID,
              sessionFile: actualFile, workingDirectory: directory)
            await store.send(.taskSessionConfirmed(ownerID: owner.id, configuration: confirmed)).finish()
            try runtime.requireActive(task: task, owner: store.canvas.nodes[id: owner.id])
            try #require(Data(contentsOf: URL(fileURLWithPath: file)) == transcript)
            receipt.values["recovered"] = true
            receipt.values["recoveryStatus"] = "durable"
            try receipt.save()
          }
        }
      }
      agent.prepareTaskReview = { actualTaskID, capability in
        guard actualTaskID == taskID else { throw TaskReviewRouter.RouteError.invalidSource }
        let current = store.canvas.nodes[id: owner.id]
        try runtime.requireConfirmed(task: task, owner: current, capability: capability)
        return try router.prepare(task: task, owner: current)
      }
      let names: Set<String> = ["mosaic_task_session_ready", "mosaic_prepare_task_review"]
      let tools = agent.makeTools().filter { names.contains($0.name) }.map { tool in
        var captured = tool
        captured.handler = { arguments in try await dependencies.yield { try await tool.handler(arguments) } }
        return captured
      }
      let server = MCPSocketServer(socketPath: socket, info: .init(name: "Mosaic isolated recovery test", version: "1"), tools: tools)
      try server.start()
      defer { server.stop() }
      try runtime.start(task: task, owner: owner, recovering: true)
      let clock = ContinuousClock()
      let deadline = clock.now.advanced(by: .seconds(30))
      while receipt.values["recovered"] as? Bool != true, clock.now < deadline {
        try #require(terminals.isRunning(owner.id), "Recovered Pi exited; inspect recovery-screen.txt.")
        try await Task.sleep(for: .milliseconds(100))
      }
      try #require(receipt.values["recovered"] as? Bool == true, "Recovery timed out; inspect recovery-screen.txt.")
      try #require(Data(contentsOf: URL(fileURLWithPath: file)) == transcript)
      #expect(store.canvas.nodes[id: owner.id]?.agentConfiguration == configuration)
      #expect(try await TaskStore.load(id: taskID) == task)
    } catch {
      receipt.values["recoveryStatus"] = "failed"
      receipt.values["recoveryError"] = error.localizedDescription
      try? receipt.save()
      throw error
    }
  }
}

@MainActor
private final class PiTaskLiveReceipt {
  let file: URL
  var values: [String: Any]

  init(file: URL, values: [String: Any]) {
    self.file = file
    self.values = values
  }

  func save() throws {
    try JSONSerialization.data(withJSONObject: values, options: [.prettyPrinted, .sortedKeys]).write(to: file, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
  }
}
