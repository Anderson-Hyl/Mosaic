import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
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
struct MoveToRoomTests {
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
  func movingAFreeTileRemovesItFromTheLoadedCanvas() async throws {
    let store = try await readyStore()
    _ = try #require(store.state.roomID)
    _ = try await RoomStore.createRoom(name: "Daily", includeStarterWorkspace: false)
    let outline = try await RoomStore.loadOutline()
    let daily = try #require(outline.first { $0.name == "Daily" })
    await store.send(.outlineLoaded(outline))

    let free = try #require(store.state.canvas.nodes.first { $0.workspaceID == nil })

    await store.send(
      .moveTilesToRoom(tileIDs: [free.id], destinationRoomID: daily.id)
    )
    await store.receive(\.movedToRoom)
    await store.receive(\.workspaceActivated)

    #expect(store.state.canvas.nodes[id: free.id] == nil)
    #expect(
      store.state.outline.first { $0.id == daily.id }?.freeTiles.map(\.id)
        == [free.id.rawValue]
    )
    await store.finish()
  }

  @Test
  func movingTheActiveWorkspaceClearsFocusOnThisCanvas() async throws {
    let store = try await readyStore()
    _ = try #require(store.state.roomID)
    let workspaceID = try #require(store.state.activeWorkspaceID)
    _ = try await RoomStore.createRoom(name: "Daily")
    let outline = try await RoomStore.loadOutline()
    let daily = try #require(outline.first { $0.name == "Daily" })
    await store.send(.outlineLoaded(outline))

    await store.send(
      .moveWorkspaceToRoom(workspaceID: workspaceID, destinationRoomID: daily.id)
    )
    await store.receive(\.movedToRoom)
    await store.receive(\.workspaceActivated)

    #expect(store.state.activeWorkspaceID == nil)
    #expect(store.state.canvas.workspaces.contains { $0.id == workspaceID } == false)
    #expect(
      store.state.outline.first { $0.id == daily.id }?.workspaces.contains { $0.id == workspaceID }
        == true
    )
    await store.finish()
  }

  @Test
  func tileSettingsOfferMoveWhenAnotherRoomExists() {
    let dest = UUID(90)
    let ids = CanvasWorkspaceViewController.tileSettingsEntries(
      kind: .terminal,
      currentDigit: nil,
      usedDigits: [],
      destinations: [(dest, "Daily")]
    ).compactMap(\.item?.id)
    #expect(ids.contains(CanvasWorkspaceViewController.moveToRoomPrefix + dest.uuidString))
  }

  @Test
  func tileSettingsOfferWorkspaceMembershipNearMoveToRoom() throws {
    let room = UUID(94)
    let workspace = UUID(95)
    let entries = CanvasWorkspaceViewController.tileSettingsEntries(
      kind: .terminal,
      currentDigit: nil,
      usedDigits: [],
      destinations: [(room, "Daily")],
      workspaceMembership: nil,
      workspaceDestinations: [(workspace, "Project")]
    )
    let ids = entries.compactMap(\.item?.id)
    #expect(ids.contains(WorkspaceMembershipMenu.connectPrefix + workspace.uuidString))
    #expect(ids.contains(CanvasWorkspaceViewController.moveToRoomPrefix + room.uuidString))
    let connectIndex = try #require(
      ids.firstIndex(of: WorkspaceMembershipMenu.connectPrefix + workspace.uuidString)
    )
    let moveRoomIndex = try #require(
      ids.firstIndex(of: CanvasWorkspaceViewController.moveToRoomPrefix + room.uuidString)
    )
    #expect(connectIndex < moveRoomIndex)
  }

  @Test
  func windowStreamDisconnectRemainsDistinctFromWorkspaceDisconnect() throws {
    let workspace = UUID(96)
    let entries = CanvasWorkspaceViewController.tileSettingsEntries(
      kind: .windowStream,
      currentDigit: nil,
      usedDigits: [],
      windowStream: WindowStreamMenuState(isBound: true, canFocusSource: true),
      workspaceMembership: workspace,
      workspaceDestinations: [(workspace, "Project")]
    )
    let ids = entries.compactMap(\.item?.id)
    #expect(ids.contains(CanvasWorkspaceViewController.unbindWindowItemID))
    #expect(ids.contains(WorkspaceMembershipMenu.disconnectID))
    #expect(CanvasWorkspaceViewController.unbindWindowItemID != WorkspaceMembershipMenu.disconnectID)
    let membership = try #require(
      entries.compactMap(\.item).first { $0.id == WorkspaceMembershipMenu.disconnectID }
    )
    #expect(membership.title == "Disconnect from Workspace")
  }

  @Test
  func tileSettingsHideMoveWhenThereIsNowhereToGo() {
    let ids = CanvasWorkspaceViewController.tileSettingsEntries(
      kind: .terminal,
      currentDigit: nil,
      usedDigits: []
    ).compactMap(\.item?.id)
    #expect(ids.contains { $0.hasPrefix(CanvasWorkspaceViewController.moveToRoomPrefix) } == false)
    #expect(ids.contains(CanvasWorkspaceViewController.moveToRoomMenuID) == false)
  }

  @Test
  func workspaceMenuOffersMoveToTheOtherRoom() {
    let region = CanvasWorkspacePresentation(
      id: UUID(),
      name: "Build",
      frame: CanvasRect(x: 0, y: 0, width: 600, height: 400)
    )
    let dest = UUID(91)
    let ids = CanvasWorkspaceViewController.createMenuEntries(
      region: region,
      isPresentingMaximize: false,
      destinations: [(dest, "Daily")]
    ).compactMap(\.item?.id)
    #expect(ids.contains(CanvasWorkspaceViewController.moveToRoomPrefix + dest.uuidString))
  }

  @Test
  func sidebarWorkspaceMenuOffersMove() {
    let dest = UUID(92)
    let ids = SidebarViewController.contextMenuEntries(
      for: SidebarID.workspace(roomID: UUID(41), workspaceID: UUID(42)),
      destinations: [(dest, "Daily")]
    ).compactMap(\.item?.id)
    #expect(ids.contains(CanvasWorkspaceViewController.moveToRoomPrefix + dest.uuidString))
  }
}
