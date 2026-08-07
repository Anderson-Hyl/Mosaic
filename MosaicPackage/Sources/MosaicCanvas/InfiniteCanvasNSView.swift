import AppKit
import MosaicComponents
import MosaicCore

@MainActor
public final class InfiniteCanvasNSView: NSView {
  public var callbacks = CanvasSceneCallbacks()
  public var contentFactory: CanvasNodeContentFactory = DefaultCanvasNodeContentFactory()
  public var theme: MosaicTheme = .standard {
    didSet {
      applyThemeColors()
      redrawBackground()
      syncHostViews()
    }
  }

  private var snapshot = CanvasSceneSnapshot()
  private var transform = CanvasTransform()
  private var spatialGrid = SpatialGrid(cellSize: 512)
  private var spatialIndex = SpatialGrid.Index()

  private var hostViews: [CanvasNodeID: CanvasNodeHostView] = [:]
  private var isInteracting = false
  private var spaceKeyDown = false

  private var panStartViewPoint: CGPoint?
  private var panStartViewport: CanvasViewport?

  private var dragNodeIDs: Set<CanvasNodeID> = []
  private var dragStartWorldPoint: CanvasPoint?
  private var dragStartFrames: [CanvasNodeID: CanvasRect] = [:]

  private var viewportSettleWorkItem: DispatchWorkItem?
  private let viewportSettleDelay: TimeInterval = 0.12

  private let backgroundLayer = CALayer()
  private let marqueeLayer = CAShapeLayer()

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    commonInit()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private func commonInit() {
    wantsLayer = true
    layerUsesCoreImageFilters = false

    backgroundLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
    layer?.addSublayer(backgroundLayer)

    marqueeLayer.lineWidth = 1
    marqueeLayer.lineDashPattern = [4, 3]
    marqueeLayer.isHidden = true
    layer?.addSublayer(marqueeLayer)

    allowedTouchTypes = [.indirect]
    applyThemeColors()
  }

  private func applyThemeColors() {
    layer?.backgroundColor = theme.colors.elevatedBackground.cgColor
    marqueeLayer.fillColor = theme.colors.accent.withAlphaComponent(0.12).cgColor
    marqueeLayer.strokeColor = theme.colors.accent.cgColor
    if let factory = contentFactory as? DefaultCanvasNodeContentFactory {
      factory.theme = theme
    }
  }

  public override var isFlipped: Bool { true }
  public override var acceptsFirstResponder: Bool { true }

  public override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    window?.acceptsMouseMovedEvents = true
  }

  public override func layout() {
    super.layout()
    transform.viewSize = CanvasSize(width: bounds.width, height: bounds.height)
    backgroundLayer.frame = bounds
    redrawBackground()
    syncHostViews()
  }

  public func apply(snapshot: CanvasSceneSnapshot, forceViewport: Bool = false) {
    let selectionChanged = snapshot.selection != self.snapshot.selection
    let nodesChanged = snapshot.nodes != self.snapshot.nodes
    let backgroundChanged = snapshot.backgroundStyle != self.snapshot.backgroundStyle

    self.snapshot.nodes = snapshot.nodes
    self.snapshot.selection = snapshot.selection
    self.snapshot.focusedNodeID = snapshot.focusedNodeID
    self.snapshot.backgroundStyle = snapshot.backgroundStyle

    if nodesChanged {
      rebuildSpatialIndex()
    }

    if forceViewport || !isInteracting {
      self.snapshot.viewport = snapshot.viewport
      transform.viewport = snapshot.viewport
    }

    if nodesChanged || selectionChanged || forceViewport || !isInteracting {
      syncHostViews()
      redrawBackground()
      needsDisplay = true
    } else if backgroundChanged {
      redrawBackground()
      needsDisplay = true
    }
  }

  public var currentSnapshot: CanvasSceneSnapshot {
    var current = snapshot
    current.viewport = transform.viewport
    return current
  }

  // MARK: - Input

  public override func mouseDown(with event: NSEvent) {
    window?.makeFirstResponder(self)
    let viewPoint = convert(event.locationInWindow, from: nil)
    let worldPoint = transform.worldPoint(for: viewPoint)

    if spaceKeyDown || event.modifierFlags.contains(.command) {
      beginPan(at: viewPoint)
      return
    }

    if let node = hitTestNode(at: worldPoint) {
      var selection = snapshot.selection
      if event.modifierFlags.contains(.shift) {
        if selection.contains(node.id) {
          selection.remove(node.id)
        } else {
          selection.insert(node.id)
        }
      } else if !selection.contains(node.id) {
        selection = [node.id]
      }
      updateSelection(selection)

      dragNodeIDs = snapshot.selection.contains(node.id) ? snapshot.selection : [node.id]
      dragStartWorldPoint = worldPoint
      dragStartFrames = Dictionary(
        uniqueKeysWithValues: snapshot.nodes
          .filter { dragNodeIDs.contains($0.id) }
          .map { ($0.id, $0.frame) }
      )
      isInteracting = true
      return
    }

    if !event.modifierFlags.contains(.shift) {
      updateSelection([])
    }
    beginPan(at: viewPoint)
  }

  public override func mouseDragged(with event: NSEvent) {
    let viewPoint = convert(event.locationInWindow, from: nil)

    if let panStartViewPoint, let panStartViewport {
      let delta = CGPoint(
        x: viewPoint.x - panStartViewPoint.x,
        y: viewPoint.y - panStartViewPoint.y
      )
      var next = panStartViewport
      next.center = CanvasPoint(
        x: panStartViewport.center.x - Double(delta.x) / panStartViewport.zoom,
        y: panStartViewport.center.y - Double(delta.y) / panStartViewport.zoom
      )
      applyInteractiveViewport(next)
      return
    }

    if let dragStartWorldPoint, !dragNodeIDs.isEmpty {
      let worldPoint = transform.worldPoint(for: viewPoint)
      let delta = CanvasPoint(
        x: worldPoint.x - dragStartWorldPoint.x,
        y: worldPoint.y - dragStartWorldPoint.y
      )
      snapshot.nodes = snapshot.nodes.map { node in
        guard let start = dragStartFrames[node.id] else { return node }
        var updated = node
        updated.frame = start.offset(by: delta)
        return updated
      }
      rebuildSpatialIndex()
      syncHostViews()
      return
    }
  }

  public override func mouseUp(with event: NSEvent) {
    defer {
      panStartViewPoint = nil
      panStartViewport = nil
      dragStartWorldPoint = nil
      dragStartFrames = [:]
      dragNodeIDs = []
      isInteracting = false
    }

    if !dragStartFrames.isEmpty {
      let updates = snapshot.nodes.compactMap { node -> CanvasNodeFrameUpdate? in
        guard dragStartFrames[node.id] != nil else { return nil }
        return CanvasNodeFrameUpdate(id: node.id, frame: node.frame)
      }
      if !updates.isEmpty {
        callbacks.nodesMoved(updates)
      }
      scheduleViewportSettle()
      return
    }

    if panStartViewport != nil {
      scheduleViewportSettle()
    }
  }

  public override func scrollWheel(with event: NSEvent) {
    if event.modifierFlags.contains(.option) || event.modifierFlags.contains(.command) {
      let factor = event.scrollingDeltaY > 0 ? 1.05 : (event.scrollingDeltaY < 0 ? 1 / 1.05 : 1)
      guard factor != 1 else { return }
      let anchor = convert(event.locationInWindow, from: nil)
      let next = transform.zooming(by: factor, anchorViewPoint: anchor)
      applyInteractiveViewport(next)
      scheduleViewportSettle()
      return
    }

    let delta = CGPoint(x: event.scrollingDeltaX, y: event.scrollingDeltaY)
    let next = transform.panning(byViewDelta: delta)
    applyInteractiveViewport(next)
    scheduleViewportSettle()
  }

  public override func magnify(with event: NSEvent) {
    let factor = 1 + event.magnification
    guard factor > 0 else { return }
    let anchor = convert(event.locationInWindow, from: nil)
    let next = transform.zooming(by: factor, anchorViewPoint: anchor)
    applyInteractiveViewport(next)
    if event.phase == .ended || event.phase == .cancelled {
      scheduleViewportSettle()
    } else {
      isInteracting = true
      scheduleViewportSettle()
    }
  }

  public override func keyDown(with event: NSEvent) {
    if event.keyCode == 49 {
      spaceKeyDown = true
      NSCursor.openHand.set()
      return
    }
    super.keyDown(with: event)
  }

  public override func keyUp(with event: NSEvent) {
    if event.keyCode == 49 {
      spaceKeyDown = false
      NSCursor.arrow.set()
      return
    }
    super.keyUp(with: event)
  }

  public override func resetCursorRects() {
    if spaceKeyDown {
      addCursorRect(bounds, cursor: .openHand)
    } else {
      addCursorRect(bounds, cursor: .arrow)
    }
  }

  // MARK: - Internals

  private func beginPan(at viewPoint: CGPoint) {
    isInteracting = true
    panStartViewPoint = viewPoint
    panStartViewport = transform.viewport
  }

  private func applyInteractiveViewport(_ viewport: CanvasViewport) {
    isInteracting = true
    transform.viewport = viewport.clamped()
    snapshot.viewport = transform.viewport
    redrawBackground()
    syncHostViews()
  }

  private func scheduleViewportSettle() {
    viewportSettleWorkItem?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.isInteracting = false
      self.callbacks.viewportSettled(self.transform.viewport)
    }
    viewportSettleWorkItem = work
    DispatchQueue.main.asyncAfter(deadline: .now() + viewportSettleDelay, execute: work)
  }

  private func updateSelection(_ selection: Set<CanvasNodeID>) {
    guard selection != snapshot.selection else { return }
    snapshot.selection = selection
    syncHostViews()
    callbacks.selectionChanged(selection)
  }

  private func hitTestNode(at worldPoint: CanvasPoint) -> CanvasNode? {
    let query = CanvasRect(x: worldPoint.x, y: worldPoint.y, width: 0.001, height: 0.001)
      .expanded(by: 1)
    let candidates = spatialIndex.nodeIDs(intersecting: query, grid: spatialGrid)
    return snapshot.nodes.last {
      candidates.contains($0.id) && $0.frame.contains(worldPoint)
    }
  }

  private func rebuildSpatialIndex() {
    spatialIndex = spatialGrid.index(nodes: snapshot.nodes)
  }

  private func syncHostViews() {
    transform.viewSize = CanvasSize(width: bounds.width, height: bounds.height)
    guard bounds.width > 0, bounds.height > 0 else { return }

    let visible = transform.viewport.visibleWorldRect(viewSize: transform.viewSize)
      .expanded(by: 64)
    let visibleIDs = spatialIndex.nodeIDs(intersecting: visible, grid: spatialGrid)

    for (id, host) in hostViews where !visibleIDs.contains(id) {
      host.removeFromSuperview()
      hostViews.removeValue(forKey: id)
    }

    let nodesByID = Dictionary(uniqueKeysWithValues: snapshot.nodes.map { ($0.id, $0) })

    for id in visibleIDs {
      guard let node = nodesByID[id] else { continue }
      let isSelected = snapshot.selection.contains(id)
      let isFocused = snapshot.focusedNodeID == id
      let tier = NodeRenderTierResolver.tier(
        for: node,
        viewport: transform.viewport,
        isSelected: isSelected,
        isFocused: isFocused
      )
      let viewRect = transform.viewRect(for: node.frame)

      if let host = hostViews[id] {
        host.frame = viewRect
        host.update(node: node, tier: tier, isSelected: isSelected)
      } else {
        let host = CanvasNodeHostView(node: node, tier: tier, contentFactory: contentFactory)
        host.frame = viewRect
        host.update(node: node, tier: tier, isSelected: isSelected)
        addSubview(host)
        hostViews[id] = host
      }
    }
  }

  private func redrawBackground() {
    transform.viewSize = CanvasSize(width: bounds.width, height: bounds.height)
    guard bounds.width > 0, bounds.height > 0 else {
      backgroundLayer.sublayers = nil
      return
    }

    switch snapshot.backgroundStyle {
    case .blank:
      backgroundLayer.sublayers = nil
    case .grid:
      backgroundLayer.sublayers = [makeGridShapeLayer()]
    case .dots:
      backgroundLayer.sublayers = [makeDotsShapeLayer()]
    }
  }

  private func majorGridStep(for zoom: Double) -> Double {
    switch zoom {
    case ..<0.35: 400
    case ..<0.75: 200
    case ..<1.5: 100
    default: 50
    }
  }

  private func makeGridShapeLayer() -> CALayer {
    let zoom = transform.zoom
    let majorStep = majorGridStep(for: zoom)
    let minorStep = majorStep / 4
    let visible = transform.viewport.visibleWorldRect(viewSize: transform.viewSize)
      .expanded(by: majorStep)
    let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2

    let container = CALayer()
    container.frame = bounds

    let minorPath = CGMutablePath()
    appendGridLines(
      to: minorPath,
      step: minorStep,
      visible: visible,
      majorStep: majorStep,
      majorOnly: false
    )
    let minor = CAShapeLayer()
    minor.frame = bounds
    minor.path = minorPath
    minor.fillColor = nil
    minor.strokeColor = theme.colors.gridMinor.cgColor
    minor.lineWidth = 1
    minor.contentsScale = scale
    container.addSublayer(minor)

    let majorPath = CGMutablePath()
    appendGridLines(
      to: majorPath,
      step: majorStep,
      visible: visible,
      majorStep: majorStep,
      majorOnly: true
    )
    let major = CAShapeLayer()
    major.frame = bounds
    major.path = majorPath
    major.fillColor = nil
    major.strokeColor = theme.colors.gridMajor.cgColor
    major.lineWidth = 1
    major.contentsScale = scale
    container.addSublayer(major)

    return container
  }

  private func makeDotsShapeLayer() -> CAShapeLayer {
    let zoom = transform.zoom
    let step = majorGridStep(for: zoom) / 2
    let visible = transform.viewport.visibleWorldRect(viewSize: transform.viewSize)
      .expanded(by: step)
    let radius = max(0.7, min(1.35, 0.95 * zoom))

    let path = CGMutablePath()
    let startX = (visible.minX / step).rounded(.down) * step
    let startY = (visible.minY / step).rounded(.down) * step

    var x = startX
    while x <= visible.maxX {
      var y = startY
      while y <= visible.maxY {
        let point = transform.viewPoint(for: CanvasPoint(x: x, y: y))
        path.addEllipse(in: CGRect(
          x: point.x - radius,
          y: point.y - radius,
          width: radius * 2,
          height: radius * 2
        ))
        y += step
      }
      x += step
    }

    let shape = CAShapeLayer()
    shape.frame = bounds
    shape.path = path
    shape.fillColor = theme.colors.gridDot.cgColor
    shape.strokeColor = nil
    shape.contentsScale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    return shape
  }

  private func appendGridLines(
    to path: CGMutablePath,
    step: Double,
    visible: CanvasRect,
    majorStep: Double,
    majorOnly: Bool
  ) {
    let startX = (visible.minX / step).rounded(.down) * step
    let startY = (visible.minY / step).rounded(.down) * step

    var x = startX
    while x <= visible.maxX {
      let isMajor = abs(x.truncatingRemainder(dividingBy: majorStep)) < 0.001
        || abs(abs(x.truncatingRemainder(dividingBy: majorStep)) - majorStep) < 0.001
      if majorOnly == isMajor {
        let a = transform.viewPoint(for: CanvasPoint(x: x, y: visible.minY))
        let b = transform.viewPoint(for: CanvasPoint(x: x, y: visible.maxY))
        path.move(to: a)
        path.addLine(to: b)
      }
      x += step
    }

    var y = startY
    while y <= visible.maxY {
      let isMajor = abs(y.truncatingRemainder(dividingBy: majorStep)) < 0.001
        || abs(abs(y.truncatingRemainder(dividingBy: majorStep)) - majorStep) < 0.001
      if majorOnly == isMajor {
        let a = transform.viewPoint(for: CanvasPoint(x: visible.minX, y: y))
        let b = transform.viewPoint(for: CanvasPoint(x: visible.maxX, y: y))
        path.move(to: a)
        path.addLine(to: b)
      }
      y += step
    }
  }
}
