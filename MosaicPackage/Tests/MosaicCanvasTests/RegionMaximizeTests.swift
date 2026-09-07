import AppKit
import MosaicCore
import Testing

@testable import MosaicCanvas

/// Maximizing projects a workspace over the whole viewport at 1:1 — content
/// reflows to genuinely use the window — and stays fully *usable*: the
/// projection is a bijection, so every world-space tile gesture (drag, resize,
/// snap, create) works through its inverse, and edits made fullscreen are real
/// edits. Only the canvas-level gestures (pan, zoom, region chrome) are gone,
/// because the canvas itself is not on screen. The close button only asks —
/// deletion is confirmed by the app layer above.
@MainActor
@Suite(.serialized)
struct RegionMaximizeTests {
  private func region(
    id: UUID = UUID(),
    name: String = "API",
    directoryPath: String? = "/tmp/api",
    frame: CanvasRect,
    layout: WorkspaceLayout = .freeform
  ) -> CanvasWorkspaceRegion {
    CanvasWorkspaceRegion(
      id: id,
      name: name,
      directoryPath: directoryPath,
      frame: frame,
      layout: layout
    )
  }

  private func makeCanvas(
    nodes: [CanvasNode] = [],
    workspaces: [CanvasWorkspaceRegion]
  ) -> (NSWindow, InfiniteCanvasNSView) {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let canvas = InfiniteCanvasNSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    window.layoutIfNeeded()
    canvas.layoutSubtreeIfNeeded()
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        workspaces: workspaces,
        nodes: nodes,
        viewport: CanvasViewport(center: .zero, zoom: 1)
      ),
      forceViewport: true
    )
    return (window, canvas)
  }

  private func viewPoint(_ world: CanvasPoint) -> NSPoint {
    NSPoint(x: 400 + world.x, y: 300 + world.y)
  }

  private func closeButtonCenter(of frame: CanvasRect) -> CanvasPoint {
    CanvasPoint(x: frame.maxX - 17, y: frame.minY + WorkspaceLayout.titleInset / 2)
  }

  private func maximizeButtonCenter(of frame: CanvasRect) -> CanvasPoint {
    CanvasPoint(x: frame.maxX - 39, y: frame.minY + WorkspaceLayout.titleInset / 2)
  }

  private func settingsButtonCenter(of frame: CanvasRect) -> CanvasPoint {
    CanvasPoint(x: frame.maxX - 61, y: frame.minY + WorkspaceLayout.titleInset / 2)
  }

  private func layoutButtonCenter(of frame: CanvasRect) -> CanvasPoint {
    CanvasPoint(x: frame.maxX - 83, y: frame.minY + WorkspaceLayout.titleInset / 2)
  }

  private func mouse(
    _ type: NSEvent.EventType,
    at viewPoint: NSPoint,
    in canvas: InfiniteCanvasNSView,
    window: NSWindow
  ) -> NSEvent {
    NSEvent.mouseEvent(
      with: type,
      location: canvas.convert(viewPoint, to: nil),
      modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: 1
    )!
  }

  private func click(at world: CanvasPoint, on canvas: InfiniteCanvasNSView, window: NSWindow) {
    let point = viewPoint(world)
    canvas.mouseDown(with: mouse(.leftMouseDown, at: point, in: canvas, window: window))
    canvas.mouseUp(with: mouse(.leftMouseUp, at: point, in: canvas, window: window))
  }

  private func drag(
    from start: NSPoint,
    to end: NSPoint,
    in canvas: InfiniteCanvasNSView,
    window: NSWindow
  ) {
    canvas.mouseDown(with: mouse(.leftMouseDown, at: start, in: canvas, window: window))
    canvas.mouseDragged(with: mouse(.leftMouseDragged, at: end, in: canvas, window: window))
    canvas.mouseUp(with: mouse(.leftMouseUp, at: end, in: canvas, window: window))
  }

  /// The projection's scales for the standard 800×600 canvas and 38pt header.
  private func scales(of regionFrame: CanvasRect) -> (x: Double, y: Double) {
    (
      800 / regionFrame.width,
      562 / (regionFrame.height - WorkspaceLayout.titleInset)
    )
  }

  /// Mirrors the canvas's fullscreen mapping: the region's content area (below
  /// its title strip) onto the viewport below the header bar. The header
  /// height is pinned here on purpose — it is part of the presentation's
  /// contract, not an implementation detail tests should shrug at.
  private func presentedFrame(
    of tileFrame: CanvasRect,
    in regionFrame: CanvasRect,
    canvasSize: NSSize = NSSize(width: 800, height: 600),
    headerHeight: CGFloat = 38
  ) -> CGRect {
    let sourceY = regionFrame.minY + WorkspaceLayout.titleInset
    let sourceHeight = regionFrame.height - WorkspaceLayout.titleInset
    let scaleX = canvasSize.width / regionFrame.width
    let scaleY = (canvasSize.height - headerHeight) / sourceHeight
    return CGRect(
      x: (tileFrame.minX - regionFrame.minX) * scaleX,
      y: headerHeight + (tileFrame.minY - sourceY) * scaleY,
      width: tileFrame.width * scaleX,
      height: tileFrame.height * scaleY
    )
  }

  private func firstDescendant<T: NSView>(in view: NSView, as type: T.Type) -> T? {
    if let match = view as? T { return match }
    for child in view.subviews {
      if let found = firstDescendant(in: child, as: type) { return found }
    }
    return nil
  }

  private func host(for id: CanvasNodeID, in canvas: InfiniteCanvasNSView) -> CanvasNodeHostView? {
    func walk(_ view: NSView) -> CanvasNodeHostView? {
      if let host = view as? CanvasNodeHostView, host.nodeID == id { return host }
      for child in view.subviews {
        if let found = walk(child) { return found }
      }
      return nil
    }
    return walk(canvas)
  }

  private func header(in canvas: InfiniteCanvasNSView) -> MaximizeHeaderView? {
    firstDescendant(in: canvas, as: MaximizeHeaderView.self)
  }

  private func expectClose(
    _ actual: CGRect,
    _ expected: CGRect,
    _ label: String,
    accuracy: CGFloat = 0.001
  ) {
    #expect(abs(actual.minX - expected.minX) < accuracy, "\(label): x \(actual) vs \(expected)")
    #expect(abs(actual.minY - expected.minY) < accuracy, "\(label): y \(actual) vs \(expected)")
    #expect(abs(actual.width - expected.width) < accuracy, "\(label): width \(actual) vs \(expected)")
    #expect(
      abs(actual.height - expected.height) < accuracy, "\(label): height \(actual) vs \(expected)"
    )
  }

  // MARK: - Close

  /// Deleting a workspace is destructive, so the button only *asks* — the app
  /// layer confirms before anything happens.
  @Test func theCloseButtonRequestsConfirmationAndTouchesNothing() {
    let frame = CanvasRect(x: -200, y: -150, width: 400, height: 300)
    let target = region(frame: frame)
    let inside = CanvasNode(
      kind: .note,
      title: "Inside",
      frame: CanvasRect(x: -100, y: -50, width: 100, height: 80),
      workspaceID: target.id
    )
    let (window, canvas) = makeCanvas(nodes: [inside], workspaces: [target])
    defer { window.orderOut(nil) }

    var requested: UUID?
    var regions: [CanvasWorkspaceRegion] = []
    var moved: [CanvasNodeFrameUpdate] = []
    canvas.callbacks = CanvasSceneCallbacks(
      nodesMoved: { moved = $0 },
      regionsChanged: { regions = $0 },
      regionCloseRequested: { requested = $0 }
    )

    click(at: closeButtonCenter(of: frame), on: canvas, window: window)

    #expect(requested == target.id)
    #expect(regions.isEmpty, "asking must not edit region geometry")
    #expect(moved.isEmpty, "asking must not move tiles")
    #expect(
      canvas.currentSnapshot.workspaces.first { $0.id == target.id }?.frame == frame,
      "the region stays exactly where it was until the app confirms"
    )
  }

  // MARK: - Maximize

  /// The button asks for the presentation and nothing else: no region resize,
  /// no tile re-flow, no persistence — the exact opposite of a geometry edit.
  @Test func theMaximizeButtonPresentsWithoutTouchingGeometry() {
    let frame = CanvasRect(x: -200, y: -150, width: 400, height: 300)
    let target = region(frame: frame)
    let (window, canvas) = makeCanvas(workspaces: [target])
    defer { window.orderOut(nil) }

    var toggled: UUID?
    var selected: UUID?
    var regions: [CanvasWorkspaceRegion] = []
    var moved: [CanvasNodeFrameUpdate] = []
    canvas.callbacks = CanvasSceneCallbacks(
      nodesMoved: { moved = $0 },
      regionsChanged: { regions = $0 },
      regionSelected: { selected = $0 },
      regionMaximizeToggleRequested: { toggled = $0 }
    )

    click(at: maximizeButtonCenter(of: frame), on: canvas, window: window)

    #expect(toggled == target.id)
    #expect(selected == target.id, "filling the window with a workspace also makes it active")
    #expect(regions.isEmpty, "presenting must not edit region geometry")
    #expect(moved.isEmpty, "presenting must not move tiles")
  }

  /// The heart of the feature: member tiles keep their arrangement, scaled to
  /// fill the space below the header, and each is laid out *at* its on-screen
  /// size — 1:1, so content reflows instead of being the small tile blown up.
  @Test func aFullscreenWorkspaceFillsTheViewportProportionallyAtOneToOne() throws {
    let frame = CanvasRect(x: -200, y: -150, width: 400, height: 300)
    let target = region(frame: frame)
    let inside = CanvasNode(
      kind: .note,
      title: "Inside",
      frame: CanvasRect(x: -180, y: -100, width: 100, height: 80),
      workspaceID: target.id
    )
    let free = CanvasNode(
      kind: .note,
      title: "Free",
      frame: CanvasRect(x: 300, y: 0, width: 80, height: 60)
    )
    let (window, canvas) = makeCanvas(nodes: [inside, free], workspaces: [target])
    defer { window.orderOut(nil) }

    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        workspaces: [target],
        nodes: [inside, free],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        maximizedRegionID: target.id
      ),
      forceViewport: true
    )

    let insideHost = try #require(host(for: inside.id, in: canvas))
    expectClose(
      insideHost.frame,
      presentedFrame(of: inside.frame, in: frame),
      "member tile"
    )
    let content = try #require(insideHost.contentView)
    #expect(
      content.frame.size == insideHost.frame.size,
      "presented 1:1 — laid out at window size, not scaled up from world size"
    )

    #expect(
      host(for: free.id, in: canvas) == nil,
      "a tile outside the workspace has no place in its fullscreen presentation"
    )

    let headerView = try #require(header(in: canvas))
    #expect(!headerView.isHidden)
    #expect(headerView.frame.width == 800)
    // The header's own exit is the way back: a presentation fills the window,
    // so nothing floats a picture of the canvas over it.
    #expect(
      canvas.subviews.allSatisfy { String(describing: type(of: $0)) != "CanvasPreviewView" },
      "no floating canvas thumbnail over a presentation"
    )

    // The world never moved: presenting is not an edit.
    let current = canvas.currentSnapshot
    #expect(current.nodes.first { $0.id == inside.id }?.frame == inside.frame)
    #expect(current.workspaces.first { $0.id == target.id }?.frame == frame)
  }

  @Test func restoreReturnsToTheCanvasExactlyAsItWas() throws {
    let frame = CanvasRect(x: -200, y: -150, width: 400, height: 300)
    let target = region(frame: frame)
    let inside = CanvasNode(
      kind: .note,
      title: "Inside",
      frame: CanvasRect(x: -100, y: -50, width: 100, height: 80),
      workspaceID: target.id
    )
    let (window, canvas) = makeCanvas(nodes: [inside], workspaces: [target])
    defer { window.orderOut(nil) }

    let maximized = CanvasSceneSnapshot(
      workspaces: [target],
      nodes: [inside],
      viewport: CanvasViewport(center: .zero, zoom: 1),
      maximizedRegionID: target.id
    )
    canvas.apply(snapshot: maximized, forceViewport: true)

    var restored = maximized
    restored.maximizedRegionID = nil
    canvas.apply(snapshot: restored, forceViewport: true)

    let insideHost = try #require(host(for: inside.id, in: canvas))
    // Viewport at centre zero, zoom 1: view = world + (400, 300).
    expectClose(
      insideHost.frame,
      CGRect(x: 300, y: 250, width: 100, height: 80),
      "restored tile"
    )
    #expect(header(in: canvas)?.isHidden == true)
  }

  @Test func theHeaderExitButtonRestoresTheWorkspace() throws {
    let frame = CanvasRect(x: -200, y: -150, width: 400, height: 300)
    let target = region(frame: frame)
    let (window, canvas) = makeCanvas(workspaces: [target])
    defer { window.orderOut(nil) }

    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        workspaces: [target],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        maximizedRegionID: target.id
      ),
      forceViewport: true
    )

    var toggled: UUID?
    canvas.callbacks = CanvasSceneCallbacks(regionMaximizeToggleRequested: { toggled = $0 })

    func walk(_ view: NSView) -> TileTitleBarButton? {
      if let button = view as? TileTitleBarButton,
        button.accessibilityLabel() == "Exit Full Screen"
      {
        return button
      }
      for subview in view.subviews {
        if let found = walk(subview) { return found }
      }
      return nil
    }
    let headerView = try #require(header(in: canvas))
    let exitButton = try #require(walk(headerView))
    exitButton.onActivate?()

    #expect(toggled == target.id, "the header's exit toggles the same presentation the button opened")
  }

  /// The fullscreen header carries the same quick access the strip has on the
  /// canvas: the layout picker and the workspace's own menu.
  @Test func theHeaderOffersLayoutAndSettings() throws {
    let frame = CanvasRect(x: -200, y: -150, width: 400, height: 300)
    let target = region(frame: frame)
    let (window, canvas) = makeCanvas(workspaces: [target])
    defer { window.orderOut(nil) }

    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        workspaces: [target],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        maximizedRegionID: target.id
      ),
      forceViewport: true
    )

    var layoutRegion: UUID?
    var contextPoint: CanvasPoint?
    canvas.callbacks = CanvasSceneCallbacks(
      emptyCanvasContextMenu: { worldPoint, _ in contextPoint = worldPoint },
      regionLayoutMenuRequested: { id, _ in layoutRegion = id }
    )

    func button(_ label: String) -> TileTitleBarButton? {
      func walk(_ view: NSView) -> TileTitleBarButton? {
        if let found = view as? TileTitleBarButton, found.accessibilityLabel() == label {
          return found
        }
        for subview in view.subviews {
          if let found = walk(subview) { return found }
        }
        return nil
      }
      return header(in: canvas).flatMap(walk)
    }

    let event = mouse(.leftMouseUp, at: NSPoint(x: 700, y: 20), in: canvas, window: window)
    try #require(button("Workspace Layout")).onActivateEvent?(event)
    #expect(layoutRegion == target.id)

    try #require(button("Workspace Settings")).onActivateEvent?(event)
    #expect(contextPoint == frame.center)
  }

  @Test func escLeavesFullscreenWhenNothingIsFocused() {
    let frame = CanvasRect(x: -200, y: -150, width: 400, height: 300)
    let target = region(frame: frame)
    let (window, canvas) = makeCanvas(workspaces: [target])
    defer { window.orderOut(nil) }

    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        workspaces: [target],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        maximizedRegionID: target.id
      ),
      forceViewport: true
    )

    var exited = false
    canvas.callbacks = CanvasSceneCallbacks(exitMaximizedRequested: { exited = true })

    let esc = NSEvent.keyEvent(
      with: .keyDown,
      location: .zero,
      modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      characters: "\u{1B}",
      charactersIgnoringModifiers: "\u{1B}",
      isARepeat: false,
      keyCode: 53
    )!
    canvas.keyDown(with: esc)

    #expect(exited)
  }

  // MARK: - Title strip quick access

  /// The gear is the region's right-click, one click away: the same create
  /// menu, with the creation point at the workspace's centre so a new tile
  /// lands inside it.
  @Test func theSettingsButtonOpensTheRegionMenu() throws {
    let frame = CanvasRect(x: -200, y: -150, width: 400, height: 300)
    let target = region(frame: frame)
    let (window, canvas) = makeCanvas(workspaces: [target])
    defer { window.orderOut(nil) }

    var contextPoint: CanvasPoint?
    var selected: UUID?
    canvas.callbacks = CanvasSceneCallbacks(
      emptyCanvasContextMenu: { worldPoint, _ in contextPoint = worldPoint },
      regionSelected: { selected = $0 }
    )

    click(at: settingsButtonCenter(of: frame), on: canvas, window: window)

    let point = try #require(contextPoint)
    #expect(point == frame.center, "creation lands at the workspace's centre")
    #expect(selected == target.id)
  }

  @Test func theLayoutButtonAsksForTheQuickPicker() {
    let frame = CanvasRect(x: -200, y: -150, width: 400, height: 300)
    let target = region(frame: frame)
    let (window, canvas) = makeCanvas(workspaces: [target])
    defer { window.orderOut(nil) }

    var requested: UUID?
    canvas.callbacks = CanvasSceneCallbacks(regionLayoutMenuRequested: { id, _ in requested = id })

    click(at: layoutButtonCenter(of: frame), on: canvas, window: window)

    #expect(requested == target.id)
  }

  // MARK: - Fullscreen interaction

  private func fullscreenCanvas(
    frame: CanvasRect,
    target: CanvasWorkspaceRegion,
    nodes: [CanvasNode]
  ) -> (NSWindow, InfiniteCanvasNSView) {
    let (window, canvas) = makeCanvas(nodes: nodes, workspaces: [target])
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        workspaces: [target],
        nodes: nodes,
        viewport: CanvasViewport(center: .zero, zoom: 1),
        maximizedRegionID: target.id
      ),
      forceViewport: true
    )
    return (window, canvas)
  }

  /// Fullscreen is usable, not a picture: dragging a presented tile's title
  /// strip moves the real tile, by the projection's inverse — a view delta
  /// divided by the scales — and the presentation follows the cursor.
  @Test func draggingATileInFullscreenMovesItInTheWorld() throws {
    let frame = CanvasRect(x: -200, y: -150, width: 400, height: 300)
    let target = region(frame: frame)
    let inside = CanvasNode(
      kind: .note,
      title: "Inside",
      frame: CanvasRect(x: -100, y: -50, width: 100, height: 80),
      workspaceID: target.id
    )
    let (window, canvas) = fullscreenCanvas(frame: frame, target: target, nodes: [inside])
    defer { window.orderOut(nil) }

    var moved: [CanvasNodeFrameUpdate] = []
    canvas.callbacks = CanvasSceneCallbacks(nodesMoved: { moved = $0 })

    let presented = presentedFrame(of: inside.frame, in: frame)
    let start = NSPoint(x: presented.midX, y: presented.minY + 6)
    // Keep the vertical delta away from the canvas alignment-guide threshold;
    // this assertion is about projection inversion, not guide snapping.
    let end = NSPoint(x: start.x + 40, y: start.y + 50)
    drag(from: start, to: end, in: canvas, window: window)

    let (scaleX, scaleY) = scales(of: frame)
    let update = try #require(moved.first { $0.id == inside.id })
    #expect(abs(update.frame.minX - (inside.frame.minX + 40 / scaleX)) < 0.01)
    #expect(abs(update.frame.minY - (inside.frame.minY + 50 / scaleY)) < 0.01)
    #expect(update.frame.size == inside.frame.size, "a move must not resize")

    let insideHost = try #require(host(for: inside.id, in: canvas))
    #expect(
      abs(insideHost.frame.minX - (presented.minX + 40)) < 0.01,
      "the pane follows the cursor"
    )
  }

  /// The workspace presentation clamps a member pane to its visible bounds;
  /// frame clamping does not alter the explicit membership.
  @Test func fullscreenDragsAreClampedInsideTheWorkspace() throws {
    let frame = CanvasRect(x: -200, y: -150, width: 400, height: 300)
    let target = region(frame: frame)
    let inside = CanvasNode(
      kind: .note,
      title: "Inside",
      frame: CanvasRect(x: -100, y: -50, width: 100, height: 80),
      workspaceID: target.id
    )
    let (window, canvas) = fullscreenCanvas(frame: frame, target: target, nodes: [inside])
    defer { window.orderOut(nil) }

    var moved: [CanvasNodeFrameUpdate] = []
    canvas.callbacks = CanvasSceneCallbacks(nodesMoved: { moved = $0 })

    let presented = presentedFrame(of: inside.frame, in: frame)
    let start = NSPoint(x: presented.midX, y: presented.minY + 6)
    drag(from: start, to: NSPoint(x: 795, y: 595), in: canvas, window: window)

    let update = try #require(moved.first { $0.id == inside.id })
    #expect(abs(update.frame.maxX - frame.maxX) < 0.01, "stops at the workspace's right edge")
    #expect(abs(update.frame.maxY - frame.maxY) < 0.01, "stops at the workspace's bottom edge")
    #expect(
      canvas.currentSnapshot.nodes.first(where: { $0.id == inside.id })?.workspaceID == target.id,
      "frame clamping must not change explicit membership"
    )
  }

  @Test func resizingATileInFullscreenResizesTheWorld() throws {
    let frame = CanvasRect(x: -200, y: -150, width: 400, height: 300)
    let target = region(frame: frame)
    let inside = CanvasNode(
      kind: .note,
      title: "Inside",
      frame: CanvasRect(x: -100, y: -50, width: 100, height: 80),
      workspaceID: target.id
    )
    let (window, canvas) = fullscreenCanvas(frame: frame, target: target, nodes: [inside])
    defer { window.orderOut(nil) }

    var moved: [CanvasNodeFrameUpdate] = []
    canvas.callbacks = CanvasSceneCallbacks(nodesMoved: { moved = $0 })

    let (scaleX, scaleY) = scales(of: frame)
    // The world-space resize handle (bottom-right 16 units), projected.
    let handle = presentedFrame(
      of: CanvasRect(x: inside.frame.maxX - 8, y: inside.frame.maxY - 8, width: 0, height: 0),
      in: frame
    )
    let start = NSPoint(x: handle.minX, y: handle.minY)
    let end = NSPoint(x: start.x + 30 * scaleX, y: start.y + 20 * scaleY)
    drag(from: start, to: end, in: canvas, window: window)

    let update = try #require(moved.first { $0.id == inside.id })
    #expect(update.frame.origin == inside.frame.origin, "the origin stays put")
    #expect(abs(update.frame.width - (inside.frame.width + 30)) < 0.01)
    #expect(abs(update.frame.height - (inside.frame.height + 20)) < 0.01)
  }

  /// The workspace floor is not the canvas floor: clicking and dragging it
  /// pans nothing and moves nothing — there is no viewport on screen.
  @Test func theWorkspaceFloorDoesNotPan() {
    let frame = CanvasRect(x: -200, y: -150, width: 400, height: 300)
    let target = region(frame: frame)
    let (window, canvas) = fullscreenCanvas(frame: frame, target: target, nodes: [])
    defer { window.orderOut(nil) }

    var regions: [CanvasWorkspaceRegion] = []
    canvas.callbacks = CanvasSceneCallbacks(regionsChanged: { regions = $0 })

    drag(from: NSPoint(x: 60, y: 500), to: NSPoint(x: 300, y: 300), in: canvas, window: window)

    #expect(regions.isEmpty, "the region must not move")
    #expect(canvas.currentSnapshot.viewport.center == .zero, "nothing should have panned")
  }

  /// Right-click still creates, fullscreen: the click's world point comes out
  /// of the projection's inverse and lands inside the workspace, so the new
  /// tile appears where the menu was opened and belongs to the region.
  @Test func rightClickInFullscreenLandsInsideTheWorkspace() throws {
    let frame = CanvasRect(x: -200, y: -150, width: 400, height: 300)
    let target = region(frame: frame)
    let (window, canvas) = fullscreenCanvas(frame: frame, target: target, nodes: [])
    defer { window.orderOut(nil) }

    var contextPoint: CanvasPoint?
    canvas.callbacks = CanvasSceneCallbacks(
      emptyCanvasContextMenu: { worldPoint, _ in contextPoint = worldPoint }
    )

    let click = NSPoint(x: 400, y: 300)
    canvas.rightMouseDown(
      with: mouse(.rightMouseDown, at: click, in: canvas, window: window)
    )

    let (scaleX, scaleY) = scales(of: frame)
    let point = try #require(contextPoint)
    #expect(abs(point.x - (frame.minX + 400 / scaleX)) < 0.01)
    #expect(
      abs(point.y - (frame.minY + WorkspaceLayout.titleInset + (300 - 38) / scaleY)) < 0.01
    )
    #expect(
      target.contains(CanvasRect(x: point.x, y: point.y, width: 1, height: 1)),
      "the point belongs to the workspace, so the menu offers its layout too"
    )
  }

  /// A laid-out workspace keeps its slot snapping fullscreen: the drop runs in
  /// world space, so the pane lands exactly in the slot it was dragged toward.
  @Test func droppingInAFullscreenLaidOutWorkspaceSnapsToASlot() throws {
    let frame = CanvasRect(x: -200, y: -150, width: 400, height: 300)
    let target = region(frame: frame, layout: .halves)
    let slots = WorkspaceLayout.halves.slots(in: frame)
    let tile = CanvasNode(
      kind: .note, title: "One", frame: try #require(slots.first), workspaceID: target.id
    )
    let (window, canvas) = fullscreenCanvas(frame: frame, target: target, nodes: [tile])
    defer { window.orderOut(nil) }

    var moved: [CanvasNodeFrameUpdate] = []
    canvas.callbacks = CanvasSceneCallbacks(nodesMoved: { moved = $0 })

    let presented = presentedFrame(of: tile.frame, in: frame)
    let start = NSPoint(x: presented.midX, y: presented.minY + 6)
    drag(from: start, to: NSPoint(x: start.x + 400, y: start.y), in: canvas, window: window)

    let update = try #require(moved.first { $0.id == tile.id })
    #expect(update.frame == slots[1], "the pane snapped into the right-half slot")
  }
}
