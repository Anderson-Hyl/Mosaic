import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicCanvas

/// Layout lives one level down, as in Campus. The submenu flies out to the side
/// on hover — the parent level stays on screen and the pointer walks into the
/// child, which is what every other macOS menu does.
@MainActor
@Suite(.serialized)
struct ContextMenuSubmenuTests {
  /// Hover delays are what make a real menu feel unhurried and a test flaky.
  /// Zero runs the work inline, so these tests never wait on the clock.
  private func withoutHoverDelay(_ body: () throws -> Void) rethrows {
    let open = MosaicContextMenu.submenuHoverDelay
    let close = MosaicContextMenu.submenuCloseDelay
    MosaicContextMenu.submenuHoverDelay = 0
    MosaicContextMenu.submenuCloseDelay = 0
    defer {
      MosaicContextMenu.submenuHoverDelay = open
      MosaicContextMenu.submenuCloseDelay = close
    }
    try body()
  }

  private func makeHost() -> (NSWindow, CanvasWorkspaceNSView) {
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
    window.layoutIfNeeded()
    return (window, workspace)
  }

  private func panel(named fragment: String) -> NSWindow? {
    NSApp.windows.first {
      $0.isVisible && String(describing: type(of: $0)).contains(fragment)
    }
  }

  private func rootPanel() -> NSWindow? { panel(named: "MosaicContextMenuPanel") }
  private func flyoutPanel() -> NSWindow? { panel(named: "MosaicContextSubmenuPanel") }

  private func rowTitles(in panel: NSWindow) -> [String] {
    var titles: [String] = []
    func walk(_ view: NSView) {
      if let field = view as? NSTextField, !field.stringValue.isEmpty {
        titles.append(field.stringValue)
      }
      view.subviews.forEach(walk)
    }
    panel.contentView.map(walk)
    return titles
  }

  private func entries() -> [MosaicContextMenuEntry] {
    [
      .item(MosaicContextMenuItem(id: "note", title: "Note")),
      .item(
        MosaicContextMenuItem(
          id: "layout",
          title: "Layout",
          submenu: WorkspaceLayout.allCases.map { layout in
            .item(
              MosaicContextMenuItem(
                id: "layout.\(layout.rawValue)",
                title: layout.title,
                isChecked: layout == .halves
              )
            )
          }
        )
      ),
    ]
  }

  private func present(
    in workspace: CanvasWorkspaceNSView,
    window: NSWindow,
    onSelect: @escaping (String) -> Void = { _ in }
  ) {
    let event = NSEvent.mouseEvent(
      with: .rightMouseDown,
      location: NSPoint(x: 400, y: 300),
      modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: 1
    )!
    MosaicContextMenu.present(
      entries: entries(),
      theme: .standard,
      relativeTo: workspace.canvasView,
      event: event,
      onSelect: onSelect
    )
  }

  @Test func submenuRowsShowAChevronAutomatically() {
    let item = MosaicContextMenuItem(
      id: "layout",
      title: "Layout",
      submenu: [.item(MosaicContextMenuItem(id: "a", title: "A"))]
    )
    #expect(item.accessory == .chevron, "a row that opens a submenu says so")

    let plain = MosaicContextMenuItem(id: "note", title: "Note")
    #expect(plain.accessory == .none)
  }

  /// The point of the change: hovering opens it, and the parent stays put.
  @Test func hoveringASubmenuRowFliesItOutBesideTheParent() throws {
    let (window, workspace) = makeHost()
    defer {
      MosaicContextMenu.dismiss()
      window.orderOut(nil)
    }

    try withoutHoverDelay {
      var fired: [String] = []
      present(in: workspace, window: window) { fired.append($0) }
      let root = try #require(rootPanel())
      #expect(MosaicContextMenu.openLevelCountForTesting == 1)

      MosaicContextMenu.hoverForTesting("layout")

      let flyout = try #require(flyoutPanel(), "hovering should have opened a second panel")
      #expect(fired.isEmpty, "hovering must not fire a selection")
      #expect(MosaicContextMenu.openLevelCountForTesting == 2)
      #expect(rowTitles(in: flyout).contains("Quadrants"), "the submenu's rows are showing")
      #expect(
        rowTitles(in: root).contains("Note"),
        "the parent level stays on screen instead of being replaced"
      )
      #expect(
        flyout.frame.minX > root.frame.minX,
        "the flyout sits beside the parent, not on top of it"
      )
    }
  }

  /// Hovering the row again while its flyout is up must be a no-op, or the panel
  /// would be torn down and rebuilt under the pointer on every mouse move.
  @Test func hoveringTheSameRowAgainDoesNotRebuildTheFlyout() throws {
    let (window, workspace) = makeHost()
    defer {
      MosaicContextMenu.dismiss()
      window.orderOut(nil)
    }

    try withoutHoverDelay {
      present(in: workspace, window: window)
      MosaicContextMenu.hoverForTesting("layout")
      let first = try #require(flyoutPanel())

      MosaicContextMenu.hoverForTesting("layout")

      #expect(MosaicContextMenu.openLevelCountForTesting == 2)
      #expect(flyoutPanel() === first, "the same panel should still be up")
    }
  }

  /// Moving onto a row that has no submenu takes the flyout away.
  @Test func hoveringAPlainRowClosesAnOpenFlyout() throws {
    let (window, workspace) = makeHost()
    defer {
      MosaicContextMenu.dismiss()
      window.orderOut(nil)
    }

    try withoutHoverDelay {
      present(in: workspace, window: window)
      MosaicContextMenu.hoverForTesting("layout")
      #expect(MosaicContextMenu.openLevelCountForTesting == 2)

      MosaicContextMenu.hoverForTesting("note")

      #expect(MosaicContextMenu.openLevelCountForTesting == 1)
      #expect(flyoutPanel() == nil, "the flyout should be gone")
      #expect(rootPanel()?.isVisible == true, "but the menu itself stays")
    }
  }

  /// Clicking the parent row opens it too — waiting out a hover delay after a
  /// deliberate click would read as the menu ignoring you.
  @Test func clickingASubmenuRowOpensItInsteadOfFiring() throws {
    let (window, workspace) = makeHost()
    defer {
      MosaicContextMenu.dismiss()
      window.orderOut(nil)
    }

    var fired: [String] = []
    present(in: workspace, window: window) { fired.append($0) }

    MosaicContextMenu.selectForTesting("layout")

    #expect(fired.isEmpty, "opening a submenu must not fire a selection")
    #expect(MosaicContextMenu.openLevelCountForTesting == 2)
    #expect(flyoutPanel() != nil)
  }

  @Test func choosingASubmenuRowFires() throws {
    let (window, workspace) = makeHost()
    defer {
      MosaicContextMenu.dismiss()
      window.orderOut(nil)
    }

    var fired: [String] = []
    present(in: workspace, window: window) { fired.append($0) }
    MosaicContextMenu.selectForTesting("layout")
    MosaicContextMenu.selectForTesting("layout.quadrants")

    #expect(fired == ["layout.quadrants"])
  }

  @Test func escapeClosesTheFlyoutBeforeTheMenu() throws {
    let (window, workspace) = makeHost()
    defer {
      MosaicContextMenu.dismiss()
      window.orderOut(nil)
    }

    present(in: workspace, window: window)
    MosaicContextMenu.selectForTesting("layout")
    #expect(MosaicContextMenu.openLevelCountForTesting == 2)

    MosaicContextMenu.goBackForTesting()

    #expect(MosaicContextMenu.openLevelCountForTesting == 1, "Esc closes the flyout first")
    #expect(flyoutPanel() == nil)
    #expect(rootPanel()?.isVisible == true, "the root is still up")
    #expect(rowTitles(in: try #require(rootPanel())).contains("Note"))

    MosaicContextMenu.goBackForTesting()
    #expect(rootPanel()?.isVisible != true, "Esc at the root closes the menu")
  }
}
