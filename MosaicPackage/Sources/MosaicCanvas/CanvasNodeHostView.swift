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
      // Laid out manually, not by constraints: the content is sized in *world*
      // units and scaled by the layer transform below.
      view.translatesAutoresizingMaskIntoConstraints = true
      view.autoresizingMask = []
      view.wantsLayer = true
      view.layer?.anchorPoint = CGPoint(x: 0, y: 0)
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

  /// Content lives at world size and is scaled into place, so text renders at
  /// its true point size and *zooms* rather than reflowing into a smaller box.
  private func layoutContent() {
    guard let contentView, worldSize.width > 0, worldSize.height > 0 else { return }
    contentView.frame = CGRect(origin: .zero, size: worldSize)
    contentView.layer?.anchorPoint = CGPoint(x: 0, y: 0)
    contentView.layer?.position = .zero
    contentView.layer?.transform = CATransform3DMakeScale(zoom, zoom, 1)
    // Keep raster output crisp when zoomed in.
    let backing = window?.backingScaleFactor ?? 2
    contentView.layer?.contentsScale = backing * max(1, zoom)
  }

  /// AppKit hit-testing walks view *frames* and knows nothing of the layer
  /// transform that scales the content — the content is laid out in world
  /// units and drawn at `zoom`. Without this mapping, every rect the content
  /// reasons about (title strip, buttons, carve-outs) is misaligned whenever
  /// the canvas is not at zoom 1, which made tile buttons dead on a zoomed
  /// canvas while working fullscreen.
  override func hitTest(_ point: NSPoint) -> NSView? {
    guard let contentView, zoom > 0 else { return super.hitTest(point) }
    let local = convert(point, from: superview)
    guard bounds.contains(local) else { return nil }
    let scaled = NSPoint(x: local.x / zoom, y: local.y / zoom)
    // Content that declines the point (a title strip, a resize corner) still
    // resolves to this host, so the event bubbles to the canvas as before.
    return contentView.hitTest(scaled) ?? self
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
