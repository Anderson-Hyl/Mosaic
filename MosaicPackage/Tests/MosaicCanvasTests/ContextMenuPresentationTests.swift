import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicCanvas

/// End-to-end presentation tests for the right-click create menu.
///
/// These drive the real AppKit dispatch path (`NSWindow.sendEvent`) against the
/// real view hierarchy, so they cover hit-testing, responder-chain forwarding
/// from tile content views, and the floating panel itself.
@MainActor
@Suite(.serialized)
struct ContextMenuPresentationTests {

  // MARK: - Harness

  private func makeHost() -> (NSWindow, CanvasWorkspaceNSView) {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 240, y: 240, width: 800, height: 600),
      styleMask: [.titled, .closable, .resizable],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let workspace = CanvasWorkspaceNSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    window.contentView = workspace
    window.makeKeyAndOrderFront(nil)
    window.layoutIfNeeded()
    return (window, workspace)
  }

  private func wireCreateMenu(
    _ workspace: CanvasWorkspaceNSView,
    onPresent: @escaping @MainActor @Sendable (CanvasPoint) -> Void = { _ in },
    onSelect: @escaping @MainActor @Sendable (String) -> Void = { _ in }
  ) {
    workspace.canvasView.callbacks = CanvasSceneCallbacks(
      emptyCanvasContextMenu: { worldPoint, event in
        onPresent(worldPoint)
        MosaicContextMenu.present(
          entries: [
            .item(MosaicContextMenuItem(id: "note", title: "Note", systemImage: "note.text")),
            .item(MosaicContextMenuItem(id: "terminal", title: "Terminal", systemImage: "terminal")),
            .separator,
            .item(MosaicContextMenuItem(id: "web", title: "Web", systemImage: "globe")),
          ],
          relativeTo: workspace.canvasView,
          event: event,
          onSelect: onSelect
        )
      }
    )
  }

  private func mouseEvent(
    _ type: NSEvent.EventType,
    at point: NSPoint,
    in window: NSWindow,
    modifiers: NSEvent.ModifierFlags = []
  ) -> NSEvent {
    NSEvent.mouseEvent(
      with: type,
      location: point,
      modifierFlags: modifiers,
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: 1
    )!
  }

  private func menuPanel() -> NSWindow? {
    NSApp.windows.first {
      String(describing: type(of: $0.contentView ?? NSView())).contains("MosaicContextMenuView")
    }
  }

  private func pumpRunLoop(seconds: TimeInterval = 0.05) {
    RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
  }

  private func tearDown(_ window: NSWindow) {
    MosaicContextMenu.dismiss()
    window.orderOut(nil)
  }

  // MARK: - Tests

  @Test func rightClickOnEmptyCanvasShowsCreateMenu() throws {
    let (window, workspace) = makeHost()
    defer { tearDown(window) }

    var presentedAt: CanvasPoint?
    wireCreateMenu(workspace, onPresent: { presentedAt = $0 })

    // Bottom-center of the window: far from the chrome card in the top-left.
    let click = NSPoint(x: 500, y: 180)
    window.sendEvent(mouseEvent(.rightMouseDown, at: click, in: window))

    #expect(presentedAt != nil, "rightMouseDown should reach the canvas and fire the menu callback")

    let panel = try #require(menuPanel(), "context menu panel should exist")
    #expect(panel.isVisible, "context menu panel should be on screen")
    #expect(panel.frame.width > 100 && panel.frame.height > 40, "panel should have a real size, got \(panel.frame)")

    // The menu opens with its top-left corner at the click point (screen coords).
    let screenClick = window.convertPoint(toScreen: click)
    #expect(abs(panel.frame.maxY - screenClick.y) < 60, "panel top \(panel.frame.maxY) should sit near click \(screenClick.y)")
    #expect(abs(panel.frame.minX - screenClick.x) < 60, "panel left \(panel.frame.minX) should sit near click \(screenClick.x)")
  }

  @Test func rightClickOverTileShowsCreateMenu() throws {
    let (window, workspace) = makeHost()
    defer { tearDown(window) }

    var fired = false
    wireCreateMenu(workspace, onPresent: { _ in fired = true })

    // A node covering world origin; default viewport centers world origin in the view.
    let node = CanvasNode(
      title: "Covering tile",
      frame: CanvasRect(x: -200, y: -150, width: 400, height: 300)
    )
    workspace.apply(snapshot: CanvasSceneSnapshot(nodes: [node]))
    window.layoutIfNeeded()

    // Center of the window = center of the tile.
    let click = NSPoint(x: 400, y: 300)
    window.sendEvent(mouseEvent(.rightMouseDown, at: click, in: window))

    #expect(fired, "right-click over a tile should still reach the canvas menu path")
    let panel = try #require(menuPanel(), "context menu panel should exist")
    #expect(panel.isVisible, "context menu panel should be on screen")
  }

  @Test func controlClickShowsCreateMenu() throws {
    let (window, workspace) = makeHost()
    defer { tearDown(window) }

    var fired = false
    wireCreateMenu(workspace, onPresent: { _ in fired = true })

    let click = NSPoint(x: 500, y: 180)
    window.sendEvent(mouseEvent(.leftMouseDown, at: click, in: window, modifiers: .control))

    #expect(fired, "control-click is the context-menu gesture on macOS")
    let panel = try #require(menuPanel(), "context menu panel should exist")
    #expect(panel.isVisible)
  }

  @Test func escapeClosesMenu() throws {
    let (window, workspace) = makeHost()
    defer { tearDown(window) }

    wireCreateMenu(workspace)
    window.sendEvent(mouseEvent(.rightMouseDown, at: NSPoint(x: 500, y: 180), in: window))
    let panel = try #require(menuPanel())
    #expect(panel.isVisible)

    let escape = NSEvent.keyEvent(
      with: .keyDown,
      location: .zero,
      modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: panel.windowNumber,
      context: nil,
      characters: "\u{1B}",
      charactersIgnoringModifiers: "\u{1B}",
      isARepeat: false,
      keyCode: 53
    )!
    panel.sendEvent(escape)

    #expect(menuPanel()?.isVisible != true, "Esc should close the menu")
  }

  @Test func clickingRowInvokesSelectionAndCloses() throws {
    let (window, workspace) = makeHost()
    defer { tearDown(window) }

    var selected: String?
    wireCreateMenu(workspace, onSelect: { selected = $0 })
    window.sendEvent(mouseEvent(.rightMouseDown, at: NSPoint(x: 500, y: 180), in: window))
    let panel = try #require(menuPanel())

    // First row centre: 4pt plate inset + half of the 28pt row height.
    let rowPoint = NSPoint(x: panel.frame.width / 2, y: panel.frame.height - 4 - 14)
    panel.sendEvent(mouseEvent(.leftMouseDown, at: rowPoint, in: panel))
    panel.sendEvent(mouseEvent(.leftMouseUp, at: rowPoint, in: panel))

    #expect(selected == "note", "clicking the first row should select 'note', got \(String(describing: selected))")
    #expect(menuPanel()?.isVisible != true, "selection should dismiss the menu")
  }

  /// The row layout always reserves the trailing accessory column, so the menu
  /// width must grant it even for accessory-less items — it once didn't, and
  /// "New Workspace" rendered with its tail truncated.
  @Test func accessorylessLabelsAreNotTruncated() throws {
    let (window, workspace) = makeHost()
    defer { tearDown(window) }

    let title = "New Workspace"
    workspace.canvasView.callbacks = CanvasSceneCallbacks(
      emptyCanvasContextMenu: { _, event in
        MosaicContextMenu.present(
          entries: [
            .item(MosaicContextMenuItem(id: "new-room", title: "New Room", systemImage: "plus.square")),
            .item(
              MosaicContextMenuItem(
                id: "new-workspace",
                title: title,
                systemImage: "folder.badge.plus"
              )
            ),
          ],
          relativeTo: workspace.canvasView,
          event: event,
          onSelect: { _ in }
        )
      }
    )
    window.sendEvent(mouseEvent(.rightMouseDown, at: NSPoint(x: 500, y: 180), in: window))

    let panel = try #require(menuPanel())
    panel.contentView?.layoutSubtreeIfNeeded()

    let label = try #require(
      findLabel(title, in: panel.contentView),
      "the menu should contain the row's title label"
    )
    let needed = label.attributedStringValue.size().width
    #expect(
      label.frame.width >= needed - 0.5,
      "label gets \(label.frame.width)pt but needs \(needed)pt — it would truncate"
    )
  }

  /// A destructive row paints its label in the danger red, not the ordinary
  /// title color — asserting the rendered color, since `isDestructive` alone
  /// only proves the model carries the flag.
  @Test func destructiveRowsPaintInTheDangerColor() throws {
    let (window, workspace) = makeHost()
    defer { tearDown(window) }

    workspace.canvasView.callbacks = CanvasSceneCallbacks(
      emptyCanvasContextMenu: { _, event in
        MosaicContextMenu.present(
          entries: [
            .item(MosaicContextMenuItem(id: "keep", title: "Add ⌘3", systemImage: "command")),
            .item(
              MosaicContextMenuItem(
                id: "remove",
                title: "Remove ⌘3",
                systemImage: "command",
                isDestructive: true
              )
            ),
          ],
          relativeTo: workspace.canvasView,
          event: event,
          onSelect: { _ in }
        )
      }
    )
    window.sendEvent(mouseEvent(.rightMouseDown, at: NSPoint(x: 500, y: 180), in: window))

    let panel = try #require(menuPanel())
    let ordinary = try #require(findLabel("Add ⌘3", in: panel.contentView))
    let destructive = try #require(findLabel("Remove ⌘3", in: panel.contentView))

    let expected = MosaicPalette.dynamic(
      dark: MosaicPalette.dangerDark,
      light: MosaicPalette.dangerLight
    )
    panel.effectiveAppearance.performAsCurrentDrawingAppearance {
      let danger = expected.usingColorSpace(.sRGB)
      let painted = destructive.textColor?.usingColorSpace(.sRGB)
      #expect(painted?.redComponent == danger?.redComponent)
      #expect(painted?.blueComponent == danger?.blueComponent)
      #expect(
        destructive.textColor != ordinary.textColor,
        "a destructive row must not read like every other row"
      )
    }
  }

  private func findLabel(_ text: String, in view: NSView?) -> NSTextField? {
    guard let view else { return nil }
    if let field = view as? NSTextField, field.stringValue == text { return field }
    for subview in view.subviews {
      if let found = findLabel(text, in: subview) { return found }
    }
    return nil
  }
}
