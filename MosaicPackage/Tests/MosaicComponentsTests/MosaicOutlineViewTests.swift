import AppKit
import Testing

@testable import MosaicComponents

@MainActor
@Suite(.serialized)
struct MosaicOutlineViewTests {
  private func items(_ names: [String]) -> [MosaicOutlineItem] {
    [
      MosaicOutlineItem(
        id: "room",
        title: "Room",
        kind: .group,
        children: names.map { MosaicOutlineItem(id: $0, title: $0, kind: .leaf) }
      )
    ]
  }

  private func outline(in view: MosaicOutlineView) -> NSOutlineView? {
    view.subviews
      .compactMap { $0 as? NSScrollView }
      .first?.documentView as? NSOutlineView
  }

  /// Deleting a middle entry must refresh the list. The outline once reloaded
  /// against a stale item cache, so the removed entry kept its row — and the
  /// row rendered blank once the cache caught up.
  @Test func removingAMiddleItemRemovesItsRow() throws {
    _ = NSApplication.shared
    let view = MosaicOutlineView(frame: NSRect(x: 0, y: 0, width: 240, height: 400))
    view.items = items(["First", "Second", "Third"])
    view.layoutSubtreeIfNeeded()

    view.items = items(["First", "Third"])
    view.layoutSubtreeIfNeeded()

    let list = try #require(outline(in: view))
    #expect(list.numberOfRows == 3, "the group and its two remaining leaves")
    for row in 0..<list.numberOfRows {
      let id = try #require(list.item(atRow: row) as? String)
      #expect(id != "Second", "the deleted entry must be gone, not lingering blank")
      #expect(
        list.view(atColumn: 0, row: row, makeIfNecessary: true) != nil,
        "every remaining row must resolve a real cell"
      )
    }
  }

  @Test func aGroupShowsItsDisclosureAfterTheTitle() throws {
    _ = NSApplication.shared
    let host = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 240, height: 400),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    host.isReleasedWhenClosed = false
    let view = MosaicOutlineView(frame: NSRect(x: 0, y: 0, width: 240, height: 400))
    host.contentView = view
    view.items = items(["Child"])
    view.layoutSubtreeIfNeeded()
    defer { host.orderOut(nil) }

    let list = try #require(outline(in: view))
    let cell = try #require(list.view(atColumn: 0, row: 0, makeIfNecessary: true))
    cell.layoutSubtreeIfNeeded()
    let title = try #require(
      cell.subviews.compactMap { $0 as? NSTextField }.first { $0.stringValue == "Room" }
    )
    let titleInOutline = cell.convert(title.frame, to: list)
    let disclosure = list.frameOfOutlineCell(atRow: 0)
    #expect(!disclosure.isEmpty)
    #expect(disclosure.minX >= titleInOutline.maxX - 1)

    #expect(list.frameOfOutlineCell(atRow: 1).isEmpty)
  }

  @Test func rowsSitFlushWithTheLeadingEdge() throws {
    _ = NSApplication.shared
    let host = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 240, height: 400),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    host.isReleasedWhenClosed = false
    let view = MosaicOutlineView(frame: NSRect(x: 0, y: 0, width: 240, height: 400))
    host.contentView = view
    view.items = items(["Child"])
    view.layoutSubtreeIfNeeded()
    defer { host.orderOut(nil) }

    let list = try #require(outline(in: view))
    #expect(list.style == .plain)
    let group = list.frameOfCell(atColumn: 0, row: 0)
    let child = list.frameOfCell(atColumn: 0, row: 1)
    #expect(group.minX <= 1, "group rows must not reserve leftover disclosure indent")
    #expect(
      abs(child.minX - list.indentationPerLevel) < 1,
      "child indent is only indentationPerLevel"
    )
  }

  @Test func aSelectedGroupRowInsetsItsIconFromThePill() throws {
    _ = NSApplication.shared
    let host = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 240, height: 400),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    host.isReleasedWhenClosed = false
    let view = MosaicOutlineView(frame: NSRect(x: 0, y: 0, width: 240, height: 400))
    host.contentView = view
    view.items = [
      MosaicOutlineItem(
        id: "room",
        title: "Room",
        systemImage: "square.grid.2x2",
        kind: .group,
        children: [MosaicOutlineItem(id: "child", title: "Child", kind: .leaf)]
      )
    ]
    view.layoutSubtreeIfNeeded()
    defer { host.orderOut(nil) }

    let list = try #require(outline(in: view))
    let cell = try #require(list.view(atColumn: 0, row: 0, makeIfNecessary: true))
    cell.layoutSubtreeIfNeeded()
    let icon = try #require(cell.subviews.compactMap { $0 as? NSImageView }.first)
    #expect(
      abs(icon.frame.minX - MosaicOutlineView.groupIconLeading) < 0.5,
      "a room row's icon must sit inside the selection pill, not against its leading edge"
    )
  }

  @Test func appearanceChangeKeepsRowsAndSelection() throws {
    _ = NSApplication.shared
    let view = MosaicOutlineView(frame: NSRect(x: 0, y: 0, width: 240, height: 400))
    view.items = items(["First", "Second"])
    view.selectedItemID = "First"
    view.layoutSubtreeIfNeeded()
    let list = try #require(outline(in: view))
    let rowsBefore = list.numberOfRows
    view.appearance = NSAppearance(named: .aqua)
    view.viewDidChangeEffectiveAppearance()
    view.appearance = NSAppearance(named: .darkAqua)
    view.viewDidChangeEffectiveAppearance()
    #expect(list.numberOfRows == rowsBefore)
    #expect(view.selectedItemID == "First")
  }

  @Test func contentHeightMatchesVisibleRows() {
    _ = NSApplication.shared
    let view = MosaicOutlineView(frame: NSRect(x: 0, y: 0, width: 240, height: 400))
    view.items = items(["First", "Second"])
    view.layoutSubtreeIfNeeded()
    #expect(abs(view.contentHeight - 88) < 0.5)
    view.items = items(["First"])
    view.layoutSubtreeIfNeeded()
    #expect(abs(view.contentHeight - 58) < 0.5)
  }

  @Test func arrowsMoveSelectionAndReturnActivates() throws {
    _ = NSApplication.shared
    let view = MosaicOutlineView(frame: NSRect(x: 0, y: 0, width: 240, height: 400))
    view.items = items(["First", "Second"])
    view.layoutSubtreeIfNeeded()
    var activated: [String] = []
    view.onSelect = { activated.append($0) }

    func key(_ code: UInt16) -> NSEvent {
      NSEvent.keyEvent(
        with: .keyDown,
        location: .zero,
        modifierFlags: [],
        timestamp: 0,
        windowNumber: 0,
        context: nil,
        characters: "",
        charactersIgnoringModifiers: "",
        isARepeat: false,
        keyCode: code
      )!
    }

    view.performKeyDownForTesting(key(125))
    #expect(view.selectedItemID == "room")
    #expect(activated.isEmpty, "arrows only highlight")
    view.performKeyDownForTesting(key(125))
    #expect(view.selectedItemID == "First")
    view.performKeyDownForTesting(key(36))
    #expect(activated == ["First"])
  }

  @Test func aRightClickReportsTheRoomAndTileRows() throws {
    _ = NSApplication.shared
    let host = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 240, height: 400),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    host.isReleasedWhenClosed = false
    let view = MosaicOutlineView(frame: NSRect(x: 0, y: 0, width: 240, height: 400))
    host.contentView = view
    view.items = [
      MosaicOutlineItem(
        id: "room",
        title: "Room",
        kind: .group,
        children: [MosaicOutlineItem(id: "tile", title: "Tile", kind: .leaf)]
      )
    ]
    view.layoutSubtreeIfNeeded()
    defer { host.orderOut(nil) }

    let list = try #require(outline(in: view))
    var reported: [String?] = []
    view.onContextMenu = { id, _ in reported.append(id) }

    func click(row: Int) -> NSEvent {
      let rect = list.rect(ofRow: row)
      let local = NSPoint(x: rect.midX, y: rect.midY)
      let windowPoint = list.convert(local, to: nil)
      return NSEvent.mouseEvent(
        with: .rightMouseDown,
        location: windowPoint,
        modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: host.windowNumber,
        context: nil,
        eventNumber: row + 1,
        clickCount: 1,
        pressure: 1
      )!
    }

    view.performContextMenuForTesting(click(row: 0))
    view.performContextMenuForTesting(click(row: 1))
    #expect(reported == ["room", "tile"])
  }

  @Test func collapsingAGroupSurvivesAReload() throws {
    _ = NSApplication.shared
    let host = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 240, height: 400),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    host.isReleasedWhenClosed = false
    let view = MosaicOutlineView(frame: NSRect(x: 0, y: 0, width: 240, height: 400))
    host.contentView = view
    view.items = items(["First", "Second"])
    view.layoutSubtreeIfNeeded()
    defer { host.orderOut(nil) }

    let list = try #require(outline(in: view))
    #expect(list.numberOfRows == 3)
    let item = try #require(list.item(atRow: 0))
    #expect(list.isItemExpanded(item))
    list.collapseItem(item)
    #expect(list.numberOfRows == 1)

    view.items = items(["First", "Third"])
    view.layoutSubtreeIfNeeded()
    #expect(list.numberOfRows == 1)
  }
}
