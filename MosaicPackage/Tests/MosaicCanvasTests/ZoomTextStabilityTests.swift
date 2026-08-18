import AppKit
import MosaicCore
import Testing

@testable import MosaicCanvas

/// Tile content is authored in world units; interactive zoom only changes the
/// host's on-screen box. So while a zoom gesture runs, the world-unit frames of
/// a tile's text must hold perfectly still — a label frame that drifts with the
/// zoom's pixel rounding is re-laid-out and re-rasterized every frame, which is
/// exactly the "text flickers while pinching" bug.
@MainActor
@Suite(.serialized)
struct ZoomTextStabilityTests {
  private let node = CanvasNode(
    kind: .note,
    title: "Readme",
    frame: CanvasRect(x: -200, y: -150, width: 400, height: 300),
    content:
      "The quick brown fox jumps over the lazy dog. "
      + "Pack my box with five dozen liquor jugs. "
      + "Sphinx of black quartz, judge my vow."
  )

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

  private func hostView(
    for id: CanvasNodeID,
    in canvas: InfiniteCanvasNSView
  ) -> CanvasNodeHostView? {
    func walk(_ view: NSView) -> CanvasNodeHostView? {
      if let host = view as? CanvasNodeHostView, host.nodeID == id { return host }
      for subview in view.subviews {
        if let found = walk(subview) { return found }
      }
      return nil
    }
    return walk(canvas)
  }

  private func textFields(in view: NSView) -> [NSTextField] {
    var found: [NSTextField] = []
    func walk(_ view: NSView) {
      if let field = view as? NSTextField { found.append(field) }
      for subview in view.subviews { walk(subview) }
    }
    walk(view)
    return found
  }

  /// ⌘-scroll is the interactive zoom path a pinch also takes:
  /// `applyInteractiveViewport` → `syncHostsForCamera` → per-frame host resize.
  private func zoomTick(on canvas: InfiniteCanvasNSView) throws {
    let cgEvent = try #require(
      CGEvent(
        scrollWheelEvent2Source: nil,
        units: .pixel,
        wheelCount: 1,
        wheel1: 40,
        wheel2: 0,
        wheel3: 0
      )
    )
    cgEvent.flags = .maskCommand
    cgEvent.location = CGPoint(x: 400, y: 300)
    let event = try #require(NSEvent(cgEvent: cgEvent))
    canvas.scrollWheel(with: event)
  }

  /// One display frame: layout, draw, commit — what the runloop does per tick
  /// of a live gesture. Kept under the 0.12s viewport-settle delay so the
  /// gesture never settles mid-test.
  private func pumpFrame(_ window: NSWindow) {
    window.layoutIfNeeded()
    window.contentView?.displayIfNeeded()
    CATransaction.flush()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
  }

  @Test func textFramesHoldStillWhileZooming() throws {
    let (window, canvas) = makeCanvas(nodes: [node])
    defer { window.orderOut(nil) }
    pumpFrame(window)

    let host = try #require(hostView(for: node.id, in: canvas))
    let content = try #require(host.contentView)
    let labels = textFields(in: content)
    #expect(labels.count >= 2, "note at .preview shows a title and a body")
    let reference = labels.map(\.frame)

    var drift: [String] = []
    for tick in 1...20 {
      try zoomTick(on: canvas)
      pumpFrame(window)
      for (index, label) in labels.enumerated() where label.frame != reference[index] {
        drift.append(
          "tick \(tick): field \(index) \(reference[index]) -> \(label.frame)"
        )
      }
      let rendered = try #require(content.layer?.superlayer).affineTransform()
      let wanted = host.bounds.width / 400
      #expect(
        abs(rendered.a - wanted) < 0.001 && abs(rendered.d - host.bounds.height / 300) < 0.001,
        "tick \(tick): content renders at the host's box — scale \(rendered.a), wanted \(wanted)"
      )
    }

    #expect(
      content.frame.size == NSSize(width: 400, height: 300),
      "content still fills the tile's world box after the gesture"
    )
    #expect(
      drift.isEmpty,
      Comment(
        rawValue:
          "world-unit text frames moved during interactive zoom — each move is a "
          + "re-layout and re-raster of the glyphs, i.e. per-frame text flicker:\n"
          + drift.joined(separator: "\n")
      )
    )
  }
}
