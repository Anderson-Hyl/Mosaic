import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import MosaicPersistence
import Testing

@testable import MosaicFeatures

/// Which canvas edits reach the database.
///
/// `persistCanvas` writes the whole canvas, so any action that triggers a save
/// flushes everything pending. That is exactly what made this class of bug easy
/// to miss: a layout pick or a raise-to-front looked durable right up until it
/// was the *last* thing you did before quitting. These tests pin each action to
/// a save of its own.
@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
@MainActor
struct CanvasPersistenceTests {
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
  func pickingALayoutIsWrittenOnItsOwn() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)

    await store.send(.canvas(.regionLayoutChanged(id: workspaceID, layout: .quadrants)))
    await store.finish()

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.workspaces.first { $0.id == workspaceID }?.layout == .quadrants)
  }

  /// A layout pick also moves every tile inside the region. Saving the layout
  /// without the frames it produced would reload into a mismatched canvas.
  @Test
  func theTilesALayoutReflowedAreWrittenWithIt() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)

    await store.send(.canvas(.regionLayoutChanged(id: workspaceID, layout: .quadrants)))
    await store.finish()
    let inMemory = Dictionary(
      uniqueKeysWithValues: store.state.canvas.nodes.map { ($0.id, $0.frame) }
    )

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(!reloaded.nodes.isEmpty)
    for node in reloaded.nodes {
      #expect(node.frame == inMemory[node.id], "\(node.title) reloaded at a different frame")
    }
  }

  /// Clicking a tile raises it to the front, and that draw order *is* the
  /// persisted `zIndex`.
  @Test
  func raisingATileToTheFrontIsWritten() async throws {
    let store = try await readyStore()
    let order = store.state.canvas.nodes.map(\.id)
    try #require(order.count > 1)
    let raised = Array(order.dropFirst()) + [order[0]]

    await store.send(.canvas(.nodesReordered(raised)))
    await store.finish()

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.nodes.map(\.id) == raised)
  }

  /// The color is a durable label, not view state.
  @Test
  func pickingAColorIsWrittenOnItsOwn() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)

    await store.send(.canvas(.regionAccentChanged(id: workspaceID, accent: .orange)))
    await store.finish()

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.workspaces.first { $0.id == workspaceID }?.accent == .orange)
  }

  @Test
  func pickingAWorkspaceWallpaperIsWrittenOnItsOwn() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)

    await store.send(.canvas(.regionWallpaperChanged(id: workspaceID, wallpaper: .navy)))
    await store.finish()

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.workspaces.first { $0.id == workspaceID }?.wallpaper == .navy)
    #expect(reloaded.backgroundStyle == .grid)
  }

  /// The rename sheet edits both fields; both must land in the database and in
  /// the canvas region driving the title strips.
  @Test
  func renamingAWorkspaceWritesNameAndSummary() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)

    await store.send(.renameWorkspaceTapped(workspaceID: workspaceID))
    #expect(store.state.workspaceRename?.workspaceID == workspaceID)
    #expect(
      store.state.workspaceRename?.name == "Project",
      "the sheet opens prefilled with what the workspace currently says"
    )

    await store.send(.workspaceRenameSubmitted(name: "Shipping", summary: "Release work"))
    #expect(store.state.workspaceRename == nil)
    await store.receive(\.outlineLoaded)
    await store.finish()

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    let workspace = try #require(reloaded.workspaces.first { $0.id == workspaceID })
    #expect(workspace.name == "Shipping")
    #expect(workspace.summary == "Release work")
    #expect(store.state.canvas.workspaces.first { $0.id == workspaceID }?.name == "Shipping")
    #expect(
      store.state.outline.first { $0.id == store.state.roomID }?.workspaces.first?.name
        == "Shipping"
    )
  }

  /// Region geometry is authored on the canvas, so it has to travel back.
  @Test
  func movingARegionIsWritten() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)
    var region = try #require(store.state.canvas.workspaces.first { $0.id == workspaceID })
    region.frame = region.frame.offset(by: CanvasPoint(x: 120, y: -80))

    await store.send(.canvas(.regionsChanged([region])))
    await store.finish()

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.workspaces.first { $0.id == workspaceID }?.frame == region.frame)
  }
}
