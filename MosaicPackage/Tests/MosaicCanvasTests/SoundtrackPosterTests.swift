import AppKit
import MosaicCore
import Testing

@testable import MosaicCanvas

@MainActor
struct SoundtrackPosterTests {
  @Test
  func posterSitsOnTheViewportAndHidesWhenMaximized() {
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

    let node = CanvasNode(
      kind: .note,
      title: "Readme",
      frame: CanvasRect(x: 0, y: 0, width: 240, height: 160)
    )
    canvas.apply(
      snapshot: CanvasSceneSnapshot(nodes: [node], viewport: CanvasViewport(center: .zero, zoom: 1)),
      forceViewport: true
    )

    let poster = NSImage(size: NSSize(width: 8, height: 8))
    poster.lockFocus()
    NSColor.red.setFill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: 8, height: 8)).fill()
    poster.unlockFocus()
    canvas.soundtrackPoster = poster
    canvas.layoutSubtreeIfNeeded()
    #expect(canvas.isSoundtrackPosterVisible)

    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        maximizedNodeID: node.id
      ),
      forceViewport: true
    )
    #expect(canvas.isSoundtrackPosterVisible == false)

    canvas.apply(
      snapshot: CanvasSceneSnapshot(nodes: [node], viewport: CanvasViewport(center: .zero, zoom: 1)),
      forceViewport: true
    )
    #expect(canvas.isSoundtrackPosterVisible)

    canvas.soundtrackPoster = nil
    #expect(canvas.isSoundtrackPosterVisible == false)
  }
}
