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
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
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
        activeWorkspaceID: snapshot.workspaceID,
        activeWorkspaceDirectory: snapshot.workspaceDirectory,
        roomDirectory: snapshot.roomDirectory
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
      .agent(.createNote(id: id, workspaceID: nil, title: "Plan", content: "- step 1"))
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
      .agent(.createNote(id: id, workspaceID: region.id, title: "Notes", content: ""))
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
    let workspace = try #require(outline.first?.workspaces.first { $0.id == region.id })
    #expect(workspace.tileCount == 3)
  }

  @Test
  func updateNoteRewritesTitleAndContentDurably() async throws {
    let store = try await makeStore()
    // First seeded demo tile is the "Readme" note.
    let id = CanvasNodeID(rawValue: UUID(2))

    await store.send(.agent(.updateNote(id: id, title: "Readme v2", content: "Updated")))

    #expect(store.state.canvas.nodes[id: id]?.title == "Readme v2")
    #expect(store.state.canvas.nodes[id: id]?.content == "Updated")

    await store.finish()
    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    let note = try #require(reloaded.nodes.first { $0.id == id })
    #expect(note.title == "Readme v2")
    #expect(note.content == "Updated")
  }

  @Test
  func updateNoteRefusesNonNoteTiles() async throws {
    let store = try await makeStore()
    // Second seeded demo tile is the "Repo shell" terminal.
    let id = CanvasNodeID(rawValue: UUID(3))
    let before = try #require(store.state.canvas.nodes[id: id])
    #expect(before.kind == .terminal)

    await store.send(.agent(.updateNote(id: id, title: "Hijacked", content: nil)))

    #expect(store.state.canvas.nodes[id: id]?.title == before.title)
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
    #expect(store.state.outline.first?.workspaces.contains { $0.id == id } == true)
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
}
