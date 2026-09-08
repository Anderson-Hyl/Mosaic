import ComposableArchitecture
import CustomDump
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
  private func readyStore(
    saveSequence: CanvasSaveSequence = CanvasSaveSequence()
  ) async throws -> TestStoreOf<AppFeature> {
    _ = try await RoomStore.seedDemoRoom()
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    } withDependencies: {
      $0.canvasSaveSequence = saveSequence
    }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)
    return store
  }

  @Test
  func editingSupersedesAnOlderSnapshotThatStartsAfterwards() async throws {
    let sequence = CanvasSaveSequence()
    let store = try await readyStore(saveSequence: sequence)
    let original = try await RoomStore.loadOrCreateActiveRoom()
    let workspaceID = try #require(store.state.activeWorkspaceID)
    let pending = sequence.next(roomID: original.roomID)

    await store.send(.canvas(.regionAccentChanged(id: workspaceID, accent: .orange)))
    await store.finish()
    try await RoomStore.persistCanvas(
      roomID: original.roomID, viewport: original.viewport,
      backgroundStyle: original.backgroundStyle, workspaces: original.workspaces,
      nodes: original.nodes, pruneMissingWorkspaces: true, saveToken: pending
    )

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    expectNoDifference(reloaded.workspaces.first { $0.id == workspaceID }?.accent, .orange)
  }

  @Test
  func preparingForTerminationInvalidatesPendingSnapshots() async throws {
    let sequence = CanvasSaveSequence()
    let store = try await readyStore(saveSequence: sequence)
    let original = try await RoomStore.loadOrCreateActiveRoom()
    let pending = sequence.next(roomID: original.roomID)

    await store.send(.prepareForTermination)
    await store.finish()
    var finalNodes = original.nodes
    finalNodes[0].title = "Final saved edit"
    try await RoomStore.persistCanvas(
      roomID: original.roomID, viewport: original.viewport,
      backgroundStyle: original.backgroundStyle, workspaces: original.workspaces,
      nodes: finalNodes, pruneMissingWorkspaces: true
    )
    try await RoomStore.persistCanvas(
      roomID: original.roomID, viewport: original.viewport,
      backgroundStyle: original.backgroundStyle, workspaces: original.workspaces,
      nodes: original.nodes, pruneMissingWorkspaces: true, saveToken: pending
    )

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    expectNoDifference(reloaded.nodes, finalNodes)
  }

  @Test
  func pickingALayoutDoesNotRewriteTheActiveWorkspaceRecord() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)

    await store.send(.canvas(.regionLayoutChanged(id: workspaceID, layout: .quadrants)))
    await store.finish()

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(
      reloaded.workspacePresentations.first { $0.id == workspaceID }?.layout == .halves,
      "legacy layout is a compatibility projection, not the workspace identity record"
    )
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
  func pickingAWorkspaceWallpaperDoesNotRewriteTheActiveWorkspaceRecord() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)

    await store.send(.canvas(.regionWallpaperChanged(id: workspaceID, wallpaper: .navy)))
    await store.finish()

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(
      reloaded.workspacePresentations.first { $0.id == workspaceID }?.wallpaper != .navy,
      "legacy wallpaper is a compatibility projection, not persisted hub identity"
    )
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

  /// Region geometry remains an in-memory compatibility projection during the
  /// data-truth cutover; the durable anchor is not rewritten from that frame.
  @Test
  func movingARegionDoesNotRewriteTheWorkspaceAnchor() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)
    var region = try #require(store.state.canvas.workspaces.first { $0.id == workspaceID })
    region.frame = region.frame.offset(by: CanvasPoint(x: 120, y: -80))

    await store.send(.canvas(.regionsChanged([region])))
    await store.finish()

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(
      reloaded.workspacePresentations.first { $0.id == workspaceID }?.frame != region.frame,
      "legacy frame movement cannot become the workspace's durable anchor"
    )
    #expect(
      reloaded.workspaces.first { $0.id == workspaceID }?.anchor
        == CanvasPoint(x: 370, y: -10)
    )
  }
}
