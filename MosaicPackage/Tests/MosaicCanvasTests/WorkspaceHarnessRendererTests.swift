import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicCanvas

@MainActor
@Suite(.serialized)
struct WorkspaceHarnessRendererTests {
  private let workspaceID = UUID(uuidString: "00000000-0000-4000-8000-000000000201")!
  private let nodeID = CanvasNodeID(
    rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000202")!
  )

  private func workspace(shortcut: Int? = nil) -> CanvasWorkspace {
    CanvasWorkspace(
      id: workspaceID,
      name: "Renderer",
      anchor: CanvasPoint(x: 0, y: 0),
      accent: .orange,
      shortcut: shortcut
    )
  }

  private func node(
    kind: CanvasNodeKind = .note,
    title: String = "Tile",
    shortcutDigit: Int? = nil
  ) -> CanvasNode {
    CanvasNode(
      id: nodeID,
      kind: kind,
      title: title,
      frame: CanvasRect(x: 180, y: -50, width: 160, height: 100),
      workspaceID: workspaceID,
      shortcutDigit: shortcutDigit
    )
  }

  private func firstHost(for id: CanvasNodeID, in view: NSView) -> CanvasNodeHostView? {
    if let host = view as? CanvasNodeHostView, host.nodeID == id { return host }
    for child in view.subviews {
      if let host = firstHost(for: id, in: child) { return host }
    }
    return nil
  }

  @Test
  func controllerCachesWorldGeometryAcrossProjectionOnlyChanges() {
    let controller = WorkspaceHarnessController()
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    host.wantsLayer = true
    controller.install(in: host)
    controller.apply(workspaces: [workspace()], nodes: [node()])
    controller.project(
      viewport: .default,
      viewSize: CanvasSize(width: 800, height: 600)
    )
    let initial = controller.metrics
    #expect(initial.worldRecomputeCount == 1)
    #expect(initial.visibleHubCount == 1)
    #expect(initial.visibleWireCount >= 1)

    controller.project(
      viewport: CanvasViewport(center: CanvasPoint(x: 20, y: 15), zoom: 1.2),
      viewSize: CanvasSize(width: 800, height: 600)
    )
    #expect(controller.metrics.worldRecomputeCount == initial.worldRecomputeCount)
    #expect(controller.metrics.projectionPassCount == initial.projectionPassCount + 1)
    #expect(controller.worldScene.wires.count == 1)
  }

  @Test
  func waitingProjectionRestylesWithoutChangingWorldGeometry() {
    let attention = TileAttentionStore()
    let controller = WorkspaceHarnessController()
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    host.wantsLayer = true
    controller.install(in: host)
    controller.attention = attention
    controller.apply(workspaces: [workspace()], nodes: [node()])
    controller.project(
      viewport: .default,
      viewSize: CanvasSize(width: 800, height: 600)
    )
    let world = controller.worldScene
    let before = controller.metrics
    attention.bell(for: nodeID)
    #expect(controller.worldScene == world)
    #expect(controller.metrics.worldRecomputeCount == before.worldRecomputeCount)
    #expect(controller.circlePreview.items.first?.waitingCount == 1)
  }

  @Test
  func runningAloneDoesNotCreateWaitingStyleOrAggregate() {
    let attention = TileAttentionStore()
    let controller = WorkspaceHarnessController()
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    host.wantsLayer = true
    controller.install(in: host)
    controller.attention = attention
    controller.apply(workspaces: [workspace()], nodes: [node()])
    controller.project(
      viewport: .default,
      viewSize: CanvasSize(width: 800, height: 600)
    )

    attention.markRunning(for: nodeID)
    #expect(attention.status(for: nodeID) == .running)
    #expect(controller.circlePreview.items.first?.waitingCount == 0)

    attention.bell(for: nodeID)
    #expect(attention.status(for: nodeID) == .waiting)
    #expect(controller.circlePreview.items.first?.waitingCount == 1)
  }

  @Test
  func becameWaitingKeepsCubicWireRouting() throws {
    let attention = TileAttentionStore()
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    host.wantsLayer = true
    let controller = WorkspaceHarnessController()
    controller.install(in: host)
    controller.attention = attention
    controller.apply(workspaces: [workspace()], nodes: [node()])
    controller.project(
      viewport: .default,
      viewSize: CanvasSize(width: 800, height: 600)
    )
    let before = try #require(controller.worldScene.wires.first?.curve)
    attention.bell(for: nodeID)
    let after = try #require(controller.worldScene.wires.first?.curve)
    #expect(after == before)
    #expect(controller.wireLayer.commandCount >= 1)
  }

  @Test
  func transientMemberFrameRefreshesWorldCurveBeforeStoreEcho() {
    let controller = WorkspaceHarnessController()
    controller.apply(workspaces: [workspace()], nodes: [node()])
    let before = controller.worldScene
    let initialMetrics = controller.metrics
    var moved = node()
    moved.frame.origin.x += 120
    controller.refreshGeometryIfNeeded(workspaces: [workspace()], nodes: [moved])
    #expect(controller.metrics.worldRecomputeCount == initialMetrics.worldRecomputeCount + 1)
    #expect(controller.worldScene != before)
    #expect(controller.worldScene.wires.first?.tilePoint != before.wires.first?.tilePoint)
  }

  @Test
  func canonicalFingerprintIgnoresFreeOrphanMovesAndNodeReordering() {
    let orphanWorkspaceID = UUID(uuidString: "00000000-0000-4000-8000-000000000203")!
    let freeID = CanvasNodeID(
      rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000204")!
    )
    let orphanID = CanvasNodeID(
      rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000205")!
    )
    let member = node()
    let free = CanvasNode(
      id: freeID,
      kind: .note,
      title: "Free",
      frame: CanvasRect(x: -300, y: -40, width: 120, height: 80)
    )
    let orphan = CanvasNode(
      id: orphanID,
      kind: .note,
      title: "Orphan",
      frame: CanvasRect(x: -500, y: -40, width: 120, height: 80),
      workspaceID: orphanWorkspaceID
    )
    let controller = WorkspaceHarnessController()
    controller.apply(workspaces: [workspace()], nodes: [member, free, orphan])
    let initialCount = controller.metrics.worldRecomputeCount

    var movedFree = free
    movedFree.frame.origin.x += 700
    var movedOrphan = orphan
    movedOrphan.frame.origin.y += 700
    controller.refreshGeometryIfNeeded(
      workspaces: [workspace()],
      nodes: [movedOrphan, movedFree, member],
      diff: SceneDiff(movedNodeIDs: [freeID, orphanID, nodeID])
    )
    #expect(controller.metrics.worldRecomputeCount == initialCount)

    var movedMember = member
    movedMember.frame.origin.x += 120
    controller.refreshGeometryIfNeeded(
      workspaces: [workspace()],
      nodes: [movedMember, movedFree, movedOrphan],
      diff: SceneDiff(movedNodeIDs: [nodeID])
    )
    #expect(controller.metrics.worldRecomputeCount == initialCount + 1)

    var detached = movedMember
    detached.workspaceID = nil
    var membershipDiff = SceneDiff()
    membershipDiff.membershipChangedNodeIDs = [nodeID]
    controller.refreshGeometryIfNeeded(
      workspaces: [workspace()],
      nodes: [detached, movedFree, movedOrphan],
      diff: membershipDiff
    )
    #expect(controller.metrics.worldRecomputeCount == initialCount + 2)

    var reattached = detached
    reattached.workspaceID = workspaceID
    controller.refreshGeometryIfNeeded(
      workspaces: [workspace()],
      nodes: [movedFree, movedOrphan, reattached]
    )
    #expect(controller.metrics.worldRecomputeCount == initialCount + 3)

    var movedWorkspace = workspace()
    movedWorkspace.anchor = CanvasPoint(x: 40, y: 30)
    controller.refreshGeometryIfNeeded(
      workspaces: [movedWorkspace],
      nodes: [movedFree, movedOrphan, reattached],
      diff: SceneDiff(movedWorkspaceIDs: [workspaceID])
    )
    #expect(controller.metrics.worldRecomputeCount == initialCount + 4)
  }

  @Test
  func refreshGeometryCopiesShortcutAndSubtitleWithoutRecompute() {
    let controller = WorkspaceHarnessController()
    var hubWorkspace = workspace(shortcut: 1)
    hubWorkspace.directoryPath = "/tmp/a"
    controller.apply(workspaces: [hubWorkspace], nodes: [node()])
    let before = controller.metrics.worldRecomputeCount
    hubWorkspace.shortcutDigit = 4
    hubWorkspace.directoryPath = "/tmp/b"
    hubWorkspace.name = "Renamed"
    controller.refreshGeometryIfNeeded(workspaces: [hubWorkspace], nodes: [node()])
    #expect(controller.metrics.worldRecomputeCount == before)
    #expect(controller.worldScene.hubs.first?.shortcutDigit == 4)
    #expect(controller.worldScene.hubs.first?.subtitle == "/tmp/b")
    #expect(controller.worldScene.hubs.first?.name == "Renamed")
  }

  @Test
  func controllerUnregistersAttentionObservationOnDestruction() {
    let attention = TileAttentionStore()
    #expect(attention.globalObserverCountForTesting == 0)
    do {
      let controller = WorkspaceHarnessController()
      controller.attention = attention
      #expect(attention.globalObserverCountForTesting == 1)
    }
    #expect(attention.globalObserverCountForTesting == 0)
  }

  @Test
  func modeAttentionAndMaximizePreserveModelAndContentIdentity() {
    _ = NSApplication.shared
    let sessions = TerminalSessionStore()
    let factory = DefaultCanvasNodeContentFactory(terminalSessions: sessions)
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let canvas = InfiniteCanvasNSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    canvas.contentFactory = factory
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    window.layoutIfNeeded()
    canvas.layoutSubtreeIfNeeded()
    defer { window.orderOut(nil) }

    let region = CanvasWorkspaceRegion(
      workspace: workspace(),
      frame: CanvasRect(x: -300, y: -200, width: 600, height: 400)
    )
    let tile = node()
    let normal = CanvasSceneSnapshot(
      workspaces: [region],
      nodes: [tile],
      viewport: .default
    )
    canvas.apply(snapshot: normal, forceViewport: true)
    guard let host = firstHost(for: nodeID, in: canvas), let content = host.contentView else {
      Issue.record("expected a stable tile host and content view")
      return
    }
    let ids = canvas.currentSnapshot.nodes.map(\.id)
    let frames = canvas.currentSnapshot.nodes.map(\.frame)
    let memberships = canvas.currentSnapshot.nodes.map(\.workspaceID)
    let anchor = canvas.currentSnapshot.workspaces.first?.workspace.anchor

    sessions.attention.markRunning(for: nodeID)
    #expect(host.contentView === content)
    #expect(canvas.currentSnapshot.nodes.map(\.id) == ids)
    #expect(canvas.currentSnapshot.nodes.map(\.frame) == frames)
    #expect(canvas.currentSnapshot.nodes.map(\.workspaceID) == memberships)
    #expect(canvas.currentSnapshot.workspaces.first?.workspace.anchor == anchor)

    let maximized = CanvasSceneSnapshot(
      workspaces: [region],
      nodes: [tile],
      viewport: .default,
      maximizedNodeID: nodeID
    )
    canvas.apply(snapshot: maximized, forceViewport: true)
    #expect(canvas.workspaceHarnessController.harnessLayer.isHidden)
    #expect(canvas.workspaceHarnessController.visibility.hubs.isEmpty)
    #expect(canvas.workspaceHarnessController.visibility.wires.isEmpty)
    #expect(host.contentView === content)
  }
}
