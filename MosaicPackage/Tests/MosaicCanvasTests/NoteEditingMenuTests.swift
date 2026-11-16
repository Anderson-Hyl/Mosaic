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

  private func findNoteNode(in view: NSView) -> NoteNodeView? {
    if let note = view as? NoteNodeView { return note }
    for subview in view.subviews {
      if let found = findNoteNode(in: subview) { return found }
    }
    return nil
  }

  private func findLabel(in view: NSView, matching text: String) -> NSTextField? {
    if let field = view as? NSTextField, field.stringValue == text { return field }
    for subview in view.subviews {
      if let found = findLabel(in: subview, matching: text) { return found }
    }
    return nil
  }

  private func titleBarButtons(in view: NSView) -> [TileTitleBarButton] {
    if let button = view as? TileTitleBarButton { return [button] }
    return view.subviews.flatMap(titleBarButtons(in:))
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

  @Test func aFocusedNoteKeepsItsTitleBarAtTheTop() throws {
    let (window, workspace, _) = makeWorkspace(focusNote: true)
    defer { window.orderOut(nil) }

    let noteView = try #require(findNoteNode(in: workspace))
    let title = try #require(findLabel(in: noteView, matching: "Note"))
    let buttons = titleBarButtons(in: noteView).filter { !$0.isHidden }
    #expect(buttons.count == 4, "copy, settings, maximize, close")

    let titleMid = title.convert(NSPoint(x: 0, y: title.bounds.midY), to: workspace).y
    for button in buttons {
      let buttonMid = button.convert(NSPoint(x: 0, y: button.bounds.midY), to: workspace).y
      #expect(
        abs(titleMid - buttonMid) < 3,
        "\(button.accessibilityLabel() ?? "?") left the title row"
      )
    }
    #expect(title.frame.maxY < 36, "title should hug the top, not stretch through the tile")

    let textView = try #require(findTextView(in: noteView))
    let textTop = textView.convert(NSPoint.zero, to: noteView).y
    #expect(textTop < 40, "the editor starts under the title, not at the bottom of the tile")
    #expect(textView.visibleRect.height > 120 || textView.bounds.height > 120)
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
    // Match on actions, not titles: the menu is localized to the system
    // language (a Chinese system shows 剪切 / 拷贝 / 粘贴).
    let titles = menu.items.map(\.title)
    let actions = Set(menu.items.compactMap(\.action))
    for (name, expected) in [
      ("Cut", #selector(NSText.cut(_:))), ("Copy", #selector(NSText.copy(_:))),
      ("Paste", #selector(NSText.paste(_:))),
    ] {
      #expect(actions.contains(expected), "text menu is missing \(name): \(titles)")
    }
    // Deliberately not asserting the Font submenu: AppKit includes it based
    // on process-level font-panel state that varies between test runs. The
    // view opts in (`usesFontPanel = true`); which extras the system offers
    // around that is its business, not this test's.
    let submenuActions = menu.items.compactMap(\.submenu).map { Set($0.items.compactMap(\.action)) }
    for (name, expected) in [
      ("Spelling and Grammar", #selector(NSTextView.toggleContinuousSpellChecking(_:))),
      ("Substitutions", #selector(NSTextView.toggleAutomaticQuoteSubstitution(_:))),
      ("Transformations", #selector(NSResponder.uppercaseWord(_:))),
    ] {
      #expect(submenuActions.contains { $0.contains(expected) }, "text menu is missing the \(name) submenu: \(titles)")
    }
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
