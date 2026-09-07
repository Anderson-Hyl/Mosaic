import AppKit
import MosaicCore
import Testing
@testable import MosaicCanvas

@MainActor
@Suite(.serialized)
struct MarqueeSelectionTests {
  @Test(arguments: [false, true], [false, true])
  func commandOnTilePreservesOrdinaryMoveAndResize(resize: Bool, group: Bool) throws {
    _ = NSApplication.shared
    let first = CanvasNode(kind: .note, title: "First", frame: CanvasRect(x: -200, y: -100, width: 200, height: 140))
    let second = CanvasNode(kind: .note, title: "Second", frame: CanvasRect(x: 200, y: -100, width: 200, height: 140))
    let initial = CanvasSceneSnapshot(nodes: [first, second], viewport: .default,
      selection: group ? [first.id, second.id] : [])
    var results: [CanvasSceneSnapshot] = []
    for command in [false, true] {
      let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700),
        styleMask: [.titled], backing: .buffered, defer: false)
      window.isReleasedWhenClosed = false
      defer { window.close() }
      let canvas = InfiniteCanvasNSView(frame: window.contentView!.bounds)
      window.contentView = canvas
      canvas.workspaceRendererMode = .harness
      canvas.apply(snapshot: initial, forceViewport: true)
      var drafted = false
      canvas.callbacks.workspaceDraftRequested = { _ in drafted = true }
      let start = resize
        ? CanvasPoint(x: first.frame.maxX - 2, y: first.frame.maxY - 2)
        : CanvasPoint(x: first.frame.minX + 30, y: first.frame.minY + 10)
      let end = CanvasPoint(x: start.x + 80, y: start.y + 60)
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseDragged, .leftMouseUp] {
        let point = type == .leftMouseDown ? start : end
        let event = try #require(NSEvent.mouseEvent(with: type,
          location: canvas.convert(canvas.viewPoint(forWorld: point), to: nil),
          modifierFlags: command ? .command : [], timestamp: 0, windowNumber: window.windowNumber,
          context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        switch type {
        case .leftMouseDown: canvas.mouseDown(with: event)
        case .leftMouseDragged: canvas.mouseDragged(with: event)
        default: canvas.mouseUp(with: event)
        }
      }
      #expect(!drafted)
      #expect(canvas.currentSnapshot.node(id: first.id)?.frame != first.frame)
      results.append(canvas.currentSnapshot)
    }
    #expect(results[0] == results[1], "Command must not replace a tile gesture with marquee selection")
  }

  @Test(arguments: [false, true], [false, true])
  func mouseDownModifiersDetermineUnionAndEscapePreservesSelection(additive: Bool, cancel: Bool) throws {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let canvas = InfiniteCanvasNSView(frame: window.contentView!.bounds)
    window.contentView = canvas
    canvas.workspaceRendererMode = .harness
    let outside = CanvasNode(kind: .note, title: "Already selected", frame: CanvasRect(x: -300, y: -100, width: 100, height: 100))
    let inside = CanvasNode(kind: .note, title: "Inside", frame: CanvasRect(x: 0, y: 0, width: 100, height: 100))
    let foldedID = UUID(uuidString: "00000000-0000-4000-8000-000000000401")!
    let hidden = CanvasNode(kind: .note, title: "Hidden", frame: inside.frame, workspaceID: foldedID)
    let domain = CanvasWorkspace(id: foldedID, name: "Folded", anchor: CanvasPoint(x: 300, y: -200), isFolded: true)
    canvas.apply(snapshot: CanvasSceneSnapshot(workspaceDomains: [domain], nodes: [outside, inside, hidden],
      viewport: .default, selection: [outside.id]), forceViewport: true)
    #expect(!canvas.isNodePresented(hidden.id))
    var selections: [Set<CanvasNodeID>] = []
    var created = false
    canvas.callbacks.selectionChanged = { selections.append($0) }
    canvas.callbacks.workspaceDraftRequested = { _ in created = true }
    let viewport = canvas.cameraViewport

    func mouse(_ type: NSEvent.EventType, at point: CanvasPoint, shift: Bool) throws -> NSEvent {
      try #require(NSEvent.mouseEvent(with: type,
        location: canvas.convert(canvas.viewPoint(forWorld: point), to: nil),
        modifierFlags: shift ? [.command, .shift] : .command, timestamp: 0,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }
    let start = CanvasPoint(x: -80, y: -80)
    let end = CanvasPoint(x: 180, y: 180)
    canvas.mouseDown(with: try mouse(.leftMouseDown, at: start, shift: additive))
    canvas.mouseDragged(with: try mouse(.leftMouseDragged, at: end, shift: !additive))
    #expect(selections.isEmpty, "Preview must not activate live hosts through selection changes")
    if cancel {
      canvas.keyDown(with: try #require(NSEvent.keyEvent(with: .keyDown, location: .zero,
        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
        characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)))
    }
    canvas.mouseUp(with: try mouse(.leftMouseUp, at: end, shift: !additive))
    if cancel {
      #expect(selections.isEmpty)
      // A following additive gesture proves the original selection survived cancel.
      canvas.mouseDown(with: try mouse(.leftMouseDown, at: start, shift: true))
      canvas.mouseDragged(with: try mouse(.leftMouseDragged, at: end, shift: false))
      canvas.mouseUp(with: try mouse(.leftMouseUp, at: end, shift: false))
    }
    #expect(selections.count == 1)
    let expected: Set<CanvasNodeID> = additive || cancel ? [outside.id, inside.id] : [inside.id]
    #expect(selections.first == expected)
    #expect(!created && canvas.cameraViewport == viewport)
  }
}
