import ComposableArchitecture
import Foundation
import MosaicCanvas
import MosaicCore
import Testing

@testable import MosaicFeatures

@MainActor
@Test
func viewportSettledUpdatesState() async {
  let store = TestStore(initialState: CanvasFeature.State(nodes: [], viewport: .default)) {
    CanvasFeature()
  }

  let viewport = CanvasViewport(center: CanvasPoint(x: 40, y: -20), zoom: 1.5)
  await store.send(.viewportSettled(viewport)) {
    $0.viewport = viewport
  }
}

@MainActor
@Test
func viewportMovedUpdatesState() async {
  let store = TestStore(initialState: CanvasFeature.State(nodes: [], viewport: .default)) {
    CanvasFeature()
  }

  let viewport = CanvasViewport(center: CanvasPoint(x: 10, y: 20), zoom: 0.5)
  await store.send(.viewportMoved(viewport)) {
    $0.viewport = viewport
  }
}

@MainActor
@Test
func selectionChangedUpdatesSelection() async {
  let node = CanvasNode(
    title: "Note",
    frame: CanvasRect(x: 0, y: 0, width: 100, height: 80)
  )
  let store = TestStore(
    initialState: CanvasFeature.State(nodes: [node], selection: [])
  ) {
    CanvasFeature()
  }

  await store.send(.selectionChanged([node.id])) {
    $0.selection = [node.id]
  }
}

@MainActor
@Test
func nodesMovedUpdatesFrames() async {
  let node = CanvasNode(
    title: "Note",
    frame: CanvasRect(x: 0, y: 0, width: 100, height: 80)
  )
  let store = TestStore(
    initialState: CanvasFeature.State(nodes: [node])
  ) {
    CanvasFeature()
  }

  let moved = CanvasRect(x: 30, y: 45, width: 100, height: 80)
  await store.send(
    .nodesMoved([CanvasNodeFrameUpdate(id: node.id, frame: moved)])
  ) {
    $0.nodes[id: node.id]?.frame = moved
  }
}

@MainActor
@Test
func backgroundStyleChangedUpdatesState() async {
  let store = TestStore(
    initialState: CanvasFeature.State(nodes: [], backgroundStyle: .grid)
  ) {
    CanvasFeature()
  }

  await store.send(.backgroundStyleChanged(.dots)) {
    $0.backgroundStyle = .dots
  }

  await store.send(.backgroundStyleChanged(.blank)) {
    $0.backgroundStyle = .blank
  }
}

@MainActor
@Test
func createTileAppendsCenteredNoteAndSelectsIt() async {
  let store = TestStore(
    initialState: CanvasFeature.State(
      nodes: [],
      viewport: CanvasViewport(center: CanvasPoint(x: 100, y: 50), zoom: 1)
    )
  ) {
    CanvasFeature()
  } withDependencies: {
    $0.uuid = .incrementing
  }

  let id = CanvasNodeID(rawValue: UUID(0))
  await store.send(.createTile(kind: .note, at: nil)) {
    $0.nodes = [
      CanvasNode(
        id: id,
        kind: .note,
        title: "Note",
        frame: CanvasRect(x: -20, y: -30, width: 240, height: 160)
      )
    ]
    $0.selection = [id]
    $0.focusedNodeID = id
  }
}

@MainActor
@Test
func createTileCanCarryAPastedNoteBody() async {
  let store = TestStore(
    initialState: CanvasFeature.State(nodes: [])
  ) {
    CanvasFeature()
  } withDependencies: {
    $0.uuid = .incrementing
  }

  let id = CanvasNodeID(rawValue: UUID(0))
  await store.send(.createTile(kind: .note, at: .zero, content: "Standup notes\n- one")) {
    $0.nodes = [
      CanvasNode(
        id: id,
        kind: .note,
        title: "Standup notes",
        frame: CanvasRect(x: -120, y: -80, width: 240, height: 160),
        content: "Standup notes\n- one"
      )
    ]
    $0.selection = [id]
    $0.focusedNodeID = id
  }
}

@MainActor
@Test
func createTileAtWorldPointCentersOnPoint() async {
  let store = TestStore(
    initialState: CanvasFeature.State(nodes: [])
  ) {
    CanvasFeature()
  } withDependencies: {
    $0.uuid = .incrementing
  }

  let id = CanvasNodeID(rawValue: UUID(0))
  let point = CanvasPoint(x: 400, y: 200)
  await store.send(.createTile(kind: .terminal, at: point)) {
    $0.nodes = [
      CanvasNode(
        id: id,
        kind: .terminal,
        title: "Terminal",
        frame: CanvasRect(x: 240, y: 100, width: 320, height: 200)
      )
    ]
    $0.selection = [id]
    $0.focusedNodeID = id
  }
}

@MainActor
@Test
func focusRegionWithFitCentersAndZoomsToTheRegion() async {
  let region = CanvasWorkspacePresentation(
    id: UUID(),
    name: "API",
    frame: CanvasRect(x: 100, y: 100, width: 640, height: 420)
  )
  let store = TestStore(initialState: CanvasFeature.State(workspaces: [region])) {
    CanvasFeature()
  }

  let viewSize = CanvasSize(width: 900, height: 700)
  await store.send(.viewSizeChanged(viewSize)) {
    $0.viewSize = viewSize
  }

  let expectedZoom = CanvasFeature.fitZoom(for: region.frame, in: viewSize, fallback: 1)
  #expect(expectedZoom > 1, "a region smaller than the view should zoom in to fill it")
  #expect(expectedZoom <= CanvasFeature.maximumFitZoom)
  await store.send(.focusRegion(region, fit: true)) {
    $0.viewport = CanvasViewport(center: region.frame.center, zoom: expectedZoom).clamped()
  }
}

/// Fitting a tiny region must not blow the zoom out to the viewport maximum —
/// "a comfortable size", not "as big as physics allows".
@MainActor
@Test
func fitZoomIsCappedForTinyRegions() {
  let zoom = CanvasFeature.fitZoom(
    for: CanvasRect(x: 0, y: 0, width: 240, height: 180),
    in: CanvasSize(width: 1600, height: 1200),
    fallback: 1
  )
  #expect(zoom == CanvasFeature.maximumFitZoom)
}

@MainActor
@Test
func focusRegionWithoutFitOnlyMovesTheCenter() async {
  let region = CanvasWorkspacePresentation(
    id: UUID(),
    name: "API",
    frame: CanvasRect(x: 100, y: 100, width: 640, height: 420)
  )
  let store = TestStore(
    initialState: CanvasFeature.State(
      workspaces: [region],
      viewport: CanvasViewport(center: .zero, zoom: 0.8),
      viewSize: CanvasSize(width: 900, height: 700)
    )
  ) {
    CanvasFeature()
  }

  await store.send(.focusRegion(region, fit: false)) {
    $0.viewport = CanvasViewport(center: region.frame.center, zoom: 0.8)
  }
}

@MainActor
@Test
func regionAccentChangedRecolorsTheRegion() async {
  let region = CanvasWorkspacePresentation(
    id: UUID(),
    name: "API",
    frame: CanvasRect(x: 0, y: 0, width: 400, height: 300)
  )
  let store = TestStore(initialState: CanvasFeature.State(workspaces: [region])) {
    CanvasFeature()
  }

  await store.send(.regionAccentChanged(id: region.id, accent: .green)) {
    $0.workspaces[0].accent = .green
  }
}

@MainActor
@Test
func regionWallpaperChangedPaintsTheRegion() async {
  let region = CanvasWorkspacePresentation(
    id: UUID(),
    name: "API",
    frame: CanvasRect(x: 0, y: 0, width: 400, height: 300)
  )
  let store = TestStore(initialState: CanvasFeature.State(workspaces: [region])) {
    CanvasFeature()
  }

  await store.send(.regionWallpaperChanged(id: region.id, wallpaper: .navy)) {
    $0.workspaces[0].wallpaper = .navy
  }
}

/// A tile born inside a laid-out region takes a slot straight away — the same
/// snap a drop gets. This is what puts a tile created in a fullscreen
/// workspace *into* the arrangement instead of below it.
@MainActor
@Test
func createTileInsideALaidOutRegionSnapsToASlot() async throws {
  let regionFrame = CanvasRect(x: 0, y: 0, width: 640, height: 420)
  let region = CanvasWorkspacePresentation(
    id: UUID(),
    name: "API",
    frame: regionFrame,
    layout: .halves
  )
  let slots = WorkspaceLayout.halves.slots(in: regionFrame)
  let occupant = CanvasNode(
    kind: .note,
    title: "One",
    frame: try #require(slots.first),
    workspaceID: region.id
  )
  let store = TestStore(
    initialState: CanvasFeature.State(
      nodes: [occupant],
      workspaces: [region]
    )
  ) {
    CanvasFeature()
  } withDependencies: {
    $0.uuid = .incrementing
  }
  store.exhaustivity = .off

  // Click near the left (occupied) slot: the free right slot wins.
  await store.send(
    .createTile(
      kind: .note,
      at: CanvasPoint(x: regionFrame.minX + 60, y: regionFrame.midY),
      workspaceID: region.id
    )
  )

  let created = try #require(store.state.nodes.last)
  #expect(created.id != occupant.id)
  #expect(created.frame == slots[1], "the new tile takes the free slot")
}

@MainActor
@Test
func createTileWithoutLayoutSnapHonorsPointInsideLaidOutRegion() async throws {
  let regionFrame = CanvasRect(x: 0, y: 0, width: 640, height: 420)
  let region = CanvasWorkspacePresentation(
    id: UUID(),
    name: "API",
    frame: regionFrame,
    layout: .halves
  )
  let store = TestStore(
    initialState: CanvasFeature.State(workspaces: [region])
  ) {
    CanvasFeature()
  } withDependencies: {
    $0.uuid = .incrementing
  }
  store.exhaustivity = .off

  let point = CanvasPoint(x: regionFrame.minX + 60, y: regionFrame.midY)
  await store.send(
    .createTile(
      kind: .note,
      at: point,
      workspaceID: region.id,
      snapToWorkspaceLayout: false
    )
  )

  let created = try #require(store.state.nodes.last)
  #expect(created.workspaceID == region.id)
  #expect(created.frame.center.x == point.x)
  #expect(created.frame.center.y == point.y)
  #expect(created.frame != WorkspaceLayout.halves.slots(in: regionFrame).first)
}

@MainActor
@Test
func createTileInFrontColumnIgnoresPointerAndUsesNextFrontColumnFrame() async throws {
  let anchor = CanvasPoint(x: 100, y: 100)
  let region = CanvasWorkspacePresentation(
    id: UUID(),
    name: "Hub",
    directoryPath: "/tmp/hub",
    anchor: anchor,
    frame: CanvasRect(x: 0, y: 0, width: 240, height: 112)
  )
  let store = TestStore(
    initialState: CanvasFeature.State(workspaces: [region])
  ) {
    CanvasFeature()
  } withDependencies: {
    $0.uuid = .incrementing
  }
  store.exhaustivity = .off

  let expected = WorkspaceHarnessGeometry.nextFrontColumnFrame(
    workspaceID: region.id,
    anchor: anchor,
    members: [],
    size: defaultSize(for: .terminal)
  )
  await store.send(
    .createTile(
      kind: .terminal,
      at: CanvasPoint(x: 900, y: 900),
      workspaceID: region.id,
      snapToWorkspaceLayout: false,
      placeInFrontColumn: true
    )
  )
  let created = try #require(store.state.nodes.last)
  #expect(created.workspaceID == region.id)
  #expect(created.frame == expected)
}

@MainActor
@Test
func deleteSelectionRemovesSelectedNodes() async {
  let keep = CanvasNode(
    id: CanvasNodeID(rawValue: UUID()),
    title: "Keep",
    frame: CanvasRect(x: 0, y: 0, width: 100, height: 80)
  )
  let drop = CanvasNode(
    id: CanvasNodeID(rawValue: UUID()),
    title: "Drop",
    frame: CanvasRect(x: 40, y: 40, width: 100, height: 80)
  )
  let store = TestStore(
    initialState: CanvasFeature.State(
      nodes: [keep, drop],
      selection: [drop.id],
      focusedNodeID: drop.id
    )
  ) {
    CanvasFeature()
  }

  await store.send(.deleteSelection) {
    $0.nodes = [keep]
    $0.selection = []
    $0.focusedNodeID = nil
  }
}

/// Picking a free tile in the sidebar is the same move as picking a workspace:
/// point the camera at it *and* size it. An agent asking for focus keeps the
/// user's zoom instead — it is showing something, not rearranging the desk.
@MainActor
@Test
func focusTileWithFitCentersAndZoomsToTheTile() async {
  let node = CanvasNode(
    kind: .note,
    title: "Scratch",
    frame: CanvasRect(x: 400, y: 260, width: 240, height: 160)
  )
  let store = TestStore(initialState: CanvasFeature.State(nodes: [node])) {
    CanvasFeature()
  }

  let viewSize = CanvasSize(width: 900, height: 700)
  await store.send(.viewSizeChanged(viewSize)) {
    $0.viewSize = viewSize
  }

  let expectedZoom = CanvasFeature.fitZoom(for: node.frame, in: viewSize, fallback: 1)
  await store.send(.focusTile(node.id, fit: true)) {
    $0.selection = [node.id]
    $0.focusedNodeID = node.id
    $0.viewport = CanvasViewport(center: node.frame.center, zoom: expectedZoom).clamped()
  }
}

@MainActor
@Test
func focusTileWithoutFitLeavesTheZoomAlone() async {
  let node = CanvasNode(
    kind: .note,
    title: "Scratch",
    frame: CanvasRect(x: 400, y: 260, width: 240, height: 160)
  )
  let store = TestStore(
    initialState: CanvasFeature.State(
      nodes: [node],
      viewport: CanvasViewport(center: .zero, zoom: 0.5)
    )
  ) {
    CanvasFeature()
  }

  await store.send(.focusTile(node.id, fit: false)) {
    $0.selection = [node.id]
    $0.focusedNodeID = node.id
    $0.viewport = CanvasViewport(center: node.frame.center, zoom: 0.5).clamped()
  }
}

@MainActor
@Test
func keyboardZoomCentersOnSubjectAndScales() async {
  let node = CanvasNode(
    kind: .note,
    title: "Scratch",
    frame: CanvasRect(x: 200, y: 100, width: 240, height: 160)
  )
  let store = TestStore(
    initialState: CanvasFeature.State(
      nodes: [node],
      viewport: CanvasViewport(center: .zero, zoom: 1)
    )
  ) {
    CanvasFeature()
  }

  let expected = CanvasFeature.viewportAfterKeyboardZoom(
    current: CanvasViewport(center: .zero, zoom: 1),
    factor: CanvasFeature.keyboardZoomFactor,
    subject: node.frame
  )
  await store.send(.zoomBy(factor: CanvasFeature.keyboardZoomFactor, subject: node.frame)) {
    $0.viewport = expected
  }
  #expect(store.state.viewport.center == node.frame.center)
  #expect(store.state.viewport.zoom == CanvasFeature.keyboardZoomFactor)
}

@MainActor
@Test
func keyboardZoomIsNoOpWhileMaximized() async {
  let node = CanvasNode(
    kind: .note,
    title: "Scratch",
    frame: CanvasRect(x: 0, y: 0, width: 200, height: 120)
  )
  let store = TestStore(
    initialState: CanvasFeature.State(
      nodes: [node],
      viewport: CanvasViewport(center: .zero, zoom: 1),
      maximizedNodeID: node.id
    )
  ) {
    CanvasFeature()
  }

  await store.send(.zoomBy(factor: CanvasFeature.keyboardZoomFactor, subject: node.frame))
}

@Test
func viewportAfterKeyboardZoomWithoutSubjectKeepsCenter() {
  let current = CanvasViewport(center: CanvasPoint(x: 40, y: -10), zoom: 1)
  let next = CanvasFeature.viewportAfterKeyboardZoom(
    current: current,
    factor: 2,
    subject: nil
  )
  #expect(next.center == current.center)
  #expect(next.zoom == 2)
}

@Test
func selectionFrameUnionsSelectedTiles() {
  let a = CanvasNode(
    kind: .note,
    title: "A",
    frame: CanvasRect(x: 0, y: 0, width: 100, height: 80)
  )
  let b = CanvasNode(
    kind: .note,
    title: "B",
    frame: CanvasRect(x: 150, y: 50, width: 100, height: 80)
  )
  let frame = CanvasFeature.selectionFrame(nodes: [a, b], selection: [a.id, b.id])
  #expect(frame == CanvasRect(x: 0, y: 0, width: 250, height: 130))
}

@Test
func nextZoomStopWalksTheChromeNotches() {
  #expect(CanvasFeature.nextZoomStop(from: 1.12, direction: .inward) == 1.5)
  #expect(CanvasFeature.nextZoomStop(from: 1.12, direction: .outward) == 1.0)
  #expect(CanvasFeature.nextZoomStop(from: 1.0, direction: .inward) == 1.5)
  #expect(CanvasFeature.nextZoomStop(from: 1.0, direction: .outward) == 0.75)
  #expect(CanvasFeature.nextZoomStop(from: 2.0, direction: .inward) == 2.0)
  #expect(CanvasFeature.nextZoomStop(from: 0.25, direction: .outward) == 0.25)
  #expect(CanvasFeature.nextZoomStop(from: 0.18, direction: .inward) == 0.25)
  #expect(CanvasFeature.nextZoomStop(from: 0.18, direction: .outward) == 0.18)
}

@Test
func nodesFrameUnionsEveryTile() {
  let a = CanvasNode(
    kind: .note,
    title: "A",
    frame: CanvasRect(x: 0, y: 0, width: 100, height: 80)
  )
  let b = CanvasNode(
    kind: .note,
    title: "B",
    frame: CanvasRect(x: 150, y: 50, width: 100, height: 80)
  )
  #expect(CanvasFeature.nodesFrame(nodes: [a, b]) == CanvasRect(x: 0, y: 0, width: 250, height: 130))
  #expect(CanvasFeature.nodesFrame(nodes: [CanvasNode]()) == nil)
}

@Test
func zoomSubjectPrefersSelectionThenActiveWorkspace() {
  let node = CanvasNode(
    kind: .note,
    title: "A",
    frame: CanvasRect(x: 10, y: 20, width: 100, height: 80)
  )
  let region = CanvasWorkspacePresentation(
    id: UUID(),
    name: "Desk",
    frame: CanvasRect(x: 0, y: 0, width: 400, height: 300)
  )
  #expect(
    CanvasFeature.zoomSubject(
      nodes: [node],
      selection: [node.id],
      workspaces: [region],
      activeWorkspaceID: region.id
    ) == node.frame
  )
  #expect(
    CanvasFeature.zoomSubject(
      nodes: [node],
      selection: [],
      workspaces: [region],
      activeWorkspaceID: region.id
    ) == region.frame
  )
  #expect(
    CanvasFeature.zoomSubject(
      nodes: [node],
      selection: [],
      workspaces: [region],
      activeWorkspaceID: nil
    ) == nil
  )
}

@Test
func viewportBySettingZoomRecentersOnSubject() {
  let current = CanvasViewport(center: .zero, zoom: 1.12)
  let subject = CanvasRect(x: 40, y: 10, width: 80, height: 60)
  let next = CanvasFeature.viewportBySettingZoom(current: current, zoom: 1, subject: subject)
  #expect(next.zoom == 1)
  #expect(next.center == subject.center)
}

@MainActor
@Test
func cloningAnAgentTileStartsANewConversation() async {
  let sessionID = UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!
  let source = CanvasNode(
    id: CanvasNodeID(rawValue: UUID(uuidString: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB")!),
    kind: .agent,
    title: "Codex",
    frame: CanvasRect(x: 0, y: 0, width: 380, height: 260),
    content: AgentTileConfiguration(tool: .codex, sessionID: sessionID).contentValue
  )
  let store = TestStore(
    initialState: CanvasFeature.State(nodes: [source], viewport: .default)
  ) {
    CanvasFeature()
  } withDependencies: {
    $0.uuid = .incrementing
  }

  await store.send(.cloneTile(source.id, edge: .right)) {
    var clone = source
    clone.id = CanvasNodeID(rawValue: UUID(0))
    clone.frame.origin.x = source.frame.maxX + CanvasFeature.cloneGap
    clone.content = "codex"
    $0.nodes = [source, clone]
    $0.selection = [clone.id]
    $0.focusedNodeID = clone.id
  }
}

@MainActor
@Test
func bindHostedAgentPromotesATerminalAndKeepsACustomTitle() async {
  let id = CanvasNodeID()
  let sessionID = UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!
  let terminal = CanvasNode(
    id: id,
    kind: .terminal,
    title: "Repo shell",
    frame: CanvasRect(x: 0, y: 0, width: 320, height: 200)
  )
  let store = TestStore(
    initialState: CanvasFeature.State(nodes: [terminal], viewport: .default)
  ) {
    CanvasFeature()
  }
  let configuration = AgentTileConfiguration(tool: .grok, sessionID: sessionID)
  await store.send(.bindHostedAgent(id, configuration)) {
    var node = terminal
    node.kind = .agent
    node.content = configuration.contentValue
    $0.nodes = [node]
  }
  #expect(store.state.nodes[id: id]?.agentSessionID == sessionID)
}

@MainActor
@Test
func bindHostedAgentRenamesADefaultTerminal() async {
  let id = CanvasNodeID()
  let sessionID = UUID(uuidString: "BBBBBBBB-BBBB-BBBB-BBBB-BBBBBBBBBBBB")!
  let terminal = CanvasNode(
    id: id,
    kind: .terminal,
    title: defaultTitle(for: .terminal),
    frame: CanvasRect(x: 0, y: 0, width: 320, height: 200)
  )
  let store = TestStore(
    initialState: CanvasFeature.State(nodes: [terminal], viewport: .default)
  ) {
    CanvasFeature()
  }
  let configuration = AgentTileConfiguration(tool: .claude, sessionID: sessionID)
  await store.send(.bindHostedAgent(id, configuration)) {
    var node = terminal
    node.kind = .agent
    node.title = "Claude"
    node.content = configuration.contentValue
    $0.nodes = [node]
  }
}

@MainActor
@Test
func bindHostedAgentStoresASessionOnAnExistingAgentTile() async {
  let id = CanvasNodeID()
  let sessionID = UUID(uuidString: "CCCCCCCC-CCCC-CCCC-CCCC-CCCCCCCCCCCC")!
  let agent = CanvasNode(
    id: id,
    kind: .agent,
    title: "Grok",
    frame: CanvasRect(x: 0, y: 0, width: 380, height: 260),
    content: "grok"
  )
  let store = TestStore(
    initialState: CanvasFeature.State(nodes: [agent], viewport: .default)
  ) {
    CanvasFeature()
  }
  let configuration = AgentTileConfiguration(tool: .grok, sessionID: sessionID)
  await store.send(.bindHostedAgent(id, configuration)) {
    var node = agent
    node.content = configuration.contentValue
    $0.nodes = [node]
  }
}

@MainActor
@Test
func bindHostedAgentIgnoresTilesThatAreNotShells() async {
  let id = CanvasNodeID()
  let note = CanvasNode(
    id: id,
    kind: .note,
    title: "Note",
    frame: CanvasRect(x: 0, y: 0, width: 240, height: 160),
    content: "hello"
  )
  let store = TestStore(
    initialState: CanvasFeature.State(nodes: [note], viewport: .default)
  ) {
    CanvasFeature()
  }
  await store.send(
    .bindHostedAgent(id, AgentTileConfiguration(tool: .grok, sessionID: UUID()))
  )
}
