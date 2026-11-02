import ComposableArchitecture
import Foundation
import MosaicCanvas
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
  func newWorkspaceQuickActionMatchesTheContextMenuItem() {
    let menuItem = CanvasWorkspaceViewController
      .newItemEntries(isPresentingMaximize: false)
      .compactMap(\.item)
      .first { $0.id == CanvasWorkspaceViewController.newWorkspaceItemID }
    let action = LobbyQuickStart.actions.first {
      $0.id == LobbyQuickStart.newWorkspaceActionID
    }
    #expect(action?.id == menuItem?.id)
    #expect(action?.id == CanvasWorkspaceViewController.newWorkspaceItemID)
    #expect(action?.title == menuItem?.title)
    #expect(action?.systemImage == menuItem?.systemImage)
  }

  /// The lobby button and the canvas context-menu row both land on
  /// `onCreateWorkspace(nil)` — the root turns that into `createWorkspaceTapped`.
  @Test
  func newWorkspaceQuickActionUsesTheContextMenuPath() {
    let store = Store(initialState: CanvasFeature.State()) { CanvasFeature() }
    let controller = CanvasWorkspaceViewController(
      store: store,
      terminalSessions: TerminalSessionStore()
    )
    var frames: [CanvasRect?] = []
    controller.onCreateWorkspace = { frames.append($0) }

    controller.handleQuickStartAction(LobbyQuickStart.newWorkspaceActionID)
    controller.handleCreateMenuSelection(
      CanvasWorkspaceViewController.newWorkspaceItemID,
      at: CanvasPoint(x: 80, y: 40)
    )

    #expect(frames == [nil, nil])
    #expect(store.nodes.isEmpty)
    #expect(store.workspaceDomains.isEmpty)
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
