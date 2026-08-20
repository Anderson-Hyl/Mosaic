import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import MosaicPersistence
import Testing

@testable import MosaicFeatures

/// The files tile's durable configuration: a JSON payload in `content`,
/// collapsing to empty for an untouched tile.
struct FilesTileConfigurationTests {
  @Test
  func emptyAndGarbageContentParseToTheDefault() {
    #expect(FilesTileConfiguration.parse(content: "") == FilesTileConfiguration())
    #expect(FilesTileConfiguration.parse(content: "  \n") == FilesTileConfiguration())
    #expect(FilesTileConfiguration.parse(content: "not json") == FilesTileConfiguration())
    #expect(FilesTileConfiguration.parse(content: "/some/plain/path") == FilesTileConfiguration())
  }

  @Test
  func theDefaultConfigurationWritesNoContent() {
    #expect(FilesTileConfiguration().contentValue == "")
  }

  @Test
  func aConfiguredTileRoundTrips() {
    let configuration = FilesTileConfiguration(
      rootPath: "/Users/someone/Projects",
      rootSubdirectory: "lib/src",
      selectedPath: "/Users/someone/Projects/lib/src/main.swift"
    )
    let reparsed = FilesTileConfiguration.parse(content: configuration.contentValue)
    #expect(reparsed == configuration)
  }

  @Test
  func encodingIsStable() {
    let configuration = FilesTileConfiguration(rootSubdirectory: "docs")
    #expect(configuration.contentValue == configuration.contentValue)
    #expect(
      FilesTileConfiguration.parse(content: configuration.contentValue).contentValue
        == configuration.contentValue,
      "re-encoding an unchanged value never dirties the tile"
    )
  }

  @Test
  func theRootResolvesAgainstBaseOrPin() {
    #expect(FilesTileConfiguration().resolvedRoot(base: "/base") == "/base")
    #expect(
      FilesTileConfiguration(rootSubdirectory: "lib/src").resolvedRoot(base: "/base")
        == "/base/lib/src"
    )
    #expect(
      FilesTileConfiguration(rootPath: "/pinned").resolvedRoot(base: "/base") == "/pinned"
    )
    #expect(
      FilesTileConfiguration(rootPath: "/pinned", rootSubdirectory: "docs")
        .resolvedRoot(base: "/base") == "/pinned/docs"
    )
    #expect(
      FilesTileConfiguration(rootSubdirectory: "  ").resolvedRoot(base: "/base") == "/base"
    )
  }

  @Test
  func inheritedDirectoryPrefersWorkspaceThenRoom() {
    #expect(TileDirectory.inherited(workspace: "/ws", room: "/room") == "/ws")
    #expect(TileDirectory.inherited(workspace: "  ", room: "/room") == "/room")
    #expect(TileDirectory.inherited(workspace: nil, room: "/room") == "/room")
    #expect(TileDirectory.inherited(workspace: nil, room: "  ") == nil)
    #expect(TileDirectory.inherited(workspace: nil, room: nil) == nil)
  }
}

@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
@MainActor
struct FilesTileTests {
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
  func applyingASubdirectoryPersistsAndUndoes() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.createTile(kind: .files, at: CanvasPoint(x: 2_000, y: 2_000))))
    let nodeID = try #require(store.state.canvas.selection.first)
    #expect(store.state.canvas.nodes[id: nodeID]?.content == "")

    await store.send(
      .filesConfigurationSubmitted(
        nodeID: nodeID,
        configuration: FilesTileConfiguration(rootSubdirectory: "lib")
      )
    )
    let written = try #require(store.state.canvas.nodes[id: nodeID]?.content)
    #expect(FilesTileConfiguration.parse(content: written).rootSubdirectory == "lib")
    await store.finish()

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    let stored = try #require(reloaded.nodes.first { $0.id == nodeID }?.content)
    #expect(FilesTileConfiguration.parse(content: stored).rootSubdirectory == "lib")

    await store.send(.undoRequested)
    #expect(store.state.canvas.nodes[id: nodeID]?.content == "")
    await store.finish()
  }

  @Test
  func theConfigurationActionRejectsOtherKinds() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.createTile(kind: .note, at: CanvasPoint(x: 3_000, y: 3_000))))
    let noteID = try #require(store.state.canvas.selection.first)
    let body = try #require(store.state.canvas.nodes[id: noteID]?.content)

    await store.send(
      .filesConfigurationSubmitted(
        nodeID: noteID,
        configuration: FilesTileConfiguration(rootSubdirectory: "lib")
      )
    )
    #expect(store.state.canvas.nodes[id: noteID]?.content == body)
    await store.finish()
  }

  @Test
  func aDroppedFolderBecomesAPinnedFilesTile() async throws {
    let store = try await readyStore()
    let folder = DroppedFile(path: "/tmp/somewhere", title: "somewhere", kind: .files)

    await store.send(.canvas(.filesDropped([folder], at: CanvasPoint(x: 2_500, y: 2_500))))
    let nodeID = try #require(store.state.canvas.selection.first)
    let node = try #require(store.state.canvas.nodes[id: nodeID])
    #expect(node.kind == .files)
    #expect(node.title == "somewhere")
    #expect(
      FilesTileConfiguration.parse(content: node.content).rootPath == "/tmp/somewhere",
      "the tile pins the dropped folder, not the room directory"
    )
    await store.finish()
  }

  @Test
  func theCreateMenuOffersAFilesTile() {
    let ids = CanvasWorkspaceViewController.createMenuEntries(
      region: nil,
      isPresentingMaximize: false
    ).compactMap(\.item?.id)
    #expect(ids.contains(CanvasNodeKind.files.rawValue))
  }

  @Test
  func agentContentForAFilesTileIsNormalized() {
    #expect(AppFeature.storedContent(for: .files, "garbage") == "")
    let configuration = FilesTileConfiguration(rootSubdirectory: "src")
    #expect(
      AppFeature.storedContent(for: .files, configuration.contentValue)
        == configuration.contentValue
    )
  }
}
