import AppKit
import MosaicCore

@MainActor
final class CanvasNodeHostView: NSView {
  private(set) var nodeID: CanvasNodeID
  private(set) var tier: NodeRenderTier
  private(set) var contentView: NSView?
  private let scaleView = FlippedView(frame: .zero)
  private let contentFactory: CanvasNodeContentFactory
  private var worldSize: CGSize = .zero
  private var zoom: Double = 1
  private var isHovered = false
  var isDeparting = false
  var prefersImmediateRemoval: Bool {
    contentView is GitNodeView || contentView is FilesNodeView
  }

  func prepareForRemoval() {
    (contentView as? GitNodeView)?.detachOutline()
    (contentView as? FilesNodeView)?.detachOutline()
  }

  init(node: CanvasNode, tier: NodeRenderTier, contentFactory: CanvasNodeContentFactory) {
    self.nodeID = node.id
    self.tier = tier
    self.contentFactory = contentFactory
    super.init(frame: .zero)
    wantsLayer = true
    layer?.masksToBounds = false
    scaleView.translatesAutoresizingMaskIntoConstraints = true
    scaleView.autoresizingMask = []
    scaleView.wantsLayer = true
    addSubview(scaleView)
    // Host-level hover: content views often return nil from hitTest so the
    // canvas owns the click, but stickies still need hover for their swatches.
    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )
    update(node: node, tier: tier, isSelected: false, zoom: 1)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool { true }

  override func hitTest(_ point: NSPoint) -> NSView? {
    if isDeparting { return nil }
    return super.hitTest(point)
  }

  var terminalText: String? { (contentView as? TerminalNodeView)?.terminalText }

  func update(node: CanvasNode, tier: NodeRenderTier, isSelected: Bool, zoom: Double) {
    nodeID = node.id
    self.tier = tier
    self.zoom = zoom
    worldSize = CGSize(width: node.frame.width, height: node.frame.height)

    // Content views handle tier changes internally (a note swaps its own label
    // for a text view, a terminal attaches or detaches its session), so the view
    // is kept across tier changes. Rebuilding it here made terminals blink and
    // cost notes their keyboard focus.
    if contentView == nil {
      let view = contentFactory.makeContentView(for: node, tier: tier)
      view.translatesAutoresizingMaskIntoConstraints = true
      view.autoresizingMask = []
      view.wantsLayer = true
      scaleView.addSubview(view)
      contentView = view
    }

    // Size first, then fill: content that lays itself out from its own bounds
    // (the terminal picks its rows and columns that way) must never see a
    // placeholder size first, or it appears at the wrong size for a frame.
    layoutContent()
    if let contentView {
      contentView.layoutSubtreeIfNeeded()
      contentFactory.updateContentView(contentView, node: node, tier: tier)
    }

    layer?.shadowOpacity = isSelected ? 0.22 : 0.08
    layer?.shadowRadius = isSelected ? 10 : 4
    layer?.shadowOffset = CGSize(width: 0, height: -1)
    layer?.shadowColor = NSColor.black.cgColor
    pushHoverToContent()
  }

  override func mouseEntered(with event: NSEvent) {
    isHovered = true
    pushHoverToContent()
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    pushHoverToContent()
  }

  private func pushHoverToContent() {
    (contentView as? StickyNodeView)?.setHovered(isHovered)
  }

  override func layout() {
    super.layout()
    layoutContent()
  }

  /// Content follows the host's size the moment it changes, not at the next
  /// layout pass. The canvas sets `update(node:…)` and `frame` in that order,
  /// so on the way into fullscreen the update would otherwise size the content
  /// against the tile's *old* on-screen box — the tile drawn small in a
  /// window-sized host, with its buttons hit-testing where they are no longer
  /// drawn.
  override func setFrameSize(_ newSize: NSSize) {
    super.setFrameSize(newSize)
    layoutContent()
  }

  /// Content is authored in world units and shown at canvas zoom without reflow.
  ///
  /// The scale must live in AppKit geometry — `frame` (on-screen size) vs
  /// `bounds` (world size) — not in a `CATransform3D`. Layer transforms paint
  /// scaled pixels but leave `convert(_:from:)` and text selection in world
  /// space, so a drag that starts on a glyph several lines up lands the
  /// highlight lower on the canvas.
  ///
  /// It cannot live on the content view itself: Auto Layout solves a view's
  /// constraints against its `frame` and writes the results into its `bounds`,
  /// so a scaled content view puts every edge-anchored subview at `1 / zoom` of
  /// where it belongs. `scaleView` carries the scale and lays out its one
  /// subview by hand; content always sees `frame == bounds`.
  private func layoutContent() {
    guard let contentView, worldSize.width > 0, worldSize.height > 0 else { return }
    let viewSize = bounds.size
    guard viewSize.width > 0, viewSize.height > 0 else { return }

    scaleView.frame = CGRect(origin: .zero, size: viewSize)
    scaleView.bounds = CGRect(origin: .zero, size: worldSize)
    contentView.frame = CGRect(origin: .zero, size: scaleView.bounds.size)

    let backing = window?.backingScaleFactor ?? 2
    contentView.layer?.contentsScale = backing * max(1, zoom)
  }

  /// Forward right-clicks to the canvas so context menus work over tiles too.
  /// AppKit does not bubble mouse events to the superview automatically.
  override func rightMouseDown(with event: NSEvent) {
    if let canvas = enclosingCanvas {
      canvas.rightMouseDown(with: event)
    } else {
      super.rightMouseDown(with: event)
    }
  }

  private var enclosingCanvas: InfiniteCanvasNSView? {
    var view: NSView? = superview
    while let current = view {
      if let canvas = current as? InfiniteCanvasNSView {
        return canvas
      }
      view = current.superview
    }
    return nil
  }
}

@MainActor
private final class FlippedView: NSView {
  override var isFlipped: Bool { true }
}
