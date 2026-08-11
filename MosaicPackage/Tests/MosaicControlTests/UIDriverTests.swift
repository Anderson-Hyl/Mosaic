import AppKit
import MosaicCanvas
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicControl

/// The point of the control surface: a script drives the UI, not the data.
/// These tests assert the driver goes through the same paths a hand does.
@MainActor
@Suite(.serialized)
struct UIDriverTests {
  private func makeHost(pin: Bool = true) -> (NSWindow, CanvasWorkspaceNSView) {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 100, y: 100, width: 900, height: 700),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let workspace = CanvasWorkspaceNSView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
    window.contentView = workspace
    window.makeKeyAndOrderFront(nil)
    window.layoutIfNeeded()
    if pin {
      UIDriver.pinnedWindow = window
    }
    return (window, workspace)
  }

  private func tearDownHost(_ window: NSWindow) {
    if UIDriver.pinnedWindow === window {
      UIDriver.pinnedWindow = nil
    }
    window.orderOut(nil)
  }

  private func writePNG(named name: String) throws -> URL {
    let image = NSImage(size: NSSize(width: 600, height: 400))
    image.lockFocus()
    NSColor.systemTeal.setFill()
    NSRect(x: 0, y: 0, width: 600, height: 400).fill()
    image.unlockFocus()
    let bitmap = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
    let data = try #require(bitmap.representation(using: .png, properties: [:]))
    let url = URL(fileURLWithPath: NSTemporaryDirectory())
      .appendingPathComponent("\(name)-\(UUID().uuidString).png")
    try data.write(to: url)
    return url
  }

  @Test func theDriverFindsTheCanvasInTheRealWindow() throws {
    let (window, workspace) = makeHost()
    defer { tearDownHost(window) }
    #expect(try UIDriver.canvas() === workspace.canvasView)
  }

  /// Parallel suites leave several canvas hosts in `NSApp.windows`. Pinning
  /// isolates this suite so typing and clicks cannot land in another host —
  /// the merge-time flake.
  @Test func theDriverFollowsThePinnedHostWhenSeveralExist() throws {
    let (other, _) = makeHost(pin: false)
    let (pinned, workspace) = makeHost(pin: true)
    defer {
      tearDownHost(pinned)
      other.orderOut(nil)
    }
    #expect(UIDriver.pinnedWindow === pinned)
    #expect(try UIDriver.canvas() === workspace.canvasView)
    #expect(UIDriver.window === pinned)
  }

  /// Without a pin, a host is chosen only if it contains a canvas — so a
  /// context-menu panel that becomes key is never the drive target.
  @Test func theDriverIgnoresWindowsThatHaveNoCanvas() throws {
    UIDriver.pinnedWindow = nil
    let (window, workspace) = makeHost(pin: false)
    defer { tearDownHost(window) }
    workspace.canvasView.callbacks = CanvasSceneCallbacks(
      emptyCanvasContextMenu: { _, event in
        MosaicContextMenu.present(
          entries: [.item(MosaicContextMenuItem(id: "note", title: "Note"))],
          relativeTo: workspace.canvasView,
          event: event,
          onSelect: { _ in }
        )
      }
    )
    // Pin for the click so the menu opens on this host, then clear the pin
    // and require auto-selection to still find the canvas (not the menu panel).
    UIDriver.pinnedWindow = window
    try UIDriver.click(x: 400, y: 300, right: true)
    UIDriver.pinnedWindow = nil
    #expect(UIDriver.openMenuLevels == 1)
    #expect(try UIDriver.canvas() === workspace.canvasView)
    #expect(UIDriver.window === window)
  }

  /// A right-click has to travel the responder chain and open the real panel —
  /// the same path that was once silently broken by an exception.
  @Test func aRightClickOpensTheRealCreateMenu() throws {
    let (window, workspace) = makeHost()
    defer {
      MosaicContextMenu.dismiss()
      tearDownHost(window)
    }
    var opened = false
    workspace.canvasView.callbacks = CanvasSceneCallbacks(
      emptyCanvasContextMenu: { _, event in
        opened = true
        MosaicContextMenu.present(
          entries: [.item(MosaicContextMenuItem(id: "note", title: "Note"))],
          relativeTo: workspace.canvasView,
          event: event,
          onSelect: { _ in }
        )
      }
    )

    try UIDriver.click(x: 400, y: 300, right: true)

    #expect(opened, "the right click never reached the canvas")
    #expect(UIDriver.openMenuLevels == 1, "no menu panel is on screen")
  }

  @Test func selectingAMenuRowFiresIt() throws {
    let (window, workspace) = makeHost()
    defer {
      MosaicContextMenu.dismiss()
      tearDownHost(window)
    }
    var selected: String?
    workspace.canvasView.callbacks = CanvasSceneCallbacks(
      emptyCanvasContextMenu: { _, event in
        MosaicContextMenu.present(
          entries: [.item(MosaicContextMenuItem(id: "mosaic.agent.claude", title: "Claude"))],
          relativeTo: workspace.canvasView,
          event: event,
          onSelect: { selected = $0 }
        )
      }
    )

    try UIDriver.click(x: 400, y: 300, right: true)
    try UIDriver.menuSelect("mosaic.agent.claude")

    #expect(selected == "mosaic.agent.claude")
  }

  /// The drop runs the canvas's own dragging destination, so what a script
  /// drops lands exactly where a Finder drag would.
  @Test func droppingAFileRunsTheCanvasDropPath() throws {
    let (window, workspace) = makeHost()
    defer { tearDownHost(window) }
    let url = try writePNG(named: "card")
    defer { try? FileManager.default.removeItem(at: url) }

    var dropped: [DroppedFile] = []
    var landedAt: CanvasPoint?
    workspace.canvasView.apply(
      snapshot: CanvasSceneSnapshot(nodes: [], viewport: CanvasViewport(center: .zero, zoom: 1)),
      forceViewport: true
    )
    workspace.canvasView.callbacks = CanvasSceneCallbacks(
      filesDropped: { files, point in
        dropped = files
        landedAt = point
      }
    )

    try UIDriver.dropFiles([url.path], x: 500, y: 240)

    #expect(dropped.count == 1)
    #expect(dropped.first?.kind == .image)
    #expect(landedAt != nil, "the drop never reached the canvas")
  }

  @Test func typingGoesThroughTheResponderChain() throws {
    let (window, workspace) = makeHost()
    defer { tearDownHost(window) }
    let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 60))
    workspace.addSubview(text)
    window.makeFirstResponder(text)

    try UIDriver.type("Hello", charactersPerSecond: 0)

    #expect(text.string == "Hello")
  }

  @Test func unknownCommandsAreRefused() {
    let request = Data(#"{"command":"nope"}"#.utf8)
    let reply = ControlCommand.run(request)
    let object = try? JSONSerialization.jsonObject(with: reply) as? [String: Any]
    #expect(object?["ok"] as? Bool == false)
  }
}
