import Foundation
import MosaicCore
import MosaicMCP

/// Codex ACP sends the MCP identity in a tool-call notification, then asks
/// permission with only its ID. Correlation is local to one provider turn.
struct ManagedAgentToolCallMetadata {
  static let maximumEntries = 64
  static let maximumEntryBytes = 32 * 1024
  private(set) var count = 0
  private var generation: UUID?
  private var requestID: String?
  private var calls: [String: JSONValue] = [:]
  private var order: [String] = []

  mutating func begin(generation: UUID, requestID: String) {
    clear()
    self.generation = generation
    self.requestID = requestID
  }

  mutating func clear() {
    generation = nil
    requestID = nil
    calls.removeAll(keepingCapacity: true)
    order.removeAll(keepingCapacity: true)
    count = 0
  }

  mutating func record(_ update: JSONValue, generation: UUID, requestID: String) {
    guard self.generation == generation, self.requestID == requestID,
      let id = update["toolCallId"]?.stringValue, !id.isEmpty, id.utf8.count <= 512 else { return }
    let kind = update["sessionUpdate"]?.stringValue
    guard kind == "tool_call" || (kind == "tool_call_update" && calls[id] != nil) else { return }
    let merged = Self.merge(kind == "tool_call" ? [:] : calls[id] ?? [:], update)
    guard merged.encodedString().utf8.count <= Self.maximumEntryBytes else {
      calls[id] = nil
      order.removeAll { $0 == id }
      count = calls.count
      return
    }
    if calls[id] == nil {
      if order.count == Self.maximumEntries, let oldest = order.first {
        order.removeFirst(); calls[oldest] = nil
      }
      order.append(id)
    }
    calls[id] = merged
    count = calls.count
  }

  func resolving(_ call: JSONValue, generation: UUID, requestID: String) -> JSONValue {
    guard self.generation == generation, self.requestID == requestID,
      let id = call["toolCallId"]?.stringValue, let original = calls[id] else { return call }
    return Self.merge(original, call)
  }

  private static func merge(_ original: JSONValue, _ update: JSONValue) -> JSONValue {
    guard var object = original.objectValue, let fields = update.objectValue else { return update }
    for (key, value) in fields {
      if let previous = object[key], previous.objectValue != nil, value.objectValue != nil {
        object[key] = merge(previous, value)
      } else { object[key] = value }
    }
    return .object(object)
  }
}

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
    var toolCalls = ManagedAgentToolCallMetadata()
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
    state.entries[id]?.permission = .init(id: permissionID, title: "Run this step's check?",
      detail: "Directory: \(task.directory)\nCommand (zsh): \(command)\nProves: \(purpose)\nMax runtime: 10 minutes\nCode version: \(task.attempts.last?.snapshot.fingerprint ?? "unknown")")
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
        if !ready { state.entries[id]?.detail = "The Loop connection was lost, so a new controlled task cannot be sent." }
      }
    }
  }

  func prepare(_ id: UUID, _ configuration: ManagedAgentConfiguration) {
    guard sessions[id] == nil else { return }
    let generation = UUID(), connection = ACPConnection()
    sessions[id] = Session(generation: generation, connection: connection, configuration: configuration)
    state.entries[id] = .init()
    state.entries[id]?.phase = .preparing
    state.entries[id]?.detail = "Checking the runtime…"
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
            guard let self else { throw ACPFailure(message: "Mosaic closed.") }
            return try await self.handle(id, generation: generation, method: method, params: params, request: request)
          }
        let info = try await connection.request("initialize", ["protocolVersion": 1,
          "clientInfo": ["name": "mosaic", "version": "0.1.0"], "clientCapabilities": [:]])
        guard current(id, generation), info["protocolVersion"]?.numberValue == 1 else {
          throw ACPFailure(message: "The adapter did not negotiate a supported ACP v1 protocol.")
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
      let executable = Bundle.main.executableURL?.path, let server else { throw ACPFailure(message: "Session preparation is no longer valid.") }
    progress(id, generation: generation, "Setting up the session and checking MCP and phase control…")
    var variables: [JSONValue] = environment.filter { $0.key.hasPrefix("MOSAIC_LOOP_") }
      .map { ["name": .string($0.key), "value": .string($0.value)] }
    variables += LoopIntegration.profileEnvironment.map { ["name": .string($0.key), "value": .string($0.value)] }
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
      throw ACPFailure(message: "The Agent returned no valid session.")
    }
    sessions[id]?.sessionID = sessionID
    let bound = try await server.receiveAgentEvent(sourceID: id, event: .init(kind: .sessionStarted,
      sessionID: sessionID, directory: session.configuration.directory))
    guard bound["decision"] == nil else { throw ACPFailure(message: "The session identity could not be bound.") }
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
      ? "The session is connected. With Loop on, the next request plans first."
      : "The session is connected, but full Loop execution control is not confirmed, so Loop stays off."
  }

  func enqueue(_ id: UUID, text: String) throws {
    guard let session = sessions[id], session.sessionID != nil, session.turn == nil,
      state.entries[id]?.phase == .ready, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      text.utf8.count <= 64 * 1024 else { throw ACPFailure(message: "Wait for the current turn to end, then submit the complete request.") }
    let requestID = UUID().uuidString
    sessions[id]?.requestID = requestID
    sessions[id]?.toolCalls.begin(generation: session.generation, requestID: requestID)
    state.entries[id]?.phase = .running
    sessions[id]?.turn = Task { [weak self] in await self?.run(id, generation: session.generation, requestID: requestID, text: text) }
  }

  private func run(_ id: UUID, generation: UUID, requestID: String, text: String) async {
    guard let session = sessions[id], let sessionID = session.sessionID, let server else { return }
    var dispatched = false
    do {
      let decision = try await server.receiveAgentEvent(sourceID: id, event: .init(kind: .userRequest,
        sessionID: sessionID, requestID: requestID, text: text))
      guard decision["decision"] == nil else { throw ACPFailure(message: decision["reason"]?.stringValue ?? "The request was not sent.") }
      let task = server.activeLoop(session: sessionID.lowercased())
      let armed = server.store.state.canvas.loopArmed.contains(id)
      let discussion = server.isLoopDiscussion(sourceID: id, requestID: requestID)
      let mode = armed && (discussion || task?.phase != .implementing) ? session.launch?.planningMode : session.launch?.implementationMode
      if let mode {
        sessions[id]?.mode = mode
        _ = try await session.connection.request("session/set_mode", ["sessionId": .string(sessionID), "modeId": .string(mode)])
        guard current(id, generation), sessions[id]?.requestID == requestID,
          state.entries[id]?.phase == .running else { throw ACPFailure(message: "The request was withdrawn before it was sent.") }
      }
      // Revalidate after changing the provider's permissions, before inference.
      if armed && !discussion {
        guard server.loopConnections.isReady(tileID: id, sessionID: sessionID), server.store.state.canvas.loopArmed.contains(id),
          let latest = server.activeLoop(session: sessionID.lowercased()), latest.runID == task?.runID,
          [.planning, .implementing].contains(latest.phase) else { throw ACPFailure(message: "The Loop permit changed. Submit again.") }
      }
      if discussion {
        guard server.isLoopDiscussion(sourceID: id, requestID: requestID),
          current(id, generation), sessions[id]?.requestID == requestID,
          state.entries[id]?.phase == .running else { throw ACPFailure(message: "The page discussion was withdrawn before it was sent.") }
      }
      state.appendUser(text, to: id)
      let context = armed && !discussion ? task.map(server.loopInstructions) ?? "" : ""
      dispatched = true
      let response = try await session.connection.request("session/prompt", ["sessionId": .string(sessionID),
        "prompt": [["type": "text", "text": .string(context + "\n\n" + text)]]], timeout: 3600)
      guard current(id, generation), sessions[id]?.requestID == requestID else { return }
      let cancelled = response["stopReason"]?.stringValue == "cancelled"
      server.cancelLoopChecks(source: id)
      _ = try await server.receiveAgentEvent(sourceID: id, event: .init(kind: cancelled ? .turnCancelled : .turnFinished,
        sessionID: sessionID, requestID: requestID, retryingStop: true))
      state.finishAgentMessage(to: id)
      state.entries[id]?.detail = cancelled ? "This turn was cancelled." : "This turn has ended."
    } catch {
      guard current(id, generation), sessions[id]?.requestID == requestID else { return }
      state.entries[id]?.detail = error.localizedDescription
      if dispatched {
        server.loopConnections.remove(tileID: id)
        server.checkLoopConnections()
        server.finishLoopFeedback(sourceID: id, failed: true)
        state.entries[id]?.phase = .failed
        state.entries[id]?.loopAvailable = false
        state.finishAgentMessage(to: id)
        sessions[id]?.turn = nil
        sessions[id]?.toolCalls.clear()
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
    sessions[id]?.toolCalls.clear()
    state.entries[id]?.phase = .ready
  }

  func stop(_ id: UUID) {
    server?.revokeLoopFeedback(sourceID: id)
    server?.cancelLoopChecks(source: id)
    guard let session = sessions[id] else { return }
    sessions[id]?.toolCalls.clear()
    if session.sessionID == nil { close(id); return }
    guard session.turn != nil, let sessionID = session.sessionID else { return }
    state.entries[id]?.phase = .stopping
    answerPermission(id, false)
    state.entries[id]?.detail = "Cancellation was requested; waiting for the Agent to confirm."
    sessions[id]?.cancelDispatch = Task { [weak self] in
      guard let self, current(id, session.generation), sessions[id]?.requestID == session.requestID else { return }
      do { try await session.connection.notify("session/cancel", ["sessionId": .string(sessionID)]) }
      catch { state.entries[id]?.detail = "The cancel request was not delivered, so the execution state is unknown." }
    }
    Task { [weak self] in
      try? await Task.sleep(for: .seconds(10))
      guard let self, current(id, session.generation), sessions[id]?.requestID == session.requestID,
        sessions[id]?.turn != nil else { return }
      state.entries[id]?.detail = "No cancel receipt arrived, so the execution state is unknown; no further tasks are sent."
    }
  }

  func close(_ id: UUID) {
    server?.revokeLoopFeedback(sourceID: id)
    server?.cancelLoopChecks(source: id)
    guard let session = sessions.removeValue(forKey: id) else { return }
    server?.finishLoopFeedback(sourceID: id, failed: true)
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
    server?.finishLoopFeedback(sourceID: id, failed: true)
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
    guard current(id, generation), let session = sessions[id], let server else { throw ACPFailure(message: "The old connection is gone.") }
    if method == "mosaic/connectionClosed" {
      sessions[id]?.toolCalls.clear()
      server.cancelLoopChecks(source: id)
      state.entries[id]?.loopAvailable = false
      state.entries[id]?.phase = .failed
      state.entries[id]?.detail = "The session connection was lost. Prepare again; the original task does not resume on its own."
      server.loopConnections.remove(tileID: id)
      answerPermission(id, false)
      server.checkLoopConnections()
      server.finishLoopFeedback(sourceID: id, failed: true)
      return [:]
    }
    if let source = params["sessionId"]?.stringValue, source != session.sessionID { throw ACPFailure(message: "The session identity does not match.") }
    if method == "session/update" {
      let update = params["update"] ?? [:]
      if state.entries[id]?.phase == .running, let requestID = session.requestID {
        sessions[id]?.toolCalls.record(update, generation: generation, requestID: requestID)
      }
      if update["sessionUpdate"]?.stringValue == "agent_message_chunk", let text = update["content"]?["text"]?.stringValue {
        state.appendAgent(text, to: id)
        server.appendLoopFeedbackReply(sourceID: id, requestID: session.requestID, text: text)
      }
      if update["sessionUpdate"]?.stringValue == "current_mode_update", let mode = update["currentModeId"]?.stringValue,
        let currentMode = session.mode, mode != currentMode, session.turn != nil {
        // Agent-driven permission changes cannot approve a Mosaic step.
        state.entries[id]?.detail = "The Agent permission mode changed, so a stop was requested."
        stop(id)
      }
      return [:]
    }
    if method == "session/request_permission" {
      // Never turn a provider's permission question into blanket approval.
      // Own MCP task tools validate phase/run again inside the host service.
      let sparseCall = params["toolCall"] ?? [:]
      let call = session.requestID.map {
        session.toolCalls.resolving(sparseCall, generation: generation, requestID: $0)
      } ?? sparseCall
      // Adapters name an MCP tool differently. Claude puts the tool and its
      // server in its own metadata. Codex may put rawInput only in the earlier
      // tool_call notification, or ask for a grant for the bounded MCP server.
      // The approval marker by itself establishes neither server nor tool.
      let claude = call["_meta"]?["claudeCode"]
      let input = call["rawInput"]
      let serverName = claude?["mcpServer"]?["name"]?.stringValue
        ?? input?["serverName"]?.stringValue
        ?? input?["server"]?.stringValue
      let name = claude?["toolName"]?.stringValue
        ?? call["name"]?.stringValue
        ?? input?["tool"]?.stringValue
        ?? ""
      // The loop server exposes the protocol tools and nothing else, so its
      // identity is enough for an adapter that names no tool.
      let pluginName = LoopIntegration.pluginName.lowercased()
      let ownServer = serverName.map { $0.lowercased() == pluginName }
        ?? name.lowercased().hasPrefix("mcp__" + pluginName + "__")
      let toolApproval = params["_meta"]?["is_mcp_tool_approval"]?.boolValue == true
      let task = session.sessionID.flatMap { server.activeLoop(session: $0.lowercased()) }
      let ordinary = session.sessionID.flatMap { server.loopOrdinaryPrompts[$0.lowercased()] } != nil
      let active = !ordinary && state.entries[id]?.phase == .running && server.store.state.canvas.loopArmed.contains(id)
        && server.loopConnections.isReady(tileID: id)
      if server.loopFeedbackTurns[id]?.intent == .ask {
        let permitted = state.entries[id]?.phase == .running
          && server.isLoopDiscussion(sourceID: id, requestID: session.requestID)
          && (serverName == nil || ownServer)
          && Self.discussionPermissionAllowed(name: name, kind: call["kind"]?.stringValue, ownServer: ownServer)
        let option = params["options"]?.arrayValue?.first { $0["kind"]?.stringValue == (permitted ? "allow_once" : "reject_once") }
        if let optionID = option?["optionId"]?.stringValue { return ["outcome": ["outcome": "selected", "optionId": .string(optionID)]] }
        return ["outcome": ["outcome": "cancelled"]]
      }
      var permitted = active && ownServer && (name.isEmpty || name.hasSuffix("mosaic_loop_status")
        || (name.hasSuffix("mosaic_loop_reply") && server.isActiveLoopFeedback(sourceID: id, requestID: session.requestID))
        || (task?.phase == .planning && name.hasSuffix("mosaic_loop_plan"))
        || (task?.phase == .implementing && ["mosaic_loop_change", "mosaic_loop_check", "mosaic_loop_run_check"].contains(where: name.hasSuffix)))
      let permissionDetail = call.encodedString()
      let mayAsk = !ownServer && state.entries[id]?.phase == .running && permissions[id] == nil && permissionDetail.utf8.count <= 32_000
        && (ordinary || (active && (task?.phase == .implementing || toolApproval)))
        && !server.loopHostedChecks.values.contains(where: { $0.sourceID == id && !$0.finished })
        && call["rawInput"]?["run_in_background"]?.boolValue != true
      if !permitted && mayAsk {
        let askTitle = [call["title"]?.stringValue ?? "The Agent asks to run this operation.",
          name.isEmpty ? serverName : name].compactMap { $0 }.joined(separator: " · ")
        state.entries[id]?.permission = .init(id: UUID(), title: askTitle, detail: permissionDetail)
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
    if request { throw ACPFailure(message: "Mosaic does not expose this client capability: \(method)") }
    return [:]
  }

  static func discussionPermissionAllowed(name: String, kind: String?, ownServer: Bool) -> Bool {
    if ownServer {
      // Codex requests a transport grant for this bounded MCP server without
      // naming the eventual tool. Every mutating host tool rejects Ask again.
      return name.isEmpty || ["mosaic_loop_status", "mosaic_loop_reply"].contains(where: name.hasSuffix)
    }
    let forbidden = ["mosaic_loop_plan", "mosaic_loop_change", "mosaic_loop_check", "mosaic_loop_run_check",
      "bash", "write", "edit", "notebookedit", "exitplanmode", "exec_command", "run_terminal_command", "search_replace"]
    let normalized = name.lowercased()
    if forbidden.contains(where: { normalized == $0 || normalized.hasSuffix("__" + $0) }) { return false }
    // ACP operation kinds are provider-owned, not user-entered strings. An
    // unclassified operation must never open the implementation approval UI.
    return ["read", "search", "fetch"].contains(kind ?? "")
  }

  private func answerPermission(_ id: UUID, _ allowed: Bool) {
    state.entries[id]?.permission = nil
    permissions.removeValue(forKey: id)?.resume(returning: allowed)
  }
}
