import AppKit
import MosaicCore

@MainActor
final class CanvasNodeHostView: NSView {
  private(set) var nodeID: CanvasNodeID
  private(set) var tier: NodeRenderTier
  private var contentView: NSView?
  private let contentFactory: CanvasNodeContentFactory
  private var worldSize: CGSize = .zero
  private var zoom: Double = 1

  init(node: CanvasNode, tier: NodeRenderTier, contentFactory: CanvasNodeContentFactory) {
    self.nodeID = node.id
    self.tier = tier
    self.contentFactory = contentFactory
    super.init(frame: .zero)
    wantsLayer = true
    layer?.masksToBounds = false
    update(node: node, tier: tier, isSelected: false, zoom: 1)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool { true }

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
      // Laid out manually: frame/bounds carry the canvas zoom (see layoutContent).
      view.translatesAutoresizingMaskIntoConstraints = true
      view.autoresizingMask = []
      view.wantsLayer = true
      addSubview(view)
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
  /// highlight lower on the canvas. Maximize sets `zoom = 1` and never hits
  /// that path; frame/bounds scaling matches that 1:1 case for every zoom.
  private func layoutContent() {
    guard let contentView, worldSize.width > 0, worldSize.height > 0 else { return }
    let viewSize = bounds.size
    guard viewSize.width > 0, viewSize.height > 0 else { return }

    contentView.layer?.transform = CATransform3DIdentity
    contentView.frame = CGRect(origin: .zero, size: viewSize)
    contentView.bounds = CGRect(origin: .zero, size: worldSize)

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
