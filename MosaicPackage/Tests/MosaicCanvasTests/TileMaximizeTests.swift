import AppKit
import MosaicCore
import Testing

@testable import MosaicCanvas

/// The maximize button fills the canvas viewport with one tile, laid out at
/// that size — 1:1, so its content reflows to use the window rather than being
/// the small tile scaled up; the close button removes a specific tile
/// regardless of what else is selected. Both are driven through the real
/// button views, not by calling the callback directly, so the factory →
/// content-view wiring is actually exercised.
@MainActor
@Suite(.serialized)
struct TileMaximizeTests {
  private func makeCanvas(nodes: [CanvasNode]) -> (NSWindow, InfiniteCanvasNSView) {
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
      snapshot: CanvasSceneSnapshot(nodes: nodes, viewport: CanvasViewport(center: .zero, zoom: 1)),
      forceViewport: true
    )
    return (window, canvas)
  }

  private func note(_ title: String, frame: CanvasRect) -> CanvasNode {
    CanvasNode(kind: .note, title: title, frame: frame, content: "body")
  }

  private func firstHost(in view: NSView, id: CanvasNodeID? = nil) -> CanvasNodeHostView? {
    if let host = view as? CanvasNodeHostView, id == nil || host.nodeID == id { return host }
    for child in view.subviews {
      if let found = firstHost(in: child, id: id) { return found }
    }
    return nil
  }

  /// Walks the real view tree to find a tile's title-bar button by its
  /// accessibility label, the same way VoiceOver would — proof the button is
  /// actually there, laid out, and reachable, not just present in source.
  private func titleBarButton(
    _ label: String,
    on canvas: InfiniteCanvasNSView,
    forNode id: CanvasNodeID
  ) -> TileTitleBarButton? {
    func walk(_ view: NSView) -> TileTitleBarButton? {
      if let button = view as? TileTitleBarButton, button.accessibilityLabel() == label {
        return button
      }
      for subview in view.subviews {
        if let found = walk(subview) { return found }
      }
      return nil
    }
    guard let host = firstHost(in: canvas, id: id) else { return nil }
    return walk(host)
  }

  private func viewPoint(_ world: CanvasPoint) -> NSPoint {
    NSPoint(x: 400 + world.x, y: 300 + world.y)
  }

  private func mouse(
    _ type: NSEvent.EventType,
    at viewPoint: NSPoint,
    clickCount: Int = 1,
    in canvas: InfiniteCanvasNSView,
    window: NSWindow
  ) -> NSEvent {
    let windowPoint = canvas.convert(viewPoint, to: nil)
    return NSEvent.mouseEvent(
      with: type,
      location: windowPoint,
      modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      eventNumber: 0,
      clickCount: clickCount,
      pressure: 1
    )!
  }

  @Test func doubleClickingTheTitleBarMaximizes() {
    let node = note("A", frame: CanvasRect(x: -80, y: -60, width: 160, height: 120))
    let (window, canvas) = makeCanvas(nodes: [node])
    defer { window.orderOut(nil) }

    var toggled: CanvasNodeID?
    var focused: CanvasNodeID??
    canvas.callbacks = CanvasSceneCallbacks(
      focusChanged: { focused = $0 },
      maximizeToggleRequested: { toggled = $0 }
    )

    let point = viewPoint(CanvasPoint(x: 0, y: node.frame.minY + 10))
    canvas.mouseDown(
      with: mouse(.leftMouseDown, at: point, clickCount: 2, in: canvas, window: window)
    )
    #expect(toggled == node.id)
    #expect(focused == nil, "maximize is a chrome gesture, not an edit")
  }

  @Test func doubleClickingTheBodyDoesNotMaximize() {
    let node = note("A", frame: CanvasRect(x: -80, y: -60, width: 160, height: 120))
    let (window, canvas) = makeCanvas(nodes: [node])
    defer { window.orderOut(nil) }

    var toggled: CanvasNodeID?
    canvas.callbacks = CanvasSceneCallbacks(maximizeToggleRequested: { toggled = $0 })

    let point = viewPoint(node.frame.center)
    canvas.mouseDown(
      with: mouse(.leftMouseDown, at: point, clickCount: 2, in: canvas, window: window)
    )
    #expect(toggled == nil)
  }

  @Test func aSingleClickOnTheTitleBarDoesNotMaximize() {
    let node = note("A", frame: CanvasRect(x: -80, y: -60, width: 160, height: 120))
    let (window, canvas) = makeCanvas(nodes: [node])
    defer { window.orderOut(nil) }

    var toggled: CanvasNodeID?
    canvas.callbacks = CanvasSceneCallbacks(maximizeToggleRequested: { toggled = $0 })

    let point = viewPoint(CanvasPoint(x: 0, y: node.frame.minY + 10))
    canvas.mouseDown(with: mouse(.leftMouseDown, at: point, in: canvas, window: window))
    canvas.mouseUp(with: mouse(.leftMouseUp, at: point, in: canvas, window: window))
    #expect(toggled == nil)
  }

  @Test func clickingTheTitleBarSelectsWithoutEditing() {
    let node = note("A", frame: CanvasRect(x: -80, y: -60, width: 160, height: 120))
    let (window, canvas) = makeCanvas(nodes: [node])
    defer { window.orderOut(nil) }

    var selection: Set<CanvasNodeID> = []
    var focused: CanvasNodeID??
    canvas.callbacks = CanvasSceneCallbacks(
      selectionChanged: { selection = $0 },
      focusChanged: { focused = $0 }
    )

    let point = viewPoint(CanvasPoint(x: 0, y: node.frame.minY + 10))
    canvas.mouseDown(with: mouse(.leftMouseDown, at: point, in: canvas, window: window))
    canvas.mouseUp(with: mouse(.leftMouseUp, at: point, in: canvas, window: window))
    #expect(selection == [node.id])
    #expect(focused == nil, "the title bar is chrome, like a window's")
  }

  @Test func doubleClickingTheTitleBarWhileMaximizedRestores() {
    let node = note("A", frame: CanvasRect(x: -80, y: -60, width: 160, height: 120))
    let (window, canvas) = makeCanvas(nodes: [node])
    defer { window.orderOut(nil) }

    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        selection: [node.id],
        focusedNodeID: node.id,
        maximizedNodeID: node.id
      ),
      forceViewport: true
    )

    var toggled: CanvasNodeID?
    canvas.callbacks = CanvasSceneCallbacks(maximizeToggleRequested: { toggled = $0 })

    let host = firstHost(in: canvas, id: node.id)
    let point = NSPoint(x: canvas.bounds.midX, y: (host?.frame.minY ?? 38) + 10)
    canvas.mouseDown(
      with: mouse(.leftMouseDown, at: point, clickCount: 2, in: canvas, window: window)
    )
    #expect(toggled == node.id)
  }

  @Test func doubleClickingTheTitleBarOnAZoomedOutCanvasMaximizes() {
    let node = note("A", frame: CanvasRect(x: -80, y: -60, width: 160, height: 120))
    let (window, canvas) = makeCanvas(nodes: [node])
    defer { window.orderOut(nil) }

    let zoom = 0.5
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: CanvasViewport(center: .zero, zoom: zoom)
      ),
      forceViewport: true
    )

    var toggled: CanvasNodeID?
    canvas.callbacks = CanvasSceneCallbacks(maximizeToggleRequested: { toggled = $0 })

    let world = CanvasPoint(x: 0, y: node.frame.minY + 10)
    let point = NSPoint(x: 400 + world.x * zoom, y: 300 + world.y * zoom)
    canvas.mouseDown(
      with: mouse(.leftMouseDown, at: point, clickCount: 2, in: canvas, window: window)
    )
    #expect(toggled == node.id)
  }

  @Test func maximizingFillsTheViewportAtOneToOne() throws {
    let node = note("A", frame: CanvasRect(x: -80, y: -60, width: 160, height: 120))
    let (window, canvas) = makeCanvas(nodes: [node])
    defer { window.orderOut(nil) }

    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        selection: [node.id],
        focusedNodeID: node.id
      ),
      forceViewport: true
    )

    var toggled: CanvasNodeID?
    canvas.callbacks = CanvasSceneCallbacks(maximizeToggleRequested: { toggled = $0 })

    let button = try #require(
      titleBarButton("Maximize", on: canvas, forNode: node.id),
      "the maximize button should exist on a preview/live tile"
    )
    button.onActivate?()
    #expect(toggled == node.id, "clicking the button should have asked to toggle maximize")

    // The store would normally round-trip this; drive the view directly with
    // what that round-trip would produce.
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        selection: [node.id],
        focusedNodeID: node.id,
        maximizedNodeID: node.id
      ),
      forceViewport: true
    )

    let host = try #require(firstHost(in: canvas))
    // The strip across the top is the header naming the tile's workspace; the
    // tile itself owns everything below it.
    let headerHeight = host.frame.minY
    #expect(headerHeight > 0, "a maximized tile leaves room for the header bar")
    #expect(
      host.frame
        == NSRect(
          x: 0,
          y: headerHeight,
          width: canvas.bounds.width,
          height: canvas.bounds.height - headerHeight
        ),
      "one tile takes the whole viewport below the header"
    )
    let content = try #require(host.contentView)
    #expect(
      content.frame.size == host.frame.size,
      "presented 1:1 — laid out at window size so content reflows, never scaled up"
    )

    // The button now reads "Restore".
    #expect(titleBarButton("Restore", on: canvas, forNode: node.id) != nil)
  }

  /// ⌥O while fullscreen must still open the room switcher: the maximize
  /// window stays, the 1:1 projection steps aside, and every tile in view
  /// becomes a glance card.
  @Test func overviewWhileMaximizedShowsTheRoomAsGlanceCards() throws {
    let a = note("A", frame: CanvasRect(x: -200, y: -80, width: 160, height: 120))
    let b = note("B", frame: CanvasRect(x: 40, y: -80, width: 160, height: 120))
    let (window, canvas) = makeCanvas(nodes: [a, b])
    defer { window.orderOut(nil) }

    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [a, b],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        selection: [a.id],
        focusedNodeID: a.id,
        maximizedNodeID: a.id
      ),
      forceViewport: true
    )
    let maximized = try #require(firstHost(in: canvas, id: a.id))
    #expect(maximized.frame.width == canvas.bounds.width)
    #expect(firstHost(in: canvas, id: b.id) == nil)

    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [a, b],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        maximizedNodeID: a.id,
        isOverviewing: true
      ),
      forceViewport: true
    )

    let hostA = try #require(firstHost(in: canvas, id: a.id))
    let hostB = try #require(firstHost(in: canvas, id: b.id))
    #expect(hostA.isShowingGlanceForTesting)
    #expect(hostB.isShowingGlanceForTesting)
    #expect(
      hostA.frame.width < canvas.bounds.width,
      "glance cards are the tile's screen box, not the window"
    )
  }

  /// A click on the maximized tile outside every button and the content itself
  /// — its title strip — must not fall through and read as an empty-canvas
  /// click.
  @Test func clickingTheMaximizedTitleStripIsAbsorbedNotTreatedAsEmptyCanvas() {
    let node = note("A", frame: CanvasRect(x: -80, y: -60, width: 160, height: 120))
    let (window, canvas) = makeCanvas(nodes: [node])
    defer { window.orderOut(nil) }

    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        selection: [node.id],
        focusedNodeID: node.id,
        maximizedNodeID: node.id
      ),
      forceViewport: true
    )

    var selection: Set<CanvasNodeID> = [node.id]
    canvas.callbacks = CanvasSceneCallbacks(selectionChanged: { selection = $0 })

    // On the fullscreen tile's title strip, clear of the corner buttons.
    let point = NSPoint(x: canvas.bounds.midX, y: 10)
    let event = NSEvent.mouseEvent(
      with: .leftMouseDown,
      location: canvas.convert(point, to: nil),
      modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: 1
    )!
    canvas.mouseDown(with: event)

    #expect(selection == [node.id], "the click should not have cleared the selection")
  }

  /// The regression that made tiles "only maximizable inside a fullscreen
  /// workspace": content is laid out in world units and scaled by a layer
  /// transform, which AppKit's frame-based hit-testing knows nothing about —
  /// so at any canvas zoom but 1 the buttons were drawn in one place and hit
  /// in another. The host maps the point; the button activates on travel, not
  /// on a frame-based containment re-check.
  @Test func maximizeButtonWorksOnAZoomedOutCanvas() throws {
    let node = note("A", frame: CanvasRect(x: -80, y: -60, width: 160, height: 120))
    let (window, canvas) = makeCanvas(nodes: [node])
    defer { window.orderOut(nil) }

    let zoom = 0.5
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: CanvasViewport(center: .zero, zoom: zoom)
      ),
      forceViewport: true
    )

    var toggled: CanvasNodeID?
    canvas.callbacks = CanvasSceneCallbacks(maximizeToggleRequested: { toggled = $0 })

    let button = try #require(titleBarButton("Maximize", on: canvas, forNode: node.id))
    let host = try #require(firstHost(in: canvas, id: node.id))
    // Where the button is *drawn*: its world-unit frame scaled by the zoom,
    // offset by the host's place on the canvas.
    let buttonWorldFrame = button.convert(button.bounds, to: host.contentView)
    let visual = NSPoint(
      x: host.frame.minX + buttonWorldFrame.midX * zoom,
      y: host.frame.minY + buttonWorldFrame.midY * zoom
    )

    // The image view inside the button is a fine result too — unhandled
    // events bubble up the responder chain into the button, which is exactly
    // how it works at zoom 1.
    let hit = try #require(host.hitTest(visual))
    #expect(
      hit === button || hit.isDescendant(of: button),
      "the visual button location must hit-test into the button, got \(hit)"
    )

    let windowPoint = canvas.convert(visual, to: nil)
    let down = NSEvent.mouseEvent(
      with: .leftMouseDown,
      location: windowPoint,
      modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: 1
    )!
    let up = NSEvent.mouseEvent(
      with: .leftMouseUp,
      location: windowPoint,
      modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: 1
    )!
    button.mouseDown(with: down)
    button.mouseUp(with: up)

    #expect(toggled == node.id, "a press that stayed put activates, at any zoom")
  }

  @Test func titleBarButtonsRemainHitTestableOutsideOverview() throws {
    let node = note("A", frame: CanvasRect(x: -80, y: -60, width: 160, height: 120))
    let (window, canvas) = makeCanvas(nodes: [node])
    defer { window.orderOut(nil) }

    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        selection: [node.id],
        focusedNodeID: node.id
      ),
      forceViewport: true
    )

    let button = try #require(titleBarButton("Maximize", on: canvas, forNode: node.id))
    let host = try #require(firstHost(in: canvas, id: node.id))
    let local = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: host)
    let hit = host.hitTest(host.convert(local, to: host.superview))
    #expect(
      hit === button || hit?.isDescendant(of: button) == true,
      "a hidden glance overlay must not steal title-bar clicks"
    )
  }

  /// A fullscreen tile IS the window: dragging its title strip must not move
  /// the world tile behind the presentation — there would be no visual
  /// feedback, only an invisible edit.
  @Test func draggingTheMaximizedTitleStripMovesNothing() {
    let node = note("A", frame: CanvasRect(x: -80, y: -60, width: 160, height: 120))
    let (window, canvas) = makeCanvas(nodes: [node])
    defer { window.orderOut(nil) }

    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        selection: [node.id],
        maximizedNodeID: node.id
      ),
      forceViewport: true
    )

    var moved: [CanvasNodeFrameUpdate] = []
    canvas.callbacks = CanvasSceneCallbacks(nodesMoved: { moved = $0 })

    func event(_ type: NSEvent.EventType, at point: NSPoint) -> NSEvent {
      NSEvent.mouseEvent(
        with: type,
        location: canvas.convert(point, to: nil),
        modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber,
        context: nil,
        eventNumber: 0,
        clickCount: 1,
        pressure: 1
      )!
    }
    let start = NSPoint(x: canvas.bounds.midX, y: 10)
    canvas.mouseDown(with: event(.leftMouseDown, at: start))
    canvas.mouseDragged(with: event(.leftMouseDragged, at: NSPoint(x: start.x + 90, y: 60)))
    canvas.mouseUp(with: event(.leftMouseUp, at: NSPoint(x: start.x + 90, y: 60)))

    #expect(moved.isEmpty)
    #expect(canvas.currentSnapshot.nodes.first?.frame == node.frame)
  }

  @Test func closingATileRemovesJustThatOneRegardlessOfSelection() throws {
    let a = note("A", frame: CanvasRect(x: -200, y: -60, width: 120, height: 90))
    let b = note("B", frame: CanvasRect(x: 100, y: -60, width: 120, height: 90))
    let (window, canvas) = makeCanvas(nodes: [a, b])
    defer { window.orderOut(nil) }

    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [a, b],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        // B is selected; A's own close button should still act on A.
        selection: [b.id]
      ),
      forceViewport: true
    )

    var closed: CanvasNodeID?
    canvas.callbacks = CanvasSceneCallbacks(closeNodeRequested: { closed = $0 })

    let button = try #require(titleBarButton("Close", on: canvas, forNode: a.id))
    button.onActivate?()

    #expect(closed == a.id)
  }
}
