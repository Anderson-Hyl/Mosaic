import AppKit
import MosaicCore
import Testing
@testable import MosaicCanvas

@MainActor
@Suite(.serialized)
struct MarqueeCancellationTests {
  @Test(arguments: [false, true], [false, true])
  func escapeCancelsBeforeOrAfterPreviewAndNextGestureStillWorks(harness: Bool, preview: Bool) throws {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let canvas = InfiniteCanvasNSView(frame: window.contentView!.bounds)
    window.contentView = canvas
    canvas.workspaceRendererMode = harness ? .harness : .legacyRegions
    let node = CanvasNode(kind: .note, title: "Inside", frame: CanvasRect(x: 0, y: 0, width: 100, height: 100))
    canvas.apply(snapshot: CanvasSceneSnapshot(nodes: [node], viewport: .default), forceViewport: true)
    var selections: [Set<CanvasNodeID>] = []
    var drafts: [CanvasRect] = []
    var exitedHub = false
    canvas.callbacks.selectionChanged = { selections.append($0) }
    canvas.callbacks.workspaceDraftRequested = { drafts.append($0) }
    canvas.callbacks.workspaceHubFocusExitRequested = { exitedHub = true }
    let viewport = canvas.cameraViewport

    func mouse(_ type: NSEvent.EventType, _ point: CanvasPoint) throws -> NSEvent {
      try #require(NSEvent.mouseEvent(with: type,
        location: canvas.convert(canvas.viewPoint(forWorld: point), to: nil),
        modifierFlags: .command, timestamp: 0, windowNumber: window.windowNumber,
        context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }
    let start = CanvasPoint(x: -100, y: -100)
    let end = CanvasPoint(x: 250, y: 250)
    canvas.mouseDown(with: try mouse(.leftMouseDown, start))
    if preview { canvas.mouseDragged(with: try mouse(.leftMouseDragged, end)) }
    let escape = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
      modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
      characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
    canvas.keyDown(with: escape)
    // Pointer events can continue after Escape while the physical button is held.
    canvas.mouseDragged(with: try mouse(.leftMouseDragged, end))
    canvas.mouseUp(with: try mouse(.leftMouseUp, end))
    #expect(selections.isEmpty && drafts.isEmpty && !exitedHub)
    #expect(canvas.cameraViewport == viewport)

    canvas.mouseDown(with: try mouse(.leftMouseDown, start))
    canvas.mouseDragged(with: try mouse(.leftMouseDragged, end))
    canvas.mouseUp(with: try mouse(.leftMouseUp, end))
    if harness {
      #expect(selections.count == 1 && selections.first?.contains(node.id) == true)
      #expect(drafts.isEmpty)
    } else {
      #expect(drafts.count == 1 && selections.isEmpty)
    }
  }
}
