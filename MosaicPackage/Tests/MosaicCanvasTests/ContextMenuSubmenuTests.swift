import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicCanvas

/// Layout lives one level down in Campus, so the menu has to nest. It drills
/// down in place rather than flying a second panel out sideways.
@MainActor
@Suite(.serialized)
struct ContextMenuSubmenuTests {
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

  private func menuPanel() -> NSWindow? {
    NSApp.windows.first {
      String(describing: type(of: $0)).contains("MosaicContextMenuPanel")
    }
  }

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

  @Test func selectingASubmenuRowDrillsDownInsteadOfFiring() throws {
    let (window, workspace) = makeHost()
    defer {
      MosaicContextMenu.dismiss()
      window.orderOut(nil)
    }

    var fired: [String] = []
    present(in: workspace, window: window) { fired.append($0) }
    let panel = try #require(menuPanel())
    #expect(rowTitles(in: panel).contains("Layout"))

    MosaicContextMenu.selectForTesting("layout")

    let afterDrill = try #require(menuPanel())
    let titles = rowTitles(in: afterDrill)
    #expect(fired.isEmpty, "opening a submenu must not fire a selection")
    #expect(titles.contains("Quadrants"), "the submenu's rows are showing: \(titles)")
    #expect(titles.contains("Layout"), "the header names the level you are in")
    #expect(!titles.contains("Note"), "the parent level was replaced, not stacked beside")
  }

  @Test func escapeGoesBackOneLevelBeforeClosing() throws {
    let (window, workspace) = makeHost()
    defer {
      MosaicContextMenu.dismiss()
      window.orderOut(nil)
    }

    present(in: workspace, window: window)
    MosaicContextMenu.selectForTesting("layout")
    #expect(rowTitles(in: try #require(menuPanel())).contains("Quadrants"))

    MosaicContextMenu.goBackForTesting()

    let back = try #require(menuPanel())
    #expect(back.isVisible, "Esc in a submenu goes back rather than closing")
    #expect(rowTitles(in: back).contains("Note"), "we are at the root again")

    MosaicContextMenu.goBackForTesting()
    #expect(menuPanel()?.isVisible != true, "Esc at the root closes")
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
}
