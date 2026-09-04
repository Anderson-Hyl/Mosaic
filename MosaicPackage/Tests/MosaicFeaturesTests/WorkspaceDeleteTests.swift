import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCanvas
import MosaicCore
import MosaicPersistence
import Testing

@testable import MosaicFeatures

/// Closing a workspace is a confirmed deletion: the close button only opens
/// the confirmation, and the confirmation decides what happens to the tiles.
@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
@MainActor
struct WorkspaceDeleteTests {
  private func readyStore() async throws -> TestStoreOf<AppFeature> {
    _ = try await RoomStore.seedDemoRoom()
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)
    return store
  }

  @Test
  func tappingCloseOnlyOpensTheConfirmation() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)
    let regionsBefore = store.state.canvas.workspaces
    let nodesBefore = store.state.canvas.nodes

    await store.send(.closeWorkspaceTapped(workspaceID: workspaceID))

    let target = try #require(store.state.workspaceDelete)
    #expect(target.workspaceID == workspaceID)
    #expect(target.tileCount == 2, "the seed puts two tiles inside the region")
    #expect(store.state.canvas.workspaces == regionsBefore, "asking deletes nothing")
    #expect(store.state.canvas.nodes == nodesBefore)

    await store.send(.workspaceDeleteCancelled)
    #expect(store.state.workspaceDelete == nil)
    #expect(store.state.canvas.workspaces == regionsBefore, "cancel deletes nothing either")
  }

  @Test
  func confirmingKeepsTheTilesWhenAskedTo() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)
    let nodeCount = store.state.canvas.nodes.count

    await store.send(.closeWorkspaceTapped(workspaceID: workspaceID))
    await store.send(.workspaceDeleteConfirmed(deleteTiles: false))
    await store.receive(\.outlineLoaded)
    await store.finish()

    #expect(store.state.canvas.workspaces.isEmpty, "the region is gone from the canvas")
    #expect(store.state.canvas.nodes.count == nodeCount, "the tiles stay put")
    #expect(
      store.state.activeWorkspaceID == nil,
      "the deleted workspace cannot stay active"
    )

    // Durable: the workspace row is gone, its former tiles are free.
    let outline = try await RoomStore.loadOutline()
    let room = try #require(outline.first { $0.id == store.state.roomID })
    #expect(room.workspaces.isEmpty == true)
    #expect(
      room.freeTileCount == nodeCount,
      "every surviving tile is free now that the only workspace is gone"
    )
    // Reload must not mistake a workspace-less room for an empty database —
    // it backfills a bare workspace rather than re-seeding the demo.
    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.nodes.count == nodeCount, "no re-seed over the user's canvas")
  }

  @Test
  func confirmingCanDeleteTheTilesToo() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)
    let region = try #require(
      store.state.canvas.workspaces.first { $0.id == workspaceID }
    )
    let insideCount = store.state.canvas.nodes.filter { $0.workspaceID == region.id }.count
    let outsideCount = store.state.canvas.nodes.count - insideCount
    #expect(insideCount > 0)

    await store.send(.closeWorkspaceTapped(workspaceID: workspaceID))
    await store.send(.workspaceDeleteConfirmed(deleteTiles: true))
    await store.receive(\.outlineLoaded)
    await store.finish()

    #expect(store.state.canvas.nodes.count == outsideCount, "only the free tiles survive")

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.nodes.count == outsideCount, "the deletion is durable")
  }

  @Test
  func deleteTilesLeavesOverlappingFreeTileOutsideCompatibilityFrame() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)
    let region = try #require(
      store.state.canvas.workspaces.first { $0.id == workspaceID }
    )
    let freeOutside = try #require(
      store.state.canvas.nodes.first { node in
        node.workspaceID == nil && !region.frame.contains(node.frame.center)
      }
    )
    let overlapping = CanvasRect(
      x: region.frame.midX - 40,
      y: region.frame.midY - 40,
      width: 80,
      height: 80
    )
    await store.send(
      .canvas(.nodesMoved([CanvasNodeFrameUpdate(id: freeOutside.id, frame: overlapping)]))
    )
    #expect(region.frame.intersects(overlapping))
    #expect(store.state.canvas.nodes[id: freeOutside.id]?.workspaceID == nil)

    let freeID = freeOutside.id
    await store.send(.closeWorkspaceTapped(workspaceID: workspaceID))
    await store.send(.workspaceDeleteConfirmed(deleteTiles: true))
    await store.receive(\.outlineLoaded)
    await store.finish()

    let survivor = try #require(store.state.canvas.nodes[id: freeID])
    #expect(survivor.workspaceID == nil)
    #expect(survivor.frame == overlapping)
    #expect(region.frame.intersects(survivor.frame))
  }
}
