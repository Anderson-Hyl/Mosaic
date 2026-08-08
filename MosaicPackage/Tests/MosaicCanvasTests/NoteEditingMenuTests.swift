import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicCanvas

/// Right-click has two owners and they must not compete: the canvas create menu
/// on the canvas and on non-editing tiles, the system text menu inside a note
/// that is being edited.
@MainActor
@Suite(.serialized)
struct NoteEditingMenuTests {
  private func makeWorkspace(
    focusNote: Bool
  ) -> (NSWindow, CanvasWorkspaceNSView, CanvasNode) {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 200, y: 200, width: 800, height: 600),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let workspace = CanvasWorkspaceNSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    window.contentView = workspace
    window.makeKeyAndOrderFront(nil)

    let note = CanvasNode(
      kind: .note,
      title: "Note",
      frame: CanvasRect(x: -160, y: -110, width: 320, height: 220),
      content: "The quick brown fox"
    )
    workspace.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [note],
        selection: [note.id],
        focusedNodeID: focusNote ? note.id : nil
      ),
      forceViewport: true
    )
    window.layoutIfNeeded()
    workspace.layoutSubtreeIfNeeded()
    return (window, workspace, note)
  }

  private func findTextView(in view: NSView) -> NSTextView? {
    if let text = view as? NSTextView { return text }
    for subview in view.subviews {
      if let found = findTextView(in: subview) { return found }
    }
    return nil
  }

  private func rightClick(in window: NSWindow, at point: NSPoint) -> NSEvent {
    NSEvent.mouseEvent(
      with: .rightMouseDown,
      location: point,
      modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: 1
    )!
  }

  @Test func editingNoteOffersTheSystemTextMenu() throws {
    let (window, workspace, _) = makeWorkspace(focusNote: true)
    defer { window.orderOut(nil) }

    let textView = try #require(
      findTextView(in: workspace),
      "a focused note should be running a real NSTextView"
    )
    textView.setSelectedRange(NSRange(location: 4, length: 5))

    let menu = try #require(
      textView.menu(for: rightClick(in: window, at: NSPoint(x: 400, y: 300))),
      "right-click inside an editing note must offer the text menu"
    )
    let titles = menu.items.map(\.title)
    for expected in ["Cut", "Copy", "Paste"] {
      #expect(titles.contains(expected), "text menu is missing \(expected): \(titles)")
    }
    for expected in ["Font", "Spelling and Grammar", "Substitutions", "Transformations"] {
      #expect(titles.contains(expected), "text menu is missing the \(expected) submenu: \(titles)")
    }

    // Font carries the system panels even while storage stays plain text.
    let font = try #require(menu.items.first { $0.title == "Font" }?.submenu)
    let fontItems = font.items.map(\.title)
    #expect(fontItems.contains("Show Fonts"), "expected Show Fonts, got \(fontItems)")
    #expect(fontItems.contains("Show Colors"), "expected Show Colors, got \(fontItems)")
  }

  @Test func nonEditingNoteStillRoutesRightClickToTheCreateMenu() throws {
    let (window, workspace, _) = makeWorkspace(focusNote: false)
    defer { window.orderOut(nil) }

    #expect(
      findTextView(in: workspace) == nil,
      "an unfocused note must not be paying for the text system"
    )

    var createMenuPoint: CanvasPoint?
    workspace.canvasView.callbacks = CanvasSceneCallbacks(
      emptyCanvasContextMenu: { point, _ in createMenuPoint = point }
    )
    window.sendEvent(rightClick(in: window, at: NSPoint(x: 400, y: 300)))

    #expect(
      createMenuPoint != nil,
      "right-click on a non-editing tile should still open the create menu"
    )
  }
}
