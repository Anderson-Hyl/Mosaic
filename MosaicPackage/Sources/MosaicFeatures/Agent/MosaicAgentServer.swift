import ComposableArchitecture
import Foundation
import IssueReporting
import MosaicCanvas
import MosaicCore
import MosaicMCP
import MosaicPersistence

/// Hosts the app's MCP surface: a Unix-socket listener whose tools read live
/// store state and mutate through semantic `AgentCommand`s. Everything an
/// agent does flows through the same reducer a user edit does, so the app
/// stays the single writer of canvas state and every change is on screen —
/// and in the undo history — the moment it happens.
///
/// The surface covers what the app itself can do: durable structure (rooms,
/// workspaces, tiles), presentation (camera / fullscreen / selection), and
/// bounded terminal runtime control. Terminal PTY ownership stays in
/// `TerminalSessionStore`; tools never see a byte stream and never persist
/// runtime state.
@MainActor
public final class MosaicAgentServer {
  private let store: StoreOf<AppFeature>
  private let terminalRuntime: TerminalRuntimeClient
  private let windowRuntime: WindowRuntimeClient
  private let noiseSessions: NoiseSessionStore
  private let catalog: MusicCatalogClient
  private let attention: TileAttentionStore
  private var server: MCPSocketServer?

  /// DEBUG / demo only: synthesize a visible Command-drag workspace marquee
  /// through the real canvas path (async, stepped over multiple main-loop
  /// turns). Arguments: frame, duration seconds, drag step count.
  /// Nil outside the live app (or when the canvas is not mounted).
  /// Not part of the 36 normal semantic tools.
  public var demoCommandDragWorkspace:
    (@MainActor (CanvasRect, TimeInterval, Int) async -> Bool)?

  /// Live app: Root's undo/redo send-site helper, so one-shot window/web
  /// sessions close when the node disappears. Tests leave this nil and send
  /// through the reducer as before.
  public var performCanvasUndoRedo: ((AppFeature.Action) -> Void)?
  public var closeRoomSessions: (@MainActor (UUID) async -> Void)?
  public var prepareTaskReview: ((UUID, String?) async throws -> TaskReviewRouter.PreparedReview)?
  public var openExplanation: ((UUID, String, String) async throws -> (tileID: CanvasNodeID, url: String))?
  public var confirmTaskSession: ((UUID, String, UUID, String, String, Bool) async throws -> Void)?
  public var startPiTask: ((CanvasNodeID, String, String, String) async throws -> UUID)?
  public var reconnectPiTask: ((UUID) throws -> Void)?
  public var openTaskReview: ((UUID, String, PlannotatorReviewURL) async throws -> CanvasNodeID)?
  public var completeTaskReview: ((TaskReviewHandoff, String, String) async throws -> Void)?
  public var bindCodexTask: ((UUID, String, UUID, String?) async throws -> String)?
  /// Kiro reports no session id: the bridge reports its own pid and Mosaic
  /// matches it to Kiro's session lock. Returns the session file and id.
  public var bindKiroTask: ((UUID, String, Int32) async throws -> (file: String, sessionID: UUID))?
  public var completeCodexReview: ((CodexReviewDelivery, String, String) async throws -> Void)?
  public var abandonCodexReview: ((UUID, UUID, String, String) async throws -> Void)?

  public init(
    store: StoreOf<AppFeature>,
    terminalRuntime: TerminalRuntimeClient = .unavailable,
    windowRuntime: WindowRuntimeClient = .unavailable,
    noiseSessions: NoiseSessionStore = NoiseSessionStore(),
    catalog: MusicCatalogClient = .unavailable,
    attention: TileAttentionStore = TileAttentionStore()
  ) {
    self.store = store
    self.terminalRuntime = terminalRuntime
    self.windowRuntime = windowRuntime
    self.noiseSessions = noiseSessions
    self.catalog = catalog
    self.attention = attention
  }

  @discardableResult
  public func start(socketPath: String = MCPEndpoint.socketPath()) -> Bool {
    guard server == nil else { return true }
    let server = MCPSocketServer(
      socketPath: socketPath,
      info: MCPServerInfo(
        name: "Mosaic",
        version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
      ),
      tools: makeTools()
    )
    do {
      try FileManager.default.createDirectory(
        atPath: (socketPath as NSString).deletingLastPathComponent,
        withIntermediateDirectories: true
      )
      try server.start()
      self.server = server
      return true
    } catch {
      reportIssue("MCP server failed to start on \(socketPath): \(error)")
      return false
    }
  }

  public func stop() {
    server?.stop()
    server = nil
  }

  // MARK: - Tools

  /// Internal rather than private so tests can drive a tool the way an agent
  /// would — the payload shape *is* the contract with the agent.
  ///
  /// Canonical count: **47** normal semantic tools. DEBUG-only demo hooks, when
  /// compiled in, are extra and must not be counted as part of that contract.
  func makeTools() -> [MCPTool] {
    var tools: [MCPTool] = [
      // Read
      overviewTool(),
      readCanvasTool(),
      // Rooms
      createRoomTool(),
      openRoomTool(),
      updateRoomTool(),
      deleteRoomTool(),
      listSoundtracksTool(),
      setSoundtrackTool(),
      // Workspaces
      createWorkspaceTool(),
      updateWorkspaceTool(),
      deleteWorkspaceTool(),
      focusWorkspaceTool(),
      setWorkspaceShortcutTool(),
      setTileWorkspaceTool(),
      // Tiles
      createTileTool(),
      updateTileTool(),
      moveTileTool(),
      deleteTileTool(),
      focusTileTool(),
      popOutTileTool(),
      setTileShortcutTool(),
      setTileStatusTool(),
      // Presentation — what the user is looking at
      presentTool(),
      selectTilesTool(),
      setCameraTool(),
      setBackgroundStyleTool(),
      lockTool(),
      undoTool(),
      redoTool(),
      // Terminal runtime — bounded text I/O, no PTY persistence
      startTerminalTool(),
      sendTerminalInputTool(),
      readTerminalTool(),
      // Window runtime — bind a tile to another app's window. Pixels and
      // focus only; nothing here clicks into the captured app.
      listWindowsTool(),
      bindWindowTool(),
      focusWindowSourceTool(),
      unbindWindowTool(),
      setWebAddressTool(),
      startPiTaskTool(),
      reconnectPiTaskTool(),
      confirmTaskSessionTool(),
      prepareTaskReviewTool(),
      openExplanationTool(),
      openTaskReviewTool(),
      taskReviewDeliveredTool(),
      bindCodexTaskTool(),
      codexReviewDeliveredTool(),
      codexReviewUnavailableTool(),
    ]
    #if DEBUG
      tools.append(contentsOf: [
        demoCommandDragWorkspaceTool(),
        demoSubmitWorkspaceEditorTool(),
      ])
    #endif
    return tools
  }

  // MARK: Read

  private func overviewTool() -> MCPTool {
    MCPTool(
      name: "mosaic_overview",
      description: """
        List every room and workspace with live tile counts, plus which room \
        is loaded on the canvas and which workspace is active. Call this \
        first to discover ids.
        """,
      inputSchema: objectSchema(properties: [:], required: [])
    ) { @MainActor [store, attention] _ in
      let state = store.state
      let placed = Set(state.canvas.workspaces.map(\.id))
      return .object([
          "rooms": .array(
            state.outlineWithLiveCounts.map { room in
              .object([
                "id": .string(room.id.uuidString),
                "name": .string(room.name),
                "pinned": .bool(room.isPinned),
                "tint": room.tint.map { .string($0.rawValue) } ?? .null,
                "workspaces": .array(
                  room.workspaces.map { workspace in
                    .object([
                      "id": .string(workspace.id.uuidString),
                      "name": .string(workspace.name),
                      "summary": .string(workspace.summary),
                      "directory": workspace.directoryPath.map(JSONValue.string) ?? .null,
                      "anchor": workspace.anchor.map { anchor in
                        .object([
                          "x": .number(anchor.x),
                          "y": .number(anchor.y),
                        ])
                      } ?? .null,
                      "shortcut_digit": workspace.shortcutDigit.map { .number(Double($0)) } ?? .null,
                      "is_folded": .bool(workspace.isFolded),
                      "tile_count": .number(Double(workspace.tileCount)),
                      "placed_on_canvas": .bool(placed.contains(workspace.id)),
                    ])
                  }
                ),
                "free_tiles": .array(
                  room.freeTiles.map { tile in
                    var entry: [String: JSONValue] = [
                      "id": .string(tile.id.uuidString),
                      "title": .string(tile.title),
                      "kind": .string(tile.kind.rawValue),
                    ]
                    if tile.kind.carriesProcess {
                      let id = CanvasNodeID(rawValue: tile.id)
                      let record = attention.record(for: id)
                      entry["status"] = .string((record?.status ?? .quiet).rawValue)
                      entry["status_note"] = record?.note.map(JSONValue.string) ?? .null
                    }
                    return .object(entry)
                  }
                ),
              ])
            }
          ),
        "loaded_room_id": state.roomID.map { .string($0.uuidString) } ?? .null,
        "active_workspace_id": state.activeWorkspaceID.map { .string($0.uuidString) } ?? .null,
        "soundtrack": state.soundtrack.map(soundtrackJSON) ?? .null,
      ])
    }
  }

  private func readCanvasTool() -> MCPTool {
    MCPTool(
      name: "mosaic_read_canvas",
      description: """
        Read the loaded room's canvas: workspaces with their active anchors, \
        shortcuts, and fold state; every tile with its geometry, content, \
        camera shortcut, explicit workspace_id (null means free in the \
        room), and hidden (folded member not currently revealed); and \
        `presentation` — what the user is looking at right now \
        (`focus_path` is the file they last pointed at in Files or Git). A \
        windowStream tile also reports the window it is showing. A web tile \
        reports its stored homepage, not the page currently on screen.
        """,
      inputSchema: objectSchema(properties: [:], required: [])
    ) { @MainActor [store, windowRuntime, attention] _ in
      let state = store.state
      guard let roomID = state.roomID else {
        throw MCPToolFailure("No room is loaded yet; try again shortly.")
      }
      let hiddenIDs = WorkspaceHubProjection.hiddenMemberIDs(
        workspaces: state.canvas.workspaceDomains,
        nodes: Array(state.canvas.nodes),
        revealedIDs: state.revealedWorkspaceMemberIDs
      )
      return .object([
          "room": .object([
            "id": .string(roomID.uuidString),
            "name": .string(state.roomName ?? ""),
            "directory": state.roomDirectory.map(JSONValue.string) ?? .null,
          ]),
          "soundtrack": state.soundtrack.map(soundtrackJSON) ?? .null,
          "tasks": .array(state.tasks.map { task in
            .object([
              "id": .string(task.id.uuidString), "title": .string(task.title),
              "goal": .string(task.goal),
              "source_tile_id": .string(task.sourceTileID.rawValue.uuidString),
              "session_tile_id": .string(task.sessionTileID.rawValue.uuidString),
            ])
          }),
          "active_workspace_id": state.activeWorkspaceID.map { .string($0.uuidString) } ?? .null,
          "viewport": .object([
            "center_x": .number(state.canvas.viewport.center.x),
            "center_y": .number(state.canvas.viewport.center.y),
            "zoom": .number(state.canvas.viewport.zoom),
          ]),
          // What is on screen, as opposed to what is stored. An agent driving
          // the UI needs to read this back the way a user reads the window.
          "presentation": .object([
            "maximized_tile_id": state.canvas.maximizedNodeID
              .map { .string($0.rawValue.uuidString) } ?? .null,
            "maximized_workspace_id": state.canvas.maximizedRegionID
              .map { .string($0.uuidString) } ?? .null,
            "focused_tile_id": state.canvas.focusedNodeID
              .map { .string($0.rawValue.uuidString) } ?? .null,
            "selected_tile_ids": .array(
              state.canvas.selection.map { .string($0.rawValue.uuidString) }.sorted {
                $0.stringValue ?? "" < $1.stringValue ?? ""
              }
            ),
            "background_style": .string(state.canvas.backgroundStyle.rawValue),
            "can_undo": .bool(!state.undoStack.isEmpty),
            "can_redo": .bool(!state.redoStack.isEmpty),
            "focus_path": state.pathFocus.map { .string($0.path) } ?? .null,
            "focus_path_display": state.pathFocus.map { .string($0.displayName) } ?? .null,
          ]),
          "workspaces": .array(
            state.canvas.workspaces.map { region in
              .object([
                "id": .string(region.id.uuidString),
                "name": .string(region.name),
                "summary": .string(region.summary),
                "directory": region.directoryPath.map(JSONValue.string) ?? .null,
                "anchor": region.anchor.map { anchor in
                  .object(["x": .number(anchor.x), "y": .number(anchor.y)])
                } ?? .null,
                "shortcut_digit": region.shortcutDigit.map { .number(Double($0)) } ?? .null,
                "is_folded": .bool(region.isFolded),
                "accent": .string(region.accent.rawValue),
              ])
            }
          ),
          "tiles": .array(
            state.canvas.nodes.map { node in
              var tile: [String: JSONValue] = [
                "id": .string(node.id.rawValue.uuidString),
                "kind": .string(node.kind.rawValue),
                "title": .string(node.title),
                "frame": frameJSON(node.frame),
                "workspace_id": node.workspaceID.map { .string($0.uuidString) } ?? .null,
                "hidden": .bool(hiddenIDs.contains(node.id)),
                "content": .string(node.content),
                "shortcut_digit": node.shortcutDigit.map { .number(Double($0)) } ?? .null,
              ]
              if let review = node.taskReview {
                tile["task_review"] = .object(["task_id": .string(review.taskID.uuidString)])
              }
              if node.kind == .agent {
                // Readable back under the name it was written with, rather
                // than as a raw string in `content`.
                tile["agent"] = node.agentTool.map { .string($0.rawValue) } ?? .null
                tile["session_id"] = node.agentSessionID.map { .string($0.uuidString) } ?? .null
                tile["session_file"] = node.agentConfiguration?.sessionFile.map(JSONValue.string) ?? .null
              }
              if node.kind == .windowStream {
                // The binding is stored in `content` as JSON; spelling it out
                // saves every reader from parsing a string out of a string.
                let binding = WindowStreamBinding(content: node.content)
                let stats = windowRuntime.stats(node.id)
                tile["window"] = .object([
                  "bound": .bool(binding != nil),
                  "app": binding.map { .string($0.applicationName) } ?? .null,
                  "bundle_id": binding.map { .string($0.bundleIdentifier) } ?? .null,
                  "window_title": binding.map { .string($0.windowTitle) } ?? .null,
                  "status": .string(windowRuntime.status(node.id).agentDescription),
                  "fps": .number((stats.framesPerSecond * 10).rounded() / 10),
                  // Monotonic while the stream runs: read it twice to tell a
                  // live stream from a frozen one, which a rate cannot.
                  "frame_count": .number(Double(stats.frameCount)),
                  "width": .number(Double(stats.width)),
                  "height": .number(Double(stats.height)),
                ])
              }
              if node.kind == .web {
                let address = WebAddress(content: node.content)
                tile["web"] = .object([
                  "bound": .bool(address != nil),
                  "homepage": address.map { .string($0.contentValue) } ?? .null,
                  "host": address.map { .string($0.displayName) } ?? .null,
                ])
              }
              if node.kind.carriesProcess {
                let record = attention.record(for: node.id)
                tile["status"] = .string((record?.status ?? .quiet).rawValue)
                tile["status_note"] = record?.note.map(JSONValue.string) ?? .null
                tile["popped_out"] = .bool(store.state.poppedOutTiles[node.id] != nil)
              }
              return .object(tile)
            }
          ),
      ])
    }
  }

  // MARK: Rooms

  private func createRoomTool() -> MCPTool {
    MCPTool(
      name: "mosaic_create_room",
      description: """
        Create a room — a whole canvas of its own — with one workspace on it. \
        Unless open is false the canvas switches to the new room, so the user \
        sees it; the previous room's edits are flushed first.
        """,
      inputSchema: objectSchema(
        properties: [
          "name": stringProperty("Room name."),
          "directory": stringProperty("Optional project folder for the room and its workspace."),
          "workspace_name": stringProperty(
            "Name of the room's first workspace; defaults to the room name."
          ),
          "open": booleanProperty("Switch the canvas to the new room. Defaults to true."),
        ],
        required: ["name"]
      )
    ) { @MainActor [store] arguments in
      let name = try requireNonEmpty(arguments["name"], field: "name")
      let workspaceName = arguments["workspace_name"]?.stringValue ?? name
      let opens = arguments["open"]?.boolValue ?? true
      let id = UUID()
      let workspaceID = UUID()

      store.send(
        .agent(
          .createRoom(
            id: id,
            workspaceID: workspaceID,
            name: name,
            workspaceName: workspaceName,
            directoryPath: arguments["directory"]?.stringValue,
            opens: opens
          )
        )
      )
      // Creation is a database write, so it lands a beat later. Always wait
      // until the room is in the outline; when opening, also wait until the
      // canvas has switched — a false `opened: true` would be a worse lie than
      // a timeout the agent can react to.
      try await waitFor("room \(id.uuidString) and its workspace to appear in the outline") {
        store.state.outline.contains { room in
          room.id == id && room.workspaces.contains { $0.id == workspaceID }
        }
      }
      if opens {
        try await waitFor(
          "room \(id.uuidString) to load with workspace \(workspaceID.uuidString) on the canvas"
        ) {
          store.state.roomID == id
            && store.state.activeWorkspaceID == workspaceID
            && store.state.canvas.workspaces.contains {
              $0.id == workspaceID && $0.frame.width > 0 && $0.frame.height > 0
            }
        }
      }
      return .object([
        "room_id": .string(id.uuidString),
        "workspace_id": .string(workspaceID.uuidString),
        "opened": .bool(opens),
      ])
    }
  }

  private func openRoomTool() -> MCPTool {
    MCPTool(
      name: "mosaic_open_room",
      description: """
        Switch the canvas to another room, optionally activating one of its \
        workspaces. The room on screen is saved first. Undo history belongs to \
        a room, so it does not follow. A room may have only free tiles and no \
        workspaces — omit workspace_id (or leave the list empty) and the room \
        still opens.
        """,
      inputSchema: objectSchema(
        properties: [
          "room_id": stringProperty("Id of the room to open, from mosaic_overview."),
          "workspace_id": stringProperty(
            "Optional workspace to activate; defaults to the room's first, or none when the room has no workspaces."
          ),
        ],
        required: ["room_id"]
      )
    ) { @MainActor [store] arguments in
      let roomID = try parseUUID(arguments["room_id"], field: "room_id")
      guard let room = store.state.outline.first(where: { $0.id == roomID }) else {
        throw MCPToolFailure("No room with id \(roomID.uuidString). Call mosaic_overview.")
      }
      let workspaceID: UUID?
      if let raw = arguments["workspace_id"]?.stringValue {
        guard let parsed = UUID(uuidString: raw) else {
          throw MCPToolFailure("workspace_id is not a UUID: \(raw)")
        }
        guard room.workspaces.contains(where: { $0.id == parsed }) else {
          throw MCPToolFailure("Workspace \(raw) is not in room “\(room.name)”.")
        }
        workspaceID = parsed
      } else {
        // Prefer the first workspace when the room has one; free-tile-only
        // rooms open with no active workspace.
        workspaceID = room.workspaces.first?.id
      }

      store.send(.agent(.openRoom(roomID: roomID, workspaceID: workspaceID)))
      // Cross-room activation applies roomID, activeWorkspaceID, and the
      // canvas snapshot atomically (`workspaceActivated`). Same-room switches
      // only move focus on an already-loaded canvas. Outline membership is
      // true *before* a cross-room load and must never make the open look
      // ready on its own.
      let waitLabel =
        workspaceID.map { "room \(roomID.uuidString) with workspace \($0.uuidString) ready" }
        ?? "room \(roomID.uuidString) ready (no active workspace)"
      try await waitFor(waitLabel) {
        store.state.roomID == roomID && store.state.activeWorkspaceID == workspaceID
      }
      return .object([
        "room_id": .string(roomID.uuidString),
        "workspace_id": workspaceID.map { .string($0.uuidString) } ?? .null,
        "opened": .bool(true),
        "tile_count": .number(Double(store.state.canvas.nodes.count)),
      ])
    }
  }

  private func updateRoomTool() -> MCPTool {
    MCPTool(
      name: "mosaic_update_room",
      description: """
        Rename the loaded room or rebind its project folder — the folder free \
        tiles' terminals start in. The lobby's name and folder cannot change. \
        Pin or unpin any room by id (omit room_id for the loaded one): tint \
        is a pin color, or "none" to unpin. Omitted fields are left alone; \
        pass an empty directory to unbind it.
        """,
      inputSchema: objectSchema(
        properties: [
          "room_id": stringProperty("Room to pin or unpin; defaults to the loaded room."),
          "name": stringProperty("New room name; omit to keep the current one."),
          "directory": stringProperty("New project folder; empty string unbinds it."),
          "tint": enumProperty(
            "Pin color, or none to unpin.",
            values: WorkspaceAccent.allCases.map(\.rawValue) + ["none"]
          ),
        ],
        required: []
      )
    ) { @MainActor [store] arguments in
      let loadedID = store.state.roomID
      let roomID: UUID
      if arguments["room_id"] != nil {
        roomID = try parseUUID(arguments["room_id"], field: "room_id")
        guard store.state.outline.contains(where: { $0.id == roomID }) else {
          throw MCPToolFailure("No room with id \(roomID.uuidString). Call mosaic_overview.")
        }
      } else if let loadedID {
        roomID = loadedID
      } else {
        throw MCPToolFailure("No room is loaded yet; try again shortly.")
      }

      let hasName = arguments["name"] != nil
      let hasDirectory = arguments["directory"] != nil
      let hasTint = arguments["tint"] != nil
      guard hasName || hasDirectory || hasTint else {
        throw MCPToolFailure("Nothing to change: pass name, directory, and/or tint.")
      }

      if hasName || hasDirectory {
        guard loadedID == roomID else {
          throw MCPToolFailure("name and directory apply to the loaded room only.")
        }
        let isLobby =
          store.state.outline.first(where: { $0.id == roomID })?.isLobby
          ?? store.state.isLobby
        if isLobby {
          throw MCPToolFailure("The lobby's name and folder cannot be changed.")
        }
        let name = arguments["name"]?.stringValue ?? store.state.roomName ?? ""
        var directory = store.state.roomDirectory
        if let raw = arguments["directory"]?.stringValue {
          directory = raw.isEmpty ? nil : raw
        }
        store.send(.agent(.updateRoom(name: name, directoryPath: directory)))
      }

      if let raw = arguments["tint"] {
        let tint: WorkspaceAccent?
        if raw.stringValue == "none" {
          tint = nil
        } else {
          tint = try parseCase(WorkspaceAccent.self, raw, field: "tint")
        }
        store.send(.agent(.pinRoom(roomID: roomID, tint: tint)))
        try await waitFor("room \(roomID.uuidString) pin to match") {
          let room = store.state.outline.first { $0.id == roomID }
          return room?.tint == tint && room?.isPinned == (tint != nil)
        }
      }

      let room = store.state.outline.first { $0.id == roomID }
      let name =
        hasName
        ? (arguments["name"]?.stringValue ?? store.state.roomName ?? "")
        : (room?.name ?? store.state.roomName ?? "")
      let directory: String?
      if hasDirectory {
        let raw = arguments["directory"]?.stringValue ?? ""
        directory = raw.isEmpty ? nil : raw
      } else {
        directory = room?.directoryPath ?? (loadedID == roomID ? store.state.roomDirectory : nil)
      }

      return .object([
        "room_id": .string(roomID.uuidString),
        "name": .string(name),
        "directory": directory.map(JSONValue.string) ?? .null,
        "pinned": .bool(room?.isPinned ?? false),
        "tint": room?.tint.map { .string($0.rawValue) } ?? .null,
      ])
    }
  }

  private func deleteRoomTool() -> MCPTool {
    MCPTool(
      name: "mosaic_delete_room",
      description: """
        Permanently delete a room and everything it owns — workspaces, tiles, \
        and their shells. The lobby cannot be deleted. This is not undoable; \
        mosaic_undo will not bring the room back.
        """,
      inputSchema: objectSchema(
        properties: [
          "room_id": stringProperty("Id of the room to delete, from mosaic_overview.")
        ],
        required: ["room_id"]
      )
    ) { @MainActor [store, terminalRuntime, windowRuntime, noiseSessions, closeRoomSessions] arguments in
      let roomID = try parseUUID(arguments["room_id"], field: "room_id")
      guard let room = store.state.outline.first(where: { $0.id == roomID }) else {
        throw MCPToolFailure("No room with id \(roomID.uuidString). Call mosaic_overview.")
      }
      if room.isLobby {
        throw MCPToolFailure("The lobby cannot be deleted.")
      }
      let name = room.name
      let wasLoaded = store.state.roomID == roomID
      var ids = Set((try? await RoomStore.tileIDs(roomID: roomID)) ?? [])
      if wasLoaded {
        ids.formUnion(store.state.canvas.nodes.map(\.id))
      }
      if let closeRoomSessions {
        await closeRoomSessions(roomID)
      } else {
        for id in ids {
          terminalRuntime.close(id)
          windowRuntime.close(id)
          noiseSessions.close(id)
        }
      }
      store.send(.agent(.deleteRoom(roomID: roomID)))
      try await waitFor("room \(roomID.uuidString) to leave the outline") {
        !store.state.outline.contains { $0.id == roomID }
      }
      if wasLoaded {
        try await waitFor("a remaining room to load after deleting \(roomID.uuidString)") {
          store.state.roomID != nil && store.state.roomID != roomID
        }
      }
      return .object([
        "room_id": .string(roomID.uuidString),
        "name": .string(name),
        "deleted_tile_count": .number(Double(ids.count)),
      ])
    }
  }

  private func listSoundtracksTool() -> MCPTool {
    MCPTool(
      name: "mosaic_list_soundtracks",
      description: """
        List recently added albums and playlists from the user's Apple Music \
        library. Each item is a container Mosaic can play (album or playlist \
        URL). Stations and radio are omitted. Bind with mosaic_set_soundtrack \
        using catalog_id and kind.
        """,
      inputSchema: objectSchema(properties: [:], required: [])
    ) { @MainActor [catalog] _ in
      let status = await catalog.requestAuthorization()
      guard status == .authorized else {
        throw MCPToolFailure(soundtrackAuthorizationMessage(status))
      }
      let picks: [SoundtrackPick]
      do {
        picks = try await catalog.recentlyAdded()
      } catch {
        throw MCPToolFailure(
          "Could not load recently added: \(error.localizedDescription)"
        )
      }
      var items: [JSONValue] = []
      for pick in picks {
        do {
          let soundtrack = try await catalog.resolvePick(pick)
          items.append(
            .object([
              "catalog_id": .string(soundtrack.id),
              "kind": .string(soundtrack.kind.rawValue),
              "title": .string(soundtrack.title),
              "artist": .string(soundtrack.artistName),
              "url": .string(soundtrack.url.absoluteString),
            ])
          )
        } catch {
          continue
        }
      }
      return .object([
        "items": .array(items),
      ])
    }
  }

  private func setSoundtrackTool() -> MCPTool {
    MCPTool(
      name: "mosaic_set_soundtrack",
      description: """
        Bind an Apple Music catalog song, album, playlist, or station as Mosaic's \
        soundtrack, or pass an empty catalog_id to clear it. Plays while \
        you work. An album or playlist plays in order. Optional start_song_id \
        drops the needle on that track. Discover ids with mosaic_list_soundtracks.
        """,
      inputSchema: objectSchema(
        properties: [
          "catalog_id": stringProperty(
            "Apple Music catalog id. Empty string clears the binding."
          ),
          "kind": enumProperty(
            "What catalog_id names. Defaults to song.",
            values: RoomSoundtrack.Kind.allCases.map(\.rawValue)
          ),
          "start_song_id": stringProperty(
            "Optional track id. Album and playlist only; plays from that song."
          ),
        ],
        required: ["catalog_id"]
      )
    ) { @MainActor [store, catalog] arguments in
      let rawID = arguments["catalog_id"]?.stringValue ?? ""
      let catalogID = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
      let soundtrack: RoomSoundtrack?
      if catalogID.isEmpty {
        soundtrack = nil
      } else {
        let status = await catalog.requestAuthorization()
        guard status == .authorized else {
          throw MCPToolFailure(soundtrackAuthorizationMessage(status))
        }
        let kind =
          try arguments["kind"].map {
            try parseCase(RoomSoundtrack.Kind.self, $0, field: "kind")
          } ?? .song
        do {
          var resolved = try await catalog.resolvePick(
            SoundtrackPick(id: catalogID, kind: kind, title: "", artistName: "")
          )
          let startID =
            arguments["start_song_id"]?.stringValue?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
          if !startID.isEmpty, kind == .album || kind == .playlist {
            let tracks = try? await catalog.tracks(
              SoundtrackPick(id: catalogID, kind: kind, title: resolved.title, artistName: resolved.artistName)
            )
            let title = tracks?.first(where: { $0.id == startID })?.title ?? startID
            resolved = resolved.startingAt(songID: startID, title: title)
          }
          soundtrack = resolved
        } catch {
          throw MCPToolFailure(
            "Could not resolve \(kind.rawValue) \(catalogID): \(error.localizedDescription)"
          )
        }
      }

      store.send(.soundtrackSet(soundtrack))
      try await waitFor("soundtrack to match") {
        store.state.soundtrack == soundtrack
      }
      return .object([
        "soundtrack": soundtrack.map(soundtrackJSON) ?? .null,
      ])
    }
  }

  // MARK: Workspaces

  private func createWorkspaceTool() -> MCPTool {
    MCPTool(
      name: "mosaic_create_workspace",
      description: """
        Create a workspace. In the loaded room it is placed on free canvas \
        and the camera moves to it; in another room it joins the tree with \
        no geometry yet and is placed automatically when that room is opened. \
        Defaults to the loaded room.
        """,
      inputSchema: objectSchema(
        properties: [
          "name": stringProperty("Workspace name."),
          "directory": stringProperty("Optional project folder for the workspace."),
          "room_id": stringProperty("Optional room id; defaults to the loaded room."),
          "shortcut_digit": integerProperty(
            "Optional workspace shortcut (0–9), unique within the room.",
            minimum: 0,
            maximum: 9
          ),
        ],
        required: ["name"]
      )
    ) { @MainActor [store] arguments in
      let name = try requireNonEmpty(arguments["name"], field: "name")
      let directory = arguments["directory"]?.stringValue
      let shortcutDigit = try parseOptionalWorkspaceShortcut(arguments["shortcut_digit"])
      let roomID: UUID
      if let raw = arguments["room_id"]?.stringValue {
        guard let parsed = UUID(uuidString: raw) else {
          throw MCPToolFailure("room_id is not a UUID: \(raw)")
        }
        guard store.state.outline.contains(where: { $0.id == parsed }) else {
          throw MCPToolFailure("No room with id \(raw). Call mosaic_overview.")
        }
        roomID = parsed
      } else if let loaded = store.state.roomID {
        roomID = loaded
      } else {
        throw MCPToolFailure("No room is loaded yet; pass room_id or try again shortly.")
      }

      let id = UUID()
      // Captured before send: the loaded room is where placement can happen.
      // Waiting on the canvas for an unloaded room would sit out the full
      // timeout for a placement that will never appear.
      let isLoadedRoom = store.state.roomID == roomID
      store.send(
        .agent(
          .createWorkspace(
            id: id,
            roomID: roomID,
            name: name,
            directoryPath: directory,
            shortcutDigit: shortcutDigit
          )
        )
      )
      if isLoadedRoom {
        try await waitFor("workspace \(id.uuidString) to appear on the canvas") {
          store.state.canvas.workspaces.contains { $0.id == id }
        }
      } else {
        try await waitFor("workspace \(id.uuidString) to appear in the room outline") {
          store.state.outline
            .first { $0.id == roomID }?
            .workspaces.contains { $0.id == id } == true
        }
      }
      return .object([
          "workspace_id": .string(id.uuidString),
          "room_id": .string(roomID.uuidString),
          "shortcut_digit": shortcutDigit.map { .number(Double($0)) } ?? .null,
        "placed_on_canvas": .bool(isLoadedRoom),
      ])
    }
  }

  private func updateWorkspaceTool() -> MCPTool {
    MCPTool(
      name: "mosaic_update_workspace",
      description: """
        Change a workspace on the loaded canvas: rename it, retitle its \
        summary, recolor its title band, assign its room-local shortcut, \
        fold or unfold it, or move its hub anchor. Tile membership is a \
        separate fact (mosaic_set_tile_workspace); this never infers \
        membership from geometry. Omitted fields are left alone.
        """,
      inputSchema: objectSchema(
        properties: [
          "workspace_id": stringProperty("Id of a workspace placed on the loaded canvas."),
          "name": stringProperty("New name."),
          "summary": stringProperty("New one-line description, shown beside the name."),
          "accent": enumProperty(
            "Title-band color.",
            values: WorkspaceAccent.allCases.map(\.rawValue)
          ),
          "shortcut_digit": integerProperty(
            "Workspace shortcut (0–9), unique within the room.",
            minimum: 0,
            maximum: 9
          ),
          "is_folded": booleanProperty(
            "Fold member tiles into the hub. Same durable preference as Fold Workspace."
          ),
          "anchor_x": numberProperty("Hub anchor x in world coordinates."),
          "anchor_y": numberProperty("Hub anchor y in world coordinates."),
        ],
        required: ["workspace_id"]
      )
    ) { @MainActor [store] arguments in
      let id = try parseUUID(arguments["workspace_id"], field: "workspace_id")
      guard let region = store.state.canvas.workspaces.first(where: { $0.id == id }) else {
        throw MCPToolFailure(
          "Workspace \(id.uuidString) is not placed on the loaded canvas. Call mosaic_overview."
        )
      }
      let accent = try arguments["accent"].map {
        try parseCase(WorkspaceAccent.self, $0, field: "accent")
      }
      let name = arguments["name"]?.stringValue
      let summary = arguments["summary"]?.stringValue
      let shortcutDigit = try parseOptionalWorkspaceShortcut(arguments["shortcut_digit"])
      let shortcutRequested = arguments["shortcut_digit"] != nil
      let isFolded = try parseOptionalBool(arguments["is_folded"], field: "is_folded")
      let anchor = try parseOptionalAnchor(arguments)
      guard name != nil || summary != nil || accent != nil || shortcutRequested
        || isFolded != nil || anchor != nil
      else {
        throw MCPToolFailure("Nothing to change: pass at least one field.")
      }

      if shortcutRequested, shortcutDigit == nil {
        store.send(.setWorkspaceShortcut(workspaceID: id, digit: nil))
      }
      if name != nil || summary != nil || accent != nil || shortcutDigit != nil
        || isFolded != nil || anchor != nil
      {
        store.send(
          .agent(
            .updateWorkspace(
              id: id,
              name: name,
              summary: summary,
              accent: accent,
              shortcutDigit: shortcutDigit,
              isFolded: isFolded,
              anchor: anchor
            )
          )
        )
      }
      let updated = store.state.canvas.workspaces.first { $0.id == id } ?? region
      return .object([
        "workspace_id": .string(id.uuidString),
        "name": .string(updated.name),
        "summary": .string(updated.summary),
        "accent": .string(updated.accent.rawValue),
        "anchor": updated.anchor.map { .object(["x": .number($0.x), "y": .number($0.y)]) } ?? .null,
        "shortcut_digit": updated.shortcutDigit.map { .number(Double($0)) } ?? .null,
        "is_folded": .bool(updated.isFolded),
      ])
    }
  }

  private func deleteWorkspaceTool() -> MCPTool {
    MCPTool(
      name: "mosaic_delete_workspace",
      description: """
        Delete a workspace from the loaded room. Its tiles survive as free \
        tiles unless delete_tiles is true, which removes its explicit member \
        tiles. The user gets the usual undo card, and ⌘Z takes it back.
        """,
      inputSchema: objectSchema(
        properties: [
          "workspace_id": stringProperty("Id of a workspace placed on the loaded canvas."),
          "delete_tiles": booleanProperty(
            "Also delete the workspace's explicit member tiles. Defaults to false."
          ),
        ],
        required: ["workspace_id"]
      )
    ) { @MainActor [store, terminalRuntime, windowRuntime, noiseSessions] arguments in
      let id = try parseUUID(arguments["workspace_id"], field: "workspace_id")
      guard let region = store.state.canvas.workspaces.first(where: { $0.id == id }) else {
        throw MCPToolFailure(
          "Workspace \(id.uuidString) is not placed on the loaded canvas. Call mosaic_overview."
        )
      }
      let deleteTiles = arguments["delete_tiles"]?.boolValue ?? false
      // Counted before the command from explicit membership. A tile can be
      // outside the compatibility frame and still belong to this workspace.
      let containedNodes = store.state.canvas.nodes.filter { $0.workspaceID == id }
      let contained = containedNodes.count
      if deleteTiles {
        // Close the runtimes the agent is about to delete. UI-side close paths
        // are untouched; this only covers the MCP delete_tiles path.
        for node in containedNodes {
          switch node.kind {
          case .terminal, .agent: terminalRuntime.close(node.id)
          case .windowStream: windowRuntime.close(node.id)
          case .noise: noiseSessions.close(node.id)
          default: break
          }
        }
      }
      store.send(.agent(.deleteWorkspace(id: id, deleteTiles: deleteTiles)))
      return .object([
        "workspace_id": .string(id.uuidString),
        "name": .string(region.name),
        "deleted_tile_count": .number(Double(deleteTiles ? contained : 0)),
        "freed_tile_count": .number(Double(deleteTiles ? 0 : contained)),
      ])
    }
  }

  private func focusWorkspaceTool() -> MCPTool {
    MCPTool(
      name: "mosaic_focus_workspace",
      description: """
        Move the user's camera to a workspace and zoom to fit the hub with \
        its explicit member tiles — use it to show the user what you did.
        """,
      inputSchema: objectSchema(
        properties: [
          "workspace_id": stringProperty("Id of a workspace placed on the loaded canvas.")
        ],
        required: ["workspace_id"]
      )
    ) { @MainActor [store] arguments in
      let id = try parseUUID(arguments["workspace_id"], field: "workspace_id")
      guard store.state.canvas.workspaces.contains(where: { $0.id == id }) else {
        throw MCPToolFailure(
          "Workspace \(id.uuidString) is not placed on the loaded canvas. Call mosaic_overview."
        )
      }
      store.send(.agent(.focusWorkspace(workspaceID: id)))
      return .object(["workspace_id": .string(id.uuidString)])
    }
  }

  private func setWorkspaceShortcutTool() -> MCPTool {
    MCPTool(
      name: "mosaic_set_workspace_shortcut",
      description: """
        Give a workspace a ⌘⇧-digit camera shortcut, or remove it by omitting \
        digit. A digit names one workspace per room, so assigning one another \
        workspace holds moves it. Prefer asking the user before rebinding \
        their keys. mosaic_update_workspace can set the same field.
        """,
      inputSchema: objectSchema(
        properties: [
          "workspace_id": stringProperty("Id of a workspace placed on the loaded canvas."),
          "digit": integerProperty(
            "Digit 0–9 for the ⌘⇧ chord; omit to remove this workspace's shortcut.",
            minimum: CanvasWorkspace.shortcutDigits.lowerBound,
            maximum: CanvasWorkspace.shortcutDigits.upperBound
          ),
        ],
        required: ["workspace_id"]
      )
    ) { @MainActor [store] arguments in
      let id = try parseUUID(arguments["workspace_id"], field: "workspace_id")
      guard store.state.canvas.workspaces.contains(where: { $0.id == id }) else {
        throw MCPToolFailure(
          "Workspace \(id.uuidString) is not placed on the loaded canvas. Call mosaic_overview."
        )
      }
      let digit = try parseOptionalWorkspaceShortcut(arguments["digit"])
      let replaced = digit.flatMap { assigned in
        store.state.canvas.workspaces.first { $0.shortcutDigit == assigned && $0.id != id }
      }
      store.send(.setWorkspaceShortcut(workspaceID: id, digit: digit))
      let updated = store.state.canvas.workspaces.first { $0.id == id }
      return .object([
        "workspace_id": .string(id.uuidString),
        "shortcut_digit": updated?.shortcutDigit.map { .number(Double($0)) } ?? .null,
        "replaced_workspace_id": replaced.map { .string($0.id.uuidString) } ?? .null,
      ])
    }
  }

  private func setTileWorkspaceTool() -> MCPTool {
    MCPTool(
      name: "mosaic_set_tile_workspace",
      description: """
        Connect, disconnect, or replug tiles by explicit membership. Pass \
        workspace_id to connect or atomically move every listed tile into \
        that workspace; omit it or pass null to disconnect them as free \
        tiles. The batch succeeds or fails together. Geometry is not \
        rewritten.
        """,
      inputSchema: objectSchema(
        properties: [
          "tile_ids": arrayProperty(
            "Tiles on the loaded canvas to assign together.",
            items: stringProperty("Tile id.")
          ),
          "workspace_id": stringProperty(
            "Workspace in the loaded room, or omit/null to disconnect."
          ),
        ],
        required: ["tile_ids"]
      )
    ) { @MainActor [store] arguments in
      guard let rawIDs = arguments["tile_ids"]?.arrayValue else {
        throw MCPToolFailure("Missing required argument: tile_ids (an array of tile ids).")
      }
      guard !rawIDs.isEmpty else {
        throw MCPToolFailure("tile_ids must contain at least one tile.")
      }
      var nodeIDs: [CanvasNodeID] = []
      nodeIDs.reserveCapacity(rawIDs.count)
      var seen: Set<CanvasNodeID> = []
      for value in rawIDs {
        let id = CanvasNodeID(rawValue: try parseUUID(value, field: "tile_ids"))
        guard store.state.canvas.nodes[id: id] != nil else {
          throw MCPToolFailure("No tile with id \(id.rawValue.uuidString) on the loaded canvas.")
        }
        guard seen.insert(id).inserted else {
          throw MCPToolFailure("tile_ids contains duplicate id \(id.rawValue.uuidString).")
        }
        nodeIDs.append(id)
      }
      let workspaceID: UUID?
      if arguments["workspace_id"] == nil || arguments["workspace_id"] == .null {
        workspaceID = nil
      } else {
        let parsed = try parseUUID(arguments["workspace_id"], field: "workspace_id")
        guard store.state.canvas.workspaces.contains(where: { $0.id == parsed }) else {
          throw MCPToolFailure(
            "Workspace \(parsed.uuidString) is not placed on the loaded canvas. Call mosaic_overview."
          )
        }
        workspaceID = parsed
      }
      let before = nodeIDs.map { id in
        (id, store.state.canvas.nodes[id: id]?.workspaceID)
      }
      store.send(.setWorkspaceMembership(nodeIDs: nodeIDs, workspaceID: workspaceID))
      return .object([
        "workspace_id": workspaceID.map { .string($0.uuidString) } ?? .null,
        "tiles": .array(
          before.map { id, oldID in
            let newID = store.state.canvas.nodes[id: id]?.workspaceID ?? oldID
            return .object([
              "tile_id": .string(id.rawValue.uuidString),
              "old_workspace_id": oldID.map { .string($0.uuidString) } ?? .null,
              "workspace_id": newID.map { .string($0.uuidString) } ?? .null,
            ])
          }
        ),
      ])
    }
  }

  // MARK: Tiles

  private func createTileTool() -> MCPTool {
    MCPTool(
      name: "mosaic_create_tile",
      description: """
        Create a tile on the loaded room's canvas. With workspace_id it gets \
        explicit membership in that workspace and is placed near the hub; \
        without it the \
        tile lands on free canvas near the viewport. A terminal tile opens a \
        shell in its explicit workspace folder, or the room folder for a free \
        tile. Notes, stickies, and \
        text labels take `content`; a web tile takes `url`; a windowStream tile takes \
        `window_id` from mosaic_list_windows. Omit those and the tile arrives \
        empty — bind a window later with mosaic_bind_window, or set a page \
        with mosaic_set_web_address. An agent tile is a terminal that enters \
        an agent CLI — pass `agent` to say which, or it is just a shell.
        """,
      inputSchema: objectSchema(
        properties: [
          "kind": enumProperty(
            "What the tile is.",
            values: CanvasNodeKind.allCases.map(\.rawValue)
          ),
          "title": stringProperty("Title shown in the tile's title bar; defaults per kind."),
          "content": stringProperty("Plain-text body. Notes, stickies, and text tiles only."),
          "url": stringProperty(
            "Homepage for a web tile. https is assumed when the scheme is omitted."
          ),
          "window_id": integerProperty(
            "Window to show, from mosaic_list_windows. windowStream only.",
            minimum: 1,
            maximum: Int(UInt32.max)
          ),
          "agent": enumProperty(
            "Which agent CLI an agent tile enters. Agent tiles only.",
            values: AgentTool.tileChoices.map(\.rawValue)
          ),
          "workspace_id": stringProperty(
            "Optional explicit workspace membership; must be in the loaded room."
          ),
        ],
        required: ["kind"]
      )
    ) { @MainActor [self] arguments in
      let kind = try parseCase(
        CanvasNodeKind.self,
        try requireArgument(arguments["kind"], field: "kind"),
        field: "kind"
      )
      let title = arguments["title"]?.stringValue ?? ""
      let agent = try arguments["agent"].map { try parseCase(AgentTool.self, $0, field: "agent") }
      if agent != nil, kind != .agent {
        throw MCPToolFailure("agent applies to an agent tile; this one is a \(kind.rawValue).")
      }
      if let agent, !AgentTool.tileChoices.contains(agent) {
        throw MCPToolFailure("\(agent.title) runs only as a Task conversation, not as a plain agent tile.")
      }
      let hasURL = arguments["url"] != nil
      let hasWindowID = arguments["window_id"] != nil
      if hasURL, hasWindowID {
        throw MCPToolFailure("Pass url or window_id, not both.")
      }
      if hasURL, kind != .web {
        throw MCPToolFailure("url applies to a web tile; this one is a \(kind.rawValue).")
      }
      if hasWindowID, kind != .windowStream {
        throw MCPToolFailure(
          "window_id applies to a windowStream tile; this one is a \(kind.rawValue)."
        )
      }
      // An agent tile's tool lives in the same text column a note's body does,
      // which is storage, not contract: callers name it with `agent`.
      let content = agent?.rawValue ?? arguments["content"]?.stringValue ?? ""
      var workspaceID: UUID?
      if let raw = arguments["workspace_id"]?.stringValue {
        guard let parsed = UUID(uuidString: raw) else {
          throw MCPToolFailure("workspace_id is not a UUID: \(raw)")
        }
        guard store.state.canvas.workspaces.contains(where: { $0.id == parsed }) else {
          throw MCPToolFailure(
            "Workspace \(raw) is not placed on the loaded canvas. Call mosaic_overview."
          )
        }
        workspaceID = parsed
      }

      if hasURL || hasWindowID {
        return try await createBoundTile(
          kind: kind,
          title: title,
          workspaceID: workspaceID,
          arguments: arguments
        )
      }

      guard store.state.roomID != nil else {
        throw MCPToolFailure("No room is loaded yet; try again shortly.")
      }

      let id = CanvasNodeID(rawValue: UUID())
      store.send(
        .agent(
          .createTile(
            id: id,
            kind: kind,
            workspaceID: workspaceID,
            title: title,
            content: content
          )
        )
      )
      guard let node = store.state.canvas.nodes[id: id] else {
        throw MCPToolFailure("The tile could not be created.")
      }
      return .object([
        "tile_id": .string(id.rawValue.uuidString),
        "kind": .string(node.kind.rawValue),
        "title": .string(node.title),
        "frame": frameJSON(node.frame),
        "workspace_id": workspaceID.map { .string($0.uuidString) } ?? .null,
      ])
    }
  }

  private func createBoundTile(
    kind: CanvasNodeKind,
    title: String,
    workspaceID: UUID?,
    arguments: JSONValue
  ) async throws -> JSONValue {
    let surface: BoundSurface
    var windowSource: WindowStreamSource?
    switch kind {
    case .windowStream:
      let source = try await resolveWindowSource(from: arguments)
      windowSource = source
      surface = .window(source.binding)
    case .web:
      surface = .web(try parseWebAddress(arguments["url"]))
    default:
      throw MCPToolFailure("url and window_id apply only to web and windowStream tiles.")
    }

    let id = CanvasNodeID(rawValue: UUID())
    store.send(
      .createBoundSurface(
        id: id,
        surface: surface,
        at: nil,
        workspaceID: workspaceID,
        title: title
      )
    )
    guard let node = store.state.canvas.nodes[id: id] else {
      throw MCPToolFailure("The tile could not be created.")
    }
    if let windowSource {
      windowRuntime.bind(id, windowSource)
    }

    var payload: [String: JSONValue] = [
      "tile_id": .string(id.rawValue.uuidString),
      "kind": .string(node.kind.rawValue),
      "title": .string(node.title),
      "frame": frameJSON(node.frame),
      "workspace_id": workspaceID.map { .string($0.uuidString) } ?? .null,
    ]
    switch surface {
    case let .web(address):
      payload["homepage"] = .string(address.contentValue)
      payload["host"] = .string(address.displayName)
    case .window:
      payload["app"] = .string(windowSource?.applicationName ?? "")
      payload["bundle_id"] = .string(windowSource?.bundleIdentifier ?? "")
      payload["window_title"] = .string(windowSource?.windowTitle ?? "")
      payload["status"] = .string(windowRuntime.status(id).agentDescription)
    }
    return .object(payload)
  }

  private func updateTileTool() -> MCPTool {
    MCPTool(
      name: "mosaic_update_tile",
      description: """
        Retitle a tile, and rewrite a note's body. Every kind has a title; \
        content applies to notes only and is ignored elsewhere.
        """,
      inputSchema: objectSchema(
        properties: [
          "tile_id": stringProperty("Id of the tile, from mosaic_read_canvas."),
          "title": stringProperty("New title; omit to keep the current one."),
          "content": stringProperty("New plain-text body (notes only)."),
        ],
        required: ["tile_id"]
      )
    ) { @MainActor [store] arguments in
      let id = CanvasNodeID(rawValue: try parseUUID(arguments["tile_id"], field: "tile_id"))
      let title = arguments["title"]?.stringValue
      let content = arguments["content"]?.stringValue
      guard title != nil || content != nil else {
        throw MCPToolFailure("Nothing to change: pass title and/or content.")
      }
      guard let node = store.state.canvas.nodes[id: id] else {
        throw MCPToolFailure("No tile with id \(id.rawValue.uuidString) on the loaded canvas.")
      }
      if content != nil, !node.kind.hasEditableBody {
        throw MCPToolFailure(
          "Tile \(id.rawValue.uuidString) is a \(node.kind.rawValue); "
            + "only a note, sticky, or text tile has a body."
        )
      }
      store.send(.agent(.updateTile(id: id, title: title, content: content)))
      return .object(["tile_id": .string(id.rawValue.uuidString)])
    }
  }

  private func moveTileTool() -> MCPTool {
    MCPTool(
      name: "mosaic_move_tile",
      description: """
        Move, resize or raise a tile. Geometry never changes membership: a tile \
        keeps its explicit workspace id while it moves. Use a workspace-aware \
        create or membership command to change it. Omitted geometry is left alone.
        """,
      inputSchema: objectSchema(
        properties: [
          "tile_id": stringProperty("Id of the tile, from mosaic_read_canvas."),
          "x": numberProperty("New left edge in world coordinates."),
          "y": numberProperty("New top edge in world coordinates."),
          "width": numberProperty("New width."),
          "height": numberProperty("New height."),
          "raise_to_front": booleanProperty(
            "Bring the tile above overlapping ones, as clicking it does."
          ),
        ],
        required: ["tile_id"]
      )
    ) { @MainActor [store] arguments in
      let id = CanvasNodeID(rawValue: try parseUUID(arguments["tile_id"], field: "tile_id"))
      guard let node = store.state.canvas.nodes[id: id] else {
        throw MCPToolFailure("No tile with id \(id.rawValue.uuidString) on the loaded canvas.")
      }
      let frame = rectOverride(arguments, base: node.frame)
      let raise = arguments["raise_to_front"]?.boolValue ?? false
      guard frame != nil || raise else {
        throw MCPToolFailure("Nothing to do: pass geometry and/or raise_to_front.")
      }
      store.send(.agent(.moveTile(id: id, frame: frame, raise: raise)))
      let moved = store.state.canvas.nodes[id: id] ?? node
      return .object([
        "tile_id": .string(id.rawValue.uuidString),
        "frame": frameJSON(moved.frame),
        "workspace_id": moved.workspaceID.map { .string($0.uuidString) } ?? .null,
      ])
    }
  }

  private func deleteTileTool() -> MCPTool {
    MCPTool(
      name: "mosaic_delete_tile",
      description: """
        Delete a tile from the loaded canvas. The user gets the usual undo \
        card, and ⌘Z takes it back. A terminal tile's shell is ended with it, \
        and a windowStream tile's capture is stopped.
        """,
      inputSchema: objectSchema(
        properties: [
          "tile_id": stringProperty("Id of the tile, from mosaic_read_canvas.")
        ],
        required: ["tile_id"]
      )
    ) { @MainActor [store, terminalRuntime, windowRuntime, noiseSessions] arguments in
      let id = CanvasNodeID(rawValue: try parseUUID(arguments["tile_id"], field: "tile_id"))
      guard let node = store.state.canvas.nodes[id: id] else {
        throw MCPToolFailure("No tile with id \(id.rawValue.uuidString) on the loaded canvas.")
      }
      switch node.kind {
      case .terminal, .agent: terminalRuntime.close(id)
      case .windowStream: windowRuntime.close(id)
      case .noise: noiseSessions.close(id)
      default: break
      }
      store.send(.agent(.deleteTile(id: id)))
      return .object([
        "tile_id": .string(id.rawValue.uuidString),
        "title": .string(node.title),
        "kind": .string(node.kind.rawValue),
      ])
    }
  }

  private func focusTileTool() -> MCPTool {
    MCPTool(
      name: "mosaic_focus_tile",
      description: """
        Move the user's camera to a tile and select it — use it to show the \
        user a tile you just created or changed. While the user is looking at \
        something fullscreen the tile is maximized instead, since the canvas \
        camera is not on screen.
        """,
      inputSchema: objectSchema(
        properties: [
          "tile_id": stringProperty("Id of a tile on the loaded canvas, from mosaic_read_canvas.")
        ],
        required: ["tile_id"]
      )
    ) { @MainActor [store] arguments in
      let id = CanvasNodeID(rawValue: try parseUUID(arguments["tile_id"], field: "tile_id"))
      guard let node = store.state.canvas.nodes[id: id] else {
        throw MCPToolFailure("No tile with id \(id.rawValue.uuidString) on the loaded canvas.")
      }
      // Read before sending: what the command will do is decided by the state
      // it arrives in.
      let mode = store.state.poppedOutTiles[id] != nil
        ? "window" : (store.state.canvas.isPresentingMaximize ? "maximized" : "camera")
      store.send(.agent(.focusTile(id: id)))
      return .object([
        "tile_id": .string(id.rawValue.uuidString),
        "mode": .string(mode),
        "frame": frameJSON(node.frame),
      ])
    }
  }

  private func popOutTileTool() -> MCPTool {
    MCPTool(
      name: "mosaic_pop_out_tile",
      description: """
        Show a running terminal or agent tile in its own window, outside the \
        Mosaic window, or put it back on the canvas with popped_out false. \
        The tile keeps its place on the canvas as a placeholder and the \
        process keeps running. Runtime-only: after a relaunch every tile is \
        on the canvas. Task owners cannot be popped out. The window is shown \
        in front but does not take the keyboard, so the user's typing stays \
        where it was. mosaic_present and mosaic_focus_tile on a popped-out \
        tile raise its window.
        """,
      inputSchema: objectSchema(
        properties: [
          "tile_id": stringProperty("Id of a terminal or agent tile, from mosaic_read_canvas."),
          "popped_out": booleanProperty("True (default) for its own window, false to return it."),
          "always_on_top": booleanProperty(
            "Keep the window above other apps' windows. Omit to leave it as it is."
          ),
        ],
        required: ["tile_id"]
      )
    ) { @MainActor [store, terminalRuntime] arguments in
      let id = CanvasNodeID(rawValue: try parseUUID(arguments["tile_id"], field: "tile_id"))
      let poppedOut = arguments["popped_out"]?.boolValue ?? true
      let alwaysOnTop = arguments["always_on_top"]?.boolValue
      // A window outlives a room switch, so returning one does not need its
      // room loaded.
      if store.state.poppedOutTiles[id] == nil {
        guard let node = store.state.canvas.nodes[id: id] else {
          throw MCPToolFailure("No tile with id \(id.rawValue.uuidString) on the loaded canvas.")
        }
        if poppedOut {
          guard node.kind == .terminal || node.kind == .agent else {
            throw MCPToolFailure("Only terminal and agent tiles have their own window.")
          }
          guard AppFeature.canPopOut(id, state: store.state) else {
            throw MCPToolFailure("This tile is a Task owner; its terminal is shown in the Task view.")
          }
          guard terminalRuntime.isRunning(id) else {
            throw MCPToolFailure("The tile has no running session. Start it with mosaic_start_terminal first.")
          }
        }
      }
      store.send(.agent(.popOutTile(id: id, poppedOut: poppedOut, alwaysOnTop: alwaysOnTop)))
      let entry = store.state.poppedOutTiles[id]
      return .object([
        "tile_id": .string(id.rawValue.uuidString),
        "popped_out": .bool(entry != nil),
        "always_on_top": .bool(entry?.isAlwaysOnTop ?? false),
      ])
    }
  }

  private func setTileShortcutTool() -> MCPTool {
    MCPTool(
      name: "mosaic_set_tile_shortcut",
      description: """
        Give a tile a ⌘-digit camera shortcut, or remove it by omitting digit. \
        A digit names one tile per room, so assigning one another tile holds \
        moves it. Prefer asking the user before rebinding their keys.
        """,
      inputSchema: objectSchema(
        properties: [
          "tile_id": stringProperty("Id of a tile on the loaded canvas, from mosaic_read_canvas."),
          "digit": integerProperty(
            "Digit 1–9 for the ⌘ chord; omit to remove this tile's shortcut.",
            minimum: CanvasNode.shortcutDigits.lowerBound,
            maximum: CanvasNode.shortcutDigits.upperBound
          ),
        ],
        required: ["tile_id"]
      )
    ) { @MainActor [store] arguments in
      let id = CanvasNodeID(rawValue: try parseUUID(arguments["tile_id"], field: "tile_id"))
      var digit: Int?
      if let raw = arguments["digit"], raw != .null {
        guard let number = raw.numberValue, let parsed = Int(exactly: number),
          CanvasNode.shortcutDigits.contains(parsed)
        else {
          throw MCPToolFailure(
            "digit must be an integer \(CanvasNode.shortcutDigits.lowerBound)–"
              + "\(CanvasNode.shortcutDigits.upperBound), or omitted to remove the shortcut."
          )
        }
        digit = parsed
      }
      guard store.state.canvas.nodes[id: id] != nil else {
        throw MCPToolFailure("No tile with id \(id.rawValue.uuidString) on the loaded canvas.")
      }
      // Named before the command runs, while the previous holder still has it.
      let replaced = digit.flatMap { assigned in
        store.state.canvas.nodes.first { $0.shortcutDigit == assigned && $0.id != id }
      }
      store.send(.agent(.setTileShortcut(id: id, digit: digit)))
      return .object([
        "tile_id": .string(id.rawValue.uuidString),
        "shortcut_digit": digit.map { .number(Double($0)) } ?? .null,
        "replaced_tile_id": replaced.map { .string($0.id.rawValue.uuidString) } ?? .null,
      ])
    }
  }

  private func setTileStatusTool() -> MCPTool {
    MCPTool(
      name: "mosaic_set_tile_status",
      description: """
        Report this process tile's work status to the attention layer. \
        waiting / succeeded / failed are self-reports; clear returns the \
        tile to quiet. Only terminal and agent tiles have a status. The \
        report is runtime-only and does not survive a restart.
        """,
      inputSchema: objectSchema(
        properties: [
          "tile_id": stringProperty(
            "Id of a terminal or agent tile on the loaded canvas, from mosaic_read_canvas."
          ),
          "status": enumProperty(
            "waiting, succeeded, failed, or clear.",
            values: TileAttentionReport.allCases.map(\.rawValue)
          ),
          "note": stringProperty(
            "Optional one-line summary shown on the tile tag. Omit to keep the default copy."
          ),
        ],
        required: ["tile_id", "status"]
      )
    ) { @MainActor [store, attention] arguments in
      let id = CanvasNodeID(rawValue: try parseUUID(arguments["tile_id"], field: "tile_id"))
      _ = try requireTerminalNode(id: id, store: store)
      let raw = try requireNonEmpty(arguments["status"], field: "status")
      guard let report = TileAttentionReport(rawValue: raw) else {
        throw MCPToolFailure(
          "status must be one of \(TileAttentionReport.allCases.map(\.rawValue).joined(separator: ", "))."
        )
      }
      let note = arguments["note"]?.stringValue
      attention.report(report, for: id, note: note)
      let record = attention.record(for: id)
      return .object([
        "tile_id": .string(id.rawValue.uuidString),
        "status": .string((record?.status ?? .quiet).rawValue),
        "status_note": record?.note.map(JSONValue.string) ?? .null,
      ])
    }
  }

  // MARK: Presentation

  private func presentTool() -> MCPTool {
    MCPTool(
      name: "mosaic_present",
      description: """
        Fill the window with one tile, or return to the canvas by passing \
        neither. A tile in its own window (mosaic_pop_out_tile) has its \
        window raised instead, reported as mode "window". Fullscreen is a way of looking at a tile — no geometry \
        changes, so returning is exact. workspace_id is compatibility only: \
        it focuses the hub the way mosaic_focus_workspace does, and does \
        not project a workspace fullscreen. Prefer mosaic_focus_workspace \
        for that.
        """,
      inputSchema: objectSchema(
        properties: [
          "tile_id": stringProperty("Tile to present fullscreen."),
          "workspace_id": stringProperty(
            "Deprecated: focuses this workspace instead of filling the window."
          ),
        ],
        required: []
      )
    ) { @MainActor [store] arguments in
      let tileRaw = arguments["tile_id"]?.stringValue
      let workspaceRaw = arguments["workspace_id"]?.stringValue
      guard tileRaw == nil || workspaceRaw == nil else {
        throw MCPToolFailure("Pass tile_id or workspace_id, not both.")
      }

      if tileRaw != nil {
        let id = CanvasNodeID(rawValue: try parseUUID(arguments["tile_id"], field: "tile_id"))
        guard store.state.canvas.nodes[id: id] != nil else {
          throw MCPToolFailure("No tile with id \(id.rawValue.uuidString) on the loaded canvas.")
        }
        let inWindow = store.state.poppedOutTiles[id] != nil
        store.send(.agent(.present(.tile(id))))
        return .object([
          "mode": .string(inWindow ? "window" : "tile"),
          "maximized_tile_id": store.state.canvas.maximizedNodeID
            .map { .string($0.rawValue.uuidString) } ?? .null,
          "maximized_workspace_id": .null,
        ])
      }

      if workspaceRaw != nil {
        let id = try parseUUID(arguments["workspace_id"], field: "workspace_id")
        guard store.state.canvas.workspaces.contains(where: { $0.id == id }) else {
          throw MCPToolFailure(
            "Workspace \(id.uuidString) is not placed on the loaded canvas. Call mosaic_overview."
          )
        }
        store.send(.agent(.focusWorkspace(workspaceID: id)))
        return .object([
          "mode": .string("harness"),
          "workspace_id": .string(id.uuidString),
          "maximized_tile_id": .null,
          "maximized_workspace_id": .null,
        ])
      }

      store.send(.agent(.present(nil)))
      return .object([
        "mode": .string("canvas"),
        "maximized_tile_id": .null,
        "maximized_workspace_id": .null,
      ])
    }
  }

  private func selectTilesTool() -> MCPTool {
    MCPTool(
      name: "mosaic_select_tiles",
      description: """
        Set the canvas selection — selected tiles carry an accent border. Pass \
        an empty list to clear it. Use it to point at what you are talking \
        about without moving anything.
        """,
      inputSchema: objectSchema(
        properties: [
          "tile_ids": arrayProperty(
            "Tiles to select; empty clears the selection.",
            items: stringProperty("Tile id.")
          )
        ],
        required: ["tile_ids"]
      )
    ) { @MainActor [store] arguments in
      guard let raw = arguments["tile_ids"]?.arrayValue else {
        throw MCPToolFailure("Missing required argument: tile_ids (an array of tile ids).")
      }
      var ids: Set<CanvasNodeID> = []
      for value in raw {
        let id = CanvasNodeID(rawValue: try parseUUID(value, field: "tile_ids"))
        guard store.state.canvas.nodes[id: id] != nil else {
          throw MCPToolFailure("No tile with id \(id.rawValue.uuidString) on the loaded canvas.")
        }
        ids.insert(id)
      }
      store.send(.agent(.selectTiles(ids: ids)))
      return .object(["selected_tile_count": .number(Double(ids.count))])
    }
  }

  private func setCameraTool() -> MCPTool {
    MCPTool(
      name: "mosaic_set_camera",
      description: """
        Pan and zoom the canvas directly. Prefer mosaic_focus_tile or \
        mosaic_focus_workspace when you are showing the user something — they \
        frame it for you. Omitted fields keep their current value. Pass \
        settled=false for high-frequency motion (interpolation frames); those \
        update the live viewport without writing the room's saved camera.
        """,
      inputSchema: objectSchema(
        properties: [
          "center_x": numberProperty("World x the viewport centers on."),
          "center_y": numberProperty("World y the viewport centers on."),
          "zoom": numberProperty(
            "Zoom factor, clamped to \(CanvasViewport.minimumZoom)–\(CanvasViewport.maximumZoom)."
          ),
          "settled": booleanProperty(
            "When true (default), persist the viewport as the room's saved camera. "
              + "When false, update the live view only — for animation frames."
          ),
        ],
        required: []
      )
    ) { @MainActor [store] arguments in
      let current = store.state.canvas.viewport
      guard
        arguments["center_x"] != nil || arguments["center_y"] != nil || arguments["zoom"] != nil
      else {
        throw MCPToolFailure("Nothing to change: pass center_x, center_y and/or zoom.")
      }
      let viewport = CanvasViewport(
        center: CanvasPoint(
          x: arguments["center_x"]?.numberValue ?? current.center.x,
          y: arguments["center_y"]?.numberValue ?? current.center.y
        ),
        zoom: arguments["zoom"]?.numberValue ?? current.zoom
      )
      let settled = arguments["settled"]?.boolValue ?? true
      store.send(.agent(.setCamera(viewport: viewport, settled: settled)))
      let applied = store.state.canvas.viewport
      return .object([
        "center_x": .number(applied.center.x),
        "center_y": .number(applied.center.y),
        "zoom": .number(applied.zoom),
        "settled": .bool(settled),
      ])
    }
  }

  private func setBackgroundStyleTool() -> MCPTool {
    MCPTool(
      name: "mosaic_set_background_style",
      description: "Set the loaded room's canvas floor (grid, dots, blank).",
      inputSchema: objectSchema(
        properties: [
          "style": enumProperty(
            "Canvas background.",
            values: CanvasBackgroundStyle.allCases.map(\.rawValue)
          )
        ],
        required: ["style"]
      )
    ) { @MainActor [store] arguments in
      let style = try parseCase(
        CanvasBackgroundStyle.self,
        try requireArgument(arguments["style"], field: "style"),
        field: "style"
      )
      store.send(.agent(.setBackgroundStyle(style)))
      return .object(["style": .string(store.state.canvas.backgroundStyle.rawValue)])
    }
  }

  private func lockTool() -> MCPTool {
    MCPTool(
      name: "mosaic_lock",
      description:
        "Lock Mosaic. Digital rain covers the windows until the user unlocks with Touch ID or password. There is no unlock tool.",
      inputSchema: objectSchema(properties: [:], required: [])
    ) { @MainActor [store] _ in
      MosaicLockFlag.isLocked = true
      store.send(.agent(.lock))
      return .object(["locked": .bool(true)])
    }
  }

  private func undoTool() -> MCPTool {
    MCPTool(
      name: "mosaic_undo",
      description: """
        Step the loaded room's canvas back over the last edit — yours or the \
        user's; it is one shared history, the same one ⌘Z walks.
        """,
      inputSchema: objectSchema(properties: [:], required: [])
    ) { @MainActor [weak self, store] _ in
      guard !store.state.undoStack.isEmpty else {
        throw MCPToolFailure("Nothing to undo in this room.")
      }
      if let perform = self?.performCanvasUndoRedo {
        perform(.undoRequested)
      } else {
        store.send(.agent(.undo))
      }
      return .object([
        "can_undo": .bool(!store.state.undoStack.isEmpty),
        "can_redo": .bool(!store.state.redoStack.isEmpty),
      ])
    }
  }

  private func redoTool() -> MCPTool {
    MCPTool(
      name: "mosaic_redo",
      description: "Step forward again over an undone edit.",
      inputSchema: objectSchema(properties: [:], required: [])
    ) { @MainActor [weak self, store] _ in
      guard !store.state.redoStack.isEmpty else {
        throw MCPToolFailure("Nothing to redo in this room.")
      }
      if let perform = self?.performCanvasUndoRedo {
        perform(.redoRequested)
      } else {
        store.send(.agent(.redo))
      }
      return .object([
        "can_undo": .bool(!store.state.undoStack.isEmpty),
        "can_redo": .bool(!store.state.redoStack.isEmpty),
      ])
    }
  }

  private func startPiTaskTool() -> MCPTool {
    MCPTool(
      name: "mosaic_start_task",
      description: "Start a new Pi Task conversation from a source terminal or agent tile. Pi receives the goal and writes a plan for explicit review. Uses installed Pi and Plannotator and existing Pi model authorization; can read and edit the project. Never replaces the source session or installs dependencies.",
      inputSchema: objectSchema(properties: [
        "source_tile_id": stringProperty("Source terminal or agent tile on the loaded canvas."),
        "title": stringProperty("Task title."), "goal": stringProperty("Goal and constraints."),
        "working_directory": stringProperty("Existing absolute project folder."),
      ], required: ["source_tile_id", "title", "goal", "working_directory"])
    ) { @MainActor [weak self] arguments in
      guard let start = self?.startPiTask,
        let title = arguments["title"]?.stringValue,
        let goal = arguments["goal"]?.stringValue,
        let directory = arguments["working_directory"]?.stringValue
      else { throw MCPToolFailure("Pi Task creation is unavailable.") }
      let source = CanvasNodeID(rawValue: try parseUUID(arguments["source_tile_id"], field: "source_tile_id"))
      let id = try await start(source, title, goal, directory)
      return .object(["task_id": .string(id.uuidString)])
    }
  }

  private func reconnectPiTaskTool() -> MCPTool {
    MCPTool(
      name: "mosaic_reconnect_task",
      description: "Explicitly reconnect a disconnected Pi Task using its exact saved session file and UUID. Refuses while its owner is running or if its transcript is missing; never creates a replacement conversation.",
      inputSchema: objectSchema(properties: ["task_id": stringProperty("Mosaic Task id.")], required: ["task_id"])
    ) { @MainActor [weak self] arguments in
      guard let reconnect = self?.reconnectPiTask else { throw MCPToolFailure("Task recovery is unavailable.") }
      try reconnect(parseUUID(arguments["task_id"], field: "task_id"))
      return .object(["started": .bool(true), "identity_confirmation_pending": .bool(true)])
    }
  }

  private func confirmTaskSessionTool() -> MCPTool {
    MCPTool(
      name: "mosaic_task_session_ready",
      description: "Acknowledge the exact Pi session for a Mosaic-owned Task launch. Requires the private runtime grant; never discovers or replaces a conversation.",
      inputSchema: objectSchema(properties: [
        "task_id": stringProperty("Mosaic Task id."), "capability": stringProperty("Private launch grant."),
        "session_id": stringProperty("Actual Pi session UUID."),
        "session_file": stringProperty("Exact absolute Pi session file."),
        "working_directory": stringProperty("Actual Pi working directory."),
        "durable": booleanProperty("True only after the session header exists on disk."),
      ], required: ["task_id", "capability", "session_id", "session_file", "working_directory", "durable"])
    ) { @MainActor [weak self] arguments in
      guard let confirm = self?.confirmTaskSession,
        let capability = arguments["capability"]?.stringValue,
        let file = arguments["session_file"]?.stringValue,
        let directory = arguments["working_directory"]?.stringValue,
        let durable = arguments["durable"]?.boolValue
      else { throw MCPToolFailure("The Task session cannot be confirmed.") }
      let taskID = try parseUUID(arguments["task_id"], field: "task_id")
      let sessionID = try parseUUID(arguments["session_id"], field: "session_id")
      try await confirm(taskID, capability, sessionID, file, directory, durable)
      return .object(["confirmed": .bool(true)])
    }
  }

  private func prepareTaskReviewTool() -> MCPTool {
    MCPTool(
      name: "mosaic_prepare_task_review",
      description: "Prepare one Plannotator review launch for an existing Mosaic Task. Returns per-launch environment for a new process; it does not start a review, type into a terminal, or alter a running agent.",
      inputSchema: objectSchema(
        properties: [
          "task_id": stringProperty("Stable Mosaic Task id."),
          "session_capability": stringProperty("Runtime grant held by the connected Task session."),
        ], required: ["task_id"]
      )
    ) { @MainActor [weak self] arguments in
      guard let self, let prepare = self.prepareTaskReview else {
        throw MCPToolFailure("Task review routing is unavailable.")
      }
      let taskID = try parseUUID(arguments["task_id"], field: "task_id")
      let launch = try await prepare(taskID, arguments["session_capability"]?.stringValue)
      return .object([
        "review_id": .string(launch.id.uuidString),
        "environment": .object(launch.environment.mapValues(JSONValue.string)),
      ])
    }
  }

  private func openExplanationTool() -> MCPTool {
    MCPTool(
      name: "mosaic_open_explanation",
      description: "Freeze git diff HEAD for a Mosaic Task and open an inferred flowchart beside its session. Requires the launch capability. Returns when the page is open. The chart JSON cites paths and line ranges; Mosaic reads those lines itself.",
      inputSchema: objectSchema(properties: [
        "task_id": stringProperty("Mosaic Task id."),
        "session_capability": stringProperty("Runtime grant held by the connected Task session."),
        "chart": stringProperty("Flowchart JSON: title, summary, and views of steps."),
      ], required: ["task_id", "session_capability", "chart"])
    ) { @MainActor [weak self] arguments in
      guard let self, let open = self.openExplanation else {
        throw MCPToolFailure("Explanation pages are unavailable.")
      }
      guard let capability = arguments["session_capability"]?.stringValue, !capability.isEmpty,
        let chart = arguments["chart"]?.stringValue, !chart.isEmpty
      else { throw MCPToolFailure("A flowchart and the Task session grant are required.") }
      let taskID = try parseUUID(arguments["task_id"], field: "task_id")
      do {
        let opened = try await open(taskID, capability, chart)
        return .object([
          "tile_id": .string(opened.tileID.rawValue.uuidString),
          "url": .string(opened.url),
        ])
      } catch let failure as MCPToolFailure {
        throw failure
      } catch {
        throw MCPToolFailure(
          (error as? LocalizedError)?.errorDescription ?? "The explanation page could not be opened.")
      }
    }
  }

  private func openTaskReviewTool() -> MCPTool {
    MCPTool(
      name: TaskReviewRoute.toolName,
      description: "Receive a localhost Plannotator page from a prepared Mosaic Task review launch. Runtime URL only; never changes a web homepage or the current camera. Requires the launch capability.",
      inputSchema: objectSchema(
        properties: [
          "review_id": stringProperty("Id returned by mosaic_prepare_task_review."),
          "capability": stringProperty("Runtime launch capability."),
          "url": stringProperty("Exact local Plannotator URL."),
        ], required: ["review_id", "capability", "url"]
      )
    ) { @MainActor [weak self] arguments in
      guard let self, let open = self.openTaskReview else {
        throw MCPToolFailure("Task review routing is unavailable.")
      }
      let id = try parseUUID(arguments["review_id"], field: "review_id")
      guard let capability = arguments["capability"]?.stringValue,
        let rawURL = arguments["url"]?.stringValue,
        let url = PlannotatorReviewURL(rawURL)
      else { throw MCPToolFailure("A valid local review URL and capability are required.") }
      let tileID = try await open(id, capability, url)
      return .object(["tile_id": .string(tileID.rawValue.uuidString)])
    }
  }

  private func taskReviewDeliveredTool() -> MCPTool {
    MCPTool(
      name: TaskReviewReceipt.handoffToolName,
      description: "Confirm a prepared Task review result persisted in its exact bound Pi session. Requires both private grants and the durable receipt entry. Never approves a plan or changes another review.",
      inputSchema: objectSchema(properties: [
        "task_id": stringProperty("Mosaic Task id."),
        "review_id": stringProperty("Exact prepared review id."),
        "session_capability": stringProperty("Private session launch grant."),
        "review_capability": stringProperty("Private review launch grant."),
        "session_id": stringProperty("Exact Pi session UUID."),
        "session_file": stringProperty("Exact absolute session file."),
        "working_directory": stringProperty("Bound project directory."),
        "receipt_entry_id": stringProperty("Persisted custom-message entry id."),
      ], required: [
        "task_id", "review_id", "session_capability", "review_capability",
        "session_id", "session_file", "working_directory", "receipt_entry_id",
      ])
    ) { @MainActor [weak self] arguments in
      guard let complete = self?.completeTaskReview,
        let sessionCapability = arguments["session_capability"]?.stringValue,
        let reviewCapability = arguments["review_capability"]?.stringValue,
        let file = arguments["session_file"]?.stringValue,
        let directory = arguments["working_directory"]?.stringValue,
        let entryID = arguments["receipt_entry_id"]?.stringValue, !entryID.isEmpty
      else { throw MCPToolFailure("The Task review delivery cannot be confirmed.") }
      let handoff = TaskReviewHandoff(
        taskID: try parseUUID(arguments["task_id"], field: "task_id"),
        reviewID: try parseUUID(arguments["review_id"], field: "review_id"),
        sessionID: try parseUUID(arguments["session_id"], field: "session_id"),
        sessionFile: file, workingDirectory: directory, receiptEntryID: entryID
      )
      try await complete(handoff, sessionCapability, reviewCapability)
      return .object(["confirmed": .bool(true)])
    }
  }

  private func bindCodexTaskTool() -> MCPTool {
    MCPTool(
      name: "mosaic_provider_task_bind",
      description: "Confirm the exact session id reported by the agent process Mosaic launched for a Task. Requires the private launch grant. Never discovers a conversation by folder or recency; a different id for the same launch is refused.",
      inputSchema: objectSchema(properties: [
        "task_id": stringProperty("Mosaic Task id."), "capability": stringProperty("Private launch grant."),
        "session_id": stringProperty("Session id: the Codex thread id from the tool call metadata, or the launch's own id for Grok, Claude and a generic CLI."),
        "config_dir": stringProperty("Optional absolute Claude config directory the launched Claude uses."),
        "bridge_pid": integerProperty("Kiro only, instead of session_id: the bridge's own process id. Mosaic matches its ancestors to Kiro's session lock.", minimum: 2, maximum: Int(Int32.max)),
      ], required: ["task_id", "capability"])
    ) { @MainActor [weak self] arguments in
      if let pid = arguments["bridge_pid"]?.numberValue, arguments["session_id"] == nil {
        guard let bindKiro = self?.bindKiroTask, let capability = arguments["capability"]?.stringValue,
          let bridgePid = Int32(exactly: pid), bridgePid > 1
        else { throw MCPToolFailure("The Task session cannot be confirmed.") }
        let bound = try await bindKiro(try parseUUID(arguments["task_id"], field: "task_id"), capability, bridgePid)
        return .object(["confirmed": .bool(true), "session_file": .string(bound.file),
          "session_id": .string(bound.sessionID.uuidString.lowercased())])
      }
      guard let bind = self?.bindCodexTask, let capability = arguments["capability"]?.stringValue else {
        throw MCPToolFailure("The Task session cannot be confirmed.")
      }
      let file = try await bind(
        try parseUUID(arguments["task_id"], field: "task_id"), capability,
        try parseUUID(arguments["session_id"], field: "session_id"), arguments["config_dir"]?.stringValue)
      return .object(["confirmed": .bool(true), "session_file": .string(file)])
    }
  }

  private func codexReviewDeliveredTool() -> MCPTool {
    MCPTool(
      name: "mosaic_provider_review_delivered",
      description: "Record that a blocking Plannotator review for a bound Task returned its decision. Mosaic re-reads the reviewed file and checks its SHA-256 against the reported one. Requires both private grants. Never approves anything itself.",
      inputSchema: objectSchema(properties: [
        "task_id": stringProperty("Mosaic Task id."), "review_id": stringProperty("Exact prepared review id."),
        "session_capability": stringProperty("Private session launch grant."),
        "review_capability": stringProperty("Private review launch grant."),
        "session_id": stringProperty("Exact session UUID."),
        "session_file": stringProperty("Exact absolute rollout file."),
        "working_directory": stringProperty("Bound project directory."),
        "plan_path": stringProperty("Exact reviewed Markdown file."),
        "sha256": stringProperty("SHA-256 of the exact reviewed bytes."),
        "decision": stringProperty("approved or changes_requested."),
        "feedback": stringProperty("Reviewer feedback; empty on approval."),
      ], required: [
        "task_id", "review_id", "session_capability", "review_capability", "session_id",
        "session_file", "working_directory", "plan_path", "sha256", "decision",
      ])
    ) { @MainActor [weak self] arguments in
      guard let complete = self?.completeCodexReview,
        let sessionCapability = arguments["session_capability"]?.stringValue,
        let reviewCapability = arguments["review_capability"]?.stringValue,
        let file = arguments["session_file"]?.stringValue,
        let directory = arguments["working_directory"]?.stringValue,
        let path = arguments["plan_path"]?.stringValue, let sha = arguments["sha256"]?.stringValue,
        let raw = arguments["decision"]?.stringValue,
        let decision = ["approved": TaskReviewDecision.approved, "changes_requested": .changesRequested][raw]
      else { throw MCPToolFailure("The review delivery cannot be confirmed.") }
      let handoff = TaskReviewHandoff(
        taskID: try parseUUID(arguments["task_id"], field: "task_id"),
        reviewID: try parseUUID(arguments["review_id"], field: "review_id"),
        sessionID: try parseUUID(arguments["session_id"], field: "session_id"),
        sessionFile: file, workingDirectory: directory, receiptEntryID: "sha256:" + sha
      )
      try await complete(
        CodexReviewDelivery(handoff: handoff, decision: decision, planPath: path, sha256: sha,
          feedback: arguments["feedback"]?.stringValue ?? ""),
        sessionCapability, reviewCapability)
      return .object(["confirmed": .bool(true)])
    }
  }

  private func codexReviewUnavailableTool() -> MCPTool {
    MCPTool(
      name: "mosaic_provider_review_unavailable",
      description: "Record that a blocking Plannotator review for a bound Task ended without a decision (Esc, cancelled, or Plannotator exited). The review tile stays and shows that the review ended; the binding is kept and nothing is approved. Requires both private grants.",
      inputSchema: objectSchema(properties: [
        "task_id": stringProperty("Mosaic Task id."), "review_id": stringProperty("Exact prepared review id."),
        "session_capability": stringProperty("Private session launch grant."),
        "review_capability": stringProperty("Private review launch grant."),
      ], required: ["task_id", "review_id", "session_capability", "review_capability"])
    ) { @MainActor [weak self] arguments in
      guard let abandon = self?.abandonCodexReview,
        let sessionCapability = arguments["session_capability"]?.stringValue,
        let reviewCapability = arguments["review_capability"]?.stringValue
      else { throw MCPToolFailure("The review state cannot be confirmed.") }
      try await abandon(
        try parseUUID(arguments["task_id"], field: "task_id"),
        try parseUUID(arguments["review_id"], field: "review_id"), sessionCapability, reviewCapability)
      return .object(["confirmed": .bool(true)])
    }
  }

  // MARK: Terminal runtime

  private func startTerminalTool() -> MCPTool {
    MCPTool(
      name: "mosaic_start_terminal",
      description: """
        Start or reuse the shell for an existing terminal or agent tile. \
        Idempotent: a second call reuses the running session. An agent tile's \
        fresh shell is entered into its CLI (resuming the bound conversation \
        when the CLI still has it); reusing a running one types nothing. With \
        focus=true (default) the tile is selected and framed the same way \
        mosaic_focus_tile would. ready_for_input means a session exists and \
        its process is running — it is NOT prompt detection. Working directory \
        resolves workspace folder → room folder → the store default.
        """,
      inputSchema: objectSchema(
        properties: [
          "tile_id": stringProperty("Id of a terminal or agent tile on the loaded canvas."),
          "focus": booleanProperty(
            "Select and frame the tile after starting. Defaults to true."
          ),
        ],
        required: ["tile_id"]
      )
    ) { @MainActor [store, terminalRuntime] arguments in
      let id = CanvasNodeID(rawValue: try parseUUID(arguments["tile_id"], field: "tile_id"))
      let node = try requireTerminalNode(id: id, store: store)
      let focus = arguments["focus"]?.boolValue ?? true
      if node.agentConfiguration?.requiresExplicitResume == true, !terminalRuntime.isRunning(id) {
        throw MCPToolFailure("Task session is disconnected. Automatic resume is disabled; reconnect the exact conversation first.")
      }

      let directory = workingDirectory(for: node, store: store)
      let bound = Set(
        store.state.canvas.nodes.compactMap { other -> UUID? in
          guard other.id != id else { return nil }
          return other.agentConfiguration?.sessionID
        }
      )
      let plan = AgentLaunch.plan(
        node: node,
        workingDirectory: directory,
        boundSessionIDs: bound
      )
      if let plan, plan.content != node.content {
        store.send(.canvas(.nodeContentChanged(id, plan.content)))
      }
      let result = terminalRuntime.start(id, directory, plan?.command)

      var focusMode: String? = nil
      if focus {
        focusMode = store.state.canvas.isPresentingMaximize ? "maximized" : "camera"
        store.send(.agent(.focusTile(id: id)))
      }

      return .object([
        "tile_id": .string(id.rawValue.uuidString),
        "started": .bool(result.started),
        "reused": .bool(result.reused),
        "is_running": .bool(result.isRunning),
        "ready_for_input": .bool(result.isRunning),
        "working_directory": result.workingDirectory.map(JSONValue.string) ?? .null,
        "focus_mode": focusMode.map(JSONValue.string) ?? .null,
        "agent": (plan?.tool ?? node.agentTool).map { .string($0.rawValue) } ?? .null,
        "session_id": (plan?.sessionID ?? node.agentSessionID).map { .string($0.uuidString) }
          ?? .null,
        "resumed": .bool(plan?.isResuming ?? false),
      ])
    }
  }

  private func sendTerminalInputTool() -> MCPTool {
    MCPTool(
      name: "mosaic_send_terminal_input",
      description: """
        Send UTF-8 text to a running terminal session. With submit=true a \
        carriage return is appended so the shell treats the line as entered. \
        Single input is capped at 16 KiB. The response never echoes the input \
        content — only the sent byte count.
        """,
      inputSchema: objectSchema(
        properties: [
          "tile_id": stringProperty("Id of a terminal tile with a running session."),
          "text": stringProperty("UTF-8 text to send (not logged back in the response)."),
          "submit": booleanProperty(
            "Append a CR after the text so the shell runs the line. Defaults to false."
          ),
        ],
        required: ["tile_id", "text"]
      )
    ) { @MainActor [store, terminalRuntime] arguments in
      let id = CanvasNodeID(rawValue: try parseUUID(arguments["tile_id"], field: "tile_id"))
      _ = try requireTerminalNode(id: id, store: store)
      guard let text = arguments["text"]?.stringValue else {
        throw MCPToolFailure("Missing required argument: text")
      }
      let submit = arguments["submit"]?.boolValue ?? false

      do {
        let result = try terminalRuntime.send(id, text, submit)
        return .object([
          "tile_id": .string(id.rawValue.uuidString),
          "byte_count": .number(Double(result.byteCount)),
          "submitted": .bool(result.submitted),
        ])
      } catch let error as TerminalSessionStore.RuntimeError {
        throw terminalRuntimeFailure(error)
      }
    }
  }

  private func readTerminalTool() -> MCPTool {
    MCPTool(
      name: "mosaic_read_terminal",
      description: """
        Read the visible active screen of a terminal session as a bounded UTF-8 \
        tail (default 16 KiB, hard max 64 KiB). With wait_for, polls until the \
        marker appears or timeout_ms elapses (max 10 s). ready_for_input is not \
        reported here — use mosaic_start_terminal. This is screen text, not a \
        streaming PTY log.
        """,
      inputSchema: objectSchema(
        properties: [
          "tile_id": stringProperty("Id of a terminal tile with a session."),
          "max_bytes": integerProperty(
            "Maximum UTF-8 bytes of the screen tail to return (1…65536). Defaults to 16384.",
            minimum: 1,
            maximum: TerminalSessionStore.maxReadBytes
          ),
          "wait_for": stringProperty(
            "Optional marker to wait for in the visible screen before returning."
          ),
          "timeout_ms": integerProperty(
            "How long to wait for wait_for, in milliseconds (1…10000). Defaults to 3000.",
            minimum: 1,
            maximum: 10_000
          ),
        ],
        required: ["tile_id"]
      )
    ) { @MainActor [store, terminalRuntime] arguments in
      let id = CanvasNodeID(rawValue: try parseUUID(arguments["tile_id"], field: "tile_id"))
      _ = try requireTerminalNode(id: id, store: store)

      let maxBytes = try parseStrictInteger(
        arguments["max_bytes"],
        field: "max_bytes",
        default: TerminalSessionStore.defaultReadBytes,
        range: 1...TerminalSessionStore.maxReadBytes
      )
      let waitFor = arguments["wait_for"]?.stringValue
      let timeoutMs = try parseStrictInteger(
        arguments["timeout_ms"],
        field: "timeout_ms",
        default: 3_000,
        range: 1...10_000
      )

      do {
        if let marker = waitFor, !marker.isEmpty {
          let deadline = ContinuousClock.now + .milliseconds(timeoutMs)
          var last = try terminalRuntime.read(id, maxBytes)
          var matched = last.text.contains(marker)
          while !matched, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(40))
            // Yield so MainActor PTY delivery can run between polls.
            await Task.yield()
            last = try terminalRuntime.read(id, maxBytes)
            matched = last.text.contains(marker)
          }
          return .object([
            "tile_id": .string(id.rawValue.uuidString),
            "text": .string(last.text),
            "is_running": .bool(last.isRunning),
            "truncated": .bool(last.truncated),
            "byte_count": .number(Double(last.byteCount)),
            "matched": .bool(matched),
          ])
        }

        let result = try terminalRuntime.read(id, maxBytes)
        return .object([
          "tile_id": .string(id.rawValue.uuidString),
          "text": .string(result.text),
          "is_running": .bool(result.isRunning),
          "truncated": .bool(result.truncated),
          "byte_count": .number(Double(result.byteCount)),
          "matched": .null,
        ])
      } catch let error as TerminalSessionStore.RuntimeError {
        throw terminalRuntimeFailure(error)
      }
    }
  }

  // MARK: Window runtime

  private func listWindowsTool() -> MCPTool {
    MCPTool(
      name: "mosaic_list_windows",
      description: """
        List the windows of other apps that a window-stream tile can show. \
        Window ids are valid for this login session only — bind one straight \
        away rather than storing it. Fails when macOS Screen Recording \
        permission has not been granted to Mosaic.
        """,
      inputSchema: objectSchema(properties: [:], required: [])
    ) { @MainActor [self] _ in
      let sources = try await listedWindowSources()
      return .object([
        "windows": .array(
          sources.map { source in
            .object([
              "window_id": .number(Double(source.id)),
              "app": .string(source.applicationName),
              "bundle_id": .string(source.bundleIdentifier),
              "title": .string(source.windowTitle),
              "width": .number(source.width),
              "height": .number(source.height),
            ])
          }
        )
      ])
    }
  }

  private func bindWindowTool() -> MCPTool {
    MCPTool(
      name: "mosaic_bind_window",
      description: """
        Point a windowStream tile at one of the windows from \
        mosaic_list_windows and start showing it. Mosaic only gets the \
        window's picture — it cannot type or click into the other app. Use \
        mosaic_present or the tile itself to bring that app forward.
        """,
      inputSchema: objectSchema(
        properties: [
          "tile_id": stringProperty("Id of a windowStream tile, from mosaic_read_canvas."),
          // `CGWindowID` is a 32-bit unsigned handle; the schema says so
          // rather than leaving the agent to guess at the range.
          "window_id": integerProperty(
            "Window to show, from mosaic_list_windows.",
            minimum: 1,
            maximum: Int(UInt32.max)
          ),
        ],
        required: ["tile_id", "window_id"]
      )
    ) { @MainActor [self] arguments in
      let id = CanvasNodeID(rawValue: try parseUUID(arguments["tile_id"], field: "tile_id"))
      guard let node = store.state.canvas.nodes[id: id] else {
        throw MCPToolFailure("No tile with id \(id.rawValue.uuidString) on the loaded canvas.")
      }
      guard node.kind == .windowStream else {
        throw MCPToolFailure(
          "Tile \(id.rawValue.uuidString) is a \(node.kind.rawValue) tile; only a windowStream "
            + "tile can show a window."
        )
      }
      let source = try await resolveWindowSource(from: arguments)

      // Opening the stream and recording the binding are two halves, the same
      // way the picker does it: the window id is a runtime handle and never
      // enters the store.
      windowRuntime.bind(id, source)
      store.send(.windowPickerSubmitted(nodeID: id, binding: source.binding))
      return .object([
        "tile_id": .string(id.rawValue.uuidString),
        "app": .string(source.applicationName),
        "bundle_id": .string(source.bundleIdentifier),
        "window_title": .string(source.windowTitle),
        "status": .string(windowRuntime.status(id).agentDescription),
      ])
    }
  }

  private func focusWindowSourceTool() -> MCPTool {
    MCPTool(
      name: "mosaic_focus_window_source",
      description: """
        Bring the app whose window a windowStream tile is showing to the front \
        — the tile's own leading title-bar button, and what clicking its \
        picture does. This is how an agent hands the user over to the real \
        app, since the tile itself cannot be typed or clicked into. Note that \
        it takes macOS focus away from Mosaic.
        """,
      inputSchema: objectSchema(
        properties: [
          "tile_id": stringProperty("Id of a windowStream tile, from mosaic_read_canvas.")
        ],
        required: ["tile_id"]
      )
    ) { @MainActor [store, windowRuntime] arguments in
      let id = CanvasNodeID(rawValue: try parseUUID(arguments["tile_id"], field: "tile_id"))
      guard let node = store.state.canvas.nodes[id: id] else {
        throw MCPToolFailure("No tile with id \(id.rawValue.uuidString) on the loaded canvas.")
      }
      guard node.kind == .windowStream else {
        throw MCPToolFailure(
          "Tile \(id.rawValue.uuidString) is a \(node.kind.rawValue) tile; it shows no window."
        )
      }
      guard windowRuntime.focusSource(id) else {
        throw MCPToolFailure(
          "Nothing to bring forward: this tile has no window open. Call mosaic_read_canvas for "
            + "its status, and mosaic_bind_window to point it at a window."
        )
      }
      return .object([
        "tile_id": .string(id.rawValue.uuidString),
        "app": .string(WindowStreamBinding(content: node.content)?.applicationName ?? ""),
      ])
    }
  }

  private func unbindWindowTool() -> MCPTool {
    MCPTool(
      name: "mosaic_unbind_window",
      description: """
        Stop showing a window in a windowStream tile. The tile stays on the \
        canvas and offers its window picker again.
        """,
      inputSchema: objectSchema(
        properties: [
          "tile_id": stringProperty("Id of a windowStream tile, from mosaic_read_canvas.")
        ],
        required: ["tile_id"]
      )
    ) { @MainActor [store, windowRuntime] arguments in
      let id = CanvasNodeID(rawValue: try parseUUID(arguments["tile_id"], field: "tile_id"))
      guard let node = store.state.canvas.nodes[id: id] else {
        throw MCPToolFailure("No tile with id \(id.rawValue.uuidString) on the loaded canvas.")
      }
      guard node.kind == .windowStream else {
        throw MCPToolFailure(
          "Tile \(id.rawValue.uuidString) is a \(node.kind.rawValue) tile; it shows no window."
        )
      }
      windowRuntime.unbind(id)
      store.send(.windowStreamUnbound(id))
      return .object([
        "tile_id": .string(id.rawValue.uuidString),
        "status": .string(windowRuntime.status(id).agentDescription),
      ])
    }
  }

  private func setWebAddressTool() -> MCPTool {
    MCPTool(
      name: "mosaic_set_web_address",
      description: """
        Point a web tile at a page. This rewrites the tile's homepage — the \
        address it opens on — the way mosaic_bind_window points a \
        windowStream tile at a window. Following a link on the page does not \
        change it; this call does.
        """,
      inputSchema: objectSchema(
        properties: [
          "tile_id": stringProperty("Id of a web tile, from mosaic_read_canvas."),
          "url": stringProperty("Homepage. https is assumed when the scheme is omitted."),
        ],
        required: ["tile_id", "url"]
      )
    ) { @MainActor [store] arguments in
      let id = CanvasNodeID(rawValue: try parseUUID(arguments["tile_id"], field: "tile_id"))
      guard let node = store.state.canvas.nodes[id: id] else {
        throw MCPToolFailure("No tile with id \(id.rawValue.uuidString) on the loaded canvas.")
      }
      guard node.kind == .web else {
        throw MCPToolFailure(
          "Tile \(id.rawValue.uuidString) is a \(node.kind.rawValue) tile; only a web "
            + "tile has a homepage."
        )
      }
      guard node.taskReview == nil else {
        throw MCPToolFailure("A task review has a runtime page, not an editable homepage.")
      }
      let address = try parseWebAddress(arguments["url"])
      store.send(.webAddressSubmitted(nodeID: id, address: address))
      return .object([
        "tile_id": .string(id.rawValue.uuidString),
        "homepage": .string(address.contentValue),
        "host": .string(address.displayName),
      ])
    }
  }

  private func listedWindowSources() async throws -> [WindowStreamSource] {
    do {
      return try await windowRuntime.listSources()
    } catch {
      throw MCPToolFailure(
        """
        Could not list windows. Mosaic needs Screen Recording permission: \
        enable it under Privacy & Security → Screen Recording, then quit and \
        reopen Mosaic.
        """
      )
    }
  }

  private func resolveWindowSource(from arguments: JSONValue) async throws -> WindowStreamSource {
    let rawWindowID = try requireNumber(arguments["window_id"], field: "window_id")
    let windowID = UInt32(max(0, rawWindowID))
    let sources = try await listedWindowSources()
    guard let source = sources.first(where: { $0.id == windowID }) else {
      throw MCPToolFailure(
        "No open window with id \(windowID). Call mosaic_list_windows again — ids change as "
          + "windows open and close."
      )
    }
    return source
  }

  #if DEBUG
    private func demoCommandDragWorkspaceTool() -> MCPTool {
      MCPTool(
        name: "mosaic_demo_command_drag_workspace",
        description: """
          DEBUG/demo only: synthesize a visible Command-drag marquee through the \
          real canvas so the workspace editor opens for the sketched frame. Not \
          part of the normal 24-tool semantic contract.
          """,
        inputSchema: objectSchema(
          properties: [
            "x": numberProperty("World left edge of the marquee."),
            "y": numberProperty("World top edge of the marquee."),
            "width": numberProperty("World width of the marquee."),
            "height": numberProperty("World height of the marquee."),
            "duration": numberProperty(
              "Optional wall seconds for the visible drag (default ~0.9)."
            ),
            "drag_steps": integerProperty(
              "Optional interpolated drag events (default ~22).",
              minimum: 1,
              maximum: 60
            ),
          ],
          required: ["x", "y", "width", "height"]
        )
      ) { @MainActor [self] arguments in
        let x = try requireNumber(arguments["x"], field: "x")
        let y = try requireNumber(arguments["y"], field: "y")
        let width = try requireNumber(arguments["width"], field: "width")
        let height = try requireNumber(arguments["height"], field: "height")
        guard width > 0, height > 0 else {
          throw MCPToolFailure("width and height must be positive.")
        }
        let duration = max(0, arguments["duration"]?.numberValue ?? 0.9)
        let dragSteps = max(
          1,
          Int(arguments["drag_steps"]?.numberValue ?? 22)
        )
        let frame = CanvasRect(x: x, y: y, width: width, height: height)
        guard let driver = demoCommandDragWorkspace else {
          throw MCPToolFailure(
            "Demo marquee driver is unavailable. Command-drag a workspace on the canvas, or run inside the live Mosaic app."
          )
        }
        // Await the stepped drag so the marquee + system cursor are visible
        // across main-loop turns before the editor opens.
        let ok = await driver(frame, duration, dragSteps)
        guard ok else {
          throw MCPToolFailure("Demo marquee could not be synthesized (canvas not ready).")
        }
        return .object([
          "ok": .bool(true),
          "frame": frameJSON(frame),
          "duration": .number(duration),
          "drag_steps": .number(Double(dragSteps)),
          "editor_open": .bool(store.state.workspaceEditor != nil),
        ])
      }
    }

    private func demoSubmitWorkspaceEditorTool() -> MCPTool {
      MCPTool(
        name: "mosaic_demo_submit_workspace_editor",
        description: """
          DEBUG/demo only: submit the open workspace editor through the normal \
          workspaceEditorSubmitted path. Requires the editor sheet to already \
          be open (from a real or demo Command-drag).
          """,
        inputSchema: objectSchema(
          properties: [
            "name": stringProperty("Workspace name."),
            "directory": stringProperty("Project directory for the workspace."),
          ],
          required: ["name"]
        )
      ) { @MainActor [store] arguments in
        guard store.state.workspaceEditor != nil else {
          throw MCPToolFailure("No workspace editor is open to submit.")
        }
        let name = try requireNonEmpty(arguments["name"], field: "name")
        let directory = arguments["directory"]?.stringValue
        store.send(
          .workspaceEditorSubmitted(
            WorkspaceDraft(
              name: name,
              directoryPath: directory,
              opensAsNewRoom: false
            )
          )
        )
        return .object([
          "ok": .bool(true),
          "name": .string(name),
        ])
      }
    }
  #endif
}

// MARK: - Terminal helpers

@MainActor
private func requireTerminalNode(
  id: CanvasNodeID,
  store: StoreOf<AppFeature>
) throws -> CanvasNode {
  guard let node = store.state.canvas.nodes[id: id] else {
    throw MCPToolFailure("No tile with id \(id.rawValue.uuidString) on the loaded canvas.")
  }
  // An agent tile *is* a terminal — same view, same PTY; the only difference
  // is the command it is entered into. Refusing it here would leave the one
  // kind of tile an agent most wants to drive unreachable from every runtime
  // tool while the user could type into it perfectly well.
  guard node.kind == .terminal || node.kind == .agent else {
    throw MCPToolFailure(
      "Tile \(id.rawValue.uuidString) is a \(node.kind.rawValue); expected a terminal."
    )
  }
  return node
}

@MainActor
private func workingDirectory(
  for node: CanvasNode,
  store: StoreOf<AppFeature>
) -> String? {
  TileDirectory.inherited(
    node: node,
    workspaces: store.state.canvas.workspaces.map(\.workspace),
    room: store.state.roomDirectory
  )
}

private func terminalRuntimeFailure(_ error: TerminalSessionStore.RuntimeError) -> MCPToolFailure {
  switch error {
  case .notStarted:
    return MCPToolFailure(
      "No terminal session for this tile. Call mosaic_start_terminal first."
    )
  case .notRunning:
    return MCPToolFailure("The terminal session is not running.")
  case let .inputTooLarge(byteCount, limit):
    return MCPToolFailure(
      "Input is \(byteCount) bytes; the limit is \(limit) bytes."
    )
  case let .invalidReadBound(requested, hardMax):
    return MCPToolFailure(
      "max_bytes \(requested) is out of range (1…\(hardMax))."
    )
  }
}

private func requireNumber(_ value: JSONValue?, field: String) throws -> Double {
  guard let number = value?.numberValue else {
    throw MCPToolFailure("Missing or invalid \(field); expected a number.")
  }
  return number
}

/// Strict finite integer: rejects fractions and non-integers the way
/// `mosaic_set_tile_shortcut` rejects non-chord digits (`Int(exactly:)`).
private func parseStrictInteger(
  _ value: JSONValue?,
  field: String,
  default defaultValue: Int? = nil,
  range: ClosedRange<Int>
) throws -> Int {
  guard let value, value != .null else {
    guard let defaultValue else {
      throw MCPToolFailure("Missing required argument: \(field)")
    }
    return defaultValue
  }
  guard let number = value.numberValue,
    let parsed = Int(exactly: number),
    range.contains(parsed)
  else {
    throw MCPToolFailure(
      "\(field) must be an integer \(range.lowerBound)–\(range.upperBound)."
    )
  }
  return parsed
}

private func parseOptionalBool(_ value: JSONValue?, field: String) throws -> Bool? {
  guard let value, value != .null else { return nil }
  guard let flag = value.boolValue else {
    throw MCPToolFailure("\(field) must be a boolean.")
  }
  return flag
}

private func parseOptionalAnchor(_ arguments: JSONValue) throws -> CanvasPoint? {
  let xValue = arguments["anchor_x"]
  let yValue = arguments["anchor_y"]
  switch (xValue, yValue) {
  case (nil, nil):
    return nil
  case (.null, .null), (.null, nil), (nil, .null):
    return nil
  case (let x?, let y?) where x != .null && y != .null:
    guard let xNumber = x.numberValue, xNumber.isFinite,
      let yNumber = y.numberValue, yNumber.isFinite
    else {
      throw MCPToolFailure("anchor_x and anchor_y must be finite numbers.")
    }
    return CanvasPoint(x: xNumber, y: yNumber)
  default:
    throw MCPToolFailure("Pass both anchor_x and anchor_y, or neither.")
  }
}

private func parseOptionalWorkspaceShortcut(_ value: JSONValue?) throws -> Int? {
  guard let value, value != .null else { return nil }
  guard let number = value.numberValue,
    let digit = Int(exactly: number),
    CanvasWorkspace.shortcutDigits.contains(digit)
  else {
    throw MCPToolFailure(
      "shortcut_digit must be an integer (CanvasWorkspace.shortcutDigits.lowerBound)–"
        + "(CanvasWorkspace.shortcutDigits.upperBound), or null to clear it."
    )
  }
  return digit
}

// MARK: - Waiting

/// Polls a store condition that a database round-trip will satisfy.
///
/// Most commands mutate synchronously, but the ones that write first — opening
/// a room, creating one — land a beat later. An agent's next call would race
/// them, so the tool waits rather than handing back a room that is not on
/// screen yet. Timing out throws an in-band `MCPToolFailure`; it must never
/// look like success.
@MainActor
private func waitFor(
  _ description: String,
  timeout: Duration = .seconds(3),
  _ condition: @MainActor () -> Bool
) async throws {
  let step = Duration.milliseconds(20)
  var waited = Duration.zero
  while waited < timeout {
    if condition() { return }
    try await Task.sleep(for: step)
    waited += step
  }
  if condition() { return }
  throw MCPToolFailure("Timed out waiting for \(description).")
}

// MARK: - JSON helpers

private func soundtrackJSON(_ soundtrack: RoomSoundtrack) -> JSONValue {
  var fields: [String: JSONValue] = [
    "id": .string(soundtrack.id),
    "kind": .string(soundtrack.kind.rawValue),
    "title": .string(soundtrack.title),
    "artist": .string(soundtrack.artistName),
    "url": .string(soundtrack.url.absoluteString),
  ]
  if let startID = soundtrack.startSongID {
    fields["start_song_id"] = .string(startID)
  }
  if let startTitle = soundtrack.startSongTitle {
    fields["start_song_title"] = .string(startTitle)
  }
  return .object(fields)
}

private func soundtrackAuthorizationMessage(_ status: MusicCatalogStatus) -> String {
  switch status {
  case .authorized:
    return "Apple Music is authorized."
  case .denied:
    return
      "Denied. Enable Media & Apple Music for Mosaic in System Settings › Privacy & Security."
  case .restricted:
    return "Restricted. This Mac cannot authorize Apple Music."
  case .notDetermined:
    return "Apple Music authorization is not determined."
  case .privacyAcknowledgementRequired:
    return
      "Open the Music app, sign in to Apple Music, and accept the latest privacy policy."
  case .unavailable:
    return "Apple Music is unavailable."
  }
}

private func frameJSON(_ frame: CanvasRect) -> JSONValue {
  [
    "x": .number(frame.origin.x),
    "y": .number(frame.origin.y),
    "width": .number(frame.width),
    "height": .number(frame.height),
  ]
}

private func objectSchema(properties: [String: JSONValue], required: [String]) -> JSONValue {
  .object([
    "type": "object",
    "properties": .object(properties),
    "required": .array(required.map(JSONValue.string)),
    "additionalProperties": false,
  ])
}

private func stringProperty(_ description: String) -> JSONValue {
  ["type": "string", "description": .string(description)]
}

private func numberProperty(_ description: String) -> JSONValue {
  ["type": "number", "description": .string(description)]
}

private func booleanProperty(_ description: String) -> JSONValue {
  ["type": "boolean", "description": .string(description)]
}

private func arrayProperty(_ description: String, items: JSONValue) -> JSONValue {
  ["type": "array", "description": .string(description), "items": items]
}

private func integerProperty(_ description: String, minimum: Int, maximum: Int) -> JSONValue {
  [
    "type": "integer",
    "description": .string(description),
    "minimum": .number(Double(minimum)),
    "maximum": .number(Double(maximum)),
  ]
}

/// A closed set of values, spelled out in the schema. The agent that had to
/// guess the tile kinds from whatever happened to be on the canvas is exactly
/// what this prevents.
private func enumProperty(_ description: String, values: [String]) -> JSONValue {
  [
    "type": "string",
    "description": .string(description),
    "enum": .array(values.map(JSONValue.string)),
  ]
}

// MARK: - Argument parsing

private func parseUUID(_ value: JSONValue?, field: String) throws -> UUID {
  guard let raw = value?.stringValue, let id = UUID(uuidString: raw) else {
    throw MCPToolFailure("Missing or invalid \(field); expected a UUID string.")
  }
  return id
}

private func requireNonEmpty(_ value: JSONValue?, field: String) throws -> String {
  guard let string = value?.stringValue, !string.isEmpty else {
    throw MCPToolFailure("Missing required argument: \(field)")
  }
  return string
}

private func parseWebAddress(_ value: JSONValue?, field: String = "url") throws -> WebAddress {
  let text = try requireNonEmpty(value, field: field)
  guard let address = WebAddress(text) else {
    throw MCPToolFailure("\(field) is not a page Mosaic can open. Pass an http(s) address.")
  }
  return address
}

private func parseCase<T: RawRepresentable & CaseIterable>(
  _ type: T.Type,
  _ value: JSONValue,
  field: String
) throws -> T where T.RawValue == String {
  guard let raw = value.stringValue, let parsed = T(rawValue: raw) else {
    let allowed = T.allCases.map(\.rawValue).joined(separator: ", ")
    throw MCPToolFailure("\(field) must be one of: \(allowed).")
  }
  return parsed
}

/// The rectangle described by any of `x`/`y`/`width`/`height` present in the
/// arguments, or nil when none are — "leave the geometry alone" and "move it
/// to exactly where it already is" are different requests.
private func rectOverride(_ arguments: JSONValue, base: CanvasRect) -> CanvasRect? {
  let keys = ["x", "y", "width", "height"]
  guard keys.contains(where: { arguments[$0] != nil }) else { return nil }
  return CanvasRect(
    x: arguments["x"]?.numberValue ?? base.origin.x,
    y: arguments["y"]?.numberValue ?? base.origin.y,
    width: arguments["width"]?.numberValue ?? base.width,
    height: arguments["height"]?.numberValue ?? base.height
  )
}

private func requireArgument(_ value: JSONValue?, field: String) throws -> JSONValue {
  guard let value else { throw MCPToolFailure("Missing required argument: \(field)") }
  return value
}
