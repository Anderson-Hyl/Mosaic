import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import IdentifiedCollections
import MosaicCanvas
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
struct WorkspaceMembershipFeatureTests {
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
  func membershipBatchCombinesFrameChangeIntoOneUndoAndRoundTrip() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)
    let nodeID = try #require(
      store.state.canvas.nodes.first(where: { $0.workspaceID == nil })?.id
    )
    let nodesBefore = store.state.canvas.nodes
    let workspacesBefore = store.state.canvas.workspaces
    let oldFrame = try #require(store.state.canvas.nodes[id: nodeID]?.frame)
    let newFrame = oldFrame.offset(by: CanvasPoint(x: 2_000, y: -2_000))

    await store.send(
      .setWorkspaceMembership(
        nodeIDs: [nodeID],
        workspaceID: workspaceID,
        frameUpdates: [CanvasNodeFrameUpdate(id: nodeID, frame: newFrame)]
      )
    )

    #expect(store.state.undoStack == [
      CanvasMemento(nodes: nodesBefore, workspaces: workspacesBefore)
    ])
    #expect(store.state.redoStack.isEmpty)
    #expect(store.state.canvas.nodes[id: nodeID]?.workspaceID == workspaceID)
    #expect(store.state.canvas.nodes[id: nodeID]?.frame == newFrame)
    await store.finish()

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    let persisted = try #require(reloaded.nodes.first { $0.id == nodeID })
    #expect(persisted.workspaceID == workspaceID)
    #expect(persisted.frame == newFrame)

    let changedNodes = store.state.canvas.nodes
    let changedWorkspaces = store.state.canvas.workspaces
    await store.send(.undoRequested)
    #expect(store.state.undoStack.isEmpty)
    #expect(store.state.redoStack == [
      CanvasMemento(nodes: changedNodes, workspaces: changedWorkspaces)
    ])
    #expect(store.state.canvas.nodes == nodesBefore)
    #expect(store.state.canvas.workspaces == workspacesBefore)
    await store.finish()

    await store.send(.redoRequested)
    #expect(store.state.undoStack == [
      CanvasMemento(nodes: nodesBefore, workspaces: workspacesBefore)
    ])
    #expect(store.state.canvas.nodes == changedNodes)
    #expect(store.state.canvas.workspaces == changedWorkspaces)
    await store.finish()
  }

  @Test
  func invalidEmptyAndNoOpBatchesHaveNoStateOrHistorySideEffects() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)
    let nodeID = try #require(store.state.canvas.nodes.first?.id)
    let before = store.state

    await store.send(.setWorkspaceMembership(nodeIDs: [], workspaceID: workspaceID))
    #expect(store.state == before)

    await store.send(
      .setWorkspaceMembership(
        nodeIDs: [CanvasNodeID(rawValue: UUID(0xfeed))],
        workspaceID: workspaceID
      )
    )
    #expect(store.state == before)

    await store.send(.setWorkspaceMembership(nodeIDs: [nodeID], workspaceID: UUID()))
    #expect(store.state == before)

    let currentMembership = store.state.canvas.nodes[id: nodeID]?.workspaceID
    await store.send(
      .setWorkspaceMembership(nodeIDs: [nodeID], workspaceID: currentMembership)
    )
    #expect(store.state == before)
    await store.finish()
  }

  @Test
  func movingASelectedTileDoesNotChangeItsExplicitMembership() async throws {
    let store = try await readyStore()
    let member = try #require(store.state.canvas.nodes.first { $0.workspaceID != nil })
    let workspaceID = member.workspaceID
    let movedFrame = member.frame.offset(by: CanvasPoint(x: 1_000, y: 500))

    await store.send(
      .canvas(.nodesMoved([CanvasNodeFrameUpdate(id: member.id, frame: movedFrame)]))
    )
    #expect(store.state.canvas.nodes[id: member.id]?.workspaceID == workspaceID)
    #expect(store.state.canvas.nodes[id: member.id]?.frame == movedFrame)

    await store.send(.setWorkspaceMembership(nodeIDs: [member.id], workspaceID: nil))
    #expect(store.state.canvas.nodes[id: member.id]?.workspaceID == nil)
    #expect(store.state.canvas.nodes[id: member.id]?.frame == movedFrame)
    await store.finish()
  }

  @Test
  func outlineAndJumpPaletteUseExplicitMembershipCounts() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)
    let free = try #require(store.state.canvas.nodes.first(where: { $0.workspaceID == nil }))
    let before =
      store.state.outlineWithLiveCounts
      .first { $0.id == store.state.roomID }?
      .workspaces.first { $0.id == workspaceID }?
      .tileCount ?? 0

    await store.send(.setWorkspaceMembership(nodeIDs: [free.id], workspaceID: workspaceID))
    let afterConnect =
      store.state.outlineWithLiveCounts
      .first { $0.id == store.state.roomID }?
      .workspaces.first { $0.id == workspaceID }?
      .tileCount ?? 0
    #expect(afterConnect == before + 1)

    let far = free.frame.offset(by: CanvasPoint(x: 4_000, y: 4_000))
    await store.send(
      .canvas(.nodesMoved([CanvasNodeFrameUpdate(id: free.id, frame: far)]))
    )
    let afterMove =
      store.state.outlineWithLiveCounts
      .first { $0.id == store.state.roomID }?
      .workspaces.first { $0.id == workspaceID }?
      .tileCount ?? 0
    #expect(afterMove == afterConnect, "frame moves do not change explicit membership counts")

    let palette = JumpPaletteAssembly.items(
      nodes: store.state.canvas.nodes,
      workspaces: store.state.canvas.workspaceDomains,
      includeWorkspaceHubs: true,
      loadedRoomID: store.state.roomID,
      outline: store.state.outline,
      attention: TileAttentionStore(),
      elsewhere: []
    )
    let workspaceItem = try #require(
      palette.first {
        if case .workspace(workspaceID) = $0.destination { return true }
        return false
      }
    )
    #expect(workspaceItem.subtitle?.contains("\(afterConnect) tile") == true)

    await store.send(.setWorkspaceMembership(nodeIDs: [free.id], workspaceID: nil))
    let afterDisconnect =
      store.state.outlineWithLiveCounts
      .first { $0.id == store.state.roomID }?
      .workspaces.first { $0.id == workspaceID }?
      .tileCount ?? 0
    #expect(afterDisconnect == before)
    await store.finish()
  }

  @Test
  func workspaceShortcutUsesOneUndoablePersistenceRouteAndRejectsInvalidChanges() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.canvas.workspaces.first?.id)
    let before = store.state

    await store.send(.setWorkspaceShortcut(workspaceID: workspaceID, digit: 0))
    #expect(store.state.canvas.workspaces.first?.shortcutDigit == 0)
    #expect(store.state.undoStack == [
      CanvasMemento(nodes: before.canvas.nodes, workspaces: before.canvas.workspaces)
    ])
    await store.finish()

    let persisted = try await RoomStore.loadOutline()
    let persistedShortcut = persisted
      .first { $0.id == store.state.roomID }?
      .workspaces.first { $0.id == workspaceID }?
      .shortcutDigit
    #expect(persistedShortcut == 0)

    let afterValid = store.state
    await store.send(.setWorkspaceShortcut(workspaceID: workspaceID, digit: 10))
    #expect(store.state == afterValid)
    await store.send(.setWorkspaceShortcut(workspaceID: workspaceID, digit: 0))
    #expect(store.state == afterValid, "reassigning the same shortcut is a no-op")
    await store.finish()
  }

  @Test
  func menuConnectDisconnectAndReplugEachRegisterOneMembershipOnlyUndo() async throws {
    let store = try await readyStore()
    let roomID = try #require(store.state.roomID)
    let workspaceA = try #require(store.state.canvas.workspaces.first?.id)
    let free = try #require(store.state.canvas.nodes.first { $0.workspaceID == nil })
    let frameBefore = try #require(store.state.canvas.nodes[id: free.id]?.frame)

    await store.send(.setWorkspaceMembership(nodeIDs: [free.id], workspaceID: workspaceA))
    #expect(store.state.canvas.nodes[id: free.id]?.workspaceID == workspaceA)
    #expect(store.state.canvas.nodes[id: free.id]?.frame == frameBefore)
    #expect(store.state.undoStack.count == 1)

    let workspaceB = UUID(0xb0b)
    await store.send(
      .agent(.createWorkspace(id: workspaceB, roomID: roomID, name: "Other", directoryPath: nil))
    )
    await store.receive(\.outlineLoaded)
    await store.receive(\.canvas.regionsLoaded)
    await store.receive(\.canvas.focusRegion)
    #expect(store.state.canvas.workspaces.contains { $0.id == workspaceB })

    let undoBeforeReplug = store.state.undoStack.count
    await store.send(.setWorkspaceMembership(nodeIDs: [free.id], workspaceID: workspaceB))
    #expect(store.state.canvas.nodes[id: free.id]?.workspaceID == workspaceB)
    #expect(store.state.canvas.nodes[id: free.id]?.frame == frameBefore)
    #expect(store.state.undoStack.count == undoBeforeReplug + 1)

    let undoBeforeDisconnect = store.state.undoStack.count
    await store.send(.setWorkspaceMembership(nodeIDs: [free.id], workspaceID: nil))
    #expect(store.state.canvas.nodes[id: free.id]?.workspaceID == nil)
    #expect(store.state.canvas.nodes[id: free.id]?.frame == frameBefore)
    #expect(store.state.undoStack.count == undoBeforeDisconnect + 1)

    await store.send(.undoRequested)
    #expect(store.state.canvas.nodes[id: free.id]?.workspaceID == workspaceB)
    await store.send(.undoRequested)
    #expect(store.state.canvas.nodes[id: free.id]?.workspaceID == workspaceA)
    await store.finish()
  }

  @Test
  func batchConnectRejectsWholeBatchWhenAnyMemberIsInvalid() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.canvas.workspaces.first?.id)
    let free = try #require(store.state.canvas.nodes.first { $0.workspaceID == nil })
    let before = store.state
    await store.send(
      .setWorkspaceMembership(
        nodeIDs: [free.id, CanvasNodeID(rawValue: UUID(0xdead))],
        workspaceID: workspaceID
      )
    )
    #expect(store.state == before)
    #expect(store.state.canvas.nodes[id: free.id]?.workspaceID == nil)
    await store.finish()
  }

  @Test
  func connectingOntoAFoldedWorkspaceEndsPresentationForHiddenMembers() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.canvas.workspaces.first?.id)
    let free = try #require(store.state.canvas.nodes.first { $0.workspaceID == nil })
    await store.send(.workspaceHarnessModeChanged(true))
    await store.send(.workspaceFoldToggleRequested(workspaceID: workspaceID))
    #expect(store.state.canvas.workspaceDomains.first { $0.id == workspaceID }?.isFolded == true)

    await store.send(.canvas(.selectionChanged([free.id])))
    await store.send(.canvas(.focusNode(free.id)))
    #expect(store.state.canvas.selection.contains(free.id))
    #expect(store.state.canvas.focusedNodeID == free.id)

    await store.send(.setWorkspaceMembership(nodeIDs: [free.id], workspaceID: workspaceID))
    #expect(store.state.canvas.nodes[id: free.id]?.workspaceID == workspaceID)
    #expect(!store.state.canvas.selection.contains(free.id))
    #expect(store.state.canvas.focusedNodeID != free.id)
    await store.finish()
  }

  @Test
  func hubCardDockIsOneMembershipWithFrameUpdates() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.canvas.workspaces.first?.id)
    let free = try #require(store.state.canvas.nodes.first { $0.workspaceID == nil })
    let dock = CanvasRect(x: 400, y: 120, width: free.frame.width, height: free.frame.height)
    let beforeCount = store.state.undoStack.count

    await store.send(
      .setWorkspaceMembership(
        nodeIDs: [free.id],
        workspaceID: workspaceID,
        frameUpdates: [CanvasNodeFrameUpdate(id: free.id, frame: dock)]
      )
    )
    #expect(store.state.canvas.nodes[id: free.id]?.workspaceID == workspaceID)
    #expect(store.state.canvas.nodes[id: free.id]?.frame == dock)
    #expect(store.state.undoStack.count == beforeCount + 1)

    await store.send(.undoRequested)
    #expect(store.state.canvas.nodes[id: free.id]?.workspaceID == nil)
    await store.finish()
  }

  @Test
  func disconnectPinsInheritedFilesDirectory() async throws {
    let store = try await readyStore()
    let workspace = try #require(store.state.canvas.workspaces.first)
    let workspaceDirectory = try #require(workspace.directoryPath)
    await store.send(
      .canvas(
        .createTile(
          kind: .files,
          at: CanvasPoint(x: 2_500, y: 2_500),
          workspaceID: workspace.id,
          snapToWorkspaceLayout: false
        )
      )
    )
    let createdID = try #require(store.state.canvas.selection.first)
    #expect(
      FilesTileConfiguration.parse(
        content: try #require(store.state.canvas.nodes[id: createdID]?.content)
      ).rootPath == nil
    )

    await store.send(.setWorkspaceMembership(nodeIDs: [createdID], workspaceID: nil))
    let content = try #require(store.state.canvas.nodes[id: createdID]?.content)
    #expect(FilesTileConfiguration.parse(content: content).rootPath == workspaceDirectory)
    #expect(store.state.canvas.nodes[id: createdID]?.workspaceID == nil)
    await store.finish()
  }
}
