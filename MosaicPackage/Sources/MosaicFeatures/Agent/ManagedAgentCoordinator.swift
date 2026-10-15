import Foundation
import MosaicCore
import MosaicMCP

@MainActor
final class ManagedAgentCoordinator {
  private struct Session {
    let generation: UUID
    let connection: ACPConnection
    let configuration: ManagedAgentConfiguration
    var launch: ManagedAgentLaunch?
    var sessionID: String?
    var requestID: String?
    var mode: String?
    var loopCapable = false
    var preparing: Task<Void, Never>?
    var turn: Task<Void, Never>?
    var cancelDispatch: Task<Void, Never>?
  }
  private weak var server: MosaicAgentServer?
  private let state: ManagedAgentSessionStore
  private let preparation = ManagedAgentPreparation()
  typealias LaunchProvider = @Sendable (ManagedAgentConfiguration, @escaping @Sendable (String) async -> Void) async throws -> ManagedAgentLaunch
  private let launchProvider: LaunchProvider
  private var sessions: [UUID: Session] = [:]
  private var permissions: [UUID: CheckedContinuation<Bool, Never>] = [:]

  init(server: MosaicAgentServer, state: ManagedAgentSessionStore = .shared, launchProvider: LaunchProvider? = nil) {
    self.server = server; self.state = state
    let preparation = self.preparation
    self.launchProvider = launchProvider ?? { configuration, progress in
      try await preparation.prepare(configuration, progress: progress)
    }
    state.prepare = { [weak self] id, configuration in self?.prepare(id, configuration) }
    state.submit = { [weak self] id, text in
      do { try self?.enqueue(id, text: text) }
      catch { self?.state.entries[id]?.detail = error.localizedDescription }
    }
    state.stop = { [weak self] id in self?.stop(id) }
    state.close = { [weak self] id in self?.close(id) }
    state.authenticate = { [weak self] id, method in self?.authenticate(id, method: method) }
    state.answerPermission = { [weak self] id, permissionID, allowed in
      guard self?.state.entries[id]?.permission?.id == permissionID else { return }
      self?.answerPermission(id, allowed)
    }
  }

  func owns(_ id: UUID) -> Bool { sessions[id]?.sessionID != nil }

  /// A check is a separate, exact command decision; a provider's permission
  /// grant or the approval of an implementation step cannot answer it.
  func approveLoopCheck(_ task: LoopTask, command: String, purpose: String) async -> [String: String]? {
    let id = task.sourceTileID
    guard let session = sessions[id], session.requestID == task.promptID,
      session.sessionID?.lowercased() == task.sourceSessionID, session.turn != nil,
      state.entries[id]?.phase == .running, permissions[id] == nil, let server else { return nil }
    let permissionID = UUID()
    state.entries[id]?.permission = .init(id: permissionID, title: "运行本步骤的检查？",
      detail: "目录：\(task.directory)\n命令（zsh）：\(command)\n证明：\(purpose)\n最长运行：10 分钟\n代码版本：\(task.attempts.last?.snapshot.fingerprint ?? "未知")")
    let expiry = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(120)) } catch { return }
      guard let self, state.entries[id]?.permission?.id == permissionID else { return }
      answerPermission(id, false)
    }
    defer { expiry.cancel() }
    let allowed = await withCheckedContinuation { permissions[id] = $0 }
    guard allowed, current(id, session.generation), sessions[id]?.requestID == session.requestID,
      state.entries[id]?.phase == .running, server.store.state.canvas.loopArmed.contains(id),
      server.loopConnections.isReady(tileID: id),
      let latest = server.loopTask(task.id), latest.runID == task.runID, latest.phase == .implementing,
      latest.attempts.last?.snapshot == task.attempts.last?.snapshot else { return nil }
    // Checks need the provider's prepared PATH, but never the bridge identity.
    return session.launch?.environment.filter { !$0.key.hasPrefix("MOSAIC_LOOP_") }
  }

  func revokePendingPermission(_ id: UUID) { answerPermission(id, false) }

  func refreshConnections() {
    guard let server else { return }
    for (id, session) in sessions where session.loopCapable && state.entries[id]?.phase != .preparing {
      let ready = server.loopConnections.isReady(tileID: id, sessionID: session.sessionID)
      if state.entries[id]?.loopAvailable != ready {
        state.entries[id]?.loopAvailable = ready
        if !ready { state.entries[id]?.detail = "Loop 接入中断，不能发送新的受控任务。" }
      }
    }
  }

  func prepare(_ id: UUID, _ configuration: ManagedAgentConfiguration) {
    guard sessions[id] == nil else { return }
    let generation = UUID(), connection = ACPConnection()
    sessions[id] = Session(generation: generation, connection: connection, configuration: configuration)
    state.entries[id] = .init()
    state.entries[id]?.phase = .preparing
    state.entries[id]?.detail = "正在检查运行环境…"
    sessions[id]?.preparing = Task { [weak self] in
      guard let self, let server = self.server else { return }
      do {
        let launch = try await launchProvider(configuration) { [weak self] progress in
          await self?.progress(id, generation: generation, progress)
        }
        guard self.current(id, generation) else { return }
        sessions[id]?.launch = launch
        let launchID = server.loopConnections.register(tileID: id)
        var environment = launch.environment
        environment.merge([
          "MOSAIC_LOOP_TILE_ID": id.uuidString, "MOSAIC_LOOP_LAUNCH_ID": launchID.uuidString,
          "MOSAIC_LOOP_INSTANCE_ID": server.loopConnections.instanceID.uuidString,
          "MOSAIC_LOOP_VARIANT": MosaicSupport.folderName
        ]) { _, value in value }
        try await connection.start(executable: launch.executable, arguments: launch.arguments,
          directory: configuration.directory, environment: environment) { [weak self] method, params, request in
            guard let self else { throw ACPFailure(message: "Mosaic 已关闭。") }
            return try await self.handle(id, generation: generation, method: method, params: params, request: request)
          }
        let info = try await connection.request("initialize", ["protocolVersion": 1,
          "clientInfo": ["name": "mosaic", "version": "0.1.0"], "clientCapabilities": [:]])
        guard current(id, generation), info["protocolVersion"]?.numberValue == 1 else {
          throw ACPFailure(message: "适配器未协商到支持的 ACP v1 协议。")
        }
        state.entries[id]?.authentication = (info["authMethods"]?.arrayValue ?? []).compactMap {
          guard let id = $0["id"]?.stringValue else { return nil }
          return (id, $0["name"]?.stringValue ?? id)
        }
        try await createSession(id, generation: generation, environment: environment)
      } catch {
        guard current(id, generation) else { return }
        state.entries[id]?.phase = .failed
        state.entries[id]?.detail = error.localizedDescription
        // Keep an initialized connection only for its advertised login flow.
        if (error as? ACPFailure)?.code != -32000 || state.entries[id]?.authentication.isEmpty != false {
          state.entries[id]?.authentication = []
          closeConnection(id, generation: generation)
        }
      }
    }
  }

  private func createSession(_ id: UUID, generation: UUID, environment: [String: String]) async throws {
    guard let session = sessions[id], let launch = session.launch,
      let executable = Bundle.main.executableURL?.path, let server else { throw ACPFailure(message: "会话准备已失效。") }
    progress(id, generation: generation, "正在建立会话并检查 MCP 与阶段控制…")
    let variables: [JSONValue] = environment.filter { $0.key.hasPrefix("MOSAIC_LOOP_") }.map { ["name": .string($0.key), "value": .string($0.value)] }
    var parameters: [String: JSONValue] = ["cwd": .string(session.configuration.directory),
      "mcpServers": [["name": .string(LoopIntegration.pluginName), "command": .string(executable),
        "args": ["--mosaic-loop-mcp", .string(MCPEndpoint.socketPath())], "env": .array(variables)]]]
    if session.configuration.adapterID == "claude" {
      parameters["_meta"] = ["claudeCode": ["options": [
        "settingSources": [], "disallowedTools": ["Agent", "Task"],
        "settings": ["permissions": ["defaultMode": "plan", "ask": ["Bash", "Edit", "Write", "NotebookEdit", "ExitPlanMode", "mcp__*"]]]
      ]]]
    }
    let result = try await session.connection.request("session/new", .object(parameters), timeout: 60)
    guard current(id, generation), let sessionID = result["sessionId"]?.stringValue, !sessionID.isEmpty else {
      throw ACPFailure(message: "Agent 没有返回有效会话。")
    }
    sessions[id]?.sessionID = sessionID
    let bound = try await server.receiveAgentEvent(sourceID: id, event: .init(kind: .sessionStarted,
      sessionID: sessionID, directory: session.configuration.directory))
    guard bound["decision"] == nil else { throw ACPFailure(message: "会话身份未能绑定。") }
    let modes = result["modes"]?["availableModes"]?.arrayValue?.compactMap { $0["id"]?.stringValue } ?? []
    let controlled = launch.planningMode.map { modes.contains($0) } == true
      && launch.implementationMode.map { modes.contains($0) } == true
    sessions[id]?.loopCapable = controlled
    if controlled, let mode = launch.planningMode {
      _ = try await session.connection.request("session/set_mode", ["sessionId": .string(sessionID), "modeId": .string(mode)])
      guard current(id, generation) else { return }
      sessions[id]?.mode = mode
    }
    // The MCP helper must actually have listed its tools; successful ACP
    // initialize or package installation alone cannot enable Task Loop.
    for _ in 0..<100 {
      guard current(id, generation) else { return }
      if server.loopConnections.isReady(tileID: id, sessionID: sessionID) { break }
      try await Task.sleep(for: .milliseconds(100))
    }
    guard current(id, generation) else { return }
    let loopAvailable = controlled && server.loopConnections.isReady(tileID: id, sessionID: sessionID)
    state.entries[id]?.loopAvailable = loopAvailable
    state.entries[id]?.phase = .ready
    state.entries[id]?.authentication = []
    state.entries[id]?.detail = loopAvailable
      ? "会话已接入。打开 Loop 后，下一条请求先规划。"
      : "会话已连接；尚未确认完整的 Loop 执行控制，Loop 保持关闭。"
  }

  func enqueue(_ id: UUID, text: String) throws {
    guard let session = sessions[id], session.sessionID != nil, session.turn == nil,
      state.entries[id]?.phase == .ready, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      text.utf8.count <= 64 * 1024 else { throw ACPFailure(message: "请等待当前回合结束，再提交完整请求。") }
    let requestID = UUID().uuidString
    sessions[id]?.requestID = requestID
    state.entries[id]?.phase = .running
    sessions[id]?.turn = Task { [weak self] in await self?.run(id, generation: session.generation, requestID: requestID, text: text) }
  }

  private func run(_ id: UUID, generation: UUID, requestID: String, text: String) async {
    guard let session = sessions[id], let sessionID = session.sessionID, let server else { return }
    var dispatched = false
    do {
      let decision = try await server.receiveAgentEvent(sourceID: id, event: .init(kind: .userRequest,
        sessionID: sessionID, requestID: requestID, text: text))
      guard decision["decision"] == nil else { throw ACPFailure(message: decision["reason"]?.stringValue ?? "请求未发送。") }
      let task = server.activeLoop(session: sessionID.lowercased())
      let armed = server.store.state.canvas.loopArmed.contains(id)
      let mode = armed && task?.phase != .implementing ? session.launch?.planningMode : session.launch?.implementationMode
      if let mode {
        sessions[id]?.mode = mode
        _ = try await session.connection.request("session/set_mode", ["sessionId": .string(sessionID), "modeId": .string(mode)])
        guard current(id, generation), sessions[id]?.requestID == requestID,
          state.entries[id]?.phase == .running else { throw ACPFailure(message: "发送前请求已撤回。") }
      }
      // Revalidate after changing the provider's permissions, before inference.
      if armed {
        guard server.loopConnections.isReady(tileID: id, sessionID: sessionID), server.store.state.canvas.loopArmed.contains(id),
          let latest = server.activeLoop(session: sessionID.lowercased()), latest.runID == task?.runID,
          [.planning, .implementing].contains(latest.phase) else { throw ACPFailure(message: "Loop 许可已变化，请重新提交。") }
      }
      state.append("\n你：\(text)\n\nAgent：", to: id)
      let context = armed ? task.map(server.loopInstructions) ?? "" : ""
      dispatched = true
      let response = try await session.connection.request("session/prompt", ["sessionId": .string(sessionID),
        "prompt": [["type": "text", "text": .string(context + "\n\n" + text)]]], timeout: 3600)
      guard current(id, generation), sessions[id]?.requestID == requestID else { return }
      let cancelled = response["stopReason"]?.stringValue == "cancelled"
      server.cancelLoopChecks(source: id)
      _ = try await server.receiveAgentEvent(sourceID: id, event: .init(kind: cancelled ? .turnCancelled : .turnFinished,
        sessionID: sessionID, requestID: requestID, retryingStop: true))
      state.entries[id]?.detail = cancelled ? "本回合已取消。" : "本回合结束。"
    } catch {
      guard current(id, generation), sessions[id]?.requestID == requestID else { return }
      state.entries[id]?.detail = error.localizedDescription
      if dispatched {
        server.loopConnections.remove(tileID: id)
        server.checkLoopConnections()
        state.entries[id]?.phase = .failed
        state.entries[id]?.loopAvailable = false
        sessions[id]?.turn = nil
        await session.connection.close()
        return
      }
      _ = try? await server.receiveAgentEvent(sourceID: id, event: .init(kind: .turnFailed, sessionID: sessionID, requestID: requestID))
    }
    await sessions[id]?.cancelDispatch?.value
    guard current(id, generation), sessions[id]?.requestID == requestID else { return }
    sessions[id]?.cancelDispatch = nil
    sessions[id]?.turn = nil
    sessions[id]?.requestID = nil
    state.entries[id]?.phase = .ready
  }

  func stop(_ id: UUID) {
    server?.cancelLoopChecks(source: id)
    guard let session = sessions[id] else { return }
    if session.sessionID == nil { close(id); return }
    guard session.turn != nil, let sessionID = session.sessionID else { return }
    state.entries[id]?.phase = .stopping
    answerPermission(id, false)
    state.entries[id]?.detail = "已请求取消，等待 Agent 确认。"
    sessions[id]?.cancelDispatch = Task { [weak self] in
      guard let self, current(id, session.generation), sessions[id]?.requestID == session.requestID else { return }
      do { try await session.connection.notify("session/cancel", ["sessionId": .string(sessionID)]) }
      catch { state.entries[id]?.detail = "取消请求未送达，执行状态未知。" }
    }
    Task { [weak self] in
      try? await Task.sleep(for: .seconds(10))
      guard let self, current(id, session.generation), sessions[id]?.requestID == session.requestID,
        sessions[id]?.turn != nil else { return }
      state.entries[id]?.detail = "尚未收到取消回执，执行状态未知；不会继续发送任务。"
    }
  }

  func close(_ id: UUID) {
    server?.cancelLoopChecks(source: id)
    guard let session = sessions.removeValue(forKey: id) else { return }
    session.preparing?.cancel()
    answerPermission(id, false)
    // Closing transport is not a successful cancellation acknowledgement.
    // Connection expiry puts any active task into executionUnknown.
    server?.loopConnections.remove(tileID: id)
    server?.checkLoopConnections()
    Task { await session.connection.close() }
    state.entries[id] = nil
  }
  func closeAll() { for id in Array(sessions.keys) { close(id) } }
  private func closeConnection(_ id: UUID, generation: UUID) {
    guard current(id, generation), let session = sessions.removeValue(forKey: id) else { return }
    server?.loopConnections.remove(tileID: id)
    Task { await session.connection.close() }
  }
  private func current(_ id: UUID, _ generation: UUID) -> Bool { sessions[id]?.generation == generation }
  private func progress(_ id: UUID, generation: UUID, _ detail: String) {
    if current(id, generation) { state.entries[id]?.detail = detail }
  }

  private func authenticate(_ id: UUID, method: String) {
    guard let session = sessions[id], let server, state.entries[id]?.phase == .failed else { return }
    state.entries[id]?.phase = .preparing
    Task { [weak self] in
      guard let self else { return }
      do {
        _ = try await session.connection.request("authenticate", ["methodId": .string(method)], timeout: 180)
        guard current(id, session.generation), let binding = server.loopConnections.bindings[id] else { return }
        try await createSession(id, generation: session.generation, environment: [
          "MOSAIC_LOOP_TILE_ID": id.uuidString, "MOSAIC_LOOP_LAUNCH_ID": binding.launchID.uuidString,
          "MOSAIC_LOOP_INSTANCE_ID": server.loopConnections.instanceID.uuidString, "MOSAIC_LOOP_VARIANT": MosaicSupport.folderName])
      } catch { progress(id, generation: session.generation, error.localizedDescription); state.entries[id]?.phase = .failed }
    }
  }

  private func handle(_ id: UUID, generation: UUID, method: String, params: JSONValue, request: Bool) async throws -> JSONValue {
    guard current(id, generation), let session = sessions[id], let server else { throw ACPFailure(message: "旧连接已失效。") }
    if method == "mosaic/connectionClosed" {
      server.cancelLoopChecks(source: id)
      state.entries[id]?.loopAvailable = false
      state.entries[id]?.phase = .failed
      state.entries[id]?.detail = "会话连接中断，请重新准备；原任务不会自动恢复。"
      server.loopConnections.remove(tileID: id)
      answerPermission(id, false)
      server.checkLoopConnections()
      return [:]
    }
    if let source = params["sessionId"]?.stringValue, source != session.sessionID { throw ACPFailure(message: "会话身份不匹配。") }
    if method == "session/update" {
      let update = params["update"] ?? [:]
      if update["sessionUpdate"]?.stringValue == "agent_message_chunk", let text = update["content"]?["text"]?.stringValue {
        state.append(text, to: id)
      }
      if update["sessionUpdate"]?.stringValue == "current_mode_update", let mode = update["currentModeId"]?.stringValue,
        let currentMode = session.mode, mode != currentMode, session.turn != nil {
        // Agent-driven permission changes cannot approve a Mosaic step.
        state.entries[id]?.detail = "Agent 的权限模式发生了变化，已请求停止。"
        stop(id)
      }
      return [:]
    }
    if method == "session/request_permission" {
      // Never turn a provider's permission question into blanket approval.
      // Own MCP task tools validate phase/run again inside the host service.
      let call = params["toolCall"] ?? [:]
      let name = call["_meta"]?["claudeCode"]?["toolName"]?.stringValue ?? ""
      let ownServer = call["_meta"]?["claudeCode"]?["mcpServer"]?["name"]?.stringValue == LoopIntegration.pluginName
      let task = session.sessionID.flatMap { server.activeLoop(session: $0.lowercased()) }
      let ordinary = session.sessionID.flatMap { server.loopOrdinaryPrompts[$0.lowercased()] } != nil
      let active = !ordinary && state.entries[id]?.phase == .running && server.store.state.canvas.loopArmed.contains(id)
        && server.loopConnections.isReady(tileID: id)
      var permitted = active && ownServer && (name.hasSuffix("__mosaic_loop_status")
        || (task?.phase == .planning && name.hasSuffix("__mosaic_loop_plan"))
        || (task?.phase == .implementing && ["__mosaic_loop_change", "__mosaic_loop_check", "__mosaic_loop_run_check"].contains(where: name.hasSuffix)))
      let permissionDetail = call.encodedString()
      let mayAsk = state.entries[id]?.phase == .running && permissions[id] == nil && permissionDetail.utf8.count <= 32_000
        && (ordinary || (active && task?.phase == .implementing))
        && !server.loopHostedChecks.values.contains(where: { $0.sourceID == id && !$0.finished })
        && call["rawInput"]?["run_in_background"]?.boolValue != true
      if !permitted && mayAsk {
        state.entries[id]?.permission = .init(id: UUID(), title: call["title"]?.stringValue ?? "Agent 请求执行此操作。", detail: permissionDetail)
        let originalRequest = session.requestID
        permitted = await withCheckedContinuation { permissions[id] = $0 }
        // Approval cannot survive stop, a different turn, or phase revocation.
        permitted = permitted && current(id, generation) && sessions[id]?.requestID == originalRequest
          && state.entries[id]?.phase == .running
          && (!active || server.store.state.canvas.loopArmed.contains(id)
            && server.activeLoop(session: session.sessionID?.lowercased() ?? "")?.runID == task?.runID)
      }
      let option = params["options"]?.arrayValue?.first { $0["kind"]?.stringValue == (permitted ? "allow_once" : "reject_once") }
      if let optionID = option?["optionId"]?.stringValue { return ["outcome": ["outcome": "selected", "optionId": .string(optionID)]] }
      return ["outcome": ["outcome": "cancelled"]]
    }
    if request { throw ACPFailure(message: "Mosaic 未开放这个客户端能力：\(method)") }
    return [:]
  }

  private func answerPermission(_ id: UUID, _ allowed: Bool) {
    state.entries[id]?.permission = nil
    permissions.removeValue(forKey: id)?.resume(returning: allowed)
  }
}
