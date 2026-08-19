import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import IdentifiedCollections
import MosaicCore
import MosaicPersistence
import Testing

@testable import MosaicFeatures

@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
@MainActor
struct AgentCommandTests {
  /// Seeds the demo room and opens a store on it, the way the app does after
  /// launch — agent commands only ever run against a loaded room.
  private func makeStore() async throws -> TestStoreOf<AppFeature> {
    let snapshot = try await RoomStore.seedDemoRoom()
    let outline = try await RoomStore.loadOutline()
    let store = TestStore(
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
        isLobby: snapshot.isLobby,
        activeWorkspaceID: snapshot.workspaceID,
        activeWorkspaceDirectory: snapshot.workspaceDirectory,
        roomDirectory: snapshot.roomDirectory,
        outline: outline
      )
    ) {
      AppFeature()
    }
    store.exhaustivity = .off
    return store
  }

  @Test
  func createNoteOnFreeCanvasAvoidsExistingWorkAndPersists() async throws {
    let store = try await makeStore()
    let id = CanvasNodeID(rawValue: UUID(100))

    await store.send(
      .agent(.createTile(id: id, kind: .note, workspaceID: nil, title: "Plan", content: "- step 1"))
    )

    let node = try #require(store.state.canvas.nodes[id: id])
    #expect(node.kind == .note)
    #expect(node.title == "Plan")
    // Free means free: outside every region, overlapping no tile.
    #expect(store.state.canvas.workspaces.region(containing: node.frame) == nil)
    for other in store.state.canvas.nodes where other.id != id {
      #expect(!other.frame.intersects(node.frame))
    }
    // Creation is an edit; ⌘Z must be able to take it back.
    #expect(store.state.undoStack.count == 1)

    await store.finish()
    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    let persisted = try #require(reloaded.nodes.first { $0.id == id })
    #expect(persisted.content == "- step 1")
  }

  @Test
  func createNoteInLaidOutWorkspaceSnapsToASlot() async throws {
    let store = try await makeStore()
    let region = try #require(store.state.canvas.workspaces.first)
    let id = CanvasNodeID(rawValue: UUID(100))

    await store.send(
      .agent(.createTile(id: id, kind: .note, workspaceID: region.id, title: "Notes", content: ""))
    )

    let node = try #require(store.state.canvas.nodes[id: id])
    #expect(region.contains(node.frame))
    // The seeded region lays out in halves; landing there means taking a slot,
    // exactly as a user drop would.
    let slots = region.layout.slots(in: region.frame)
    #expect(slots.contains(node.frame))

    await store.finish()
    // Membership is recomputed on save, so the outline must count it.
    let outline = try await RoomStore.loadOutline()
    let workspace = try #require(
      outline.first { $0.id == store.state.roomID }?.workspaces.first { $0.id == region.id }
    )
    #expect(workspace.tileCount == 3)
  }

  @Test
  func updateNoteRewritesTitleAndContentDurably() async throws {
    let store = try await makeStore()
    // First seeded demo tile is the "Readme" note.
    let id = CanvasNodeID(rawValue: UUID(2))

    await store.send(.agent(.updateTile(id: id, title: "Readme v2", content: "Updated")))

    #expect(store.state.canvas.nodes[id: id]?.title == "Readme v2")
    #expect(store.state.canvas.nodes[id: id]?.content == "Updated")

    await store.finish()
    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    let note = try #require(reloaded.nodes.first { $0.id == id })
    #expect(note.title == "Readme v2")
    #expect(note.content == "Updated")
  }

  /// Every kind has a title, but a body is a note's alone — a terminal is a
  /// window onto a process, and giving it content would invent state nothing
  /// renders.
  @Test
  func updateTileRetitlesAnyKindButOnlyANoteTakesContent() async throws {
    let store = try await makeStore()
    // Second seeded demo tile is the "Repo shell" terminal.
    let id = CanvasNodeID(rawValue: UUID(3))
    let before = try #require(store.state.canvas.nodes[id: id])
    #expect(before.kind == .terminal)

    await store.send(.agent(.updateTile(id: id, title: "Build shell", content: "Hijacked")))

    #expect(store.state.canvas.nodes[id: id]?.title == "Build shell")
    #expect(store.state.canvas.nodes[id: id]?.content == before.content)
    await store.finish()
  }

  @Test
  func createWorkspacePlacesRegionAndUpdatesOutline() async throws {
    let store = try await makeStore()
    let roomID = try #require(store.state.roomID)
    let id = UUID(200)

    await store.send(
      .agent(.createWorkspace(id: id, roomID: roomID, name: "Docs", directoryPath: nil))
    )
    await store.receive(\.outlineLoaded)
    await store.receive(\.canvas.regionsLoaded)
    await store.receive(\.canvas.focusRegion)
    await store.finish()

    let region = try #require(store.state.canvas.workspaces.first { $0.id == id })
    #expect(!region.frame.isEmpty)
    #expect(
      store.state.outline.first { $0.id == store.state.roomID }?.workspaces.contains { $0.id == id }
        == true
    )
    // The camera moved to show the new region.
    #expect(store.state.canvas.viewport.center == region.frame.center)
  }

  @Test
  func focusWorkspaceCentersTheViewport() async throws {
    let store = try await makeStore()
    let region = try #require(store.state.canvas.workspaces.first)

    await store.send(.agent(.focusWorkspace(workspaceID: region.id)))
    await store.receive(\.canvas.focusRegion)

    #expect(store.state.canvas.viewport.center == region.frame.center)
  }

  /// A settled camera cut is durable; a transient frame is not. Both update
  /// the live viewport the user (and `read_canvas`) sees.
  @Test
  func setCameraPersistsOnlyWhenSettled() async throws {
    let store = try await makeStore()
    let roomID = try #require(store.state.roomID)
    let before = store.state.canvas.viewport
    let transient = CanvasViewport(center: CanvasPoint(x: 50, y: 60), zoom: 1.4)
    let settled = CanvasViewport(center: CanvasPoint(x: 70, y: 80), zoom: 1.8)

    await store.send(.agent(.setCamera(viewport: transient, settled: false)))
    await store.receive(\.canvas.viewportMoved)
    #expect(store.state.canvas.viewport.center == transient.center)
    #expect(store.state.canvas.viewport.zoom == transient.zoom)
    await store.finish()

    let afterTransient = try await RoomStore.loadOrCreateActiveRoom()
    #expect(afterTransient.roomID == roomID)
    #expect(afterTransient.viewport.center == before.center)
    #expect(afterTransient.viewport.zoom == before.zoom)

    await store.send(.agent(.setCamera(viewport: settled, settled: true)))
    await store.receive(\.canvas.viewportSettled)
    #expect(store.state.canvas.viewport.center == settled.center)
    await store.finish()

    let afterSettled = try await RoomStore.loadOrCreateActiveRoom()
    #expect(afterSettled.viewport.center == settled.center)
    #expect(afterSettled.viewport.zoom == settled.zoom)
  }

  /// Pointing the camera is not an edit: it shows the user something, it does
  /// not change what is stored, so it must not consume a ⌘Z.
  @Test
  func focusTileCentersTheViewportWithoutAnUndoStep() async throws {
    let store = try await makeStore()
    let node = try #require(store.state.canvas.nodes.first)

    await store.send(.agent(.focusTile(id: node.id)))
    await store.receive(\.canvas.focusTile)

    #expect(store.state.canvas.viewport.center == node.frame.center)
    #expect(store.state.canvas.selection == [node.id])
    #expect(store.state.canvas.focusedNodeID == node.id)
    #expect(store.state.undoStack.isEmpty)
    await store.finish()
  }

  /// The chord is durable tile data, so an agent's assignment persists and
  /// steps back under ⌘Z exactly like the settings menu's.
  @Test
  func setTileShortcutPersistsAndUndoes() async throws {
    let store = try await makeStore()
    let first = try #require(store.state.canvas.nodes.first?.id)
    let second = try #require(store.state.canvas.nodes.dropFirst().first?.id)

    await store.send(.agent(.setTileShortcut(id: first, digit: 6)))
    #expect(store.state.canvas.nodes[id: first]?.shortcutDigit == 6)
    #expect(store.state.undoStack.count == 1)
    await store.finish()

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.nodes.first { $0.id == first }?.shortcutDigit == 6)

    // Room-unique through this path too: the digit moves, it never forks.
    await store.send(.agent(.setTileShortcut(id: second, digit: 6)))
    #expect(store.state.canvas.nodes[id: second]?.shortcutDigit == 6)
    #expect(store.state.canvas.nodes[id: first]?.shortcutDigit == nil)

    await store.send(.undoRequested)
    #expect(store.state.canvas.nodes[id: first]?.shortcutDigit == 6)
    #expect(store.state.canvas.nodes[id: second]?.shortcutDigit == nil)
    await store.finish()
  }

  // MARK: - Structure

  /// A room the user cannot see is not a room they got. Creating one opens it,
  /// and its first workspace has to be *drawn*, not merely listed.
  @Test
  func createRoomOpensItWithAPlacedWorkspace() async throws {
    let store = try await makeStore()
    let roomID = UUID(300)
    let workspaceID = UUID(301)
    let outgoing = try #require(store.state.roomID)

    await store.send(
      .agent(
        .createRoom(
          id: roomID,
          workspaceID: workspaceID,
          name: "Docs Room",
          workspaceName: "Docs",
          directoryPath: nil,
          opens: true
        )
      )
    )
    await store.receive(\.outlineLoaded)
    await store.receive(\.agent)
    await store.receive(\.workspaceSelected)
    await store.receive(\.workspaceActivated)
    await store.finish()

    #expect(store.state.roomID == roomID)
    #expect(store.state.roomID != outgoing, "the canvas actually switched")
    let region = try #require(store.state.canvas.workspaces.first { $0.id == workspaceID })
    #expect(!region.frame.isEmpty, "a zero frame would leave it invisible on its own canvas")
    #expect(store.state.canvas.nodes.isEmpty)
    #expect(store.state.undoStack.isEmpty, "a different room is a different history")
  }

  @Test
  func updateWorkspaceRenamesRelaysOutLayoutAndMovesTheRegion() async throws {
    let store = try await makeStore()
    let region = try #require(store.state.canvas.workspaces.first)
    let moved = CanvasRect(x: 1_000, y: 1_000, width: 800, height: 600)

    await store.send(
      .agent(
        .updateWorkspace(
          id: region.id,
          name: "Reference",
          summary: "Docs and notes",
          layout: .quadrants,
          accent: .orange,
          frame: moved
        )
      )
    )
    // Geometry first, so the layout lays its slots out in the final frame and
    // no later whole-array update reverts the targeted edits.
    await store.receive(\.canvas.regionsChanged)
    await store.receive(\.canvas.nodesMoved)
    await store.receive(\.canvas.regionLayoutChanged)
    await store.receive(\.canvas.regionAccentChanged)
    await store.receive(\.workspaceRenameSubmitted)
    await store.receive(\.outlineLoaded)
    await store.finish()

    let updated = try #require(store.state.canvas.workspaces.first { $0.id == region.id })
    #expect(updated.name == "Reference")
    #expect(updated.summary == "Docs and notes")
    #expect(updated.layout == .quadrants)
    #expect(updated.accent == .orange)
    #expect(updated.frame == moved)
    // The sidebar reads the outline, not the canvas.
    let outline = try await RoomStore.loadOutline()
    #expect(
      outline.first { $0.id == store.state.roomID }?.workspaces.first { $0.id == region.id }?.name
        == "Reference"
    )
  }

  @Test
  func deleteWorkspaceFreesItsTilesUnlessAskedToRemoveThem() async throws {
    let store = try await makeStore()
    let region = try #require(store.state.canvas.workspaces.first)
    let inside = store.state.canvas.nodes.filter { region.contains($0.frame) }.map(\.id)
    try #require(!inside.isEmpty)

    await store.send(.agent(.deleteWorkspace(id: region.id, deleteTiles: false)))
    await store.receive(\.workspaceDeleteConfirmed)

    #expect(!store.state.canvas.workspaces.contains { $0.id == region.id })
    for id in inside {
      #expect(store.state.canvas.nodes[id: id] != nil, "the tiles outlive the region")
    }
    // Deletions announce themselves, and ⌘Z takes them back.
    #expect(store.state.undoToast != nil)
    await store.send(.undoRequested)
    #expect(store.state.canvas.workspaces.contains { $0.id == region.id })
    await store.finish()
  }

  @Test
  func moveTileChangesWorkspaceMembershipByGeometry() async throws {
    let store = try await makeStore()
    let region = try #require(store.state.canvas.workspaces.first)
    let id = try #require(
      store.state.canvas.nodes.first { region.contains($0.frame) }?.id
    )

    await store.send(
      .agent(
        .moveTile(
          id: id,
          frame: CanvasRect(x: 4_000, y: 4_000, width: 240, height: 160),
          raise: true
        )
      )
    )
    await store.receive(\.canvas.nodesMoved)
    await store.receive(\.canvas.nodesReordered)
    await store.finish()

    let node = try #require(store.state.canvas.nodes[id: id])
    #expect(store.state.canvas.workspaces.region(containing: node.frame) == nil)
    #expect(store.state.canvas.nodes.last?.id == id, "raised means drawn last")
    // Forwarded to `.canvas(.nodesMoved)` / `.nodesReordered`, which carry the
    // memento — one command must not push two.
    #expect(store.state.undoStack.count == 2)
  }

  // MARK: - Presentation

  /// `toggleMaximized` means "the button was pressed". An agent asking for
  /// fullscreen twice must not close what it just opened.
  @Test
  func presentIsIdempotentAndExitsOnNil() async throws {
    let store = try await makeStore()
    let node = try #require(store.state.canvas.nodes.first)

    await store.send(.agent(.present(.tile(node.id))))
    await store.receive(\.canvas.toggleMaximized)
    #expect(store.state.canvas.maximizedNodeID == node.id)

    await store.send(.agent(.present(.tile(node.id))))
    #expect(store.state.canvas.maximizedNodeID == node.id, "asking again keeps it up")

    await store.send(.agent(.present(nil)))
    await store.receive(\.canvas.exitMaximized)
    #expect(!store.state.canvas.isPresentingMaximize)
    #expect(store.state.undoStack.isEmpty, "looking at something is not an edit")
    await store.finish()
  }

  /// A workspace opening while a tile fills the window would sit underneath it.
  @Test
  func presentingAWorkspaceDropsATilePresentationFirst() async throws {
    let store = try await makeStore()
    let node = try #require(store.state.canvas.nodes.first)
    let region = try #require(store.state.canvas.workspaces.first)

    await store.send(.agent(.present(.tile(node.id))))
    await store.receive(\.canvas.toggleMaximized)
    await store.send(.agent(.present(.workspace(region.id))))
    await store.receive(\.canvas.exitMaximized)
    await store.receive(\.canvas.toggleRegionMaximized)

    #expect(store.state.canvas.maximizedNodeID == nil)
    #expect(store.state.canvas.maximizedRegionID == region.id)
    await store.finish()
  }

  @Test
  func undoAndRedoWalkTheSameHistoryTheUserDoes() async throws {
    let store = try await makeStore()
    let id = CanvasNodeID(rawValue: UUID(400))

    await store.send(
      .agent(.createTile(id: id, kind: .note, workspaceID: nil, title: "Draft", content: ""))
    )
    try #require(store.state.canvas.nodes[id: id] != nil)

    await store.send(.agent(.undo))
    await store.receive(\.undoRequested)
    #expect(store.state.canvas.nodes[id: id] == nil)

    await store.send(.agent(.redo))
    await store.receive(\.redoRequested)
    #expect(store.state.canvas.nodes[id: id] != nil)
    await store.finish()
  }

  /// Last line of defense — the tool rejects these before they ever reach the
  /// store, but ⌘0 and ⌘12 are not chords the key monitor can ever deliver, so
  /// the reducer must not record them either.
  @Test
  func setTileShortcutRefusesDigitsOutsideTheChord() async throws {
    let store = try await makeStore()
    let id = try #require(store.state.canvas.nodes.first?.id)

    await store.send(.agent(.setTileShortcut(id: id, digit: 0)))
    #expect(store.state.canvas.nodes[id: id]?.shortcutDigit == nil)

    await store.send(.agent(.setTileShortcut(id: id, digit: 12)))
    #expect(store.state.canvas.nodes[id: id]?.shortcutDigit == nil)
    await store.finish()
  }
}
