import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import IdentifiedCollections
import MosaicCore
import MosaicMCP
import MosaicPersistence
import Testing

@testable import MosaicFeatures

/// The MCP tools as an agent meets them: arguments in, payload out. Driven
/// against a live store, since the payload shape — not the reducer — is what
/// the agent contracts with.
@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
@MainActor
struct AgentToolTests {
  private struct Harness {
    let store: StoreOf<AppFeature>
    let tools: [MCPTool]

    func tool(_ name: String) throws -> MCPTool {
      try #require(tools.first { $0.name == name })
    }

    func call(_ name: String, _ arguments: JSONValue = .object([:])) async throws -> JSONValue {
      try await tool(name).handler(arguments)
    }
  }

  /// Seeds the demo room and opens a store on it, the way the app does after
  /// launch — tools only ever run against a loaded room.
  private func makeHarness() async throws -> Harness {
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
    let store = Store(
      initialState: AppFeature.State(
        phase: .ready,
        canvas: CanvasFeature.State(
          nodes: IdentifiedArray(uniqueElements: snapshot.nodes),
          workspaces: snapshot.workspaces,
          viewport: snapshot.viewport,
          backgroundStyle: snapshot.backgroundStyle
        ),
        roomID: snapshot.roomID,
        roomName: snapshot.roomName,
        activeWorkspaceID: snapshot.workspaceID,
        activeWorkspaceDirectory: snapshot.workspaceDirectory,
        roomDirectory: snapshot.roomDirectory
      )
    ) {
      AppFeature()
    }
    return Harness(store: store, tools: MosaicAgentServer(store: store).makeTools())
  }

  // MARK: - mosaic_read_canvas

  /// A tile's chord is part of what the tile *is*; an agent reading the canvas
  /// has to see it, or it cannot tell an assigned digit from a free one.
  @Test
  func readCanvasReportsEachTilesCameraShortcut() async throws {
    let harness = try await makeHarness()
    let assigned = try #require(harness.store.canvas.nodes.first?.id)
    let bare = try #require(harness.store.canvas.nodes.dropFirst().first?.id)
    harness.store.send(.canvas(.setTileShortcut(assigned, digit: 4)))

    let payload = try await harness.call("mosaic_read_canvas")

    let tiles = try #require(payload["tiles"]?.arrayValue)
    let assignedTile = try #require(
      tiles.first { $0["id"]?.stringValue == assigned.rawValue.uuidString }
    )
    let bareTile = try #require(tiles.first { $0["id"]?.stringValue == bare.rawValue.uuidString })
    #expect(assignedTile["shortcut_digit"]?.numberValue == 4)
    #expect(bareTile["shortcut_digit"] == .null)
  }

  // MARK: - mosaic_focus_tile

  @Test
  func focusTileMovesTheCameraAndReportsWhereItWent() async throws {
    let harness = try await makeHarness()
    let node = try #require(harness.store.canvas.nodes.last)

    let payload = try await harness.call(
      "mosaic_focus_tile",
      ["tile_id": .string(node.id.rawValue.uuidString)]
    )

    #expect(payload["mode"]?.stringValue == "camera")
    #expect(payload["frame"]?["x"]?.numberValue == node.frame.origin.x)
    #expect(harness.store.canvas.viewport.center == node.frame.center)
    #expect(harness.store.canvas.selection == [node.id])
    #expect(harness.store.canvas.focusedNodeID == node.id)
  }

  /// While the user is looking at something fullscreen there is no canvas
  /// camera to move, so the tile is brought up instead — and the payload says
  /// so, since "I moved the camera" would be a lie the agent might repeat.
  @Test
  func focusTileMaximizesWhileFullscreenAndSaysSo() async throws {
    let harness = try await makeHarness()
    let workspaceID = try #require(harness.store.activeWorkspaceID)
    let node = try #require(harness.store.canvas.nodes.first)
    harness.store.send(.canvas(.toggleRegionMaximized(workspaceID)))
    try #require(harness.store.canvas.isPresentingMaximize)

    let payload = try await harness.call(
      "mosaic_focus_tile",
      ["tile_id": .string(node.id.rawValue.uuidString)]
    )

    #expect(payload["mode"]?.stringValue == "maximized")
    #expect(harness.store.canvas.maximizedNodeID == node.id)
  }

  @Test
  func focusTileRejectsATileThatIsNotOnTheCanvas() async throws {
    let harness = try await makeHarness()
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_focus_tile",
        ["tile_id": .string(UUID(999).uuidString)]
      )
    }
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call("mosaic_focus_tile", ["tile_id": "not-a-uuid"])
    }
  }

  // MARK: - mosaic_set_tile_shortcut

  @Test
  func setTileShortcutAssignsAndNamesTheTileItTookTheDigitFrom() async throws {
    let harness = try await makeHarness()
    let first = try #require(harness.store.canvas.nodes.first?.id)
    let second = try #require(harness.store.canvas.nodes.dropFirst().first?.id)

    let assigned = try await harness.call(
      "mosaic_set_tile_shortcut",
      ["tile_id": .string(first.rawValue.uuidString), "digit": 3]
    )
    #expect(assigned["shortcut_digit"]?.numberValue == 3)
    #expect(assigned["replaced_tile_id"] == .null)

    let stolen = try await harness.call(
      "mosaic_set_tile_shortcut",
      ["tile_id": .string(second.rawValue.uuidString), "digit": 3]
    )
    // One chord, one tile: the agent is told whose digit it just took, so it
    // can report the trade rather than silently rebinding the user's keys.
    #expect(stolen["replaced_tile_id"]?.stringValue == first.rawValue.uuidString)
    #expect(harness.store.canvas.nodes[id: first]?.shortcutDigit == nil)
    #expect(harness.store.canvas.nodes[id: second]?.shortcutDigit == 3)
  }

  @Test
  func setTileShortcutRemovesWhenTheDigitIsOmitted() async throws {
    let harness = try await makeHarness()
    let id = try #require(harness.store.canvas.nodes.first?.id)
    harness.store.send(.canvas(.setTileShortcut(id, digit: 8)))

    let payload = try await harness.call(
      "mosaic_set_tile_shortcut",
      ["tile_id": .string(id.rawValue.uuidString)]
    )

    #expect(payload["shortcut_digit"] == .null)
    #expect(harness.store.canvas.nodes[id: id]?.shortcutDigit == nil)
  }

  @Test
  func setTileShortcutRejectsDigitsThatAreNotChords() async throws {
    let harness = try await makeHarness()
    let id = try #require(harness.store.canvas.nodes.first?.id)

    for digit: JSONValue in [0, 10, 2.5, "3"] {
      await #expect(throws: MCPToolFailure.self) {
        _ = try await harness.call(
          "mosaic_set_tile_shortcut",
          ["tile_id": .string(id.rawValue.uuidString), "digit": digit]
        )
      }
    }
    #expect(harness.store.canvas.nodes[id: id]?.shortcutDigit == nil)
  }

  // MARK: - mosaic_create_tile

  /// The agent that had to guess the tile kinds from whatever happened to be
  /// on the canvas is what the schema enum prevents — and every kind it lists
  /// has to actually work.
  @Test
  func createTileCoversEveryKindAndAdvertisesThemInItsSchema() async throws {
    let harness = try await makeHarness()
    let schema = try harness.tool("mosaic_create_tile").inputSchema
    let kindEnum = try #require(schema["properties"]?["kind"]?["enum"]?.arrayValue)
    #expect(
      Set(kindEnum.compactMap(\.stringValue)) == Set(CanvasNodeKind.allCases.map(\.rawValue))
    )

    for kind in CanvasNodeKind.allCases {
      let payload = try await harness.call("mosaic_create_tile", ["kind": .string(kind.rawValue)])
      let id = try #require(payload["tile_id"]?.stringValue.flatMap(UUID.init(uuidString:)))
      let node = try #require(harness.store.canvas.nodes[id: CanvasNodeID(rawValue: id)])
      #expect(node.kind == kind)
      #expect(!node.title.isEmpty, "an unnamed tile still gets its kind's default title")
    }
  }

  @Test
  func createTileRejectsAKindThatDoesNotExist() async throws {
    let harness = try await makeHarness()
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call("mosaic_create_tile", ["kind": "spreadsheet"])
    }
  }

  /// Only a note has a body. Quietly accepting content for a terminal would
  /// tell the agent it stored something nothing renders.
  @Test
  func updateTileRefusesContentForKindsWithoutABody() async throws {
    let harness = try await makeHarness()
    let terminal = try #require(harness.store.canvas.nodes.first { $0.kind == .terminal })

    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_update_tile",
        ["tile_id": .string(terminal.id.rawValue.uuidString), "content": "echo hi"]
      )
    }
    let renamed = try await harness.call(
      "mosaic_update_tile",
      ["tile_id": .string(terminal.id.rawValue.uuidString), "title": "Build"]
    )
    #expect(renamed["tile_id"]?.stringValue == terminal.id.rawValue.uuidString)
    #expect(harness.store.canvas.nodes[id: terminal.id]?.title == "Build")
  }

  // MARK: - Rooms

  /// The gap the owner hit: an agent could not make a room at all. Creating one
  /// opens it, and the tool waits for that rather than handing back a room id
  /// the very next call would be told is not loaded.
  @Test
  func createRoomOpensItAndReportsWhatToBuildIn() async throws {
    let harness = try await makeHarness()
    let before = try #require(harness.store.roomID)

    let payload = try await harness.call(
      "mosaic_create_room",
      ["name": "Gallery", "workspace_name": "Kinds"]
    )

    #expect(payload["opened"] == .bool(true))
    let roomID = try #require(payload["room_id"]?.stringValue.flatMap(UUID.init(uuidString:)))
    let workspaceID = try #require(
      payload["workspace_id"]?.stringValue.flatMap(UUID.init(uuidString:))
    )
    #expect(roomID != before)
    #expect(harness.store.roomID == roomID)
    // Reported ids have to be usable straight away — that is the whole point
    // of choosing them up front.
    let region = try #require(harness.store.canvas.workspaces.first { $0.id == workspaceID })
    #expect(!region.frame.isEmpty)
    let tile = try await harness.call(
      "mosaic_create_tile",
      ["kind": "note", "workspace_id": .string(workspaceID.uuidString), "title": "Inside"]
    )
    #expect(tile["workspace_id"]?.stringValue == workspaceID.uuidString)
  }

  @Test
  func openRoomSwitchesTheCanvasBackAndForth() async throws {
    let harness = try await makeHarness()
    let first = try #require(harness.store.roomID)
    let created = try await harness.call("mosaic_create_room", ["name": "Second"])
    let second = try #require(created["room_id"]?.stringValue.flatMap(UUID.init(uuidString:)))
    try #require(harness.store.roomID == second)

    let payload = try await harness.call(
      "mosaic_open_room",
      ["room_id": .string(first.uuidString)]
    )

    #expect(payload["opened"] == .bool(true))
    #expect(harness.store.roomID == first)
    #expect(!harness.store.canvas.nodes.isEmpty, "the demo room's tiles came back")
  }

  // MARK: - Workspaces

  /// Resizing a region on the canvas carries its tiles; the tool has to do the
  /// same, or an agent shrinking a workspace would strand what was inside it.
  @Test
  func updateWorkspaceCarriesItsTilesWhenTheRegionResizes() async throws {
    let harness = try await makeHarness()
    let region = try #require(harness.store.canvas.workspaces.first)
    let inside = harness.store.canvas.nodes.filter { region.contains($0.frame) }
    try #require(!inside.isEmpty)

    _ = try await harness.call(
      "mosaic_update_workspace",
      [
        "workspace_id": .string(region.id.uuidString),
        "width": .number(region.frame.width / 2),
        "height": .number(region.frame.height / 2),
      ]
    )

    let shrunk = try #require(harness.store.canvas.workspaces.first { $0.id == region.id })
    for node in inside {
      let moved = try #require(harness.store.canvas.nodes[id: node.id])
      #expect(
        shrunk.contains(moved.frame),
        "a tile that was inside stays inside"
      )
    }
  }

  @Test
  func deleteWorkspaceReportsWhatHappenedToTheTiles() async throws {
    let harness = try await makeHarness()
    let region = try #require(harness.store.canvas.workspaces.first)
    let contained = harness.store.canvas.nodes.filter { region.contains($0.frame) }.count
    try #require(contained > 0)

    let payload = try await harness.call(
      "mosaic_delete_workspace",
      ["workspace_id": .string(region.id.uuidString)]
    )

    #expect(payload["freed_tile_count"]?.numberValue == Double(contained))
    #expect(payload["deleted_tile_count"]?.numberValue == 0)
    #expect(harness.store.canvas.nodes.count >= contained)
  }

  // MARK: - Presentation

  /// The point of the presentation tools: an agent can put things on screen and
  /// read back what the user is looking at, without a screenshot.
  @Test
  func presentationToolsDriveTheWindowAndReadBackThroughReadCanvas() async throws {
    let harness = try await makeHarness()
    let region = try #require(harness.store.canvas.workspaces.first)
    let node = try #require(harness.store.canvas.nodes.first)

    _ = try await harness.call("mosaic_select_tiles", ["tile_ids": [.string(node.id.rawValue.uuidString)]])
    _ = try await harness.call("mosaic_set_background_style", ["style": "dots"])
    _ = try await harness.call("mosaic_set_camera", ["zoom": 2])
    _ = try await harness.call(
      "mosaic_present",
      ["workspace_id": .string(region.id.uuidString)]
    )

    let canvas = try await harness.call("mosaic_read_canvas")
    let presentation = try #require(canvas["presentation"])
    #expect(presentation["maximized_workspace_id"]?.stringValue == region.id.uuidString)
    #expect(presentation["background_style"]?.stringValue == "dots")
    let selected = try #require(presentation["selected_tile_ids"]?.arrayValue)
    #expect(selected.compactMap(\.stringValue) == [node.id.rawValue.uuidString])
    #expect(harness.store.canvas.viewport.zoom == 2)

    _ = try await harness.call("mosaic_present")
    #expect(!harness.store.canvas.isPresentingMaximize)
  }

  @Test
  func presentRefusesTwoTargetsAtOnce() async throws {
    let harness = try await makeHarness()
    let region = try #require(harness.store.canvas.workspaces.first)
    let node = try #require(harness.store.canvas.nodes.first)

    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call(
        "mosaic_present",
        [
          "tile_id": .string(node.id.rawValue.uuidString),
          "workspace_id": .string(region.id.uuidString),
        ]
      )
    }
  }

  /// One history, shared with the user — the agent undoes its own edit here,
  /// but ⌘Z would have reached the same step.
  @Test
  func undoStepsBackOverAnAgentEditAndRedoRestoresIt() async throws {
    let harness = try await makeHarness()
    await #expect(throws: MCPToolFailure.self) {
      _ = try await harness.call("mosaic_undo")
    }

    let created = try await harness.call("mosaic_create_tile", ["kind": "note", "title": "Draft"])
    let id = CanvasNodeID(
      rawValue: try #require(created["tile_id"]?.stringValue.flatMap(UUID.init(uuidString:)))
    )

    _ = try await harness.call("mosaic_undo")
    #expect(harness.store.canvas.nodes[id: id] == nil)

    _ = try await harness.call("mosaic_redo")
    #expect(harness.store.canvas.nodes[id: id] != nil)
  }
}
