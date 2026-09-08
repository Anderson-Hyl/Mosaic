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
struct WorkspaceHubNavigationTests {
  @Test(arguments: [false, true], WorkspaceArrangement.allCases)
  func radialArrangementPersistsAsOneUndo(isFolded: Bool, arrangement: WorkspaceArrangement) async throws {
    let store = try await readyStore(isFolded: isFolded)
    let before = store.state
    let updates = try #require(WorkspaceRadialLayout.frames(workspaceID: workspaceID,
      nodes: Array(before.canvas.nodes), workspaces: before.canvas.workspaceDomains, arrangement: arrangement))
    await store.send(.canvas(.nodesMoved(updates)))
    await store.finish()
    let after = store.state
    expectNoDifference(after.undoStack.count, before.undoStack.count + 1)
    expectNoDifference(after.canvas.workspaceDomains, before.canvas.workspaceDomains)
    expectNoDifference(after.canvas.selection, before.canvas.selection)
    expectNoDifference(after.canvas.viewport, before.canvas.viewport)
    expectNoDifference(after.canvas.nodes[id: nodeID]?.frame, updates.first?.frame)
    let saved = try await RoomStore.loadOrCreateActiveRoom()
    expectNoDifference(saved.nodes, Array(after.canvas.nodes))
    await store.send(.undoRequested)
    await store.finish()
    expectNoDifference(store.state.canvas.nodes, before.canvas.nodes)
    await store.send(.redoRequested)
    await store.finish()
    expectNoDifference(store.state.canvas.nodes, after.canvas.nodes)
  }

  @Test func rejectedRoomMovePreservesCanvasAndReportsRecoverableFailure() async throws {
    let store = try await readyStore(isFolded: true)
    let destination = try #require(
      (try await RoomStore.createRoom(name: "Blocked", includeStarterWorkspace: false))
        .first { $0.name == "Blocked" }
    )
    try await RoomStore.persistCanvas(
      roomID: destination.id, viewport: .default, backgroundStyle: .grid,
      workspaces: [], nodes: [CanvasNode(
        id: CanvasNodeID(rawValue: UUID(-1)), kind: .note, title: "Obstacle",
        frame: CanvasRect(x: -100_000, y: -100_000, width: 200_000, height: 200_000)
      )]
    )
    let original = store.state
    await store.send(.moveWorkspaceToRoom(workspaceID: workspaceID, destinationRoomID: destination.id))
    await store.receive(\.workspaceRoomMoveFailed) {
      $0.workspaceRoomMoveFailure = .noAvailableSpace
    }
    await store.send(.workspaceRoomMoveFailureConsumed(.invalidGeometry))
    await store.send(.workspaceRoomMoveFailureConsumed(.noAvailableSpace)) {
      $0.workspaceRoomMoveFailure = nil
    }
    await store.finish()
    expectNoDifference(store.state, original)
  }

  private let roomID = UUID(uuidString: "00000000-0000-4000-8000-000000000501")!
  private let workspaceID = UUID(uuidString: "00000000-0000-4000-8000-000000000502")!
  private let nodeID = CanvasNodeID(
    rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000503")!
  )

  private func readyStore(
    anchor: CanvasPoint? = CanvasPoint(x: 20, y: 30),
    isFolded: Bool = false,
    selectMember: Bool = false,
    hasActiveWorkspace: Bool = true
  ) async throws -> TestStoreOf<AppFeature> {
    if let anchor {
      _ = try await RoomStore.createRoom(
        id: roomID,
        workspaceID: workspaceID,
        name: "Room",
        workspaceName: "Project",
        directoryPath: "/tmp/project",
        frame: CanvasRect(x: -300, y: -200, width: 600, height: 400),
        workspaceAnchor: anchor
      )
    } else {
      _ = try await RoomStore.createRoom(
        id: roomID,
        name: "Room",
        directoryPath: "/tmp/project",
        includeStarterWorkspace: false
      )
      _ = try await RoomStore.createWorkspace(
        id: workspaceID,
        roomID: roomID,
        name: "Project",
        directoryPath: "/tmp/project",
        frame: .zero,
        anchor: nil
      )
    }
    var snapshot = try await RoomStore.activateWorkspace(
      roomID: roomID,
      workspaceID: workspaceID
    )
    var workspace = try #require(snapshot.workspaces.first { $0.id == workspaceID })
    workspace.isFolded = isFolded
    let node = CanvasNode(
      id: nodeID,
      kind: .note,
      title: "Member",
      frame: CanvasRect(x: 300, y: 100, width: 120, height: 80),
      workspaceID: workspaceID
    )
    try await RoomStore.persistCanvas(
      roomID: roomID,
      viewport: CanvasViewport(center: CanvasPoint(x: -800, y: 900), zoom: 2),
      backgroundStyle: snapshot.backgroundStyle,
      workspaces: [workspace],
      workspacePresentations: snapshot.workspacePresentations,
      nodes: [node]
    )
    snapshot = try await RoomStore.activateWorkspace(
      roomID: roomID,
      workspaceID: workspaceID
    )
    let outline = try await RoomStore.loadOutline()
    var state = AppFeature.State(
      phase: .ready,
      canvas: CanvasFeature.State(
        nodes: IdentifiedArray(uniqueElements: snapshot.nodes),
        workspaceDomains: snapshot.workspaces,
        workspacePresentations: snapshot.workspacePresentations,
        viewport: snapshot.viewport,
        selection: selectMember ? [nodeID] : [],
        focusedNodeID: selectMember ? nodeID : nil,
        viewSize: CanvasSize(width: 1_000, height: 700)
      ),
      roomID: snapshot.roomID,
      roomName: snapshot.roomName,
      activeWorkspaceID: hasActiveWorkspace ? snapshot.workspaceID : nil,
      activeWorkspaceDirectory: hasActiveWorkspace ? snapshot.workspaceDirectory : nil,
      roomDirectory: snapshot.roomDirectory,
      outline: outline
    )
    // Normal room activation intentionally performs the one-time nil-anchor
    // placement. Restore the malformed read-path fixture here so this test
    // exercises the reducer's defensive rejection without bypassing the real
    // persistence bootstrap used by the rest of the suite.
    if anchor == nil {
      state.canvas.workspaceDomains[0].anchor = nil
      state.canvas.workspacePresentations[0].workspace.anchor = nil
    }
    let store = TestStore(initialState: state) { AppFeature() }
    store.exhaustivity = .off
    return store
  }

  @Test(arguments: [false, true], WorkspaceMemberCreation.choices)
  func inspectorCreationPreservesExistingMembersAndIsOneUndo(isFolded: Bool, choice: WorkspaceMemberCreation.Choice) async throws {
    let store = try await readyStore(isFolded: isFolded)
    await store.send(.workspaceSelected(roomID: roomID, workspaceID: workspaceID, source: .canvas))
    await store.finish()
    let before = store.state
    await store.send(.inspectorAddTileTapped(workspaceID: workspaceID, kind: choice.kind, agent: choice.agent))
    await store.finish()
    let added = try #require(store.state.canvas.nodes.last)
    expectNoDifference(Array(store.state.canvas.nodes.dropLast()), Array(before.canvas.nodes))
    expectNoDifference(store.state.canvas.workspaceDomains, before.canvas.workspaceDomains)
    expectNoDifference(added.workspaceID, workspaceID)
    expectNoDifference(added.kind, choice.kind)
    expectNoDifference(added.content, choice.agent?.rawValue ?? "")
    expectNoDifference(TileDirectory.resolvedLaunch(node: added,
      workspaces: store.state.canvas.workspaceDomains, room: store.state.roomDirectory), "/tmp/project")
    expectNoDifference(store.state.canvas.selection, [added.id])
    expectNoDifference(store.state.canvas.focusedNodeID, added.id)
    expectNoDifference(store.state.revealedWorkspaceMemberIDs.contains(added.id), isFolded)
    expectNoDifference(store.state.canvas.viewport, before.canvas.viewport)
    expectNoDifference(store.state.workspaceCameraRequest?.target,
      .revealMember(added.frame, insetPoints: WorkspaceHubProjection.comfortableInsetPoints))
    expectNoDifference(store.state.undoStack.count, before.undoStack.count + 1)
    let saved = try await RoomStore.loadOrCreateActiveRoom()
    expectNoDifference(saved.nodes, Array(store.state.canvas.nodes))
    await store.send(.undoRequested)
    await store.finish()
    expectNoDifference(store.state.canvas.nodes, before.canvas.nodes)
    #expect(!store.state.revealedWorkspaceMemberIDs.contains(added.id))
    await store.send(.redoRequested)
    await store.finish()
    expectNoDifference(store.state.canvas.nodes.last, added)
  }

  @Test(arguments: WorkspaceMemberCreation.choices)
  func wireCreationUsesCapturedPointAndWorkspaceWithOneUndo(choice: WorkspaceMemberCreation.Choice) async throws {
    let store = try await readyStore(isFolded: true, selectMember: true)
    let before = store.state
    let point = CanvasPoint(x: -1200, y: 800)
    await store.send(.workspaceWireCreateTileTapped(workspaceID: workspaceID,
      kind: choice.kind, agent: choice.agent, point: point))
    await store.finish()
    let added = try #require(store.state.canvas.nodes.last)
    expectNoDifference(Array(store.state.canvas.nodes.dropLast()), Array(before.canvas.nodes))
    expectNoDifference(added.workspaceID, workspaceID)
    expectNoDifference(added.kind, choice.kind)
    expectNoDifference(added.content, choice.agent?.rawValue ?? "")
    expectNoDifference(added.frame.center, point)
    guard case let .workspace(inspected) = store.state.inspectorSubject else {
      Issue.record("Created member must retain its Hub Inspector")
      return
    }
    expectNoDifference(inspected.value.id, workspaceID)
    expectNoDifference(inspected.memberCount, before.canvas.nodes.count + 1)
    expectNoDifference(store.state.canvas.workspaceDomains, before.canvas.workspaceDomains)
    expectNoDifference(store.state.revealedWorkspaceMemberIDs.contains(added.id), true)
    expectNoDifference(store.state.undoStack.count, before.undoStack.count + 1)
    let saved = try await RoomStore.loadOrCreateActiveRoom()
    expectNoDifference(saved.nodes, Array(store.state.canvas.nodes))
    await store.send(.undoRequested)
    await store.finish()
    expectNoDifference(store.state.canvas.nodes, before.canvas.nodes)
    await store.send(.redoRequested)
    await store.finish()
    expectNoDifference(store.state.canvas.nodes.last, added)
  }

  @Test(arguments: [false, true])
  func wireConnectAddsFreeTileInPlaceWithOneUndo(isFolded: Bool) async throws {
    let store = try await readyStore(isFolded: isFolded)
    await store.send(.canvas(.createTile(kind: .terminal, at: CanvasPoint(x: -1200, y: 800),
      snapToWorkspaceLayout: false)))
    await store.finish()
    let tile = try #require(store.state.canvas.nodes.last)
    expectNoDifference(tile.workspaceID, nil)
    let before = store.state
    await store.send(.workspaceWireConnectTileTapped(workspaceID: workspaceID, nodeID: tile.id))
    await store.finish()
    let after = store.state
    let connected = try #require(after.canvas.nodes[id: tile.id])
    expectNoDifference(connected.workspaceID, workspaceID)
    expectNoDifference(connected.frame, tile.frame)
    expectNoDifference(connected.content, tile.content)
    expectNoDifference(Array(after.canvas.nodes.dropLast()), Array(before.canvas.nodes.dropLast()))
    expectNoDifference(after.canvas.workspaceDomains, before.canvas.workspaceDomains)
    expectNoDifference(after.canvas.selection, before.canvas.selection)
    expectNoDifference(after.canvas.focusedNodeID, before.canvas.focusedNodeID)
    expectNoDifference(after.canvas.viewport, before.canvas.viewport)
    expectNoDifference(after.workspaceCameraRequest, before.workspaceCameraRequest)
    expectNoDifference(after.expandedWorkspaceID, workspaceID)
    expectNoDifference(after.revealedWorkspaceMemberIDs.contains(tile.id), isFolded)
    expectNoDifference(after.undoStack.count, before.undoStack.count + 1)
    let saved = try await RoomStore.loadOrCreateActiveRoom()
    expectNoDifference(saved.nodes, Array(after.canvas.nodes))
    await store.send(.undoRequested)
    await store.finish()
    expectNoDifference(store.state.canvas.nodes, before.canvas.nodes)
    await store.send(.redoRequested)
    await store.finish()
    expectNoDifference(store.state.canvas.nodes[id: tile.id], connected)
  }

  @Test(arguments: [false, true])
  func hubDropConnectMovesAndJoinsWithOneUndo(isFolded: Bool) async throws {
    let store = try await readyStore(isFolded: isFolded)
    await store.send(.canvas(.createTile(kind: .terminal, at: CanvasPoint(x: -1200, y: 800),
      snapToWorkspaceLayout: false)))
    await store.finish()
    let tile = try #require(store.state.canvas.nodes.last)
    expectNoDifference(tile.workspaceID, nil)
    let moved = CanvasRect(x: 40, y: -20, width: tile.frame.width, height: tile.frame.height)
    let before = store.state
    await store.send(.workspaceHubDropConnectTapped(
      workspaceID: workspaceID, nodeIDs: [tile.id],
      frameUpdates: [CanvasNodeFrameUpdate(id: tile.id, frame: moved)]))
    await store.finish()
    let after = store.state
    let connected = try #require(after.canvas.nodes[id: tile.id])
    expectNoDifference(connected.workspaceID, workspaceID)
    expectNoDifference(connected.frame, moved)
    expectNoDifference(connected.content, tile.content)
    expectNoDifference(Array(after.canvas.nodes.dropLast()), Array(before.canvas.nodes.dropLast()))
    expectNoDifference(after.canvas.workspaceDomains, before.canvas.workspaceDomains)
    expectNoDifference(after.canvas.selection, before.canvas.selection)
    expectNoDifference(after.canvas.focusedNodeID, before.canvas.focusedNodeID)
    expectNoDifference(after.canvas.viewport, before.canvas.viewport)
    expectNoDifference(after.expandedWorkspaceID, workspaceID)
    expectNoDifference(after.revealedWorkspaceMemberIDs.contains(tile.id), isFolded)
    expectNoDifference(after.undoStack.count, before.undoStack.count + 1)
    let saved = try await RoomStore.loadOrCreateActiveRoom()
    expectNoDifference(saved.nodes, Array(after.canvas.nodes))
    await store.send(.undoRequested)
    await store.finish()
    expectNoDifference(store.state.canvas.nodes, before.canvas.nodes)
    await store.send(.redoRequested)
    await store.finish()
    expectNoDifference(store.state.canvas.nodes[id: tile.id], connected)
  }

  @Test func hubDropConnectRejectsMembersAndUnknownTargetsWithoutUndo() async throws {
    let store = try await readyStore()
    let before = store.state
    let frame = try #require(before.canvas.nodes[id: nodeID]?.frame)
    await store.send(.workspaceHubDropConnectTapped(
      workspaceID: workspaceID, nodeIDs: [nodeID],
      frameUpdates: [CanvasNodeFrameUpdate(id: nodeID, frame: frame.offset(by: CanvasPoint(x: 12, y: 8)))]))
    await store.send(.workspaceHubDropConnectTapped(
      workspaceID: roomID, nodeIDs: [nodeID], frameUpdates: []))
    await store.send(.workspaceHubDropConnectTapped(
      workspaceID: workspaceID, nodeIDs: [CanvasNodeID(rawValue: UUID())], frameUpdates: []))
    await store.finish()
    expectNoDifference(store.state, before)
  }

  @Test func wireConnectRejectsMembersAndUnknownTargetsWithoutUndo() async throws {
    let store = try await readyStore()
    let before = store.state
    await store.send(.workspaceWireConnectTileTapped(workspaceID: workspaceID, nodeID: nodeID))
    await store.send(.workspaceWireConnectTileTapped(workspaceID: roomID, nodeID: nodeID))
    await store.send(.workspaceWireConnectTileTapped(workspaceID: workspaceID,
      nodeID: CanvasNodeID(rawValue: UUID())))
    await store.finish()
    expectNoDifference(store.state, before)
  }

  @Test func wireCreationRejectsInvalidTargetAndPointWithoutUndo() async throws {
    let store = try await readyStore()
    let before = store.state
    await store.send(.workspaceWireCreateTileTapped(workspaceID: roomID, kind: .note, agent: nil, point: .zero))
    await store.send(.workspaceWireCreateTileTapped(workspaceID: workspaceID, kind: .note, agent: nil,
      point: CanvasPoint(x: .infinity, y: 0)))
    await store.finish()
    expectNoDifference(store.state, before)
  }

  @Test func workspaceOpenSpacePersistsAllMembersAndAnchorWithOneUndo() async throws {
    let store = try await readyStore(isFolded: true)
    let member = try #require(store.state.canvas.nodes[id: nodeID])
    await store.send(.canvas(.createTile(kind: .note, at: member.frame.center, snapToWorkspaceLayout: false)))
    await store.send(.workspaceSelected(roomID: roomID, workspaceID: workspaceID, source: .canvas))
    await store.finish()
    let before = store.state
    await store.send(.canvas(.moveToOpenSpace(.workspace(workspaceID))))
    await store.finish()
    let after = store.state
    #expect(after.canvas.nodes[id: nodeID]?.frame != member.frame)
    expectNoDifference(after.canvas.nodes.last, before.canvas.nodes.last)
    expectNoDifference(after.canvas.nodes[id: nodeID]?.workspaceID, workspaceID)
    expectNoDifference(after.canvas.workspaceDomains[0].isFolded, true)
    expectNoDifference(after.revealedWorkspaceMemberIDs, before.revealedWorkspaceMemberIDs)
    expectNoDifference(after.undoStack.count, before.undoStack.count + 1)
    let persisted = try await RoomStore.loadOrCreateActiveRoom()
    expectNoDifference(persisted.nodes, Array(after.canvas.nodes))
    expectNoDifference(persisted.workspaces, after.canvas.workspaceDomains)
    await store.send(.undoRequested)
    await store.finish()
    expectNoDifference(store.state.canvas.nodes, before.canvas.nodes)
    expectNoDifference(store.state.canvas.workspaceDomains, before.canvas.workspaceDomains)
    await store.send(.redoRequested)
    await store.finish()
    expectNoDifference(store.state.canvas.nodes, after.canvas.nodes)
    expectNoDifference(store.state.canvas.workspaceDomains, after.canvas.workspaceDomains)
  }

  @Test func inspectorCreationRejectsStaleUnsupportedAndModalRequests() async throws {
    let store = try await readyStore()
    await store.send(.workspaceSelected(roomID: roomID, workspaceID: workspaceID, source: .canvas))
    await store.finish()
    let before = store.state
    await store.send(.inspectorAddTileTapped(workspaceID: roomID, kind: .note))
    expectNoDifference(store.state, before)
    await store.send(.inspectorAddTileTapped(workspaceID: workspaceID, kind: .web))
    expectNoDifference(store.state, before)
    await store.send(.inspectorAddTileTapped(workspaceID: workspaceID, kind: .agent))
    expectNoDifference(store.state, before)
    await store.send(.renameWorkspaceTapped(workspaceID: workspaceID))
    let editing = store.state
    await store.send(.inspectorAddTileTapped(workspaceID: workspaceID, kind: .note))
    expectNoDifference(store.state, editing)
    await store.finish()
  }

  @Test
  func explicitHubNavigationAndSidebarUseCanonicalBoundsAndRefitOnRepeat() async throws {
    let store = try await readyStore()
    let originalViewport = store.state.canvas.viewport
    let expected = try #require(
      WorkspaceHarnessGeometry.resolve(
        workspaces: store.state.canvas.workspaceDomains,
        nodes: Array(store.state.canvas.nodes)
      ).workspaceBounds[workspaceID]
    )

    await store.send(
      .workspaceHubNavigationRequested(workspaceID: workspaceID)
    )
    #expect(store.state.activeWorkspaceID == workspaceID)
    #expect(store.state.expandedWorkspaceID == workspaceID)
    #expect(store.state.activeWorkspaceDirectory == "/tmp/project")
    #expect(store.state.canvas.viewport == originalViewport)
    #expect(
      store.state.workspaceCameraRequest
        == WorkspaceCameraRequest(revision: 1, target: .fitWorkspace(expected))
    )

    await store.send(.workspaceCameraRequestConsumed(revision: 0))
    #expect(store.state.workspaceCameraRequest?.revision == 1)
    await store.send(.workspaceCameraRequestConsumed(revision: 1))
    #expect(store.state.workspaceCameraRequest == nil)

    await store.send(
      .workspaceSelected(roomID: roomID, workspaceID: workspaceID, source: .sidebar)
    )
    #expect(
      store.state.workspaceCameraRequest
        == WorkspaceCameraRequest(revision: 2, target: .fitWorkspace(expected))
    )
    await store.finish()
  }

  @Test(arguments: [false, true])
  func commandGSelectsExistingWorkspaceWithoutCreatingOrFitting(isFolded: Bool) async throws {
    let store = try await readyStore(isFolded: isFolded, selectMember: true)
    store.exhaustivity = .on
    await store.send(.encloseSelectionAsWorkspace) {
      $0.canvas.focusedNodeID = nil
      $0.canvas.selection = []
      $0.expandedWorkspaceID = self.workspaceID
    }
    await store.finish()
  }

  @Test(arguments: [false, true])
  func canvasSelectionKeepsCameraGeometryAndFoldWhileTakingSelection(isFolded: Bool) async throws {
    let store = try await readyStore(isFolded: isFolded, selectMember: true)
    store.exhaustivity = .on

    await store.send(
      .workspaceSelected(roomID: roomID, workspaceID: workspaceID, source: .canvas)
    ) {
      $0.canvas.focusedNodeID = nil
      $0.canvas.selection = []
      $0.expandedWorkspaceID = self.workspaceID
    }
    // Repeated selection must not enqueue a camera request or add undo history.
    await store.send(
      .workspaceSelected(roomID: roomID, workspaceID: workspaceID, source: .canvas)
    )
    await store.finish()
  }

  @Test
  func canvasSelectionActivatesWorkspaceContextWithoutFit() async throws {
    let store = try await readyStore(hasActiveWorkspace: false)
    store.exhaustivity = .on
    await store.send(
      .workspaceSelected(roomID: roomID, workspaceID: workspaceID, source: .canvas)
    ) {
      $0.activeWorkspaceID = self.workspaceID
      $0.activeWorkspaceDirectory = "/tmp/project"
      $0.expandedWorkspaceID = self.workspaceID
    }
    await store.finish()
  }

  @Test
  func canvasSelectionSupersedesAnUnconsumedFitWithoutIssuingAnother() async throws {
    let store = try await readyStore()
    await store.send(.workspaceHubNavigationRequested(workspaceID: workspaceID))
    #expect(store.state.workspaceCameraRequest != nil)
    let revision = store.state.workspaceCameraRevision
    store.exhaustivity = .on

    await store.send(
      .workspaceSelected(roomID: roomID, workspaceID: workspaceID, source: .canvas)
    ) {
      $0.workspaceCameraRequest = nil
    }
    expectNoDifference(store.state.workspaceCameraRevision, revision)
    await store.finish()
  }

  @Test
  func explicitHubNavigationRejectsMissingWorkspace() async throws {
    let store = try await readyStore()
    store.exhaustivity = .on
    await store.send(.workspaceHubNavigationRequested(workspaceID: roomID))
    await store.finish()
  }

  @Test
  func canonicalFocusRejectsAnUnanchoredWorkspaceWithoutSideEffects() async throws {
    let store = try await readyStore(anchor: nil)
    let before = store.state
    await store.send(
      .workspaceSelected(roomID: roomID, workspaceID: workspaceID, source: .sidebar)
    )
    #expect(store.state == before)
    await store.finish()
  }

  @Test
  func crossRoomWorkspaceSelectionFocusesAfterDestinationMount() async throws {
    let store = try await readyStore()
    let destinationRoomID = UUID(
      uuidString: "00000000-0000-4000-8000-000000000504"
    )!
    let destinationWorkspaceID = UUID(
      uuidString: "00000000-0000-4000-8000-000000000505"
    )!
    let destinationNodeID = CanvasNodeID(
      rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000506")!
    )
    let destinationAnchor = CanvasPoint(x: 1_200, y: -450)
    _ = try await RoomStore.createRoom(
      id: destinationRoomID,
      workspaceID: destinationWorkspaceID,
      name: "Destination",
      workspaceName: "Destination Workspace",
      directoryPath: "/tmp/destination",
      frame: CanvasRect(x: 900, y: -650, width: 600, height: 400),
      workspaceAnchor: destinationAnchor
    )
    let destination = try await RoomStore.activateWorkspace(
      roomID: destinationRoomID,
      workspaceID: destinationWorkspaceID
    )
    let destinationNode = CanvasNode(
      id: destinationNodeID,
      kind: .note,
      title: "Destination Member",
      frame: CanvasRect(x: 1_520, y: -500, width: 140, height: 90),
      workspaceID: destinationWorkspaceID
    )
    try await RoomStore.persistCanvas(
      roomID: destinationRoomID,
      viewport: destination.viewport,
      backgroundStyle: destination.backgroundStyle,
      workspaces: destination.workspaces,
      workspacePresentations: destination.workspacePresentations,
      nodes: [destinationNode]
    )
    let expected = try #require(
      WorkspaceHarnessGeometry.resolve(
        workspaces: destination.workspaces,
        nodes: [destinationNode]
      ).workspaceBounds[destinationWorkspaceID]
    )

    await store.send(
      .workspaceSelected(
        roomID: destinationRoomID,
        workspaceID: destinationWorkspaceID,
        source: .sidebar
      )
    )
    await store.receive(\.workspaceActivated)
    #expect(store.state.roomID == destinationRoomID)
    #expect(store.state.activeWorkspaceID == destinationWorkspaceID)
    #expect(store.state.expandedWorkspaceID == destinationWorkspaceID)
    #expect(store.state.workspaceCameraRequest?.target == .fitWorkspace(expected))
    #expect(store.state.pendingWorkspaceFocus == nil)
    await store.finish()
  }

  @Test
  func focusExitPreservesIdentityCameraFoldAndReveal() async throws {
    let store = try await readyStore(isFolded: true)
    await store.send(
      .workspaceSelected(roomID: roomID, workspaceID: workspaceID, source: .canvas)
    )
    await store.send(.workspaceMemberRevealEnsured(workspaceID: workspaceID, nodeID: nodeID))
    let request = store.state.workspaceCameraRequest
    let viewport = store.state.canvas.viewport

    await store.send(.workspaceFocusExited)
    #expect(store.state.expandedWorkspaceID == nil)
    #expect(store.state.activeWorkspaceID == workspaceID)
    #expect(store.state.revealedWorkspaceMemberIDs == [nodeID])
    #expect(store.state.canvas.workspaceDomains.first?.isFolded == true)
    #expect(store.state.workspaceCameraRequest == request)
    #expect(store.state.canvas.viewport == viewport)
    await store.finish()
  }

  @Test
  func hubMoveIsOneAnchorOnlyHistoryStepAndFoldSurvivesUndoRedo() async throws {
    let store = try await readyStore()
    let originalWorkspace = try #require(store.state.canvas.workspaces.first)
    let originalNodes = store.state.canvas.nodes
    let movedAnchor = CanvasPoint(x: 700, y: -250)

    await store.send(
      .workspaceHubMoveCommitted(workspaceID: workspaceID, anchor: movedAnchor)
    )
    #expect(store.state.canvas.workspaces.first?.anchor == movedAnchor)
    #expect(store.state.canvas.workspaces.first?.frame == originalWorkspace.frame)
    #expect(store.state.canvas.nodes == originalNodes)
    #expect(store.state.undoStack.count == 1)
    #expect(
      store.state.outline.first { $0.id == roomID }?.workspaces.first?.anchor == movedAnchor
    )

    await store.send(.workspaceFoldToggleRequested(workspaceID: workspaceID))
    #expect(store.state.canvas.workspaceDomains.first?.isFolded == true)
    #expect(store.state.undoStack.count == 1, "fold is durable but not an undo step")

    await store.send(.undoRequested)
    #expect(store.state.canvas.workspaces.first?.anchor == originalWorkspace.anchor)
    #expect(store.state.canvas.workspaceDomains.first?.isFolded == true)
    await store.send(.redoRequested)
    #expect(store.state.canvas.workspaces.first?.anchor == movedAnchor)
    #expect(store.state.canvas.workspaceDomains.first?.isFolded == true)
    await store.finish()
  }

  @Test
  func optionDragHubMoveIsOneHistoryStepPreservingRelativeMemberFrames() async throws {
    let store = try await readyStore()
    let originalAnchor = try #require(store.state.canvas.workspaces.first?.anchor)
    let originalNode = try #require(store.state.canvas.nodes[id: nodeID])
    let delta = CanvasPoint(x: 40, y: -25)
    let movedAnchor = CanvasPoint(x: originalAnchor.x + delta.x, y: originalAnchor.y + delta.y)
    let movedFrame = originalNode.frame.offset(by: delta)

    await store.send(
      .workspaceHubMoveCommitted(
        workspaceID: workspaceID,
        anchor: movedAnchor,
        memberFrameUpdates: [CanvasNodeFrameUpdate(id: nodeID, frame: movedFrame)]
      )
    )
    #expect(store.state.canvas.workspaces.first?.anchor == movedAnchor)
    #expect(store.state.canvas.nodes[id: nodeID]?.frame == movedFrame)
    #expect(store.state.canvas.nodes[id: nodeID]?.frame.size == originalNode.frame.size)
    #expect(
      store.state.canvas.nodes[id: nodeID]!.frame.origin.x - movedAnchor.x
        == originalNode.frame.origin.x - originalAnchor.x
    )
    #expect(store.state.undoStack.count == 1)

    await store.send(.undoRequested)
    #expect(store.state.canvas.workspaces.first?.anchor == originalAnchor)
    #expect(store.state.canvas.nodes[id: nodeID]?.frame == originalNode.frame)
    await store.finish()
  }

  @Test
  func foldAndChipRevealCleanOnlyNewlyHiddenPresentation() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.focusNode(nodeID)))
    await store.send(.canvas(.toggleMaximized(nodeID)))
    await store.send(.workspaceFoldToggleRequested(workspaceID: workspaceID))
    #expect(store.state.canvas.workspaceDomains.first?.isFolded == true)
    #expect(store.state.canvas.focusedNodeID == nil)
    #expect(store.state.canvas.maximizedNodeID == nil)
    #expect(!store.state.canvas.selection.contains(nodeID))
    #expect(store.state.canvas.nodes[id: nodeID] != nil)

    await store.send(.workspaceMemberRevealToggled(workspaceID: workspaceID, nodeID: nodeID))
    #expect(store.state.revealedWorkspaceMemberIDs == [nodeID])
    await store.send(
      .workspaceMemberNavigationRequested(workspaceID: workspaceID, nodeID: nodeID)
    )
    #expect(store.state.canvas.focusedNodeID == nodeID)
    #expect(store.state.revealedWorkspaceMemberIDs == [nodeID])
    #expect(
      store.state.workspaceCameraRequest?.target
        == .revealMember(
          try #require(store.state.canvas.nodes[id: nodeID]?.frame),
          insetPoints: WorkspaceHubProjection.comfortableInsetPoints
        )
    )
    await store.send(.workspaceMemberRevealToggled(workspaceID: workspaceID, nodeID: nodeID))
    #expect(store.state.canvas.focusedNodeID == nil)
    #expect(store.state.revealedWorkspaceMemberIDs.isEmpty)

    await store.send(.workspaceFoldToggleRequested(workspaceID: workspaceID))
    #expect(store.state.canvas.workspaceDomains.first?.isFolded == false)
    #expect(store.state.revealedWorkspaceMemberIDs.isEmpty)
    await store.finish()
  }

  @Test
  func ordinaryRoomLoadResetsS4PresentationButKeepsRestoredActiveIdentity() async throws {
    let store = try await readyStore(isFolded: true)
    await store.send(
      .workspaceSelected(roomID: roomID, workspaceID: workspaceID, source: .canvas)
    )
    await store.send(.workspaceMemberRevealEnsured(workspaceID: workspaceID, nodeID: nodeID))
    let snapshot = try await RoomStore.activateWorkspace(
      roomID: roomID,
      workspaceID: workspaceID
    )

    await store.send(.roomLoaded(snapshot))
    #expect(store.state.activeWorkspaceID == workspaceID)
    #expect(store.state.expandedWorkspaceID == nil)
    #expect(store.state.revealedWorkspaceMemberIDs.isEmpty)
    #expect(store.state.workspaceCameraRequest == nil)
    await store.finish()
  }
}
