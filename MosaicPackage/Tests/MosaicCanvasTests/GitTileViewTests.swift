import AppKit
import MosaicCore
import Testing

@testable import MosaicCanvas

@MainActor
@Suite
struct GitTileViewTests {
  @Test
  func gitOutlineDoesNotFloatGroupRows() {
    let factory = DefaultCanvasNodeContentFactory()
    let view = factory.makeContentView(
      for: CanvasNode(
        kind: .git,
        title: "Git",
        frame: CanvasRect(x: 0, y: 0, width: 480, height: 320)
      ),
      tier: .live
    )
    let outlines = descendants(of: view, as: NSOutlineView.self)
    #expect(!outlines.isEmpty)
    #expect(outlines.allSatisfy { !$0.floatsGroupRows })
    #expect(outlines.allSatisfy { $0.style == .plain })
  }

  @Test
  func filesOutlineDoesNotFloatGroupRows() {
    let factory = DefaultCanvasNodeContentFactory()
    let view = factory.makeContentView(
      for: CanvasNode(
        kind: .files,
        title: "Files",
        frame: CanvasRect(x: 0, y: 0, width: 480, height: 320)
      ),
      tier: .live
    )
    let outlines = descendants(of: view, as: NSOutlineView.self)
    #expect(!outlines.isEmpty)
    #expect(outlines.allSatisfy { !$0.floatsGroupRows })
    #expect(outlines.allSatisfy { $0.style == .plain })
  }

  @Test
  func closingAGitTileDoesNotLeaveAGhostHost() {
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
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    window.layoutIfNeeded()
    canvas.layoutSubtreeIfNeeded()
    defer { window.orderOut(nil) }

    let keep = CanvasNode(
      kind: .note,
      title: "Note",
      frame: CanvasRect(x: -80, y: 0, width: 160, height: 120)
    )
    let git = CanvasNode(
      kind: .git,
      title: "Git",
      frame: CanvasRect(x: 120, y: 0, width: 560, height: 380)
    )
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [keep, git],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      ),
      forceViewport: true
    )
    #expect(canvas.attachedHostCount == 2)

    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [keep],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      )
    )
    #expect(canvas.attachedHostCount == 1)
    #expect(canvas.departingHostCount == 0)
  }

  private func descendants<T: NSView>(of root: NSView, as type: T.Type) -> [T] {
    var found: [T] = []
    var stack: [NSView] = [root]
    while let view = stack.popLast() {
      if let match = view as? T { found.append(match) }
      stack.append(contentsOf: view.subviews)
    }
    return found
  }
}
