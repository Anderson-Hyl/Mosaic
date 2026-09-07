import AppKit
import MosaicComponents
import MosaicCore

@MainActor
final class CanvasNodeHostView: NSView {
  private(set) var nodeID: CanvasNodeID
  private(set) var tier: NodeRenderTier
  private(set) var contentView: NSView?
  private let scaleView = FlippedView(frame: .zero)
  private let glanceView = GlanceNodeView(frame: .zero)
  private let haloChrome = CALayer()
  private let workspacePortLayer = CAShapeLayer()
  private let workspacePortHaloLayer = CAShapeLayer()
  private let workspacePortRingLayer = CAShapeLayer()
  private let contentFactory: CanvasNodeContentFactory
  private var worldSize: CGSize = .zero
  private var zoom: Double = 1
  private var theme = MosaicTheme.standard
  private var isHovered = false
  private var isOverviewing = false
  private var cameraScalesContent = false
  private var isSettingCameraFrame = false
  private var appliedNode: CanvasNode?
  private var appliedIsSelected = false
  private var appliedInWindow = false
  private var workspacePortEdge: PortEdge?
  private var workspacePortAccent: WorkspaceAccent = .standard
  private var workspacePortWaiting = false
  private var workspacePortDirectoryLagging = false
  private var workspacePortLamp: WorkspacePortLampKind = .idle
  var isDeparting = false
  var prefersImmediateRemoval: Bool {
    contentView is GitNodeView || contentView is FilesNodeView
  }

  var focusHaloLayer: CALayer? {
    haloChrome.isHidden ? nil : haloChrome
  }

  func prepareForRemoval() {
    (contentView as? GitNodeView)?.detachOutline()
    (contentView as? FilesNodeView)?.detachOutline()
  }

  init(node: CanvasNode, tier: NodeRenderTier, contentFactory: CanvasNodeContentFactory, deferContent: Bool = false) {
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
    glanceView.translatesAutoresizingMaskIntoConstraints = true
    glanceView.autoresizingMask = []
    glanceView.isHidden = true
    haloChrome.name = MosaicSelectionChrome.haloLayerName
    haloChrome.masksToBounds = false
    haloChrome.isHidden = true
    layer?.insertSublayer(haloChrome, at: 0)
    workspacePortLayer.name = "mosaic.workspacePort"
    workspacePortHaloLayer.name = "mosaic.workspacePort.halo"
    workspacePortRingLayer.name = "mosaic.workspacePort.ring"
    for portLayer in [workspacePortHaloLayer, workspacePortLayer, workspacePortRingLayer] {
      portLayer.fillColor = nil
      portLayer.strokeColor = nil
      portLayer.masksToBounds = false
      layer?.addSublayer(portLayer)
    }
    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )
    update(node: node, tier: tier, isSelected: false, zoom: 1, deferContent: deferContent)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool { true }

  override func hitTest(_ point: NSPoint) -> NSView? {
    if isDeparting { return nil }
    if let edge = workspacePortEdge, bounds.width > 0, bounds.height > 0 {
      let local = convert(point, from: superview)
      let center = workspacePortLocalCenter(edge: edge)
      if hypot(local.x - center.x, local.y - center.y) <= 12 {
        return nil
      }
    }
    return super.hitTest(point)
  }

  func isTitleBar(atCanvasPoint point: CGPoint, from canvas: NSView) -> Bool {
    let local = convert(point, from: canvas)
    guard bounds.contains(local) else { return false }
    let size = scaleView.frame.size
    guard size.width > 0, size.height > 0 else { return false }
    let worldY = local.y / size.height * scaleView.bounds.height
    return worldY >= 0 && worldY < TileChrome.titleBarHeight(theme: theme)
  }

  var terminalText: String? { (contentView as? TerminalNodeView)?.terminalText }
  var needsContentMaterialization: Bool {
    contentView == nil && tier != .thumbnail && !isOverviewing
  }

  func update(
    node: CanvasNode,
    tier: NodeRenderTier,
    isSelected: Bool,
    zoom: Double,
    theme: MosaicTheme = .standard,
    isOverviewing: Bool = false,
    attention: TileAttentionStore? = nil,
    deferContent: Bool = false
  ) {
    // Skip until the host has been updated in a window — first responder
    // restore only works after addSubview.
    if contentView != nil,
      appliedInWindow,
      appliedNode == node,
      self.tier == tier,
      appliedIsSelected == isSelected,
      self.zoom == zoom,
      self.theme == theme,
      self.isOverviewing == isOverviewing
    {
      return
    }
    appliedNode = node
    appliedIsSelected = isSelected
    appliedInWindow = window != nil
    nodeID = node.id
    self.tier = tier
    self.zoom = zoom
    self.theme = theme
    self.isOverviewing = isOverviewing
    worldSize = CGSize(width: node.frame.width, height: node.frame.height)
    cameraScalesContent = false
    let lightweight = isOverviewing || (contentView == nil && (tier == .thumbnail || (deferContent && tier != .live)))
    scaleView.isHidden = lightweight
    if lightweight {
      if glanceView.superview !== self {
        addSubview(glanceView)
      }
      glanceView.isHidden = false
      layoutGlance()
      glanceView.apply(node: node, theme: theme, attention: attention)
    } else if glanceView.superview != nil {
      glanceView.isHidden = true
      glanceView.removeFromSuperview()
    }

    // Content views handle tier changes internally (a note swaps its own label
    // for a text view, a terminal attaches or detaches its session), so the view
    // is kept across tier changes. Rebuilding it here made terminals blink and
    // cost notes their keyboard focus.
    if contentView == nil, !lightweight {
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
    if !lightweight { layoutContent() }
    if let contentView, !lightweight {
      contentView.layoutSubtreeIfNeeded()
      let contentTier = isOverviewing ? NodeRenderTier.thumbnail : tier
      contentFactory.updateContentView(contentView, node: node, tier: contentTier)
    }

    let lifted = isSelected || tier == .live
    if let layer {
      if lifted {
        theme.paintShadow(theme.shadowSmall, on: layer)
      } else {
        layer.shadowColor = NSColor.black.cgColor
        layer.shadowOpacity = 0.08
        layer.shadowRadius = 4
        layer.shadowOffset = CGSize(width: 0, height: -1)
      }
    }
    applyFocusHalo()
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
    if cameraScalesContent {
      scaleContent()
    } else {
      layoutContent()
    }
    layoutGlance()
    applyFocusHalo()
    applyWorkspacePort()
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyFocusHalo()
  }

  /// The camera's per-frame resize. Rewriting scaleView geometry every frame
  /// re-runs the content's Auto Layout, whose screen-pixel rounding lands text
  /// on a slightly different world frame each tick — every label re-measures
  /// and re-rasterizes per frame, which reads as flickering text while zooming.
  /// So a camera resize keeps the settled geometry and only scales the layer;
  /// the next `update(node:…)` (viewport settle, at the latest) lands real
  /// geometry again.
  func setCameraFrame(_ rect: CGRect) {
    isSettingCameraFrame = true
    frame = rect
    isSettingCameraFrame = false
  }

  func updateWorkspacePort(
    _ edge: PortEdge?,
    accent: WorkspaceAccent = .standard,
    waiting: Bool = false,
    directoryLagging: Bool = false,
    lamp: WorkspacePortLampKind? = nil
  ) {
    workspacePortEdge = edge
    workspacePortAccent = accent
    workspacePortWaiting = waiting
    workspacePortDirectoryLagging = directoryLagging
    if let lamp {
      workspacePortLamp = lamp
    } else if waiting {
      workspacePortLamp = .waiting
    } else if directoryLagging {
      workspacePortLamp = .lagging
    } else {
      workspacePortLamp = .idle
    }
    applyWorkspacePort()
  }

  var workspacePortEdgeForHitTest: PortEdge? { workspacePortEdge }

  func workspacePortCenterInCanvas(_ canvas: NSView) -> CGPoint? {
    guard let edge = workspacePortEdge, bounds.width > 0, bounds.height > 0 else { return nil }
    let local = workspacePortLocalCenter(edge: edge)
    return canvas.convert(local, from: self)
  }

  /// Content follows the host's size the moment it changes, not at the next
  /// layout pass. The canvas sets `update(node:…)` and `frame` in that order,
  /// so on the way into fullscreen the update would otherwise size the content
  /// against the tile's *old* on-screen box.
  override func setFrameSize(_ newSize: NSSize) {
    super.setFrameSize(newSize)
    cameraScalesContent = isSettingCameraFrame && hasSettledContentGeometry
    if cameraScalesContent {
      scaleContent()
    } else {
      layoutContent()
    }
    layoutGlance()
    applyFocusHalo()
    applyWorkspacePort()
  }

  private var hasSettledContentGeometry: Bool {
    contentView != nil
      && worldSize.width > 0 && worldSize.height > 0
      && scaleView.frame.width > 0 && scaleView.frame.height > 0
  }

  /// Content is authored in world units and shown at canvas zoom without reflow.
  /// `scaleView.frame` is the on-screen box and `scaleView.bounds` is the world
  /// box. Both must be written every layout: setting `frame` can reset `bounds`
  /// to match, and skipping a "same" bounds write lets Auto Layout solve chrome
  /// against the screen size so title-bar buttons swim while zooming. The layer
  /// scale is written explicitly because an equal-geometry write would leave a
  /// stale camera transform in place.
  private func layoutContent() {
    guard let contentView, worldSize.width > 0, worldSize.height > 0 else { return }
    let viewSize = bounds.size
    guard viewSize.width > 0, viewSize.height > 0 else { return }

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    scaleView.frame = CGRect(origin: .zero, size: viewSize)
    scaleView.bounds = CGRect(origin: .zero, size: worldSize)
    scaleView.layer?.setAffineTransform(
      CGAffineTransform(
        scaleX: viewSize.width / worldSize.width,
        y: viewSize.height / worldSize.height
      )
    )
    contentView.frame = CGRect(origin: .zero, size: scaleView.bounds.size)

    let backing = window?.backingScaleFactor ?? 2
    contentView.layer?.contentsScale = backing * max(1, zoom)
    CATransaction.commit()
  }

  private func layoutGlance() {
    guard glanceView.superview === self else { return }
    glanceView.frame = bounds
  }

  var isShowingGlanceForTesting: Bool {
    glanceView.superview === self && !glanceView.isHidden
  }

  /// The gesture-time half of `layoutContent`: same on-screen box, but carried
  /// entirely by the layer so no view below the host is touched. The layer's
  /// bounds stay the world box, so the absolute scale is view size over world.
  private func scaleContent() {
    guard worldSize.width > 0, worldSize.height > 0 else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    scaleView.layer?.setAffineTransform(
      CGAffineTransform(
        scaleX: bounds.width / worldSize.width,
        y: bounds.height / worldSize.height
      )
    )
    CATransaction.commit()
  }

  private func applyFocusHalo() {
    if haloChrome.superlayer != layer {
      layer?.insertSublayer(haloChrome, at: 0)
    }
    let showing = tier == .live && !isOverviewing
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    haloChrome.isHidden = !showing
    if showing {
      let scale =
        worldSize.width > 0
        ? bounds.width / worldSize.width
        : CGFloat(zoom)
      let spread = MosaicSelectionChrome.haloSpread * scale
      haloChrome.frame = bounds.insetBy(dx: -spread, dy: -spread)
      haloChrome.cornerRadius =
        (theme.cornerRadiusMedium + MosaicSelectionChrome.haloSpread) * scale
      haloChrome.borderWidth = spread
      withEffectiveAppearance {
        haloChrome.borderColor = theme.colors.accentMuted.cgColor
      }
    }
    CATransaction.commit()
  }

  private func workspacePortLocalCenter(edge: PortEdge) -> CGPoint {
    let titleInset: CGFloat
    if worldSize.height > 0 {
      titleInset = CGFloat(ExpandedWorkspaceLayout.tileTitlePortInset)
        * (bounds.height / worldSize.height)
    } else {
      titleInset = min(bounds.height / 2, TileChrome.titleBarHeight(theme: theme) * 0.5)
    }
    switch edge {
    case .left:
      return CGPoint(x: 0, y: titleInset)
    case .right:
      return CGPoint(x: bounds.width, y: titleInset)
    case .top:
      return CGPoint(x: bounds.midX, y: 0)
    case .bottom:
      return CGPoint(x: bounds.midX, y: bounds.height)
    }
  }

  private func applyWorkspacePort() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    let portLayers = [workspacePortHaloLayer, workspacePortLayer, workspacePortRingLayer]
    guard let edge = workspacePortEdge, bounds.width > 0, bounds.height > 0 else {
      for portLayer in portLayers {
        portLayer.isHidden = true
        portLayer.path = nil
      }
      return
    }
    let scale = window?.backingScaleFactor ?? 2
    for portLayer in portLayers {
      portLayer.isHidden = false
      portLayer.frame = bounds
      portLayer.contentsScale = scale
    }
    WorkspacePortLampChrome.paint(
      lamp: workspacePortLamp,
      core: workspacePortLayer,
      halo: workspacePortHaloLayer,
      ring: workspacePortRingLayer,
      at: workspacePortLocalCenter(edge: edge),
      theme: theme,
      accent: workspacePortAccent.rgba
    )
  }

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
