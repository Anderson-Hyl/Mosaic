import AppKit
import MosaicCore
import Testing

@testable import MosaicCanvas

@MainActor
@Suite(.serialized)
struct CanvasPasteTests {
  private func makeCanvas() -> (NSWindow, InfiniteCanvasNSView) {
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
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      ),
      forceViewport: true
    )
    return (window, canvas)
  }

  private func pasteboard() -> NSPasteboard {
    let board = NSPasteboard(name: NSPasteboard.Name("mosaic.paste.\(UUID().uuidString)"))
    board.clearContents()
    return board
  }

  @Test
  func pastingPlainTextMakesANoteAtTheCameraCenter() {
    let (window, canvas) = makeCanvas()
    defer { window.orderOut(nil) }

    var text: String?
    var landed: CanvasPoint?
    canvas.callbacks.textPasted = { pasted, point in
      text = pasted
      landed = point
    }

    let board = pasteboard()
    board.setString("  Standup notes\n- one  ", forType: .string)
    #expect(canvas.applyPasteboard(board))
    #expect(text == "Standup notes\n- one")
    #expect(landed == .zero)
  }

  @Test
  func pastingAURLMakesAWebTile() throws {
    let (window, canvas) = makeCanvas()
    defer { window.orderOut(nil) }

    var pages: [WebAddress] = []
    canvas.callbacks.pagesDropped = { received, _ in
      pages = received
    }
    canvas.callbacks.textPasted = { _, _ in
      Issue.record("a URL paste must not become a note")
    }

    let board = pasteboard()
    board.setString("https://example.com/docs", forType: .string)
    #expect(canvas.applyPasteboard(board))
    #expect(pages == [try #require(WebAddress("https://example.com/docs"))])
  }

  @Test
  func emptyPasteIsIgnored() {
    let (window, canvas) = makeCanvas()
    defer { window.orderOut(nil) }

    var pasted = false
    canvas.callbacks.textPasted = { _, _ in pasted = true }
    let board = pasteboard()
    board.setString("   \n", forType: .string)
    #expect(!canvas.applyPasteboard(board))
    #expect(!pasted)
  }
}
