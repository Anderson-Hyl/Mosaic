import AppKit
import MosaicCore
import Testing

@testable import MosaicCanvas

/// Click-to-activate, drag-to-move, and drag-the-corner-to-resize all start from
/// the same mouse-down, so they are pinned together here.
@MainActor
@Suite(.serialized)
struct TileInteractionTests {
  private func makeCanvas() -> (NSWindow, InfiniteCanvasNSView, CanvasNode) {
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

    // Centred on the origin, so the tile sits in the middle of an 800x600 view.
    let node = CanvasNode(
      kind: .note,
      title: "Note",
      frame: CanvasRect(x: -160, y: -110, width: 320, height: 220),
      content: "body"
    )
    canvas.apply(
      snapshot: CanvasSceneSnapshot(nodes: [node], viewport: CanvasViewport(center: .zero, zoom: 1)),
      forceViewport: true
    )
    return (window, canvas, node)
  }

  /// Converts a world point into the view coordinates the canvas expects.
  private func viewPoint(_ world: CanvasPoint) -> NSPoint {
    // Default viewport: world origin maps to the centre of the 800x600 view.
    NSPoint(x: 400 + world.x, y: 300 + world.y)
  }

  private func mouse(
    _ type: NSEvent.EventType,
    at viewPoint: NSPoint,
    in canvas: InfiniteCanvasNSView,
    window: NSWindow
  ) -> NSEvent {
    // The canvas is flipped; NSEvent locations are in window (bottom-left) space.
    let windowPoint = canvas.convert(viewPoint, to: nil)
    return NSEvent.mouseEvent(
      with: type,
      location: windowPoint,
      modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: 1
    )!
  }

  @Test func singleClickActivatesTheTile() {
    let (window, canvas, node) = makeCanvas()
    defer { window.orderOut(nil) }

    var focused: CanvasNodeID??
    canvas.callbacks = CanvasSceneCallbacks(focusChanged: { focused = $0 })

    let point = viewPoint(CanvasPoint(x: 0, y: 0))
    canvas.mouseDown(with: mouse(.leftMouseDown, at: point, in: canvas, window: window))
    #expect(focused == nil, "activation waits for mouse-up, so a drag can win instead")

    canvas.mouseUp(with: mouse(.leftMouseUp, at: point, in: canvas, window: window))
    #expect(focused == node.id, "a single click should activate the tile")
  }

  @Test func draggingATileMovesItInsteadOfActivating() {
    let (window, canvas, node) = makeCanvas()
    defer { window.orderOut(nil) }

    var focused: CanvasNodeID??
    var moved: [CanvasNodeFrameUpdate] = []
    canvas.callbacks = CanvasSceneCallbacks(
      nodesMoved: { moved = $0 },
      focusChanged: { focused = $0 }
    )

    let start = viewPoint(CanvasPoint(x: 0, y: 0))
    canvas.mouseDown(with: mouse(.leftMouseDown, at: start, in: canvas, window: window))
    let end = NSPoint(x: start.x + 60, y: start.y + 40)
    canvas.mouseDragged(with: mouse(.leftMouseDragged, at: end, in: canvas, window: window))
    canvas.mouseUp(with: mouse(.leftMouseUp, at: end, in: canvas, window: window))

    #expect(focused == nil, "dragging must not activate the tile")
    #expect(moved.count == 1, "the tile should have been moved")
    #expect(moved.first?.id == node.id)
    #expect(
      moved.first?.frame.origin.x ?? 0 > node.frame.origin.x,
      "moving right should increase x"
    )
  }

  @Test func draggingTheBottomRightCornerResizes() {
    let (window, canvas, node) = makeCanvas()
    defer { window.orderOut(nil) }

    var moved: [CanvasNodeFrameUpdate] = []
    var focused: CanvasNodeID??
    canvas.callbacks = CanvasSceneCallbacks(
      nodesMoved: { moved = $0 },
      focusChanged: { focused = $0 }
    )

    // Inside the 16pt handle at the tile's bottom-right corner.
    let corner = viewPoint(CanvasPoint(x: node.frame.maxX - 8, y: node.frame.maxY - 8))
    canvas.mouseDown(with: mouse(.leftMouseDown, at: corner, in: canvas, window: window))
    let dragged = NSPoint(x: corner.x + 80, y: corner.y + 50)
    canvas.mouseDragged(with: mouse(.leftMouseDragged, at: dragged, in: canvas, window: window))
    canvas.mouseUp(with: mouse(.leftMouseUp, at: dragged, in: canvas, window: window))

    let frame = try? #require(moved.first?.frame)
    #expect(moved.count == 1, "resizing reports through the same frame-update path as moving")
    #expect(frame?.origin == node.frame.origin, "the origin stays put; only the size grows")
    #expect((frame?.width ?? 0) > node.frame.width)
    #expect((frame?.height ?? 0) > node.frame.height)
    #expect(focused == nil, "grabbing the handle must not activate the tile")
  }

  @Test func resizeStopsAtAMinimumSize() {
    let (window, canvas, node) = makeCanvas()
    defer { window.orderOut(nil) }

    var moved: [CanvasNodeFrameUpdate] = []
    canvas.callbacks = CanvasSceneCallbacks(nodesMoved: { moved = $0 })

    let corner = viewPoint(CanvasPoint(x: node.frame.maxX - 8, y: node.frame.maxY - 8))
    canvas.mouseDown(with: mouse(.leftMouseDown, at: corner, in: canvas, window: window))
    // Drag far past the top-left corner.
    let dragged = NSPoint(x: corner.x - 900, y: corner.y - 900)
    canvas.mouseDragged(with: mouse(.leftMouseDragged, at: dragged, in: canvas, window: window))
    canvas.mouseUp(with: mouse(.leftMouseUp, at: dragged, in: canvas, window: window))

    let frame = moved.first?.frame
    #expect((frame?.width ?? 0) >= 120, "a tile must not collapse to nothing")
    #expect((frame?.height ?? 0) >= 80)
  }
}
