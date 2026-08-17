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
      frame: CanvasRect(x: -90, y: -19, width: 180, height: 38),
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
    #expect(frame.height > 38)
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
      frame: CanvasRect(x: -90, y: -19, width: 180, height: 38),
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
    #expect(grown > 38)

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
      frame: CanvasRect(x: -90, y: -19, width: 180, height: 38),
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
    #expect((persisted?.height ?? 0) > 38)
    #expect(canvas.snapshotForTesting.focusedNodeID == nil)
    window.orderOut(nil)
  }
}
