import AppKit
import MosaicCore
import Testing
@testable import MosaicCanvas

@MainActor
@Suite(.serialized)
struct CommandTileSelectionTests {
  @Test(arguments: [false, true], [false, true])
  func commandClickTogglesOnReleaseWithoutMovingOrEditing(selected: Bool, cancel: Bool) throws {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let canvas = InfiniteCanvasNSView(frame: window.contentView!.bounds)
    window.contentView = canvas
    canvas.workspaceRendererMode = .harness
    let tile = CanvasNode(kind: .note, title: "Toggle", frame: CanvasRect(x: -250, y: -100, width: 240, height: 180))
    let other = CanvasNode(kind: .note, title: "Keep", frame: CanvasRect(x: 100, y: -100, width: 240, height: 180))
    let selection: Set<CanvasNodeID> = selected ? [tile.id, other.id] : [other.id]
    let initial = CanvasSceneSnapshot(nodes: [tile, other], selection: selection)
    canvas.apply(snapshot: initial, forceViewport: true)
    var changes: [Set<CanvasNodeID>] = []
    var maximized = false
    canvas.callbacks.selectionChanged = { changes.append($0) }
    canvas.callbacks.maximizeToggleRequested = { _ in maximized = true }
    let world = CanvasPoint(x: tile.frame.minX + 70, y: tile.frame.minY + 10)
    let point = canvas.convert(canvas.viewPoint(forWorld: world), to: nil)
    func mouse(_ type: NSEvent.EventType, point: NSPoint, flags: NSEvent.ModifierFlags) throws -> NSEvent {
      try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: flags,
        timestamp: 0, windowNumber: window.windowNumber, context: nil,
        eventNumber: 0, clickCount: 1, pressure: 1))
    }
    canvas.mouseDown(with: try mouse(.leftMouseDown, point: point, flags: .command))
    #expect(changes.isEmpty, "Command click waits until click/drag intent is known")
    let jitter = NSPoint(x: point.x + 1, y: point.y + 1)
    canvas.mouseDragged(with: try mouse(.leftMouseDragged, point: jitter, flags: []))
    #expect(canvas.currentSnapshot.nodes == initial.nodes)
    if cancel {
      canvas.keyDown(with: try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
        characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)))
    }
    canvas.mouseUp(with: try mouse(.leftMouseUp, point: jitter, flags: []))
    let expected: Set<CanvasNodeID> = cancel ? selection : (selected ? [other.id] : [tile.id, other.id])
    #expect(canvas.currentSnapshot.selection == expected)
    #expect(changes.count == (cancel ? 0 : 1))
    #expect(canvas.currentSnapshot.nodes == initial.nodes, "Click does not raise or move a tile")
    #expect(canvas.currentSnapshot.viewport == initial.viewport)
    #expect(canvas.currentSnapshot.focusedNodeID == nil && !maximized)
  }
}
