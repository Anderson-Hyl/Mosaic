import AppKit
import MosaicCore
import Testing

@testable import MosaicCanvas

/// A tile's chrome is anchored to the tile's own edges, so where it sits across
/// the tile can never depend on the canvas zoom.
///
/// It used to. The host scaled content by giving the content view a `frame` in
/// screen points and a `bounds` in world units, and Auto Layout solves a view's
/// constraints against its `frame` while writing the results into its `bounds`
/// — so every edge-anchored control landed at `1 / zoom` of where it belonged.
/// Pinching drove that factor continuously and the whole title bar swam across
/// the tile.
@MainActor
@Suite(.serialized)
struct TileChromeZoomTests {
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
    guard let host = hostView(for: id, in: canvas) else { return nil }
    return walk(host)
  }

  private func hostView(
    for id: CanvasNodeID,
    in canvas: InfiniteCanvasNSView
  ) -> CanvasNodeHostView? {
    func walk(_ view: NSView) -> CanvasNodeHostView? {
      if let host = view as? CanvasNodeHostView, host.nodeID == id { return host }
      for child in view.subviews {
        if let found = walk(child) { return found }
      }
      return nil
    }
    return walk(canvas)
  }

  /// Where the button is drawn, as a fraction of the tile's on-screen box. The
  /// reading is deliberately independent of world units, zoom and the host's
  /// place on the canvas — it is what the eye reports.
  private func buttonPositionAcrossTile(
    _ label: String,
    node: CanvasNode,
    zoom: Double,
    on canvas: InfiniteCanvasNSView
  ) throws -> (x: Double, y: Double) {
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: CanvasViewport(center: node.frame.center, zoom: zoom)
      ),
      forceViewport: true
    )
    canvas.layoutSubtreeIfNeeded()

    let button = try #require(titleBarButton(label, on: canvas, forNode: node.id))
    let tile = try #require(hostView(for: node.id, in: canvas))
    let drawn = canvas.convert(button.bounds, from: button)
    return (
      x: (drawn.midX - tile.frame.minX) / tile.frame.width,
      y: (drawn.midY - tile.frame.minY) / tile.frame.height
    )
  }

  @Test func titleBarButtonsSitInTheSamePlaceAtEveryZoom() throws {
    let node = CanvasNode(
      kind: .note,
      title: "A",
      frame: CanvasRect(x: -200, y: -150, width: 400, height: 300),
      content: "body"
    )
    let (window, canvas) = makeCanvas(nodes: [node])
    defer { window.orderOut(nil) }

    let reference = try buttonPositionAcrossTile("Close", node: node, zoom: 1, on: canvas)
    #expect(
      reference.x > 0.8,
      "the close button hugs the tile's trailing edge — \(reference.x) across it"
    )

    for zoom in [0.4, 0.5, 0.75, 1.5, 2.0, 3.0] {
      let position = try buttonPositionAcrossTile("Close", node: node, zoom: zoom, on: canvas)
      #expect(
        abs(position.x - reference.x) < 0.01,
        "at zoom \(zoom) the close button sits \(position.x) across the tile, not \(reference.x)"
      )
      #expect(
        abs(position.y - reference.y) < 0.01,
        "at zoom \(zoom) the close button sits \(position.y) down the tile, not \(reference.y)"
      )
    }
  }

  /// The same invariant one level down: content is laid out in world units, so
  /// its subview frames must not move when only the zoom changes.
  @Test func contentIsLaidOutInWorldUnitsWhateverTheZoom() throws {
    let node = CanvasNode(
      kind: .note,
      title: "A",
      frame: CanvasRect(x: -200, y: -150, width: 400, height: 300),
      content: "body"
    )
    let (window, canvas) = makeCanvas(nodes: [node])
    defer { window.orderOut(nil) }

    var frames: [Double: NSRect] = [:]
    for zoom in [0.5, 1.0, 2.0] {
      canvas.apply(
        snapshot: CanvasSceneSnapshot(
          nodes: [node],
          viewport: CanvasViewport(center: node.frame.center, zoom: zoom)
        ),
        forceViewport: true
      )
      canvas.layoutSubtreeIfNeeded()

      let tile = try #require(hostView(for: node.id, in: canvas))
      let content = try #require(tile.contentView)
      #expect(
        content.frame.size == NSSize(width: 400, height: 300),
        "content keeps its world size at zoom \(zoom), got \(content.frame.size)"
      )
      #expect(
        content.frame.size == content.bounds.size,
        "content must never be the scaled view — Auto Layout inside it depends on it"
      )
      let button = try #require(titleBarButton("Close", on: canvas, forNode: node.id))
      frames[zoom] = button.convert(button.bounds, to: content)
    }

    let reference = try #require(frames[1.0])
    for (zoom, frame) in frames {
      #expect(
        abs(frame.midX - reference.midX) < 1 && abs(frame.midY - reference.midY) < 1,
        "at zoom \(zoom) the button is at \(frame) in world units, not \(reference)"
      )
    }
  }
}
