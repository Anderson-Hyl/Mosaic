import AppKit
import MosaicCore
import Testing

@testable import MosaicCanvas

/// A drag freezes the geometry of what is under the pointer — and nothing else.
///
/// It used to freeze the whole scene: any tile created while a drag was live
/// (or while a drag state was left behind) never reached the canvas, so it
/// showed up in the sidebar and only appeared on the canvas after a relaunch.
@MainActor
@Suite(.serialized)
struct DragAdoptionTests {
  private func makeCanvas() -> (NSWindow, InfiniteCanvasNSView) {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 900, height: 700),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let canvas = InfiniteCanvasNSView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    window.layoutIfNeeded()
    return (window, canvas)
  }

  private func node(_ title: String, x: Double, y: Double) -> CanvasNode {
    CanvasNode(
      kind: .note,
      title: title,
      frame: CanvasRect(x: x, y: y, width: 200, height: 140)
    )
  }

  @Test func aTileCreatedDuringADragStillAppears() {
    let (window, canvas) = makeCanvas()
    defer { window.orderOut(nil) }

    let dragged = node("Dragged", x: -300, y: -100)
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [dragged],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      ),
      forceViewport: true
    )
    canvas.beginDragForTesting([dragged.id])

    // The store catches up with the tile still at its old position, and a new
    // tile alongside it.
    let created = node("Created", x: 100, y: 0)
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [dragged, created],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      ),
      forceViewport: true
    )

    #expect(
      canvas.snapshotForTesting.nodes.contains { $0.id == created.id },
      "a tile created during a drag never reached the canvas"
    )
  }

  @Test func theDraggedTileKeepsTheCanvasGeometry() {
    let (window, canvas) = makeCanvas()
    defer { window.orderOut(nil) }

    let dragged = node("Dragged", x: -300, y: -100)
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [dragged],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      ),
      forceViewport: true
    )
    canvas.beginDragForTesting([dragged.id])
    canvas.moveDragForTesting(byWorldDelta: CanvasPoint(x: 120, y: 60))
    let moved = canvas.snapshotForTesting.nodes[0].frame

    // The store is a step behind: it still has the tile where it started.
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [dragged],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      ),
      forceViewport: true
    )

    #expect(
      canvas.snapshotForTesting.nodes[0].frame == moved,
      "a stale store frame snapped the dragged tile back mid-drag"
    )
  }
}
