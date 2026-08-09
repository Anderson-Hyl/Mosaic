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
}
