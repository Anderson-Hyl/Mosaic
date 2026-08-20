import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import MosaicPersistence
import Testing

@testable import MosaicFeatures

/// Renaming a tile writes the name its title bar and sidebar row show.
/// Stickies still name themselves from the first line.
@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
@MainActor
struct TileRenameTests {
  private func readyStore() async throws -> TestStoreOf<AppFeature> {
    _ = try await RoomStore.seedDemoRoom()
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)
    return store
  }

  private func createTile(
    _ kind: CanvasNodeKind,
    in store: TestStoreOf<AppFeature>
  ) async throws -> CanvasNodeID {
    await store.send(.canvas(.createTile(kind: kind, at: CanvasPoint(x: 2_000, y: 2_000))))
    return try #require(store.state.canvas.selection.first)
  }

  @Test
  func renameUpdatesTitleDurablyAndUndoes() async throws {
    let store = try await readyStore()
    let nodeID = try await createTile(.terminal, in: store)
    let original = try #require(store.state.canvas.nodes[id: nodeID]?.title)

    await store.send(.renameTileTapped(nodeID))
    #expect(store.state.tileRename == TileRenameTarget(nodeID: nodeID, title: original))

    await store.send(.tileRenameSubmitted(title: "  Build box  "))
    #expect(store.state.tileRename == nil)
    #expect(store.state.canvas.nodes[id: nodeID]?.title == "Build box", "whitespace is trimmed")
    await store.finish()

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(
      reloaded.nodes.first { $0.id == nodeID }?.title == "Build box",
      "the name survives a reload"
    )

    await store.send(.undoRequested)
    #expect(store.state.canvas.nodes[id: nodeID]?.title == original)
    await store.finish()
  }

  @Test
  func anEmptyNameFallsBackToTheKindDefault() async throws {
    let store = try await readyStore()
    let nodeID = try await createTile(.terminal, in: store)

    await store.send(.renameTileTapped(nodeID))
    await store.send(.tileRenameSubmitted(title: "   "))
    #expect(store.state.canvas.nodes[id: nodeID]?.title == "Terminal")
    await store.finish()
  }

  @Test
  func aNoteCanBeRenamed() async throws {
    let store = try await readyStore()
    let nodeID = try await createTile(.note, in: store)
    await store.send(.renameTileTapped(nodeID))
    #expect(store.state.tileRename?.nodeID == nodeID)
    await store.send(.tileRenameSubmitted(title: "Standup"))
    #expect(store.state.canvas.nodes[id: nodeID]?.title == "Standup")
    await store.finish()
  }

  @Test
  func selfTitlingTilesAreNeverRenameTargets() async throws {
    let store = try await readyStore()
    let nodeID = try await createTile(.sticky, in: store)
    await store.send(.renameTileTapped(nodeID))
    #expect(store.state.tileRename == nil, "a sticky names itself from its first line")
    await store.finish()
  }

  @Test
  func cancellingLeavesTheTitleAlone() async throws {
    let store = try await readyStore()
    let nodeID = try await createTile(.terminal, in: store)
    let original = try #require(store.state.canvas.nodes[id: nodeID]?.title)

    await store.send(.renameTileTapped(nodeID))
    await store.send(.tileRenameCancelled)
    #expect(store.state.tileRename == nil)
    #expect(store.state.canvas.nodes[id: nodeID]?.title == original)
    await store.finish()
  }

  // MARK: - Menu entries

  @Test
  func theGearOffersRenameForEveryKindThatDoesNotSelfTitle() {
    for kind in CanvasNodeKind.allCases {
      let ids = CanvasWorkspaceViewController.tileSettingsEntries(
        kind: kind,
        currentDigit: nil,
        usedDigits: []
      ).compactMap(\.item?.id)
      #expect(
        ids.contains(CanvasWorkspaceViewController.renameTileItemID) == !kind.isSelfTitling,
        "\(kind)"
      )
    }
  }

  @Test
  func theSidebarTileRowOffersRenameForEveryKindThatDoesNotSelfTitle() {
    let rowID = SidebarID.tile(roomID: UUID(), tileID: UUID())
    let terminalIDs = SidebarViewController.contextMenuEntries(for: rowID, tileKind: .terminal)
      .compactMap(\.item?.id)
    #expect(terminalIDs.contains("rename-tile"))
    #expect(terminalIDs.contains("delete-tile"), "delete stays alongside rename")

    let noteIDs = SidebarViewController.contextMenuEntries(for: rowID, tileKind: .note)
      .compactMap(\.item?.id)
    #expect(noteIDs.contains("rename-tile"))
    let stickyIDs = SidebarViewController.contextMenuEntries(for: rowID, tileKind: .sticky)
      .compactMap(\.item?.id)
    #expect(stickyIDs.contains("rename-tile") == false)
    let textIDs = SidebarViewController.contextMenuEntries(for: rowID, tileKind: .text)
      .compactMap(\.item?.id)
    #expect(textIDs.contains("rename-tile") == false)
  }
}
