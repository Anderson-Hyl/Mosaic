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

  private func layer(named name: String, from view: NSView) -> CALayer? {
    func search(_ layer: CALayer?) -> CALayer? {
      guard let layer else { return nil }
      if layer.name == name { return layer }
      return layer.sublayers?.lazy.compactMap(search).first
    }
    return search(view.layer)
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
    #expect(initial.visibleWireCount == 1)
    #expect(initial.visiblePortCount == 1)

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
    #expect(controller.visibility.wires.map(\.nodeID) == [nodeID])
    #expect(controller.visibleHubViews.first?.waitingMemberCount == 1)
  }

  @Test
  func runningAloneDoesNotCreateWaitingStyleOrAggregate() {
    let attention = TileAttentionStore()
    let controller = WorkspaceHarnessController()
    controller.attention = attention
    controller.apply(workspaces: [workspace()], nodes: [node()])
    controller.project(
      viewport: .default,
      viewSize: CanvasSize(width: 800, height: 600)
    )

    attention.markRunning(for: nodeID)
    #expect(attention.status(for: nodeID) == .running)
    #expect(controller.visibleHubViews.first?.waitingMemberCount == 0)
    #expect(controller.visibility.wires.first?.nodeID == nodeID)

    attention.bell(for: nodeID)
    #expect(attention.status(for: nodeID) == .waiting)
    #expect(controller.visibleHubViews.first?.waitingMemberCount == 1)
  }

  @Test
  func expandedPortsCarryFiveStateLampsAndTitles() throws {
    let attention = TileAttentionStore()
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    host.wantsLayer = true
    let controller = WorkspaceHarnessController()
    controller.install(in: host)
    controller.attention = attention
    let member = node(kind: .terminal, title: "Agent", shortcutDigit: 2)
    controller.apply(workspaces: [workspace(shortcut: 1)], nodes: [member])
    controller.presentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: workspaceID,
      expandedWorkspaceID: workspaceID
    )
    attention.markRunning(for: nodeID)
    controller.project(
      viewport: .default,
      viewSize: CanvasSize(width: 800, height: 600)
    )
    let hub = try #require(controller.visibleHubViews.first)
    #expect(hub.mode.isExpanded == true)
    #expect(controller.worldScene.hubs.first?.shortcutDigit == 1)
    let port = try #require(hub.portPresentations.first)
    #expect(port.nodeID == nodeID)
    #expect(port.title == "Agent")
    #expect(port.shortcutDigit == 2)
    #expect(port.lamp == .running)
    #expect(port.edge != nil)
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
  func waitingPulseFiresOncePerBecameWaitingAndSkipsReduceMotion() throws {
    let attention = TileAttentionStore()
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    host.wantsLayer = true
    let controller = WorkspaceHarnessController()
    controller.install(in: host)
    controller.attention = attention
    controller.apply(workspaces: [workspace()], nodes: [node(kind: .terminal)])
    controller.project(
      viewport: .default,
      viewSize: CanvasSize(width: 800, height: 600)
    )

    attention.bell(for: nodeID)
    let firstPulse = controller.activePulseLayerForTesting
    #expect(firstPulse != nil)

    attention.bell(for: nodeID)
    #expect(controller.activePulseLayerForTesting === firstPulse)

    attention.userInput(for: nodeID)
    attention.markRunning(for: nodeID)
    #expect(controller.visibleHubViews.first?.waitingMemberCount == 0)

    attention.bell(for: nodeID)
    let secondPulse = try #require(controller.activePulseLayerForTesting)
    #expect(secondPulse !== firstPulse)

    controller.isEnabled = false
    attention.userInput(for: nodeID)
    attention.bell(for: nodeID)
    #expect(controller.activePulseLayerForTesting == nil)
  }

  @Test
  func collapsedLampPressNavigatesMember() throws {
    let attention = TileAttentionStore()
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    host.wantsLayer = true
    let window = NSWindow(
      contentRect: host.frame,
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    window.contentView = host
    window.makeKeyAndOrderFront(nil)
    defer { window.orderOut(nil) }

    let controller = WorkspaceHarnessController()
    controller.install(in: host)
    controller.attention = attention
    controller.apply(
      workspaces: [workspace()],
      nodes: [node(kind: .terminal, title: "Shell", shortcutDigit: 3)]
    )
    controller.presentation = WorkspaceHubRuntimePresentation(activeWorkspaceID: workspaceID)
    controller.project(
      viewport: .default,
      viewSize: CanvasSize(width: 800, height: 600)
    )
    let hub = try #require(controller.visibleHubViews.first)
    #expect(hub.mode.isCompact)
    let needle = nodeID.rawValue.uuidString
    let lamp = try #require(
      hub.subviews.compactMap { $0 as? NSButton }.first {
        $0.accessibilityIdentifier().contains(needle)
      }
    )
    var navigated: CanvasNodeID?
    controller.onMemberNavigationRequested = { _, id in navigated = id }
    lamp.performClick(nil as Any?)
    #expect(navigated == nodeID)
  }

  @Test
  func gitCaptionProviderRunsOnExpandNotCollapsed() async throws {
    let host = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    host.wantsLayer = true
    let controller = WorkspaceHarnessController()
    controller.install(in: host)
    final class Counter: @unchecked Sendable {
      var value = 0
      var lastPath = ""
    }
    let fetches = Counter()
    controller.gitCaptionProvider = { path in
      fetches.value += 1
      fetches.lastPath = path
      return "main · 2"
    }
    var hubWorkspace = workspace(shortcut: 1)
    hubWorkspace.directoryPath = "/tmp/mosaic-hub"
    controller.apply(workspaces: [hubWorkspace], nodes: [node()])
    controller.project(
      viewport: .default,
      viewSize: CanvasSize(width: 800, height: 600)
    )
    #expect(fetches.value == 0)
    #expect(controller.visibleHubViews.first?.mode.isCompact == true)

    controller.presentation = WorkspaceHubRuntimePresentation(
      activeWorkspaceID: workspaceID,
      expandedWorkspaceID: workspaceID
    )
    controller.project(
      viewport: .default,
      viewSize: CanvasSize(width: 800, height: 600)
    )
    await Task.yield()
    await Task.yield()
    #expect(fetches.value == 1)
    #expect(fetches.lastPath == "/tmp/mosaic-hub")
    let hub = try #require(controller.visibleHubViews.first)
    #expect(hub.mode.isExpanded)
    let home = NSHomeDirectory()
    #expect(WorkspaceHubView.abbreviatedPath(home + "/Code/mosaic") == "~/Code/mosaic")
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
    // The diff deliberately claims all three nodes moved. It is a legacy
    // animation signal, not permission to invalidate the canonical harness
    // graph.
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
  func hubUsesOpaqueAccentForInkContrastInBothAppearances() {
    let hubView = WorkspaceHubView(frame: .zero)
    let hub = Hub(
      id: workspaceID,
      name: "Orange workspace",
      accent: .orange,
      anchor: .zero,
      memberIDs: [nodeID]
    )
    let pill = { layer(named: "mosaic.workspaceHub.pill", from: hubView) as? CAShapeLayer }

    for appearance in [NSAppearance(named: .aqua), NSAppearance(named: .darkAqua)] {
      hubView.appearance = appearance
      hubView.update(hub: hub, waitingMemberCount: 0, theme: .standard)
      hubView.frame = NSRect(x: 0, y: 0, width: hubView.intrinsicContentSize.width, height: 28)
      hubView.layoutSubtreeIfNeeded()
      #expect((pill()?.fillColor?.alpha ?? 0) == 1)
      #expect(pill()?.strokeColor != nil)
      let labels = hubView.subviews.compactMap { $0 as? NSTextField }
        .filter { !$0.isHidden && !$0.stringValue.isEmpty }
      #expect(labels.count >= 2)
      #expect(labels.allSatisfy { ($0.textColor?.alphaComponent ?? 0) == 1 })
    }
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
  func departingHostClearsPortBeforeAnimatedRemoval() {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let canvas = InfiniteCanvasNSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    canvas.sceneAnimationDuration = 0.22
    canvas.workspaceRendererMode = .harness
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
    let retained = CanvasNode(
      id: CanvasNodeID(
        rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000206")!
      ),
      kind: .note,
      title: "Retained",
      frame: CanvasRect(x: -280, y: 120, width: 120, height: 80)
    )
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        workspaces: [region],
        nodes: [tile, retained],
        viewport: .default
      ),
      forceViewport: true
    )
    guard let host = firstHost(for: nodeID, in: canvas) else {
      Issue.record("expected the member host to be attached")
      return
    }
    let port = layer(named: "mosaic.workspacePort", from: host)
    #expect(port?.isHidden == false)

    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        workspaces: [region],
        nodes: [retained],
        viewport: .default
      )
    )
    #expect(canvas.departingHostCount == 1)
    #expect(layer(named: "mosaic.workspacePort", from: host)?.isHidden == true)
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
    canvas.workspaceRendererMode = .harness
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
    canvas.workspaceRendererMode = .legacyRegions
    canvas.workspaceRendererMode = .harness
    #expect(host.contentView === content)
    #expect(canvas.currentSnapshot.nodes.map(\.id) == ids)
    #expect(canvas.currentSnapshot.nodes.map(\.frame) == frames)
    #expect(canvas.currentSnapshot.nodes.map(\.workspaceID) == memberships)
    #expect(canvas.currentSnapshot.workspaces.first?.workspace.anchor == anchor)

    let maximized = CanvasSceneSnapshot(
      workspaces: [region],
      nodes: [tile],
      viewport: .default,
      maximizedRegionID: workspaceID
    )
    canvas.apply(snapshot: maximized, forceViewport: true)
    #expect(canvas.workspaceHarnessController.harnessLayer.isHidden)
    #expect(canvas.workspaceHarnessController.visibility.hubs.isEmpty)
    #expect(canvas.workspaceHarnessController.visibility.wires.isEmpty)
    #expect(layer(named: "mosaic.workspacePort", from: host)?.isHidden == true)
    #expect(host.contentView === content)
  }

  @Test
  func disabledHarnessClearsPresentationButKeepsScene() {
    let controller = WorkspaceHarnessController()
    controller.apply(workspaces: [workspace()], nodes: [node()])
    controller.project(
      viewport: .default,
      viewSize: CanvasSize(width: 800, height: 600)
    )
    let world = controller.worldScene
    controller.isEnabled = false
    #expect(controller.worldScene == world)
    #expect(controller.visibleHubViews.isEmpty)
    #expect(controller.visibility.wires.isEmpty)
    #expect(controller.harnessLayer.isHidden)
  }
}
