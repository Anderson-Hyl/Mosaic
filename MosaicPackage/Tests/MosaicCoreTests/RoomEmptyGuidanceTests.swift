import MosaicCore
import Testing

struct RoomEmptyGuidanceTests {
  @Test
  func copySaysTheRoomIsReadyAndNamesTheNextActions() {
    #expect(RoomEmptyGuidance.headline == "This room is empty")
    #expect(RoomEmptyGuidance.situation == "This room is ready, and nothing is on the canvas yet.")
    #expect(
      RoomEmptyGuidance.nextStep
        == "Drop a folder, paste, or create a Terminal, Agent, Note, Web, or Worktree — the same actions as ⌘N."
    )
    #expect(RoomEmptyGuidance.headline != LobbyQuickStart.headline)
    #expect(RoomEmptyGuidance.situation != LobbyQuickStart.subtitle)
  }

  @Test
  func emptyOrdinaryRoomShowsUntilSomethingIsPlaced() {
    #expect(
      RoomEmptyGuidance.shouldShow(isLobby: false, nodeCount: 0, workspaceCount: 0)
    )
    #expect(
      !RoomEmptyGuidance.shouldShow(isLobby: false, nodeCount: 1, workspaceCount: 0)
    )
    #expect(
      !RoomEmptyGuidance.shouldShow(isLobby: false, nodeCount: 0, workspaceCount: 1)
    )
  }

  @Test
  func lobbyMaximizeAndOverviewStayOnTheLobbyGuide() {
    #expect(
      !RoomEmptyGuidance.shouldShow(isLobby: true, nodeCount: 0, workspaceCount: 0)
    )
    #expect(
      LobbyQuickStart.shouldShow(isLobby: true, nodeCount: 0, workspaceCount: 0)
    )
    #expect(
      !LobbyQuickStart.shouldShow(isLobby: false, nodeCount: 0, workspaceCount: 0)
    )
    #expect(
      !RoomEmptyGuidance.shouldShow(
        isLobby: false,
        nodeCount: 0,
        workspaceCount: 0,
        isPresentingMaximize: true
      )
    )
    #expect(
      !RoomEmptyGuidance.shouldShow(
        isLobby: false,
        nodeCount: 0,
        workspaceCount: 0,
        isOverviewing: true
      )
    )
  }
}
