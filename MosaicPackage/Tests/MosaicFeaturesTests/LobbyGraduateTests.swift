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
struct LobbyGraduateFeatureTests {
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
  func graduateMenuListsSplitFirst() {
    let dest = UUID(90)
    let ids = CanvasWorkspaceViewController.graduateMenuEntries(
      destinations: [(dest, "Daily")]
    ).compactMap(\.item?.id)
    #expect(ids.first == CanvasWorkspaceViewController.splitToNewRoomItemID)
    #expect(ids.contains(CanvasWorkspaceViewController.encloseWorkspaceItemID))
    #expect(ids.contains(CanvasWorkspaceViewController.moveToRoomPrefix + dest.uuidString))
  }

  @Test
  func graduateMenuHidesMoveWhenThereIsNowhereToGo() {
    let ids = CanvasWorkspaceViewController.graduateMenuEntries(destinations: [])
      .compactMap(\.item?.id)
    #expect(ids.contains { $0.hasPrefix(CanvasWorkspaceViewController.moveToRoomPrefix) } == false)
    #expect(ids.contains(CanvasWorkspaceViewController.moveToRoomMenuID) == false)
  }

  @Test
  func graduateMenuOffersWorkspaceConnectForFreeTiles() {
    let workspace = UUID(91)
    let entries = CanvasWorkspaceViewController.graduateMenuEntries(
      destinations: [],
      selectedMemberships: [nil],
      workspaceDestinations: [(workspace, "Project")]
    )
    let ids = entries.compactMap(\.item?.id)
    #expect(ids.contains(WorkspaceMembershipMenu.connectPrefix + workspace.uuidString))
    #expect(!ids.contains(WorkspaceMembershipMenu.disconnectID))
  }

  @Test
  func graduateMenuOffersMoveAndDisconnectForMembers() {
    let current = UUID(92)
    let other = UUID(93)
    let ids = CanvasWorkspaceViewController.graduateMenuEntries(
      destinations: [],
      selectedMemberships: [current],
      workspaceDestinations: [(current, "A"), (other, "B")]
    ).compactMap(\.item?.id)
    #expect(ids.contains(WorkspaceMembershipMenu.movePrefix + other.uuidString))
    #expect(!ids.contains(WorkspaceMembershipMenu.movePrefix + current.uuidString))
    #expect(ids.contains(WorkspaceMembershipMenu.disconnectID))
  }

  @Test
  func splittingTilesLeavesThisCanvasAndKeepsTheSameIds() async throws {
    let store = try await readyStore()
    let free = try #require(store.state.canvas.nodes.first { $0.workspaceID == nil })
    await store.send(.graduateSplitTapped(tileIDs: [free.id])) {
      $0.pendingGraduateTileIDs = [free.id]
      $0.isRoomEditorPresented = true
    }
    await store.send(
      .roomEditorSubmitted(RoomDraft(name: "Cluster", source: .folder(path: nil)))
    ) {
      $0.isRoomEditorPresented = false
      $0.pendingGraduateTileIDs = []
    }
    await store.receive(\.tilesGraduated)
    #expect(store.state.canvas.nodes[id: free.id] == nil)
    let dest = try #require(store.state.outline.first { $0.name == "Cluster" })
    #expect(dest.freeTiles.map(\.id) == [free.id.rawValue])
    #expect(store.state.undoStack.last?.split?.roomID == dest.id)

    await store.send(.undoRequested)
    await store.receive(\.outlineLoaded)
    #expect(store.state.canvas.nodes[id: free.id] != nil)
    #expect(store.state.outline.contains { $0.name == "Cluster" } == false)

    await store.send(.redoRequested)
    await store.receive(\.graduateHistoryApplied)
    #expect(store.state.canvas.nodes[id: free.id] == nil)
    #expect(store.state.outline.contains { $0.name == "Cluster" })
    await store.finish()
  }

  @Test
  func enclosingSelectionClaimsTheTiles() async throws {
    let store = try await readyStore()
    let free = store.state.canvas.nodes.filter { $0.workspaceID == nil }
    #expect(free.count >= 2)
    let selected = Array(free.prefix(2))
    let ids = Set(selected.map(\.id))
    await store.send(.canvas(.selectionChanged(ids)))
    let before = store.state.canvas.workspaces.count
    await store.send(.encloseSelectionAsWorkspace)
    let editor = try #require(store.state.workspaceEditor)
    #expect(editor.memberIDs == selected.map(\.id))
    #expect(editor.allowsOpenAsNewRoom == false)
    #expect(editor.hubAnchor != nil)
    await store.send(
      .workspaceEditorSubmitted(
        WorkspaceDraft(name: "Connected", directoryPath: nil, opensAsNewRoom: false)
      )
    )
    #expect(store.state.canvas.workspaces.count == before + 1)
    let workspaceID = try #require(store.state.canvas.workspaces.last?.id)
    for node in selected {
      #expect(store.state.canvas.nodes[id: node.id]?.workspaceID == workspaceID)
    }
    await store.send(.undoRequested)
    #expect(store.state.canvas.workspaces.count == before)
    for node in selected {
      #expect(store.state.canvas.nodes[id: node.id]?.workspaceID == nil)
    }
    await store.send(.redoRequested)
    #expect(store.state.canvas.workspaces.count == before + 1)
    await store.finish()
    let reloaded = try await RoomStore.activateWorkspace(
      roomID: try #require(store.state.roomID), workspaceID: workspaceID
    )
    for node in selected {
      #expect(reloaded.nodes.first { $0.id == node.id }?.workspaceID == workspaceID)
    }
  }
}
