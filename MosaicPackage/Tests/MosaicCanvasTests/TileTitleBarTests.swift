import AppKit
import MosaicCore
import Testing

@testable import MosaicCanvas

/// A tile's title bar is a row: one title, one shortcut, one cluster of
/// controls. Every part of it has to sit on the same line as the others.
///
/// Both rules here were broken and looked like sloppiness rather than a bug.
/// The controls were centred by Auto Layout, which aligns a view by its
/// *alignment rect* — `xmark` is the one symbol whose insets are vertically
/// asymmetric, so the close glyph drew half a point below its neighbours. And
/// each glyph was scaled into a fixed box from a different natural size (16×16
/// for the gear, 14×13 for the ✕), so the cluster came out at four weights.
@MainActor
@Suite(.serialized)
struct TileTitleBarTests {
  private func makeCanvas(nodes: [CanvasNode]) -> (NSWindow, InfiniteCanvasNSView) {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let canvas = InfiniteCanvasNSView(frame: NSRect(x: 0, y: 0, width: 1200, height: 800))
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    window.layoutIfNeeded()
    canvas.layoutSubtreeIfNeeded()
    canvas.apply(
      snapshot: CanvasSceneSnapshot(nodes: nodes, viewport: CanvasViewport(center: .zero, zoom: 1)),
      forceViewport: true
    )
    return (window, canvas)
  }

  private func firstHost(in view: NSView, id: CanvasNodeID) -> CanvasNodeHostView? {
    if let host = view as? CanvasNodeHostView, host.nodeID == id { return host }
    for child in view.subviews {
      if let found = firstHost(in: child, id: id) { return found }
    }
    return nil
  }

  private func titleBarButtons(in view: NSView) -> [TileTitleBarButton] {
    if let button = view as? TileTitleBarButton { return [button] }
    return view.subviews.flatMap(titleBarButtons(in:))
  }

  private func labels(in view: NSView, matching text: String) -> [NSTextField] {
    if let field = view as? NSTextField, field.stringValue == text { return [field] }
    return view.subviews.flatMap { labels(in: $0, matching: text) }
  }

  private func streamNode() -> CanvasNode {
    var node = CanvasNode(
      kind: .windowStream,
      title: "Fork",
      frame: CanvasRect(x: -300, y: -200, width: 600, height: 400),
      content: WindowStreamBinding(
        bundleIdentifier: "com.danpristupov.fork",
        applicationName: "Fork",
        windowTitle: "Mosaic"
      ).contentValue
    )
    node.shortcutDigit = 2
    return node
  }

  /// Four different SF Symbols, one row: identical boxes, identical centres.
  @Test(arguments: [false, true])
  func everyTitleBarControlDrawsInTheSameBox(maximized: Bool) throws {
    let node = streamNode()
    let (window, canvas) = makeCanvas(nodes: [node])
    defer { window.orderOut(nil) }

    canvas.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        maximizedNodeID: maximized ? node.id : nil
      ),
      forceViewport: true
    )
    canvas.layoutSubtreeIfNeeded()

    // Scoped to the tile itself: the fullscreen header and the canvas chrome
    // use the same control, and they are laid out on their own terms.
    let host = try #require(firstHost(in: canvas, id: node.id))
    let tile = try #require(host.contentView)
    let buttons = titleBarButtons(in: tile).filter { !$0.isHidden }
    #expect(buttons.count == 4, "a bound window tile shows focus, settings, maximize and close")

    let glyphs = try buttons.map { button -> NSRect in
      let imageView = try #require(button.subviews.first as? NSImageView)
      // In the button's own space, so the comparison is about the glyph inside
      // the control rather than about where the control sits in the row.
      return imageView.frame
    }
    let reference = try #require(glyphs.first)
    for (button, glyph) in zip(buttons, glyphs) {
      let label = button.accessibilityLabel() ?? "?"
      #expect(
        glyph.size == reference.size,
        "\(label) draws a \(glyph.size) glyph where the others draw \(reference.size)"
      )
      #expect(
        abs(glyph.midY - reference.midY) < 0.01,
        "\(label) sits at \(glyph.midY) while the others sit at \(reference.midY)"
      )
      #expect(
        abs(glyph.midX - reference.midX) < 0.01,
        "\(label) is off-centre horizontally in its own button"
      )
    }
  }

  /// The ⌘-digit badge is text beside text, so it belongs on the title's
  /// baseline. Centring the two frames floats the smaller one above the line.
  @Test func theShortcutBadgeSitsOnTheTitlesBaseline() throws {
    let node = streamNode()
    let (window, canvas) = makeCanvas(nodes: [node])
    defer { window.orderOut(nil) }
    canvas.layoutSubtreeIfNeeded()

    let title = try #require(labels(in: canvas, matching: "Fork").first)
    let badge = try #require(labels(in: canvas, matching: "⌘2").first)
    #expect(
      title.font?.pointSize != badge.font?.pointSize,
      "the two differ in size, or this proves nothing"
    )

    let titleBaseline = title.frame.minY + title.firstBaselineOffsetFromTop
    let badgeBaseline = badge.frame.minY + badge.firstBaselineOffsetFromTop
    #expect(
      abs(titleBaseline - badgeBaseline) < 0.01,
      "badge baseline \(badgeBaseline) against title baseline \(titleBaseline)"
    )
  }
}

/// The floating canvas chrome belongs to the canvas, so nothing of it may sit
/// over a presentation that has taken the whole window.
@MainActor
@Suite(.serialized)
struct MaximizeChromeTests {
  @Test(arguments: [false, true])
  func maximizingHidesTheCanvasChromeAndMinimap(region: Bool) {
    _ = NSApplication.shared
    let workspace = CanvasWorkspaceRegion(
      id: UUID(),
      name: "Project",
      frame: CanvasRect(x: -400, y: -300, width: 800, height: 600)
    )
    let node = CanvasNode(
      kind: .note,
      title: "A",
      frame: CanvasRect(x: -80, y: -60, width: 160, height: 120)
    )
    let view = CanvasWorkspaceNSView(frame: NSRect(x: 0, y: 0, width: 900, height: 700))
    view.layoutSubtreeIfNeeded()

    let canvasOnly = CanvasSceneSnapshot(
      workspaces: [workspace],
      nodes: [node],
      viewport: CanvasViewport(center: .zero, zoom: 1)
    )
    view.apply(snapshot: canvasOnly, forceViewport: true)
    #expect(!view.minimapView.isHidden, "the minimap belongs on the canvas")
    #expect(!view.chromeView.isHidden)

    let presented = CanvasSceneSnapshot(
      workspaces: [workspace],
      nodes: [node],
      viewport: CanvasViewport(center: .zero, zoom: 1),
      maximizedNodeID: region ? nil : node.id,
      maximizedRegionID: region ? workspace.id : nil
    )
    view.apply(snapshot: presented, forceViewport: true)
    #expect(
      view.minimapView.isHidden,
      "a presentation fills the window; the minimap has no place on it"
    )
    #expect(view.chromeView.isHidden)

    view.apply(snapshot: canvasOnly, forceViewport: true)
    #expect(!view.minimapView.isHidden, "leaving fullscreen gives the canvas its chrome back")
  }
}
