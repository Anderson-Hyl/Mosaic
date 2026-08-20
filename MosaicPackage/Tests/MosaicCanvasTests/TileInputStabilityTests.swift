import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicCanvas

@MainActor
@Suite(.serialized)
struct TileInputStabilityTests {
  @Test
  func configuringAnEditorTwiceDoesNotRewriteStorage() throws {
    let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 240, height: 120))
    text.string = "The quick brown fox"
    TileChrome.configureNoteEditor(
      text,
      font: MosaicTheme.standard.fontRegular,
      color: MosaicTheme.standard.colors.text
    )
    let probe = TextStorageProbe()
    text.textStorage?.delegate = probe
    TileChrome.configureNoteEditor(
      text,
      font: MosaicTheme.standard.fontRegular,
      color: MosaicTheme.standard.colors.text
    )
    #expect(probe.attributeEdits == 0)
  }

  @Test
  func reapplyingALiveNoteDoesNotRestyleTheBody() throws {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let node = CanvasNode(
      kind: .note,
      title: "Scratch",
      frame: CanvasRect(x: 0, y: 0, width: 280, height: 180),
      content: "The quick brown fox"
    )
    let view = NoteNodeView(node: node, tier: .live, theme: .standard)
    view.frame = NSRect(x: 0, y: 0, width: 280, height: 180)
    window.contentView = view
    window.makeKeyAndOrderFront(nil)
    let editor = try #require(firstTextView(in: view))
    window.makeFirstResponder(editor)
    let caret = editor.selectedRange()
    let probe = TextStorageProbe()
    editor.textStorage?.delegate = probe
    var next = node
    next.content = "The quick brown fox."
    view.apply(node: next, tier: .live, theme: .standard, isSelected: false)
    #expect(probe.attributeEdits == 0)
    #expect(editor.string == node.content)
    #expect(editor.selectedRange() == caret)
    window.orderOut(nil)
  }

  @Test
  func aStoreEchoAfterLocalTypingDoesNotRestyleTheLiveEditor() throws {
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

    let note = CanvasNode(
      kind: .note,
      title: "Scratch",
      frame: CanvasRect(x: -160, y: -110, width: 320, height: 220),
      content: "The quick brown fox"
    )
    let sibling = CanvasNode(
      kind: .note,
      title: "Other",
      frame: CanvasRect(x: 180, y: -110, width: 320, height: 220),
      content: "Leave this tile alone."
    )
    let viewport = CanvasViewport(center: .zero, zoom: 1)
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [note, sibling],
        viewport: viewport,
        selection: [note.id],
        focusedNodeID: note.id
      ),
      forceViewport: true
    )

    let editor = try #require(firstTextView(in: canvas))
    window.makeFirstResponder(editor)
    let typed = note.content + "."
    editor.insertText(typed, replacementRange: NSRange(location: 0, length: editor.string.count))
    let caret = editor.selectedRange()
    let probe = TextStorageProbe()
    editor.textStorage?.delegate = probe

    canvas.applyLocalNoteContent(note.id, typed)
    var echoed = note
    echoed.content = typed
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [echoed, sibling],
        viewport: viewport,
        selection: [note.id],
        focusedNodeID: note.id
      )
    )

    #expect(probe.attributeEdits == 0)
    #expect(editor.string == typed)
    #expect(editor.selectedRange() == caret)
    window.orderOut(nil)
  }

  @Test
  func assigningTheSameThemeDoesNotRestyleALiveEditor() throws {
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

    let note = CanvasNode(
      kind: .note,
      title: "Scratch",
      frame: CanvasRect(x: -160, y: -110, width: 320, height: 220),
      content: "Stable body"
    )
    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [note],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        selection: [note.id],
        focusedNodeID: note.id
      ),
      forceViewport: true
    )
    let editor = try #require(firstTextView(in: canvas))
    let probe = TextStorageProbe()
    editor.textStorage?.delegate = probe
    canvas.theme = .standard
    #expect(probe.attributeEdits == 0)
    window.orderOut(nil)
  }

  private func firstTextView(in view: NSView) -> NSTextView? {
    if let text = view as? NSTextView { return text }
    for child in view.subviews {
      if let found = firstTextView(in: child) { return found }
    }
    return nil
  }
}

private final class TextStorageProbe: NSObject, NSTextStorageDelegate {
  private(set) var attributeEdits = 0

  func textStorage(
    _ textStorage: NSTextStorage,
    didProcessEditing editedMask: NSTextStorageEditActions,
    range editedRange: NSRange,
    changeInLength delta: Int
  ) {
    if editedMask.contains(.editedAttributes) {
      attributeEdits += 1
    }
  }
}
