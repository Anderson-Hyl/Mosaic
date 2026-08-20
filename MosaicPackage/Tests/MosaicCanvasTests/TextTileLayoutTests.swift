import AppKit
import MosaicCore
import Testing

@testable import MosaicCanvas

@MainActor
@Suite
struct TextTileLayoutTests {
  @Test
  func editingGrowsTheLocalFrameWithoutWaitingForAStoreEcho() {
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
      kind: .text,
      title: "Text",
      frame: CanvasRect(
        x: -90,
        y: -19,
        width: TextTileMetrics.defaultSize.width,
        height: TextTileMetrics.defaultSize.height
      ),
      content: ""
    )
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      ),
      forceViewport: true
    )

    canvas.applyLocalNoteContent(
      node.id,
      "Saturday, 6:42 AM ☕️\nRain on the window. Easy morning."
    )
    let frame = canvas.snapshotForTesting.nodes[0].frame
    #expect(frame.width == 180)
    #expect(frame.height > TextTileMetrics.defaultSize.height)
    window.orderOut(nil)
  }

  @Test
  func aStoreEchoDoesNotClipAFocusedTextTile() {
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
      kind: .text,
      title: "Text",
      frame: CanvasRect(
        x: -90,
        y: -19,
        width: TextTileMetrics.defaultSize.width,
        height: TextTileMetrics.defaultSize.height
      ),
      content: ""
    )
    let viewport = CanvasViewport(center: .zero, zoom: 1)
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: viewport,
        focusedNodeID: node.id
      ),
      forceViewport: true
    )

    let body = "Saturday, 6:42 AM ☕️\nRain on the window. Easy morning."
    canvas.applyLocalNoteContent(node.id, body)
    let grown = canvas.snapshotForTesting.nodes[0].frame.height
    #expect(grown > TextTileMetrics.defaultSize.height)

    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: viewport,
        focusedNodeID: node.id
      )
    )
    #expect(canvas.snapshotForTesting.nodes[0].frame.height == grown)
    #expect(canvas.snapshotForTesting.nodes[0].content == body)
    window.orderOut(nil)
  }

  @Test
  func endingAnEditPersistsTheHuggedWidth() {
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
      kind: .text,
      title: "Text",
      frame: CanvasRect(
        x: -90,
        y: -19,
        width: TextTileMetrics.defaultSize.width,
        height: TextTileMetrics.defaultSize.height
      ),
      content: ""
    )
    var persisted: CanvasRect?
    canvas.callbacks.nodesMoved = { updates in
      persisted = updates.first?.frame
    }
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        focusedNodeID: node.id
      ),
      forceViewport: true
    )
    canvas.applyLocalNoteContent(
      node.id,
      "Saturday, 6:42 AM ☕️\nRain on the window. Easy morning."
    )
    canvas.endEditing()

    #expect(persisted?.width == 180)
    #expect((persisted?.height ?? 0) > TextTileMetrics.defaultSize.height)
    #expect(canvas.snapshotForTesting.focusedNodeID == nil)
    window.orderOut(nil)
  }

  @Test
  func localTypingResizesTheHostOnScreen() {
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
      kind: .text,
      title: "Text",
      frame: CanvasRect(
        x: -90,
        y: -19,
        width: TextTileMetrics.defaultSize.width,
        height: TextTileMetrics.defaultSize.height
      ),
      content: ""
    )
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        focusedNodeID: node.id
      ),
      forceViewport: true
    )
    let before = hostView(for: node.id, in: canvas)?.frame.height ?? 0
    canvas.applyLocalNoteContent(
      node.id,
      "Saturday, 6:42 AM ☕️\nRain on the window. Easy morning."
    )
    let after = hostView(for: node.id, in: canvas)?.frame.height ?? 0
    #expect(after > before)
    window.orderOut(nil)
  }

  private func hostView(for id: CanvasNodeID, in canvas: InfiniteCanvasNSView) -> CanvasNodeHostView?
  {
    func walk(_ view: NSView) -> CanvasNodeHostView? {
      if let host = view as? CanvasNodeHostView, host.nodeID == id { return host }
      for subview in view.subviews {
        if let found = walk(subview) { return found }
      }
      return nil
    }
    return walk(canvas)
  }
}
