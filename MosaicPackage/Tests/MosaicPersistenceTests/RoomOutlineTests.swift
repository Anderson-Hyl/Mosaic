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
    let back = try await RoomStore.activateWorkspace(
      roomID: seeded.roomID,
      workspaceID: seeded.workspaceID
    )

    #expect(back.nodes.count == 4, "the room's canvas is unchanged either way")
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
      workspaceID: seeded.workspaceID,
      name: "Main"
    )
    #expect(outline.first?.workspaces.first?.name == "Main")
    #expect(
      outline.first?.workspaces.first?.tileCount == 2,
      "renaming must not disturb the tiles"
    )
  }
}
