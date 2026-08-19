import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import MosaicPersistence
import Testing

@testable import MosaicFeatures

@Suite
@MainActor
struct GitTileTests {
  @Test
  func aDroppedGitCheckoutPinsTheRoot() {
    let file = DroppedFile(path: "/tmp/checkout", title: "checkout", kind: .git)
    #expect(
      CanvasFeature.droppedContent(for: file)
        == GitTileConfiguration(rootPath: "/tmp/checkout").contentValue
    )
  }

  @Test
  func theCreateMenuOffersAGitTile() {
    let ids = CanvasWorkspaceViewController.createMenuEntries(
      region: nil,
      isPresentingMaximize: false
    ).compactMap(\.item?.id)
    #expect(ids.contains(CanvasNodeKind.git.rawValue))
    #expect(ids.contains(CanvasWorkspaceViewController.worktreeItemID))
  }

  @Test
  func agentContentForAGitTileIsNormalized() {
    #expect(AppFeature.storedContent(for: .git, "garbage") == "")
    let configuration = GitTileConfiguration(rootPath: "/tmp/repo")
    #expect(
      AppFeature.storedContent(for: .git, configuration.contentValue)
        == configuration.contentValue
    )
    let selected = GitTileConfiguration(selectedItem: "commit:abc1234")
    #expect(
      AppFeature.storedContent(for: .git, selected.contentValue) == selected.contentValue
    )
  }

  @Test
  func defaultTitleAndSize() {
    #expect(defaultTitle(for: .git) == "Git")
    let size = defaultSize(for: .git)
    #expect(size.width >= 520)
    #expect(size.height >= 360)
  }

  @Test
  func sidebarSymbol() {
    #expect(SidebarViewController.tileSymbol(for: .git) == "arrow.triangle.branch")
  }

  @Test
  func anUnpinnedGitTileProbesTheInheritedDirectory() {
    #expect(
      GitTileConfiguration().resolvedProbePath(
        base: TileDirectory.inherited(workspace: nil, room: "/Users/me/project")
          ?? "/should-not-use"
      ) == "/Users/me/project"
    )
  }

  @Test
  func gearCopyNamesAPinnedFolder() {
    #expect(
      CanvasWorkspaceViewController.gitDirectoryHelper(source: .pin)
        .contains("Pinned")
    )
    #expect(
      CanvasWorkspaceViewController.gitDirectoryHelper(source: .workspace)
        .contains("workspace")
    )
  }
}

@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    $0.continuousClock = ImmediateClock()
    try $0.bootstrapDatabase()
  }
)
@MainActor
struct GitTilePlacementTests {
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
  func followContainerClearsAPin() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.createTile(kind: .git, at: CanvasPoint(x: 2_000, y: 2_000))))
    let nodeID = try #require(store.state.canvas.selection.first)
    let pinned = GitTileConfiguration(rootPath: "/tmp/old-repo").contentValue
    await store.send(.canvas(.nodeContentChanged(nodeID, pinned)))

    await store.send(.gitFollowContainer(nodeID))
    let content = try #require(store.state.canvas.nodes[id: nodeID]?.content)
    #expect(GitTileConfiguration.parse(content: content).isPinned == false)
    await store.finish()
  }

  @Test
  func followContainerIgnoresAnUnpinnedTile() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.createTile(kind: .git, at: CanvasPoint(x: 2_000, y: 2_000))))
    let nodeID = try #require(store.state.canvas.selection.first)
    await store.send(.gitFollowContainer(nodeID))
    #expect(store.state.canvas.nodes[id: nodeID]?.content == "")
    await store.finish()
  }

  @Test
  func movingIntoAWorkspacePlacesTheTileAndClearsThePin() async throws {
    let store = try await readyStore()
    let destination = CanvasWorkspaceRegion(
      id: UUID(),
      name: "API",
      directoryPath: "/tmp/api",
      frame: CanvasRect(x: 0, y: 0, width: 800, height: 600)
    )
    await store.send(.canvas(.regionsChanged(store.state.canvas.workspaces + [destination])))
    await store.send(.canvas(.createTile(kind: .git, at: CanvasPoint(x: 4_000, y: 4_000))))
    let nodeID = try #require(store.state.canvas.selection.first)
    let pinned = GitTileConfiguration(rootPath: "/tmp/old-repo").contentValue
    await store.send(.canvas(.nodeContentChanged(nodeID, pinned)))

    await store.send(.gitMoveIntoWorkspace(nodeID: nodeID, workspaceID: destination.id))
    let moved = try #require(store.state.canvas.nodes[id: nodeID])
    #expect(destination.contains(moved.frame))
    #expect(GitTileConfiguration.parse(content: moved.content).isPinned == false)
    await store.finish()
  }

  @Test
  func bindingAFreeTileSetsTheRoomFolder() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.createTile(kind: .git, at: CanvasPoint(x: 3_000, y: 3_000))))
    let nodeID = try #require(store.state.canvas.selection.first)
    let pinned = GitTileConfiguration(rootPath: "/tmp/old-repo").contentValue
    await store.send(.canvas(.nodeContentChanged(nodeID, pinned)))

    await store.send(
      .gitBindContainerSubmitted(nodeID: nodeID, directoryPath: "/tmp/new-checkout")
    )
    #expect(store.state.roomDirectory == "/tmp/new-checkout")
    let content = try #require(store.state.canvas.nodes[id: nodeID]?.content)
    #expect(GitTileConfiguration.parse(content: content).isPinned == false)
    await store.finish()
  }

  @Test
  func bindingAWorkspaceTileSetsThatAreaFolder() async throws {
    let store = try await readyStore()
    let region = CanvasWorkspaceRegion(
      id: UUID(),
      name: "API",
      directoryPath: "/tmp/notes",
      frame: CanvasRect(x: 0, y: 0, width: 800, height: 600)
    )
    await store.send(.canvas(.regionsChanged([region])))
    await store.send(.canvas(.createTile(kind: .git, at: CanvasPoint(x: 200, y: 200))))
    let nodeID = try #require(store.state.canvas.selection.first)
    let tile = try #require(store.state.canvas.nodes[id: nodeID])
    #expect(region.contains(tile.frame))

    await store.send(
      .gitBindContainerSubmitted(nodeID: nodeID, directoryPath: "/tmp/api-checkout")
    )
    #expect(
      store.state.canvas.workspaces.first { $0.id == region.id }?.directoryPath
        == "/tmp/api-checkout"
    )
    await store.finish()
  }
}
