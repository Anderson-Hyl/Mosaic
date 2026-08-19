import Foundation
import MosaicCore
import MosaicPersistence
import Testing

@testable import MosaicFeatures

@MainActor
struct LobbyQuickStartAssemblyTests {
  @Test
  func worktreeIDMatchesTheCreateMenu() {
    #expect(
      LobbyQuickStart.worktreeActionID == CanvasWorkspaceViewController.worktreeItemID
    )
  }

  @Test
  func recentRoomsSkipTheLobbyAndKeepRecency() {
    let mosaic = UUID(uuidString: "00000000-0000-0000-0000-0000000000D1")!
    let studio = UUID(uuidString: "00000000-0000-0000-0000-0000000000D2")!
    let rooms = LobbyQuickStartAssembly.recentRooms(
      from: [
        RoomOutline(
          id: Room.lobbyID,
          name: Room.lobbyName,
          isLobby: true,
          lastOpenedAt: Date(timeIntervalSince1970: 400),
          workspaces: []
        ),
        RoomOutline(
          id: studio,
          name: "Studio",
          lastOpenedAt: Date(timeIntervalSince1970: 100),
          workspaces: []
        ),
        RoomOutline(
          id: mosaic,
          name: "Mosaic",
          lastOpenedAt: Date(timeIntervalSince1970: 300),
          workspaces: [
            WorkspaceOutline(
              id: UUID(uuidString: "00000000-0000-0000-0000-0000000000D3")!,
              roomID: mosaic,
              name: "App",
              tileCount: 4
            )
          ]
        ),
      ]
    )
    #expect(rooms.map(\.id) == [mosaic, studio])
    #expect(rooms[0].tileCount == 4)
    #expect(!rooms.contains { $0.id == Room.lobbyID })
  }
}
