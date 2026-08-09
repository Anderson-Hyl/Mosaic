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

  private func makeTools() -> [MCPTool] {
    [overviewTool(), readCanvasTool(), createNoteTool(), updateNoteTool(),
     createWorkspaceTool(), focusWorkspaceTool()]
  }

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
        and layouts, and every tile with its geometry, content, and the \
        workspace containing it (tiles outside every region are free).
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
          "workspaces": .array(
            state.canvas.workspaces.map { region in
              .object([
                "id": .string(region.id.uuidString),
                "name": .string(region.name),
                "summary": .string(region.summary),
                "directory": region.directoryPath.map(JSONValue.string) ?? .null,
                "frame": frameJSON(region.frame),
                "layout": .string(region.layout.rawValue),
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
              ])
            }
          ),
      ])
    }
  }

  private func createNoteTool() -> MCPTool {
    MCPTool(
      name: "mosaic_create_note",
      description: """
        Create a note tile on the loaded room's canvas. With workspace_id the \
        note is placed inside that workspace (snapping to its layout); \
        without it the note lands on free canvas near the viewport.
        """,
      inputSchema: objectSchema(
        properties: [
          "title": stringProperty("Title shown in the note's title bar."),
          "content": stringProperty("Plain-text body of the note."),
          "workspace_id": stringProperty(
            "Optional workspace to place the note in; must be placed on the canvas."
          ),
        ],
        required: ["title"]
      )
    ) { @MainActor [store] arguments in
      guard let title = arguments["title"]?.stringValue, !title.isEmpty else {
        throw MCPToolFailure("Missing required argument: title")
      }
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
        .agent(.createNote(id: id, workspaceID: workspaceID, title: title, content: content))
      )
      guard let node = store.state.canvas.nodes[id: id] else {
        throw MCPToolFailure("The note could not be created.")
      }
      return .object([
        "tile_id": .string(id.rawValue.uuidString),
        "frame": frameJSON(node.frame),
        "workspace_id": workspaceID.map { .string($0.uuidString) } ?? .null,
      ])
    }
  }

  private func updateNoteTool() -> MCPTool {
    MCPTool(
      name: "mosaic_update_note",
      description: "Rewrite a note tile's title and/or content, by tile id.",
      inputSchema: objectSchema(
        properties: [
          "tile_id": stringProperty("Id of the note tile, from mosaic_read_canvas."),
          "title": stringProperty("New title; omit to keep the current one."),
          "content": stringProperty("New plain-text body; omit to keep the current one."),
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
      guard node.kind == .note else {
        throw MCPToolFailure("Tile \(id.rawValue.uuidString) is a \(node.kind.rawValue), not a note.")
      }
      store.send(.agent(.updateNote(id: id, title: title, content: content)))
      return .object(["tile_id": .string(id.rawValue.uuidString)])
    }
  }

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
          "directory": stringProperty("Optional project folder path for the workspace."),
          "room_id": stringProperty("Optional room id; defaults to the loaded room."),
        ],
        required: ["name"]
      )
    ) { @MainActor [store] arguments in
      guard let name = arguments["name"]?.stringValue, !name.isEmpty else {
        throw MCPToolFailure("Missing required argument: name")
      }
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
      return .object([
        "workspace_id": .string(id.uuidString),
        "room_id": .string(roomID.uuidString),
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

private func parseUUID(_ value: JSONValue?, field: String) throws -> UUID {
  guard let raw = value?.stringValue, let id = UUID(uuidString: raw) else {
    throw MCPToolFailure("Missing or invalid \(field); expected a UUID string.")
  }
  return id
}
