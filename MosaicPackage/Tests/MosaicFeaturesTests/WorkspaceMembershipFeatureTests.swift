import ComposableArchitecture
import CustomDump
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
  func batchMembershipPreservesAllGeometryOrderAndCameraThroughUndoRedo() async throws {
    let store = try await readyStore()
    let roomID = try #require(store.state.roomID)
    let workspaceA = try #require(store.state.activeWorkspaceID)
    let workspaceB = UUID(0xb0b)
    await store.send(.agent(.createWorkspace(id: workspaceB, roomID: roomID, name: "Other", directoryPath: nil)))
    await store.receive(\.outlineLoaded)
    await store.receive(\.canvas.regionsLoaded)
    await store.receive(\.canvas.focusRegion)
    await store.finish()

    let ids = Array(store.state.canvas.nodes.ids)
    #expect(ids.count > 1)
    let frames = store.state.canvas.nodes.map(\.frame)
    let viewport = store.state.canvas.viewport
    let domains = store.state.canvas.workspaceDomains

    // Connect a mixed free/member batch, replug the whole batch, then disconnect.
    // Array order is the canvas's z-order; frame includes both position and size.
    for target: UUID? in [workspaceA, workspaceB, nil] {
      let before = store.state.canvas.nodes
      let historyCount = store.state.undoStack.count
      await store.send(.setWorkspaceMembership(nodeIDs: ids, workspaceID: target))
      await store.finish()
      let after = store.state.canvas.nodes
      expectNoDifference(Array(after.ids), ids)
      expectNoDifference(after.map(\.frame), frames)
      expectNoDifference(store.state.canvas.viewport, viewport)
      expectNoDifference(store.state.canvas.workspaceDomains, domains)
      #expect(after.allSatisfy { $0.workspaceID == target })
      expectNoDifference(store.state.undoStack.count, historyCount + 1)
      let persisted = try await RoomStore.loadOrCreateActiveRoom()
      expectNoDifference(persisted.nodes, Array(after))

      await store.send(.undoRequested)
      await store.finish()
      expectNoDifference(store.state.canvas.nodes, before)
      expectNoDifference(store.state.canvas.viewport, viewport)
      await store.send(.redoRequested)
      await store.finish()
      expectNoDifference(store.state.canvas.nodes, after)
      expectNoDifference(store.state.canvas.viewport, viewport)
    }
  }

  @Test(arguments: ["mixed", "invalid"])
  func commandGKeepsConfirmationAndRejectsPartialSelections(kind: String) async throws {
    let store = try await readyStore()
    await store.send(.workspaceHarnessModeChanged(true))
    let free = try #require(store.state.canvas.nodes.first { $0.workspaceID == nil })
    let member = try #require(store.state.canvas.nodes.first { $0.workspaceID != nil })
    let ids: Set<CanvasNodeID>
    switch kind {
    case "free": ids = [free.id]
    case "mixed": ids = [free.id, member.id]
    default: ids = [free.id, CanvasNodeID(rawValue: UUID(0xdead))]
    }
    await store.send(.canvas(.selectionChanged(ids)))
    let before = store.state
    await store.send(.encloseSelectionAsWorkspace)
    if kind == "invalid" {
      expectNoDifference(store.state, before)
    } else {
      let editor = try #require(store.state.workspaceEditor)
      expectNoDifference(Set(editor.memberIDs), ids)
      expectNoDifference(store.state.canvas, before.canvas)
      expectNoDifference(store.state.undoStack, before.undoStack)
      expectNoDifference(store.state.workspaceCameraRequest, before.workspaceCameraRequest)
      if kind == "mixed" {
        let summary = try #require(editor.transferSummary)
        #expect(summary.matches(nodes: Array(store.state.canvas.nodes)))
        #expect(summary.text.contains("1 unassigned tile"))
        var changed = Array(store.state.canvas.nodes)
        changed.removeAll { $0.id == member.id }
        #expect(!summary.matches(nodes: changed))
        changed = Array(store.state.canvas.nodes)
        let index = try #require(changed.firstIndex { $0.id == free.id })
        changed[index].workspaceID = member.workspaceID
        #expect(!summary.matches(nodes: changed))
      } else {
        #expect(editor.transferSummary == nil)
      }
      await store.send(.workspaceEditorCancelled)
      expectNoDifference(store.state.canvas, before.canvas)
      expectNoDifference(store.state.undoStack, before.undoStack)
      #expect(store.state.workspaceEditor == nil)
    }
    await store.finish()
  }

  @Test
  func freeSelectionQuickCreatesOneUndoableWorkspaceWithoutMovingTiles() async throws {
    let store = try await readyStore()
    await store.send(.workspaceHarnessModeChanged(true))
    let ids = Set(store.state.canvas.nodes.filter { $0.workspaceID == nil }.map(\.id))
    #expect(!ids.isEmpty)
    await store.send(.canvas(.selectionChanged(ids)))
    let before = store.state
    await store.send(.encloseSelectionAsWorkspace)
    await store.finish()
    let id = try #require(store.state.expandedWorkspaceID)
    let after = store.state.canvas
    #expect(store.state.workspaceEditor == nil)
    #expect(after.selection.isEmpty)
    expectNoDifference(after.workspaces.count, before.canvas.workspaces.count + 1)
    expectNoDifference(after.nodes.map(\.frame), before.canvas.nodes.map(\.frame))
    expectNoDifference(after.nodes.map(\.id), before.canvas.nodes.map(\.id))
    expectNoDifference(after.viewport, before.canvas.viewport)
    expectNoDifference(store.state.workspaceCameraRequest, before.workspaceCameraRequest)
    for node in after.nodes {
      expectNoDifference(node.workspaceID, ids.contains(node.id) ? id : before.canvas.nodes[id: node.id]?.workspaceID)
    }
    expectNoDifference(store.state.undoStack.count, before.undoStack.count + 1)
    let persisted = try await RoomStore.loadOrCreateActiveRoom()
    expectNoDifference(persisted.nodes, Array(after.nodes))
    await store.send(.undoRequested)
    await store.finish()
    expectNoDifference(store.state.canvas.nodes, before.canvas.nodes)
    expectNoDifference(store.state.canvas.workspaces, before.canvas.workspaces)
    await store.send(.redoRequested)
    await store.finish()
    expectNoDifference(store.state.canvas.nodes, after.nodes)
    expectNoDifference(store.state.canvas.workspaces, after.workspaces)
  }

  @Test
  func mixedConfirmationRejectsChangedMembershipAtSubmission() async throws {
    let store = try await readyStore()
    await store.send(.workspaceHarnessModeChanged(true))
    let free = try #require(store.state.canvas.nodes.first { $0.workspaceID == nil })
    let member = try #require(store.state.canvas.nodes.first { $0.workspaceID != nil })
    await store.send(.canvas(.selectionChanged([free.id, member.id])))
    await store.send(.encloseSelectionAsWorkspace)
    await store.send(.setWorkspaceMembership(nodeIDs: [free.id], workspaceID: member.workspaceID))
    let before = store.state
    await store.send(.workspaceEditorSubmitted(.init(
      name: "Should not create", directoryPath: nil, opensAsNewRoom: false
    )))
    #expect(store.state.workspaceEditorError != nil)
    expectNoDifference(store.state.canvas, before.canvas)
    expectNoDifference(store.state.undoStack, before.undoStack)
    expectNoDifference(store.state.workspaceEditor, before.workspaceEditor)
    await store.finish()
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
    let persistedBefore = try await RoomStore.loadOrCreateActiveRoom()
    await store.send(
      .setWorkspaceMembership(
        nodeIDs: [free.id, CanvasNodeID(rawValue: UUID(0xdead))],
        workspaceID: workspaceID
      )
    )
    #expect(store.state == before)
    #expect(store.state.canvas.nodes[id: free.id]?.workspaceID == nil)
    await store.finish()
    let persistedAfter = try await RoomStore.loadOrCreateActiveRoom()
    expectNoDifference(persistedAfter.nodes, persistedBefore.nodes)
    expectNoDifference(persistedAfter.workspaces, persistedBefore.workspaces)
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
