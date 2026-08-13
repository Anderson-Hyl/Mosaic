import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import Testing

@testable import MosaicPersistence

@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
struct RoomOutlineTests {
  @Test
  func outlineReportsRoomsWorkspacesAndTileCounts() async throws {
    let seeded = try await RoomStore.loadOrCreateActiveRoom()

    let outline = try await RoomStore.loadOutline()
    #expect(outline.count == 1)
    let room = try #require(outline.first)
    #expect(room.id == seeded.roomID)
    #expect(room.name == "Main Room")
    #expect(room.workspaces.count == 1)

    let workspace = try #require(room.workspaces.first)
    #expect(workspace.id == seeded.workspaceID)
    #expect(workspace.roomID == room.id)
    #expect(
      workspace.tileCount == 2,
      "the seed places two tiles inside the region and leaves two free"
    )
    #expect(room.freeTileCount == 2, "the free tiles count on the room itself")
    #expect(room.tileCount == 4, "the room's total spans workspaces and free tiles")
  }

  @Test
  func creatingARoomAlsoCreatesAWorkspace() async throws {
    _ = try await RoomStore.loadOrCreateActiveRoom()

    let outline = try await RoomStore.createRoom(name: "Side Quest")
    #expect(outline.count == 2)
    let created = try #require(outline.last)
    #expect(created.name == "Side Quest")
    #expect(
      created.workspaces.count == 1,
      "a room with no workspace would have nothing to show"
    )
    #expect(created.workspaces.first?.tileCount == 0)
  }

  @Test
  func creatingAWorkspaceAppearsUnderItsRoom() async throws {
    let seeded = try await RoomStore.loadOrCreateActiveRoom()

    let outline = try await RoomStore.createWorkspace(
      roomID: seeded.roomID,
      name: "Docs",
      directoryPath: "/tmp/docs"
    )
    let room = try #require(outline.first { $0.id == seeded.roomID })
    #expect(room.workspaces.count == 2)
    let added = try #require(room.workspaces.last)
    #expect(added.name == "Docs")
    #expect(added.directoryPath == "/tmp/docs")
    #expect(added.tileCount == 0, "a fresh workspace starts empty")
  }

  @Test
  func activatingAWorkspaceLoadsItsTilesAndSticks() async throws {
    let seeded = try await RoomStore.loadOrCreateActiveRoom()
    let outline = try await RoomStore.createWorkspace(roomID: seeded.roomID, name: "Empty")
    let empty = try #require(outline.first?.workspaces.last)

    let snapshot = try await RoomStore.activateWorkspace(
      roomID: seeded.roomID,
      workspaceID: empty.id
    )
    #expect(snapshot.workspaceID == empty.id)
    #expect(
      snapshot.nodes.count == 4,
      "one room, one canvas: focusing a workspace does not change what is on it"
    )

    // The choice is durable: reloading picks the workspace we switched to.
    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.workspaceID == empty.id)
    #expect(reloaded.nodes.count == 4)
  }

  @Test
  func switchingBackFindsTheOriginalTiles() async throws {
    let seeded = try await RoomStore.loadOrCreateActiveRoom()
    let outline = try await RoomStore.createWorkspace(roomID: seeded.roomID, name: "Empty")
    let empty = try #require(outline.first?.workspaces.last)

    _ = try await RoomStore.activateWorkspace(roomID: seeded.roomID, workspaceID: empty.id)
    let homeWorkspace = try #require(seeded.workspaceID)
    let back = try await RoomStore.activateWorkspace(
      roomID: seeded.roomID,
      workspaceID: homeWorkspace
    )

    #expect(back.nodes.count == 4, "the room's canvas is unchanged either way")
  }

  /// A room may hold only free tiles. Activating it with no workspace must
  /// load the canvas without inventing a region.
  @Test
  func activatingARoomWithNoWorkspacesLoadsFreeTilesOnly() async throws {
    let seeded = try await RoomStore.loadOrCreateActiveRoom()
    let regions = try await RoomStore.loadRegions(roomID: seeded.roomID)
    for region in regions {
      _ = try await RoomStore.deleteWorkspace(workspaceID: region.id)
    }

    let opened = try await RoomStore.activateWorkspace(
      roomID: seeded.roomID,
      workspaceID: nil
    )
    #expect(opened.workspaceID == nil)
    #expect(opened.workspaces.isEmpty)
    #expect(
      !opened.nodes.isEmpty,
      "tiles outside regions survive as free tiles on the room canvas"
    )

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.roomID == seeded.roomID)
    #expect(reloaded.workspaceID == nil, "must not invent a bare workspace on reload")
    #expect(reloaded.nodes.count == opened.nodes.count)
  }

  @Test
  func activatingAWorkspaceFromAnotherRoomIsRejected() async throws {
    let seeded = try await RoomStore.loadOrCreateActiveRoom()
    let outline = try await RoomStore.createRoom(name: "Other")
    let other = try #require(outline.last)
    let otherWorkspace = try #require(other.workspaces.first)

    // Typed failure, not an optional nil + known issue: a workspace must not
    // be activated under the wrong room.
    await #expect(
      throws: WorkspaceActivationError.workspaceNotInRoom(
        workspaceID: otherWorkspace.id,
        roomID: seeded.roomID,
        actualRoomID: other.id
      )
    ) {
      _ = try await RoomStore.activateWorkspace(
        roomID: seeded.roomID,
        workspaceID: otherWorkspace.id
      )
    }
  }

  @Test
  func renamingShowsUpInTheOutline() async throws {
    let seeded = try await RoomStore.loadOrCreateActiveRoom()

    var outline = try await RoomStore.renameRoom(roomID: seeded.roomID, name: "Studio")
    #expect(outline.first?.name == "Studio")

    outline = try await RoomStore.renameWorkspace(
      workspaceID: try #require(seeded.workspaceID),
      name: "Main"
    )
    #expect(outline.first?.workspaces.first?.name == "Main")
    #expect(
      outline.first?.workspaces.first?.tileCount == 2,
      "renaming must not disturb the tiles"
    )
  }

  @Test
  func movingAWorkspaceTakesItsTilesToTheOtherRoom() async throws {
    let seeded = try await RoomStore.loadOrCreateActiveRoom()
    let outline = try await RoomStore.createRoom(name: "Daily")
    let daily = try #require(outline.last)
    let workspaceID = try #require(seeded.workspaceID)
    let members = seeded.nodes.filter { node in
      seeded.workspaces.region(containing: node.frame)?.id == workspaceID
    }

    let moved = try await RoomStore.moveWorkspace(
      workspaceID: workspaceID,
      toRoom: daily.id,
      tileIDs: members.map(\.id.rawValue)
    )
    let source = try #require(moved.first { $0.id == seeded.roomID })
    let dest = try #require(moved.first { $0.id == daily.id })
    #expect(source.workspaces.isEmpty)
    #expect(dest.workspaces.contains { $0.id == workspaceID })
    #expect(
      dest.workspaces.first { $0.id == workspaceID }?.tileCount == members.count
    )

    let destCanvas = try await RoomStore.activateWorkspace(roomID: daily.id, workspaceID: workspaceID)
    #expect(Set(destCanvas.nodes.map(\.id)) == Set(members.map(\.id)))
    let sourceCanvas = try await RoomStore.activateWorkspace(
      roomID: seeded.roomID,
      workspaceID: nil
    )
    #expect(sourceCanvas.workspaces.isEmpty)
    #expect(Set(sourceCanvas.nodes.map(\.id)).isDisjoint(with: Set(members.map(\.id))))
  }

  @Test
  func movingTilesLandsThemFreeOnTheDestination() async throws {
    let seeded = try await RoomStore.loadOrCreateActiveRoom()
    let outline = try await RoomStore.createRoom(
      name: "Inbox",
      includeStarterWorkspace: false
    )
    let inbox = try #require(outline.last)
    let free = try #require(seeded.nodes.first { node in
      seeded.workspaces.region(containing: node.frame) == nil
    })

    let moved = try await RoomStore.moveTiles(
      tileIDs: [free.id.rawValue],
      toRoom: inbox.id
    )
    let dest = try #require(moved.first { $0.id == inbox.id })
    #expect(dest.freeTiles.map(\.id) == [free.id.rawValue])
    #expect(moved.first { $0.id == seeded.roomID }?.freeTileCount == 1)

    let destCanvas = try await RoomStore.activateWorkspace(roomID: inbox.id, workspaceID: nil)
    #expect(destCanvas.nodes.map(\.id) == [free.id])
    #expect(destCanvas.workspaces.isEmpty)
  }

  @Test
  func movingAGitTilePinsTheFolderItAlreadyInherited() async throws {
    let sourceOutline = try await RoomStore.createRoom(
      name: "Source",
      directoryPath: "/tmp/source-project",
      includeStarterWorkspace: false
    )
    let destOutline = try await RoomStore.createRoom(
      name: "Dest",
      directoryPath: "/tmp/dest-project",
      includeStarterWorkspace: false
    )
    let source = try #require(sourceOutline.first { $0.name == "Source" })
    let dest = try #require(destOutline.first { $0.name == "Dest" })
    let tileID = CanvasNodeID()
    try await RoomStore.persistCanvas(
      roomID: source.id,
      viewport: .default,
      backgroundStyle: .grid,
      nodes: [
        CanvasNode(
          id: tileID,
          kind: .git,
          title: "Git",
          frame: CanvasRect(x: 40, y: 40, width: 320, height: 280)
        )
      ]
    )

    _ = try await RoomStore.moveTiles(tileIDs: [tileID.rawValue], toRoom: dest.id)
    let destCanvas = try await RoomStore.activateWorkspace(roomID: dest.id, workspaceID: nil)
    let moved = try #require(destCanvas.nodes.first { $0.id == tileID })
    #expect(
      GitTileConfiguration.parse(content: moved.content).rootPath == "/tmp/source-project"
    )
  }

  @Test
  func movingAPinnedGitTileDoesNotOverwriteItsFolder() async throws {
    let sourceOutline = try await RoomStore.createRoom(
      name: "Source",
      directoryPath: "/tmp/source-project",
      includeStarterWorkspace: false
    )
    let destOutline = try await RoomStore.createRoom(
      name: "Dest",
      directoryPath: "/tmp/dest-project",
      includeStarterWorkspace: false
    )
    let source = try #require(sourceOutline.first { $0.name == "Source" })
    let dest = try #require(destOutline.first { $0.name == "Dest" })
    let tileID = CanvasNodeID()
    let pin = GitTileConfiguration(rootPath: "/tmp/already-pinned")
    try await RoomStore.persistCanvas(
      roomID: source.id,
      viewport: .default,
      backgroundStyle: .grid,
      nodes: [
        CanvasNode(
          id: tileID,
          kind: .git,
          title: "Git",
          frame: CanvasRect(x: 40, y: 40, width: 320, height: 280),
          content: pin.contentValue
        )
      ]
    )

    _ = try await RoomStore.moveTiles(tileIDs: [tileID.rawValue], toRoom: dest.id)
    let destCanvas = try await RoomStore.activateWorkspace(roomID: dest.id, workspaceID: nil)
    let moved = try #require(destCanvas.nodes.first { $0.id == tileID })
    #expect(GitTileConfiguration.parse(content: moved.content).rootPath == "/tmp/already-pinned")
  }

  @Test
  func movingAWorkspaceTilePinsTheWorkspaceFolder() async throws {
    let sourceOutline = try await RoomStore.createRoom(
      name: "Source",
      directoryPath: "/tmp/source-project"
    )
    let destOutline = try await RoomStore.createRoom(
      name: "Dest",
      directoryPath: "/tmp/dest-project",
      includeStarterWorkspace: false
    )
    let source = try #require(sourceOutline.first { $0.name == "Source" })
    let dest = try #require(destOutline.first { $0.name == "Dest" })
    let workspaceID = try #require(source.workspaces.first?.id)
    let sourceCanvas = try await RoomStore.activateWorkspace(
      roomID: source.id,
      workspaceID: workspaceID
    )
    let tileID = CanvasNodeID()
    try await RoomStore.persistCanvas(
      roomID: source.id,
      viewport: .default,
      backgroundStyle: .grid,
      workspaces: sourceCanvas.workspaces,
      nodes: [
        CanvasNode(
          id: tileID,
          kind: .git,
          title: "Git",
          frame: CanvasRect(x: -300, y: -200, width: 320, height: 280)
        )
      ]
    )

    _ = try await RoomStore.moveTiles(tileIDs: [tileID.rawValue], toRoom: dest.id)
    let destCanvas = try await RoomStore.activateWorkspace(roomID: dest.id, workspaceID: nil)
    let moved = try #require(destCanvas.nodes.first { $0.id == tileID })
    #expect(
      GitTileConfiguration.parse(content: moved.content).rootPath == "/tmp/source-project"
    )
  }

  @Test
  func movingAWorkspaceDoesNotPinItsTiles() async throws {
    let sourceOutline = try await RoomStore.createRoom(
      name: "Source",
      directoryPath: "/tmp/source-project"
    )
    let destOutline = try await RoomStore.createRoom(
      name: "Dest",
      directoryPath: "/tmp/dest-project",
      includeStarterWorkspace: false
    )
    let source = try #require(sourceOutline.first { $0.name == "Source" })
    let dest = try #require(destOutline.first { $0.name == "Dest" })
    let workspaceID = try #require(source.workspaces.first?.id)
    let sourceCanvas = try await RoomStore.activateWorkspace(
      roomID: source.id,
      workspaceID: workspaceID
    )
    let tileID = CanvasNodeID()
    try await RoomStore.persistCanvas(
      roomID: source.id,
      viewport: .default,
      backgroundStyle: .grid,
      workspaces: sourceCanvas.workspaces,
      nodes: [
        CanvasNode(
          id: tileID,
          kind: .git,
          title: "Git",
          frame: CanvasRect(x: -300, y: -200, width: 320, height: 280)
        )
      ]
    )

    _ = try await RoomStore.moveWorkspace(
      workspaceID: workspaceID,
      toRoom: dest.id,
      tileIDs: [tileID.rawValue]
    )
    let destCanvas = try await RoomStore.activateWorkspace(
      roomID: dest.id,
      workspaceID: workspaceID
    )
    let moved = try #require(destCanvas.nodes.first { $0.id == tileID })
    #expect(moved.content.isEmpty)
    #expect(
      destCanvas.workspaces.first { $0.id == workspaceID }?.directoryPath == "/tmp/source-project"
    )
  }

  @Test
  func movingToTheSameRoomIsANoOp() async throws {
    let seeded = try await RoomStore.loadOrCreateActiveRoom()
    let workspaceID = try #require(seeded.workspaceID)
    let outline = try await RoomStore.moveWorkspace(
      workspaceID: workspaceID,
      toRoom: seeded.roomID
    )
    #expect(outline.first?.workspaces.first?.id == workspaceID)
    #expect(outline.first?.tileCount == 4)
  }
}
