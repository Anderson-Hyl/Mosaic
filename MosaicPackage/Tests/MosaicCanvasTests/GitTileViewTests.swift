import AppKit
import MosaicCore
import Testing

@testable import MosaicCanvas

@MainActor
@Suite
struct GitTileViewTests {
  @Test
  func gitOutlineDoesNotFloatGroupRows() {
    let factory = DefaultCanvasNodeContentFactory()
    let view = factory.makeContentView(
      for: CanvasNode(
        kind: .git,
        title: "Git",
        frame: CanvasRect(x: 0, y: 0, width: 480, height: 320)
      ),
      tier: .live
    )
    let outlines = descendants(of: view, as: NSOutlineView.self)
    #expect(!outlines.isEmpty)
    #expect(outlines.allSatisfy { !$0.floatsGroupRows })
  }

  @Test
  func filesOutlineDoesNotFloatGroupRows() {
    let factory = DefaultCanvasNodeContentFactory()
    let view = factory.makeContentView(
      for: CanvasNode(
        kind: .files,
        title: "Files",
        frame: CanvasRect(x: 0, y: 0, width: 480, height: 320)
      ),
      tier: .live
    )
    let outlines = descendants(of: view, as: NSOutlineView.self)
    #expect(!outlines.isEmpty)
    #expect(outlines.allSatisfy { !$0.floatsGroupRows })
  }

  private func descendants<T: NSView>(of root: NSView, as type: T.Type) -> [T] {
    var found: [T] = []
    var stack: [NSView] = [root]
    while let view = stack.popLast() {
      if let match = view as? T { found.append(match) }
      stack.append(contentsOf: view.subviews)
    }
    return found
  }
}
