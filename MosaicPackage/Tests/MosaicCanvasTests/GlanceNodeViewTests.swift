import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicCanvas

@MainActor
@Suite
struct GlanceNodeViewTests {
  @Test func waitingCardsExposeTheWaitingValue() {
    let node = CanvasNode(
      title: "Build",
      frame: CanvasRect(x: 0, y: 0, width: 240, height: 160)
    )
    let attention = TileAttentionStore()
    attention.bell(for: node.id)
    let view = GlanceNodeView(frame: NSRect(x: 0, y: 0, width: 200, height: 140))
    view.apply(node: node, theme: .standard, attention: attention)
    #expect(view.accessibilityLabel() == "Build")
    #expect(view.accessibilityRole() == .button)
    let value = view.accessibilityValue() as? String
    #expect(value?.hasPrefix("waiting") == true)
  }

  @Test func anIconAppearsAfterTheCardGetsARealSize() {
    let node = CanvasNode(
      kind: .terminal,
      title: "Repo shell",
      frame: CanvasRect(x: 0, y: 0, width: 240, height: 160)
    )
    let view = GlanceNodeView(frame: .zero)
    view.apply(node: node, theme: .standard, attention: nil)
    view.setFrameSize(NSSize(width: 200, height: 140))
    view.layoutSubtreeIfNeeded()
    #expect(!view.isIconHiddenForTesting)
  }

  @Test func emptyTitlesFallBackToTheKindName() {
    let node = CanvasNode(
      kind: .terminal,
      title: "",
      frame: CanvasRect(x: 0, y: 0, width: 240, height: 160)
    )
    let view = GlanceNodeView(frame: NSRect(x: 0, y: 0, width: 200, height: 140))
    view.apply(node: node, theme: .standard, attention: nil)
    #expect(view.accessibilityLabel() == "Terminal")
  }
}
