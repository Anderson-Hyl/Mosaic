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
    let seeded = try await RoomStore.seedDemoRoom()

    let outline = try await RoomStore.loadOutline()
    #expect(outline.contains { $0.isLobby })
    let room = try #require(outline.first { $0.id == seeded.roomID })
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
    _ = try await RoomStore.seedDemoRoom()

    let outline = try await RoomStore.createRoom(name: "Side Quest")
    #expect(outline.contains { $0.name == "Side Quest" })
    let created = try #require(outline.first { $0.name == "Side Quest" })
    #expect(created.name == "Side Quest")
    #expect(
      created.workspaces.count == 1,
      "a room with no workspace would have nothing to show"
    )
    #expect(created.workspaces.first?.tileCount == 0)
  }

  @Test
  func creatingAWorkspaceAppearsUnderItsRoom() async throws {
    let seeded = try await RoomStore.seedDemoRoom()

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
    let seeded = try await RoomStore.seedDemoRoom()
    let outline = try await RoomStore.createWorkspace(roomID: seeded.roomID, name: "Empty")
    let empty = try #require(outline.first { $0.id == seeded.roomID }?.workspaces.last)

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
    let seeded = try await RoomStore.seedDemoRoom()
    let outline = try await RoomStore.createWorkspace(roomID: seeded.roomID, name: "Empty")
    let empty = try #require(outline.first { $0.id == seeded.roomID }?.workspaces.last)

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
    let seeded = try await RoomStore.seedDemoRoom()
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
    let seeded = try await RoomStore.seedDemoRoom()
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
    let seeded = try await RoomStore.seedDemoRoom()

    var outline = try await RoomStore.renameRoom(roomID: seeded.roomID, name: "Studio")
    #expect(outline.first { $0.id == seeded.roomID }?.name == "Studio")

    outline = try await RoomStore.renameWorkspace(
      workspaceID: try #require(seeded.workspaceID),
      name: "Main"
    )
    let renamed = try #require(outline.first { $0.id == seeded.roomID })
    #expect(renamed.workspaces.first?.name == "Main")
    #expect(
      renamed.workspaces.first?.tileCount == 2,
      "renaming must not disturb the tiles"
    )
  }

  @Test
  func movingAWorkspaceTakesItsTilesToTheOtherRoom() async throws {
    let seeded = try await RoomStore.seedDemoRoom()
    let outline = try await RoomStore.createRoom(name: "Daily")
    let daily = try #require(outline.first { $0.name == "Daily" })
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
    let seeded = try await RoomStore.seedDemoRoom()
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
          frame: CanvasRect(x: -300, y: -200, width: 320, height: 280),
          workspaceID: workspaceID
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
  func pinningALaterRoomLiftsItAboveUnpinnedOnes() async throws {
    _ = try await RoomStore.loadOrCreateActiveRoom()
    _ = try await RoomStore.seedDemoRoom()
    let outline = try await RoomStore.createRoom(name: "Daily")
    let daily = try #require(outline.first { $0.name == "Daily" })
    #expect(outline.map(\.name) == ["Lobby", "Main Room", "Daily"])

    let pinned = try await RoomStore.setRoomPin(roomID: daily.id, tint: .orange)
    #expect(pinned.map(\.name) == ["Lobby", "Daily", "Main Room"])
    #expect(pinned.first?.isLobby == true)
    #expect(pinned.first { $0.id == daily.id }?.isPinned == true)
    #expect(pinned.first { $0.id == daily.id }?.tint == .orange)

    let recolored = try await RoomStore.setRoomPin(roomID: daily.id, tint: .pink)
    #expect(recolored.map(\.name) == ["Lobby", "Daily", "Main Room"])
    #expect(recolored.first { $0.id == daily.id }?.tint == .pink)

    let unpinned = try await RoomStore.setRoomPin(roomID: daily.id, tint: nil)
    #expect(unpinned.map(\.name) == ["Lobby", "Main Room", "Daily"])
    #expect(unpinned.first { $0.id == daily.id }?.isPinned == false)
    #expect(unpinned.first { $0.id == daily.id }?.tint == nil)
  }

  @Test
  func pinningTheLobbyIsANoOp() async throws {
    let lobby = try await RoomStore.loadOrCreateActiveRoom()
    let pinned = try await RoomStore.setRoomPin(roomID: lobby.roomID, tint: .orange)
    #expect(pinned.first?.id == lobby.roomID)
    #expect(pinned.first?.isLobby == true)
    #expect(pinned.first?.isPinned == false)
    #expect(pinned.first?.tint == nil)
  }

  @Test
  func firstPinStaysAboveALaterPin() async throws {
    try await withDependencies {
      let tick = DateTicker(Date(timeIntervalSince1970: 1_700_000_000))
      $0.date = .init { tick.next() }
    } operation: {
      _ = try await RoomStore.loadOrCreateActiveRoom()
      _ = try await RoomStore.seedDemoRoom()
      var outline = try await RoomStore.createRoom(name: "Daily")
      outline = try await RoomStore.createRoom(name: "Review")
      let daily = try #require(outline.first { $0.name == "Daily" })
      let review = try #require(outline.first { $0.name == "Review" })
      let main = try #require(outline.first { $0.name == "Main Room" })

      _ = try await RoomStore.setRoomPin(roomID: review.id, tint: .teal)
      outline = try await RoomStore.setRoomPin(roomID: daily.id, tint: .green)
      #expect(outline.map(\.name) == ["Lobby", "Review", "Daily", "Main Room"])

      outline = try await RoomStore.setRoomPin(roomID: review.id, tint: .red)
      #expect(
        outline.map(\.name) == ["Lobby", "Review", "Daily", "Main Room"],
        "recoloring must not reshuffle pin order"
      )
      #expect(outline.first { $0.id == review.id }?.tint == .red)

      outline = try await RoomStore.setRoomPin(roomID: main.id, tint: .blue)
      #expect(outline.map(\.name) == ["Lobby", "Review", "Daily", "Main Room"])
    }
  }

  @Test
  func renamingARoomKeepsItsPin() async throws {
    _ = try await RoomStore.loadOrCreateActiveRoom()
    let outline = try await RoomStore.createRoom(name: "Daily")
    let daily = try #require(outline.first { $0.name == "Daily" })
    _ = try await RoomStore.setRoomPin(roomID: daily.id, tint: .teal)
    let renamed = try await RoomStore.renameRoom(roomID: daily.id, name: "Today")
    let room = try #require(renamed.first { $0.id == daily.id })
    #expect(room.name == "Today")
    #expect(room.isPinned)
    #expect(room.tint == .teal)
    #expect(renamed.first?.isLobby == true)
    #expect(renamed.dropFirst().first?.id == daily.id)
  }

  @Test
  func movingToTheSameRoomIsANoOp() async throws {
    let seeded = try await RoomStore.seedDemoRoom()
    let workspaceID = try #require(seeded.workspaceID)
    let outline = try await RoomStore.moveWorkspace(
      workspaceID: workspaceID,
      toRoom: seeded.roomID
    )
    let room = try #require(outline.first { $0.id == seeded.roomID })
    #expect(room.workspaces.first?.id == workspaceID)
    #expect(room.tileCount == 4)
  }

  @Test
  func splittingTilesCreatesARoomAndKeepsTheSameIds() async throws {
    let seeded = try await RoomStore.seedDemoRoom()
    let free = try #require(
      seeded.nodes.first { node in
        seeded.workspaces.region(containing: node.frame) == nil
      }
    )
    let result = try #require(
      try await RoomStore.splitTilesToNewRoom(
        tileIDs: [free.id.rawValue],
        name: "Cluster"
      )
    )
    let dest = try #require(result.outline.first { $0.id == result.roomID })
    #expect(dest.name == "Cluster")
    #expect(dest.workspaces.isEmpty)
    #expect(dest.freeTiles.map(\.id) == [free.id.rawValue])

    let destCanvas = try await RoomStore.activateWorkspace(
      roomID: result.roomID,
      workspaceID: nil
    )
    #expect(destCanvas.nodes.map(\.id) == [free.id])

    let source = try await RoomStore.activateWorkspace(
      roomID: seeded.roomID,
      workspaceID: nil
    )
    #expect(source.nodes.contains { $0.id == free.id } == false)
  }

  @Test
  func unsplittingMovesTilesBackAndDeletesTheEmptyRoom() async throws {
    let seeded = try await RoomStore.seedDemoRoom()
    let free = try #require(
      seeded.nodes.first { node in
        seeded.workspaces.region(containing: node.frame) == nil
      }
    )
    let original = free.frame
    let split = try #require(
      try await RoomStore.splitTilesToNewRoom(
        tileIDs: [free.id.rawValue],
        name: "Cluster"
      )
    )
    let outline = try await RoomStore.unsplitTiles(
      fromRoom: split.roomID,
      into: seeded.roomID,
      frames: [free.id.rawValue: original]
    )
    #expect(outline.contains { $0.id == split.roomID } == false)
    let source = try await RoomStore.activateWorkspace(
      roomID: seeded.roomID,
      workspaceID: nil
    )
    let restored = try #require(source.nodes.first { $0.id == free.id })
    #expect(restored.frame == original)
  }
}

private final class DateTicker: @unchecked Sendable {
  private var now: Date
  init(_ start: Date) { now = start }
  func next() -> Date {
    now += 1
    return now
  }
}
