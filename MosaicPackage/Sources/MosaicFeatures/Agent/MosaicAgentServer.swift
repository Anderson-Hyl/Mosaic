import ComposableArchitecture
import Foundation
import IssueReporting
import MosaicCore
import MosaicMCP

/// Hosts the app's MCP surface: a Unix-socket listener whose tools read live
/// store state and mutate through semantic `AgentCommand`s. Everything an
/// agent does flows through the same reducer a user edit does, so the app
/// stays the single writer of canvas state and every change is on screen —
/// and in the undo history — the moment it happens.
///
/// The surface covers what the app itself can do, in three groups: the durable
/// structure (rooms, workspaces, tiles), and the *presentation* — what the user
/// is looking at right now. The second group is what lets an agent walk
/// somebody through a flow rather than only leaving results behind.
@MainActor
public final class MosaicAgentServer {
  private let store: StoreOf<AppFeature>
  private var server: MCPSocketServer?

  public init(store: StoreOf<AppFeature>) {
    self.store = store
  }

  public func start(socketPath: String = MCPEndpoint.socketPath()) {
    guard server == nil else { return }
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
    } catch {
      reportIssue("MCP server failed to start on \(socketPath): \(error)")
    }
  }

  public func stop() {
    server?.stop()
    server = nil
  }

  // MARK: - Tools

  /// Internal rather than private so tests can drive a tool the way an agent
  /// would — the payload shape *is* the contract with the agent.
  func makeTools() -> [MCPTool] {
    [
      // Read
      overviewTool(),
      readCanvasTool(),
      // Rooms
      createRoomTool(),
      openRoomTool(),
      updateRoomTool(),
      // Workspaces
      createWorkspaceTool(),
      updateWorkspaceTool(),
      deleteWorkspaceTool(),
      focusWorkspaceTool(),
      // Tiles
      createTileTool(),
      updateTileTool(),
      moveTileTool(),
      deleteTileTool(),
      focusTileTool(),
      setTileShortcutTool(),
      // Presentation — what the user is looking at
      presentTool(),
      selectTilesTool(),
      setCameraTool(),
      setBackgroundStyleTool(),
      undoTool(),
      redoTool(),
    ]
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
    ) { @MainActor [store] _ in
      let state = store.state
      let placed = Set(state.canvas.workspaces.map(\.id))
      return .object([
          "rooms": .array(
            state.outlineWithLiveCounts.map { room in
              .object([
                "id": .string(room.id.uuidString),
                "name": .string(room.name),
                "workspaces": .array(
                  room.workspaces.map { workspace in
                    .object([
                      "id": .string(workspace.id.uuidString),
                      "name": .string(workspace.name),
                      "directory": workspace.directoryPath.map(JSONValue.string) ?? .null,
                      "tile_count": .number(Double(workspace.tileCount)),
                      "placed_on_canvas": .bool(placed.contains(workspace.id)),
                    ])
                  }
                ),
                "free_tiles": .array(
                  room.freeTiles.map { tile in
                    .object([
                      "id": .string(tile.id.uuidString),
                      "title": .string(tile.title),
                      "kind": .string(tile.kind.rawValue),
                    ])
                  }
                ),
              ])
            }
          ),
        "loaded_room_id": state.roomID.map { .string($0.uuidString) } ?? .null,
        "active_workspace_id": state.activeWorkspaceID.map { .string($0.uuidString) } ?? .null,
      ])
    }
  }

  private func readCanvasTool() -> MCPTool {
    MCPTool(
      name: "mosaic_read_canvas",
      description: """
        Read the loaded room's canvas: workspace regions with their frames \
        and layouts, every tile with its geometry, content, camera shortcut \
        and the workspace containing it (tiles outside every region are \
        free), and `presentation` — what the user is looking at right now.
        """,
      inputSchema: objectSchema(properties: [:], required: [])
    ) { @MainActor [store] _ in
      let state = store.state
      guard let roomID = state.roomID else {
        throw MCPToolFailure("No room is loaded yet; try again shortly.")
      }
      return .object([
          "room": .object([
            "id": .string(roomID.uuidString),
            "name": .string(state.roomName ?? ""),
            "directory": state.roomDirectory.map(JSONValue.string) ?? .null,
          ]),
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
          ]),
          "workspaces": .array(
            state.canvas.workspaces.map { region in
              .object([
                "id": .string(region.id.uuidString),
                "name": .string(region.name),
                "summary": .string(region.summary),
                "directory": region.directoryPath.map(JSONValue.string) ?? .null,
                "frame": frameJSON(region.frame),
                "layout": .string(region.layout.rawValue),
                "accent": .string(region.accent.rawValue),
              ])
            }
          ),
          "tiles": .array(
            state.canvas.nodes.map { node in
              .object([
                "id": .string(node.id.rawValue.uuidString),
                "kind": .string(node.kind.rawValue),
                "title": .string(node.title),
                "frame": frameJSON(node.frame),
                "workspace_id": state.canvas.workspaces.region(containing: node.frame)
                  .map { .string($0.id.uuidString) } ?? .null,
                "content": .string(node.content),
                "shortcut_digit": node.shortcutDigit.map { .number(Double($0)) } ?? .null,
              ])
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
      // Creation is a database write, so it lands a beat later — and an agent
      // whose next call is "put a tile in it" would otherwise race the room
      // onto the canvas and be told no room is loaded.
      var opened = false
      if opens {
        opened = await waitFor { store.state.roomID == id }
      }
      return .object([
        "room_id": .string(id.uuidString),
        "workspace_id": .string(workspaceID.uuidString),
        "opened": .bool(opened),
      ])
    }
  }

  private func openRoomTool() -> MCPTool {
    MCPTool(
      name: "mosaic_open_room",
      description: """
        Switch the canvas to another room, optionally activating one of its \
        workspaces. The room on screen is saved first. Undo history belongs to \
        a room, so it does not follow.
        """,
      inputSchema: objectSchema(
        properties: [
          "room_id": stringProperty("Id of the room to open, from mosaic_overview."),
          "workspace_id": stringProperty(
            "Optional workspace to activate; defaults to the room's first."
          ),
        ],
        required: ["room_id"]
      )
    ) { @MainActor [store] arguments in
      let roomID = try parseUUID(arguments["room_id"], field: "room_id")
      guard let room = store.state.outline.first(where: { $0.id == roomID }) else {
        throw MCPToolFailure("No room with id \(roomID.uuidString). Call mosaic_overview.")
      }
      let workspaceID: UUID
      if let raw = arguments["workspace_id"]?.stringValue {
        guard let parsed = UUID(uuidString: raw) else {
          throw MCPToolFailure("workspace_id is not a UUID: \(raw)")
        }
        guard room.workspaces.contains(where: { $0.id == parsed }) else {
          throw MCPToolFailure("Workspace \(raw) is not in room “\(room.name)”.")
        }
        workspaceID = parsed
      } else if let first = room.workspaces.first?.id {
        workspaceID = first
      } else {
        throw MCPToolFailure("Room “\(room.name)” has no workspace to activate.")
      }

      store.send(.agent(.openRoom(roomID: roomID, workspaceID: workspaceID)))
      let opened = await waitFor { store.state.roomID == roomID }
      return .object([
        "room_id": .string(roomID.uuidString),
        "workspace_id": .string(workspaceID.uuidString),
        "opened": .bool(opened),
        "tile_count": .number(Double(store.state.canvas.nodes.count)),
      ])
    }
  }

  private func updateRoomTool() -> MCPTool {
    MCPTool(
      name: "mosaic_update_room",
      description: """
        Rename the loaded room or rebind its project folder — the folder free \
        tiles' terminals start in. Omitted fields are left alone; pass an \
        empty directory to unbind it.
        """,
      inputSchema: objectSchema(
        properties: [
          "name": stringProperty("New room name; omit to keep the current one."),
          "directory": stringProperty("New project folder; empty string unbinds it."),
        ],
        required: []
      )
    ) { @MainActor [store] arguments in
      guard let roomID = store.state.roomID else {
        throw MCPToolFailure("No room is loaded yet; try again shortly.")
      }
      let name = arguments["name"]?.stringValue ?? store.state.roomName ?? ""
      var directory = store.state.roomDirectory
      if let raw = arguments["directory"]?.stringValue {
        directory = raw.isEmpty ? nil : raw
      }
      guard arguments["name"] != nil || arguments["directory"] != nil else {
        throw MCPToolFailure("Nothing to change: pass name and/or directory.")
      }
      store.send(.agent(.updateRoom(name: name, directoryPath: directory)))
      return .object([
        "room_id": .string(roomID.uuidString),
        "name": .string(name),
        "directory": directory.map(JSONValue.string) ?? .null,
      ])
    }
  }

  // MARK: Workspaces

  private func createWorkspaceTool() -> MCPTool {
    MCPTool(
      name: "mosaic_create_workspace",
      description: """
        Create a workspace. In the loaded room it is placed on free canvas \
        and the camera moves to it; in another room it joins the tree \
        unplaced. Defaults to the loaded room.
        """,
      inputSchema: objectSchema(
        properties: [
          "name": stringProperty("Workspace name."),
          "directory": stringProperty("Optional project folder for the workspace."),
          "room_id": stringProperty("Optional room id; defaults to the loaded room."),
        ],
        required: ["name"]
      )
    ) { @MainActor [store] arguments in
      let name = try requireNonEmpty(arguments["name"], field: "name")
      let directory = arguments["directory"]?.stringValue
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
      store.send(
        .agent(.createWorkspace(id: id, roomID: roomID, name: name, directoryPath: directory))
      )
      let placed = await waitFor { store.state.canvas.workspaces.contains { $0.id == id } }
      return .object([
        "workspace_id": .string(id.uuidString),
        "room_id": .string(roomID.uuidString),
        "placed_on_canvas": .bool(placed),
      ])
    }
  }

  private func updateWorkspaceTool() -> MCPTool {
    MCPTool(
      name: "mosaic_update_workspace",
      description: """
        Change a workspace on the loaded canvas: rename it, retitle its \
        summary, arrange it (a layout re-flows the tiles inside it into \
        slots), recolor its title band, or move and resize the region (its \
        tiles scale with it). Omitted fields are left alone.
        """,
      inputSchema: objectSchema(
        properties: [
          "workspace_id": stringProperty("Id of a workspace placed on the loaded canvas."),
          "name": stringProperty("New name."),
          "summary": stringProperty("New one-line description, shown beside the name."),
          "layout": enumProperty(
            "How tiles inside are arranged.",
            values: WorkspaceLayout.allCases.map(\.rawValue)
          ),
          "accent": enumProperty(
            "Title-band color.",
            values: WorkspaceAccent.allCases.map(\.rawValue)
          ),
          "x": numberProperty("New left edge in world coordinates."),
          "y": numberProperty("New top edge in world coordinates."),
          "width": numberProperty("New width."),
          "height": numberProperty("New height."),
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
      let layout = try arguments["layout"].map {
        try parseCase(WorkspaceLayout.self, $0, field: "layout")
      }
      let accent = try arguments["accent"].map {
        try parseCase(WorkspaceAccent.self, $0, field: "accent")
      }
      let frame = rectOverride(arguments, base: region.frame)
      let name = arguments["name"]?.stringValue
      let summary = arguments["summary"]?.stringValue
      guard name != nil || summary != nil || layout != nil || accent != nil || frame != nil else {
        throw MCPToolFailure("Nothing to change: pass at least one field.")
      }

      store.send(
        .agent(
          .updateWorkspace(
            id: id,
            name: name,
            summary: summary,
            layout: layout,
            accent: accent,
            frame: frame
          )
        )
      )
      let updated = store.state.canvas.workspaces.first { $0.id == id } ?? region
      return .object([
        "workspace_id": .string(id.uuidString),
        "name": .string(updated.name),
        "summary": .string(updated.summary),
        "layout": .string(updated.layout.rawValue),
        "accent": .string(updated.accent.rawValue),
        "frame": frameJSON(updated.frame),
      ])
    }
  }

  private func deleteWorkspaceTool() -> MCPTool {
    MCPTool(
      name: "mosaic_delete_workspace",
      description: """
        Delete a workspace from the loaded room. Its tiles survive as free \
        tiles unless delete_tiles is true, which removes everything inside \
        the region. The user gets the usual undo card, and ⌘Z takes it back.
        """,
      inputSchema: objectSchema(
        properties: [
          "workspace_id": stringProperty("Id of a workspace placed on the loaded canvas."),
          "delete_tiles": booleanProperty(
            "Also delete the tiles inside the region. Defaults to false."
          ),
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
      let deleteTiles = arguments["delete_tiles"]?.boolValue ?? false
      // Counted before the command, while the region is still there to contain
      // them — membership is geometric.
      let contained = store.state.canvas.nodes.filter { region.contains($0.frame) }.count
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
        Move the user's camera to a workspace and zoom to fit it — use it to \
        show the user what you did.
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

  // MARK: Tiles

  private func createTileTool() -> MCPTool {
    MCPTool(
      name: "mosaic_create_tile",
      description: """
        Create a tile on the loaded room's canvas. With workspace_id it is \
        placed inside that workspace (snapping to its layout); without it the \
        tile lands on free canvas near the viewport. A terminal tile opens a \
        shell in the folder of whatever contains it; only a note carries \
        content.
        """,
      inputSchema: objectSchema(
        properties: [
          "kind": enumProperty(
            "What the tile is.",
            values: CanvasNodeKind.allCases.map(\.rawValue)
          ),
          "title": stringProperty("Title shown in the tile's title bar; defaults per kind."),
          "content": stringProperty("Plain-text body. Notes only; ignored for other kinds."),
          "workspace_id": stringProperty(
            "Optional workspace to place the tile in; must be placed on the canvas."
          ),
        ],
        required: ["kind"]
      )
    ) { @MainActor [store] arguments in
      let kind = try parseCase(
        CanvasNodeKind.self,
        try requireArgument(arguments["kind"], field: "kind"),
        field: "kind"
      )
      let title = arguments["title"]?.stringValue ?? ""
      let content = arguments["content"]?.stringValue ?? ""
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
      if content != nil, node.kind != .note {
        throw MCPToolFailure(
          "Tile \(id.rawValue.uuidString) is a \(node.kind.rawValue); only a note has content."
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
        Move, resize or raise a tile. Geometry decides membership: a tile whose \
        centre lands inside a workspace region belongs to it and inherits its \
        folder. Omitted geometry is left alone.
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
        "workspace_id": store.state.canvas.workspaces.region(containing: moved.frame)
          .map { .string($0.id.uuidString) } ?? .null,
      ])
    }
  }

  private func deleteTileTool() -> MCPTool {
    MCPTool(
      name: "mosaic_delete_tile",
      description: """
        Delete a tile from the loaded canvas. The user gets the usual undo \
        card, and ⌘Z takes it back. A terminal tile's shell is ended with it.
        """,
      inputSchema: objectSchema(
        properties: [
          "tile_id": stringProperty("Id of the tile, from mosaic_read_canvas.")
        ],
        required: ["tile_id"]
      )
    ) { @MainActor [store] arguments in
      let id = CanvasNodeID(rawValue: try parseUUID(arguments["tile_id"], field: "tile_id"))
      guard let node = store.state.canvas.nodes[id: id] else {
        throw MCPToolFailure("No tile with id \(id.rawValue.uuidString) on the loaded canvas.")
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
      let mode = store.state.canvas.isPresentingMaximize ? "maximized" : "camera"
      store.send(.agent(.focusTile(id: id)))
      return .object([
        "tile_id": .string(id.rawValue.uuidString),
        "mode": .string(mode),
        "frame": frameJSON(node.frame),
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

  // MARK: Presentation

  private func presentTool() -> MCPTool {
    MCPTool(
      name: "mosaic_present",
      description: """
        Fill the window with one tile or one workspace, or return to the \
        canvas by passing neither. Fullscreen is a way of looking at \
        something — no geometry changes, so returning is exact. Use it to walk \
        the user through what you did.
        """,
      inputSchema: objectSchema(
        properties: [
          "tile_id": stringProperty("Tile to present fullscreen."),
          "workspace_id": stringProperty("Workspace to present fullscreen."),
        ],
        required: []
      )
    ) { @MainActor [store] arguments in
      let tileRaw = arguments["tile_id"]?.stringValue
      let workspaceRaw = arguments["workspace_id"]?.stringValue
      guard tileRaw == nil || workspaceRaw == nil else {
        throw MCPToolFailure("Pass tile_id or workspace_id, not both.")
      }

      let target: FullscreenTarget?
      if tileRaw != nil {
        let id = CanvasNodeID(rawValue: try parseUUID(arguments["tile_id"], field: "tile_id"))
        guard store.state.canvas.nodes[id: id] != nil else {
          throw MCPToolFailure("No tile with id \(id.rawValue.uuidString) on the loaded canvas.")
        }
        target = .tile(id)
      } else if workspaceRaw != nil {
        let id = try parseUUID(arguments["workspace_id"], field: "workspace_id")
        guard
          store.state.canvas.workspaces.contains(where: { $0.id == id && !$0.frame.isEmpty })
        else {
          throw MCPToolFailure(
            "Workspace \(id.uuidString) is not placed on the loaded canvas, so it cannot fill "
              + "the window."
          )
        }
        target = .workspace(id)
      } else {
        target = nil
      }

      store.send(.agent(.present(target)))
      return .object([
        "maximized_tile_id": store.state.canvas.maximizedNodeID
          .map { .string($0.rawValue.uuidString) } ?? .null,
        "maximized_workspace_id": store.state.canvas.maximizedRegionID
          .map { .string($0.uuidString) } ?? .null,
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
        frame it for you. Omitted fields keep their current value.
        """,
      inputSchema: objectSchema(
        properties: [
          "center_x": numberProperty("World x the viewport centers on."),
          "center_y": numberProperty("World y the viewport centers on."),
          "zoom": numberProperty(
            "Zoom factor, clamped to \(CanvasViewport.minimumZoom)–\(CanvasViewport.maximumZoom)."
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
      store.send(.agent(.setCamera(viewport: viewport)))
      let settled = store.state.canvas.viewport
      return .object([
        "center_x": .number(settled.center.x),
        "center_y": .number(settled.center.y),
        "zoom": .number(settled.zoom),
      ])
    }
  }

  private func setBackgroundStyleTool() -> MCPTool {
    MCPTool(
      name: "mosaic_set_background_style",
      description: "Set the loaded room's canvas background.",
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

  private func undoTool() -> MCPTool {
    MCPTool(
      name: "mosaic_undo",
      description: """
        Step the loaded room's canvas back over the last edit — yours or the \
        user's; it is one shared history, the same one ⌘Z walks.
        """,
      inputSchema: objectSchema(properties: [:], required: [])
    ) { @MainActor [store] _ in
      guard !store.state.undoStack.isEmpty else {
        throw MCPToolFailure("Nothing to undo in this room.")
      }
      store.send(.agent(.undo))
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
    ) { @MainActor [store] _ in
      guard !store.state.redoStack.isEmpty else {
        throw MCPToolFailure("Nothing to redo in this room.")
      }
      store.send(.agent(.redo))
      return .object([
        "can_undo": .bool(!store.state.undoStack.isEmpty),
        "can_redo": .bool(!store.state.redoStack.isEmpty),
      ])
    }
  }
}

// MARK: - Waiting

/// Polls a store condition that a database round-trip will satisfy.
///
/// Most commands mutate synchronously, but the ones that write first — opening
/// a room, creating one — land a beat later. An agent's next call would race
/// them, so the tool waits rather than handing back a room that is not on
/// screen yet.
@MainActor
private func waitFor(
  timeout: Duration = .seconds(3),
  _ condition: @MainActor () -> Bool
) async -> Bool {
  let step = Duration.milliseconds(20)
  var waited = Duration.zero
  while waited < timeout {
    if condition() { return true }
    guard (try? await Task.sleep(for: step)) != nil else { return condition() }
    waited += step
  }
  return condition()
}

// MARK: - JSON helpers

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
