import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import IdentifiedCollections
import MosaicComponents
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
struct SidebarTests {
  @Test
  func launchLoadsTheOutlineAlongsideTheCanvas() async {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    #expect(store.state.outline.count == 1)
    #expect(store.state.outline.first?.workspaces.count == 1)
    #expect(
      store.state.outline.first?.workspaces.first?.tileCount == 0,
      "seeded tiles are free, so no region claims them"
    )
  }

  /// The tree stops at workspaces; tiles only contribute a number.
  @Test
  func outlineRowsAreRoomsAndWorkspacesOnly() {
    let roomID = UUID(10)
    let workspaceID = UUID(11)
    let rows = SidebarViewController.outlineItems(for: [
      RoomOutline(
        id: roomID,
        name: "Main Room",
        workspaces: [
          WorkspaceOutline(id: workspaceID, roomID: roomID, name: "Default", tileCount: 7)
        ]
      )
    ])

    #expect(rows.count == 1)
    let room = try! #require(rows.first)
    #expect(room.title == "Main Room")
    #expect(room.kind == .group, "a room is a header, not a destination")
    #expect(room.badge == nil)

    let workspace = try! #require(room.children.first)
    #expect(workspace.title == "Default")
    #expect(workspace.kind == .leaf)
    #expect(workspace.badge == 7, "tile count rides on the workspace row")
    #expect(workspace.children.isEmpty, "tiles are never listed")
  }

  @Test
  func emptyNamesFallBackToPlaceholders() {
    let roomID = UUID(20)
    let rows = SidebarViewController.outlineItems(for: [
      RoomOutline(
        id: roomID,
        name: "",
        workspaces: [WorkspaceOutline(id: UUID(21), roomID: roomID, name: "", tileCount: 0)]
      )
    ])
    #expect(rows.first?.title == "Untitled Room")
    #expect(rows.first?.children.first?.title == "Untitled Workspace")
  }

  /// One room, one canvas: selecting a workspace moves the camera onto its
  /// region, it does not swap what is on the canvas.
  @Test
  func selectingAWorkspaceSwapsTheCanvas() async throws {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    let roomID = try #require(store.state.roomID)
    let seededWorkspaceID = try #require(store.state.activeWorkspaceID)
    #expect(store.state.canvas.nodes.count == 5)

    // A second, empty workspace to switch into.
    let outline = try await RoomStore.createWorkspace(roomID: roomID, name: "Empty")
    let empty = try #require(outline.first?.workspaces.last)
    #expect(empty.id != seededWorkspaceID)

    await store.send(.workspaceSelected(roomID: roomID, workspaceID: empty.id))

    #expect(store.state.activeWorkspaceID == empty.id)
    #expect(
      store.state.canvas.nodes.count == 5,
      "the canvas keeps every tile in the room; only the camera moves"
    )
  }

  /// Moving a tile then focusing another workspace must not lose the move.
  /// Within a room this relies on the ordinary canvas save, since focusing does
  /// not reload anything.
  @Test
  func switchingAwayPersistsTheOutgoingWorkspace() async throws {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    let roomID = try #require(store.state.roomID)
    let originalWorkspaceID = try #require(store.state.activeWorkspaceID)
    let noteID = try #require(store.state.canvas.nodes.first?.id)

    // Move a tile, then leave without any other save being triggered.
    let moved = CanvasRect(x: 500, y: 600, width: 240, height: 160)
    await store.send(.canvas(.nodesMoved([.init(id: noteID, frame: moved)])))

    let outline = try await RoomStore.createWorkspace(roomID: roomID, name: "Empty")
    let empty = try #require(outline.first?.workspaces.last)
    await store.send(.workspaceSelected(roomID: roomID, workspaceID: empty.id))
    await store.finish()

    let back = try await RoomStore.activateWorkspace(
      roomID: roomID,
      workspaceID: originalWorkspaceID
    )
    let restored = try #require(back?.nodes.first { $0.id == noteID })
    #expect(restored.frame == moved, "the move survived leaving the workspace")
  }

  @Test
  func reselectingTheCurrentWorkspaceIsANoOp() async throws {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    let roomID = try #require(store.state.roomID)
    let workspaceID = try #require(store.state.activeWorkspaceID)
    let nodesBefore = store.state.canvas.nodes

    await store.send(.workspaceSelected(roomID: roomID, workspaceID: workspaceID))
    #expect(
      store.state.canvas.nodes == nodesBefore,
      "reselecting must not reload and lose in-flight canvas state"
    )
  }

  /// "New room" opens a sheet now; the room appears once it is submitted.
  @Test
  func creatingARoomShowsUpInTheSidebar() async {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)
    #expect(store.state.outline.count == 1)

    await store.send(.createRoomTapped)
    #expect(store.state.isRoomEditorPresented)
    #expect(store.state.outline.count == 1, "the sheet alone creates nothing")

    await store.send(
      .roomEditorSubmitted(RoomDraft(name: "Side Quest", source: .folder(path: "/tmp")))
    )
    await store.receive(\.outlineLoaded)

    #expect(store.state.isRoomEditorPresented == false)
    #expect(store.state.outline.count == 2)
    #expect(store.state.outline.last?.workspaces.count == 1)
    #expect(
      store.state.outline.last?.workspaces.first?.directoryPath == "/tmp",
      "the room's workspace binds to the chosen folder"
    )
  }

  @Test
  func cancellingTheRoomSheetCreatesNothing() async {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    await store.send(.createRoomTapped)
    await store.send(.roomEditorCancelled)

    #expect(store.state.isRoomEditorPresented == false)
    #expect(store.state.outline.count == 1)
  }

  /// A worktree draft still reports the repository as the room's folder, which
  /// is what the folder binding needs once worktrees are implemented.
  @Test
  func roomDraftReportsItsDirectoryForBothSources() {
    let folder = RoomDraft(name: "A", source: .folder(path: "/tmp/a"))
    #expect(folder.directoryPath == "/tmp/a")

    let worktree = RoomDraft(
      name: "B",
      source: .gitWorktree(
        repositoryPath: "/tmp/repo",
        baseBranch: "main",
        worktreeName: "feature"
      )
    )
    #expect(worktree.directoryPath == "/tmp/repo")
  }

  /// The badge tracks drags without waiting for a database round-trip, and it
  /// counts by geometry: a tile is in a region when it sits inside it.
  @Test
  func badgeForTheActiveWorkspaceTracksLiveTileCount() async throws {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    let activeID = try #require(store.state.activeWorkspaceID)
    #expect(
      store.state.outlineWithLiveCounts.first?.workspaces.first?.tileCount == 0,
      "no region has been placed, so nothing is inside one"
    )

    // Place a region over the origin, then drop a tile into it.
    let region = CanvasWorkspaceRegion(
      id: activeID,
      name: "Region",
      frame: CanvasRect(x: -400, y: -400, width: 800, height: 800)
    )
    store.exhaustivity = .off
    await store.send(.canvas(.regionsChanged([region])))
    await store.send(.canvas(.createTile(kind: .note, at: CanvasPoint(x: 0, y: 0))))

    let live = store.state.outlineWithLiveCounts
      .first?.workspaces.first { $0.id == activeID }?.tileCount
    #expect(
      (live ?? 0) >= 1,
      "a tile dropped inside the region is counted there straight away"
    )
  }
}
