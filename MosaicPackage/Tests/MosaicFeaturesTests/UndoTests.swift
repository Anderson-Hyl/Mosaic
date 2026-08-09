import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import MosaicPersistence
import Testing

@testable import MosaicFeatures

/// Undo steps the durable canvas structure — tiles and workspaces — back
/// through the user's edits, and each restored state is written through, so
/// what undo shows is what a relaunch would load.
@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
@MainActor
struct UndoTests {
  private func readyStore() async -> TestStoreOf<AppFeature> {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)
    return store
  }

  @Test
  func aMoveUndoesAndRedoes() async throws {
    let store = await readyStore()
    let nodeID = try #require(store.state.canvas.nodes.first?.id)
    let original = try #require(store.state.canvas.nodes[id: nodeID]?.frame)
    let moved = CanvasRect(x: 900, y: 900, width: original.width, height: original.height)

    await store.send(.canvas(.nodesMoved([.init(id: nodeID, frame: moved)])))
    #expect(store.state.canvas.nodes[id: nodeID]?.frame == moved)

    await store.send(.undoRequested)
    #expect(store.state.canvas.nodes[id: nodeID]?.frame == original)

    await store.send(.redoRequested)
    #expect(store.state.canvas.nodes[id: nodeID]?.frame == moved)
    await store.finish()
  }

  /// The HANDOFF's oldest debt: deleting a tile was irreversible. Undo brings
  /// it back — including its row in the database, via the ordinary save.
  @Test
  func deletingATileIsNoLongerIrreversible() async throws {
    let store = await readyStore()
    let nodeID = try #require(store.state.canvas.nodes.first?.id)
    let nodeCount = store.state.canvas.nodes.count

    await store.send(.canvas(.selectionChanged([nodeID])))
    await store.send(.canvas(.deleteSelection))
    #expect(store.state.canvas.nodes.count == nodeCount - 1)

    await store.send(.undoRequested)
    await store.finish()
    #expect(store.state.canvas.nodes.count == nodeCount)
    #expect(store.state.canvas.nodes[id: nodeID] != nil)

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(
      reloaded.nodes.contains { $0.id == nodeID },
      "the restored tile is durable again"
    )
  }

  /// Undoing a workspace deletion must restore the *row*, not just the
  /// rectangle — `persistCanvas` re-creates missing workspace rows for
  /// exactly this path.
  @Test
  func deletingAWorkspaceUndoes() async throws {
    let store = await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)

    await store.send(.closeWorkspaceTapped(workspaceID: workspaceID))
    await store.send(.workspaceDeleteConfirmed(deleteTiles: false))
    await store.receive(\.outlineLoaded)
    #expect(store.state.canvas.workspaces.isEmpty)

    await store.send(.undoRequested)
    await store.finish()
    #expect(
      store.state.canvas.workspaces.contains { $0.id == workspaceID },
      "the region is back on the canvas"
    )

    let regions = try await RoomStore.loadRegions(
      roomID: try #require(store.state.roomID)
    )
    #expect(
      regions.contains { $0.id == workspaceID },
      "the workspace row was re-created by the write-through"
    )
  }

  @Test
  func selectionAndCameraChangesAreNotEdits() async throws {
    let store = await readyStore()
    let nodeID = try #require(store.state.canvas.nodes.first?.id)

    await store.send(.canvas(.selectionChanged([nodeID])))
    await store.send(
      .canvas(.viewportSettled(CanvasViewport(center: CanvasPoint(x: 500, y: 0), zoom: 2)))
    )

    #expect(store.state.undoStack.isEmpty, "nothing to undo — nothing was edited")
    await store.send(.undoRequested)
    #expect(
      store.state.canvas.viewport.center == CanvasPoint(x: 500, y: 0),
      "undo with an empty history changes nothing"
    )
    await store.finish()
  }

  @Test
  func aFreshEditClearsTheRedoStack() async throws {
    let store = await readyStore()
    let nodeID = try #require(store.state.canvas.nodes.first?.id)
    let original = try #require(store.state.canvas.nodes[id: nodeID]?.frame)
    let size = original.size

    await store.send(
      .canvas(.nodesMoved([.init(id: nodeID, frame: CanvasRect(origin: CanvasPoint(x: 900, y: 900), size: size))]))
    )
    await store.send(.undoRequested)
    #expect(!store.state.redoStack.isEmpty)

    await store.send(
      .canvas(.nodesMoved([.init(id: nodeID, frame: CanvasRect(origin: CanvasPoint(x: -900, y: -900), size: size))]))
    )
    #expect(store.state.redoStack.isEmpty, "history is a line, not a tree")
    await store.finish()
  }

  /// A deletion announces itself with the undo card, worded from the state
  /// before anything was removed; taking the undo clears the card and brings
  /// the tile back.
  @Test
  func deletionShowsTheUndoCardAndUndoTakesIt() async throws {
    let store = await readyStore()
    let node = try #require(store.state.canvas.nodes.first)

    await store.send(.canvas(.selectionChanged([node.id])))
    await store.send(.canvas(.deleteSelection))
    #expect(store.state.undoToast?.message == "Deleted “\(node.title)”")

    await store.send(.undoRequested)
    #expect(store.state.undoToast == nil, "undoing consumes the card")
    #expect(store.state.canvas.nodes[id: node.id] != nil)
    await store.finish()
  }

  /// Deleting several tiles counts them, a second deletion bumps the card's
  /// revision (so its timer restarts), and the timeout clears it.
  @Test
  func undoCardCountsRevisesAndTimesOut() async throws {
    let store = await readyStore()
    let ids = store.state.canvas.nodes.map(\.id)
    try #require(ids.count >= 3)

    await store.send(.canvas(.selectionChanged(Set(ids.prefix(2)))))
    await store.send(.canvas(.deleteSelection))
    #expect(store.state.undoToast?.message == "Deleted 2 tiles")
    #expect(store.state.undoToast?.revision == 1)

    await store.send(.canvas(.selectionChanged([ids[2]])))
    await store.send(.canvas(.deleteSelection))
    #expect(store.state.undoToast?.revision == 2, "each deletion is a fresh card")

    await store.send(.undoToastDismissed)
    #expect(store.state.undoToast == nil)
    await store.finish()
  }

  /// Deleting a workspace earns the card too — undoing one is exactly the
  /// path `persistCanvas`'s row re-creation exists for.
  @Test
  func workspaceDeletionShowsTheUndoCard() async throws {
    let store = await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)
    let name = try #require(
      store.state.canvas.workspaces.first { $0.id == workspaceID }?.name
    )

    await store.send(.closeWorkspaceTapped(workspaceID: workspaceID))
    #expect(store.state.undoToast == nil, "asking is not deleting")

    await store.send(.workspaceDeleteConfirmed(deleteTiles: false))
    #expect(store.state.undoToast?.message == "Deleted workspace “\(name)”")
    await store.finish()
  }
}
