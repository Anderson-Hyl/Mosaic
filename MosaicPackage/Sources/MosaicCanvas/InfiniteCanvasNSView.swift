import AppKit
import MosaicComponents
import MosaicCore
import os

private let canvasMenuLogger = Logger(
  subsystem: "com.stareraadaspace.mosaic",
  category: "ContextMenu"
)

@MainActor
public final class InfiniteCanvasNSView: NSView {
  public var callbacks = CanvasSceneCallbacks()
  public var contentFactory: CanvasNodeContentFactory = DefaultCanvasNodeContentFactory() {
    didSet { configureFactory() }
  }

  /// The session store backing terminal tiles, if the factory provides one.
  public var terminalSessions: TerminalSessionStore {
    (contentFactory as? DefaultCanvasNodeContentFactory)?.terminalSessions
      ?? TerminalSessionStore()
  }
  public var theme: MosaicTheme = .standard {
    didSet {
      applyThemeColors()
      redrawBackground()
      redrawRegions()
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

  /// A control-click can arrive via both `menu(for:)` and `mouseDown`
  /// depending on how the window routes it; present once per event.
  private var lastContextMenuEvent: (timestamp: TimeInterval, number: Int)?

  /// Set on mouse-down over a tile, resolved on mouse-up: a click activates the
  /// tile, a drag moves it.
  private var pendingActivationNodeID: CanvasNodeID?
  private var mouseDownViewPoint: CGPoint?
  /// Movement beyond this counts as a drag rather than a click.
  private let dragActivationSlop: CGFloat = 3

  /// Region under the tiles being dragged, highlighted as a drop target.
  private var dropTargetRegionID: UUID?

  private var resizeNodeID: CanvasNodeID?
  private var resizeStartFrame: CanvasRect?
  private var resizeStartWorldPoint: CanvasPoint?
  /// Bottom-right grab area, in world units so it scales with the tile.
  private let resizeHandleSize: Double = 16
  private let minimumNodeSize = CanvasSize(width: 120, height: 80)

  /// The tile whose resize handle contains `worldPoint`, topmost first.
  private func hitTestResizeHandle(at worldPoint: CanvasPoint) -> CanvasNode? {
    snapshot.nodes.last { node in
      let handle = CanvasRect(
        x: node.frame.maxX - resizeHandleSize,
        y: node.frame.maxY - resizeHandleSize,
        width: resizeHandleSize,
        height: resizeHandleSize
      )
      return handle.contains(worldPoint)
    }
  }

  private let backgroundLayer = CALayer()
  /// Workspace regions live between the background and the tiles.
  private let regionLayer = CALayer()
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
    regionLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
    layer?.addSublayer(regionLayer)

    marqueeLayer.lineWidth = 1
    marqueeLayer.lineDashPattern = [4, 3]
    marqueeLayer.isHidden = true
    layer?.addSublayer(marqueeLayer)

    allowedTouchTypes = [.indirect]
    applyThemeColors()
  }

  private func applyThemeColors() {
    withEffectiveAppearance {
      layer?.backgroundColor = theme.colors.canvasBackground.cgColor
      marqueeLayer.fillColor = theme.colors.accentMuted.cgColor
      marqueeLayer.strokeColor = theme.colors.accent.cgColor
    }
    configureFactory()
  }

  private func configureFactory() {
    guard let factory = contentFactory as? DefaultCanvasNodeContentFactory else { return }
    factory.theme = theme
    factory.selection = snapshot.selection
    factory.onNoteContentChange = { [weak self] id, content in
      guard let self else { return }
      // Keep the local snapshot in step so a later re-render doesn't resurrect
      // stale text under the caret.
      if let index = self.snapshot.nodes.firstIndex(where: { $0.id == id }) {
        self.snapshot.nodes[index].content = content
      }
      self.callbacks.nodeContentChanged(id, content)
    }
    factory.onNoteEndEditing = { [weak self] _ in
      self?.endEditing()
    }
    // A terminal opens in the folder of whichever region it sits inside; a free
    // tile gets no folder and falls back to the store's default.
    factory.workingDirectoryForNode = { [weak self] id in
      guard let self,
        let node = self.snapshot.nodes.first(where: { $0.id == id })
      else { return nil }
      return self.snapshot.workspaces.region(containing: node.frame)?.directoryPath
    }
  }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    // Layer colours are resolved snapshots; rebuild them for the new appearance.
    applyThemeColors()
    redrawBackground()
    redrawRegions()
    syncHostViews()
  }

  public override var isFlipped: Bool { true }
  public override var acceptsFirstResponder: Bool { true }

  /// Canvas interactions start on the activating click — no dead first click
  /// when the window isn't key yet.
  public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  public override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    window?.acceptsMouseMovedEvents = true
  }

  public override func layout() {
    super.layout()
    transform.viewSize = CanvasSize(width: bounds.width, height: bounds.height)
    backgroundLayer.frame = bounds
    redrawBackground()
    redrawRegions()
    syncHostViews()
  }

  public func apply(snapshot: CanvasSceneSnapshot, forceViewport: Bool = false) {
    let selectionChanged = snapshot.selection != self.snapshot.selection
    let nodesChanged = snapshot.nodes != self.snapshot.nodes
    let backgroundChanged = snapshot.backgroundStyle != self.snapshot.backgroundStyle
    let regionsChanged = snapshot.workspaces != self.snapshot.workspaces

    self.snapshot.nodes = snapshot.nodes
    self.snapshot.workspaces = snapshot.workspaces
    self.snapshot.selection = snapshot.selection
    self.snapshot.focusedNodeID = snapshot.focusedNodeID
    self.snapshot.backgroundStyle = snapshot.backgroundStyle

    if nodesChanged {
      rebuildSpatialIndex()
    }
    if regionsChanged {
      // Membership is geometric, so moving a region can change which folder a
      // terminal would open in.
      configureFactory()
    }

    if forceViewport || !isInteracting {
      self.snapshot.viewport = snapshot.viewport
      transform.viewport = snapshot.viewport
    }

    if nodesChanged || selectionChanged || regionsChanged || forceViewport || !isInteracting {
      syncHostViews()
      redrawBackground()
      redrawRegions()
      needsDisplay = true
    } else if backgroundChanged {
      redrawBackground()
      redrawRegions()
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
    if event.modifierFlags.contains(.control) {
      // macOS convention: control-click is the context-menu gesture.
      presentContextMenu(for: event)
      return
    }

    window?.makeFirstResponder(self)
    let viewPoint = convert(event.locationInWindow, from: nil)
    let worldPoint = transform.worldPoint(for: viewPoint)

    if spaceKeyDown || event.modifierFlags.contains(.command) {
      beginPan(at: viewPoint)
      return
    }

    // Resize wins over move: the handle sits inside the tile's own bounds.
    if let node = hitTestResizeHandle(at: worldPoint) {
      resizeNodeID = node.id
      resizeStartFrame = node.frame
      resizeStartWorldPoint = worldPoint
      isInteracting = true
      return
    }

    if let node = hitTestNode(at: worldPoint) {
      if snapshot.focusedNodeID != nil, snapshot.focusedNodeID != node.id {
        endEditing()
      }
      // A click activates the tile, but only once we know it was a click and not
      // the start of a drag — decided in `mouseUp`, so dragging never puts a
      // caret in a note or steals the keyboard into a shell.
      pendingActivationNodeID = node.id
      mouseDownViewPoint = viewPoint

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

      // Bring the tile to the front so it is not left under its neighbours.
      raiseToFront(node.id)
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

    if snapshot.focusedNodeID != nil {
      endEditing()
    }
    if !event.modifierFlags.contains(.shift) {
      updateSelection([])
    }
    beginPan(at: viewPoint)
  }

  // MARK: - Editing

  public func beginEditing(_ id: CanvasNodeID) {
    guard snapshot.focusedNodeID != id else { return }
    snapshot.focusedNodeID = id
    snapshot.selection = [id]
    syncHostViews()
    if let host = hostViews[id], let factory = contentFactory as? DefaultCanvasNodeContentFactory,
      let content = host.subviews.first
    {
      factory.beginEditing(content)
    }
    callbacks.selectionChanged(snapshot.selection)
    callbacks.focusChanged(id)
  }

  public func endEditing() {
    guard snapshot.focusedNodeID != nil else { return }
    snapshot.focusedNodeID = nil
    window?.makeFirstResponder(self)
    syncHostViews()
    callbacks.focusChanged(nil)
  }

  public override func mouseDragged(with event: NSEvent) {
    let viewPoint = convert(event.locationInWindow, from: nil)

    if let resizeNodeID, let resizeStartFrame, let resizeStartWorldPoint {
      let worldPoint = transform.worldPoint(for: viewPoint)
      // Bottom-right handle: the origin stays put, only the size follows.
      let size = CanvasSize(
        width: max(
          minimumNodeSize.width,
          resizeStartFrame.width + (worldPoint.x - resizeStartWorldPoint.x)
        ),
        height: max(
          minimumNodeSize.height,
          resizeStartFrame.height + (worldPoint.y - resizeStartWorldPoint.y)
        )
      )
      let resized = CanvasRect(origin: resizeStartFrame.origin, size: size)
      snapshot.nodes = snapshot.nodes.map { node in
        guard node.id == resizeNodeID else { return node }
        var updated = node
        updated.frame = resized
        return updated
      }
      rebuildSpatialIndex()
      syncHostViews()
      return
    }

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
      updateDropTarget()
      syncHostViews()
      return
    }
  }

  /// Highlights the region the dragged tiles would land in.
  private func updateDropTarget() {
    let dragged = snapshot.nodes.filter { dragNodeIDs.contains($0.id) }
    let target = dragged.compactMap { snapshot.workspaces.region(containing: $0.frame)?.id }.last
    guard target != dropTargetRegionID else { return }
    dropTargetRegionID = target
    redrawRegions()
  }

  /// On release, a tile that landed in a laid-out region takes a slot.
  private func snapDroppedTilesIntoLayout() {
    guard !dragNodeIDs.isEmpty else { return }
    for id in dragNodeIDs {
      guard let index = snapshot.nodes.firstIndex(where: { $0.id == id }),
        let region = snapshot.workspaces.region(containing: snapshot.nodes[index].frame),
        region.layout != .freeform
      else { continue }

      // Slots already taken by tiles that were not part of this drag.
      let occupied = snapshot.nodes
        .filter { !dragNodeIDs.contains($0.id) && region.contains($0.frame) }
        .map(\.frame)
      guard
        let slot = region.layout.slot(
          forDropAt: snapshot.nodes[index].frame,
          in: region.frame,
          occupied: occupied
        )
      else { continue }
      snapshot.nodes[index].frame = slot
    }
    rebuildSpatialIndex()
  }

  public override func mouseUp(with event: NSEvent) {
    // Resolve click-vs-drag before the drag state is torn down below.
    if let pendingActivationNodeID, let mouseDownViewPoint {
      let end = convert(event.locationInWindow, from: nil)
      let moved = hypot(end.x - mouseDownViewPoint.x, end.y - mouseDownViewPoint.y)
      if moved <= dragActivationSlop {
        beginEditing(pendingActivationNodeID)
      }
    }
    pendingActivationNodeID = nil
    mouseDownViewPoint = nil

    if let resizeNodeID {
      if let node = snapshot.nodes.first(where: { $0.id == resizeNodeID }) {
        // Reuses the move path: both are just a new frame for the node.
        callbacks.nodesMoved([CanvasNodeFrameUpdate(id: node.id, frame: node.frame)])
      }
      self.resizeNodeID = nil
      resizeStartFrame = nil
      resizeStartWorldPoint = nil
      isInteracting = false
      window?.invalidateCursorRects(for: self)
      return
    }

    defer {
      panStartViewPoint = nil
      panStartViewport = nil
      dragStartWorldPoint = nil
      dragStartFrames = [:]
      dragNodeIDs = []
      isInteracting = false
    }

    if !dragStartFrames.isEmpty {
      snapDroppedTilesIntoLayout()
      dropTargetRegionID = nil
      redrawRegions()
      syncHostViews()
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

  public override func rightMouseDown(with event: NSEvent) {
    presentContextMenu(for: event)
  }

  private func presentContextMenu(for event: NSEvent) {
    let eventKey = (timestamp: event.timestamp, number: event.eventNumber)
    if let last = lastContextMenuEvent, last == eventKey { return }
    lastContextMenuEvent = eventKey

    window?.makeFirstResponder(self)
    let viewPoint = convert(event.locationInWindow, from: nil)
    let worldPoint = transform.worldPoint(for: viewPoint)

    canvasMenuLogger.notice(
      """
      context-menu gesture view=(\(viewPoint.x), \(viewPoint.y)) \
      world=(\(worldPoint.x), \(worldPoint.y))
      """
    )

    // Always offer the create menu for now (node-specific menus come later).
    // Placement uses the click's world point whether empty or over a tile.
    callbacks.emptyCanvasContextMenu(worldPoint, event)
  }

  /// Control-click never reaches `mouseDown`: AppKit intercepts it at the
  /// window level and asks `menu(for:)`. Present the custom menu from here and
  /// return nil so no system menu is substituted.
  public override func menu(for event: NSEvent) -> NSMenu? {
    if event.type == .leftMouseDown, event.modifierFlags.contains(.control) {
      presentContextMenu(for: event)
    }
    return nil
  }

  public override func keyDown(with event: NSEvent) {
    if event.keyCode == 49 {
      spaceKeyDown = true
      NSCursor.openHand.set()
      return
    }
    if event.keyCode == 51 || event.keyCode == 117 {  // delete / forward delete
      // Only reached when nothing is being edited — a focused NSTextView is
      // first responder and consumes the key itself.
      guard !snapshot.selection.isEmpty else { return }
      callbacks.deleteSelectionRequested()
      return
    }
    if event.keyCode == 53 {  // esc
      endEditing()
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
      return
    }
    addCursorRect(bounds, cursor: .arrow)

    // Diagonal resize cursor over each tile's bottom-right handle.
    let resizeCursor = NSCursor.frameResize(position: .bottomRight, directions: .all)
    for node in snapshot.nodes {
      let handle = CanvasRect(
        x: node.frame.maxX - resizeHandleSize,
        y: node.frame.maxY - resizeHandleSize,
        width: resizeHandleSize,
        height: resizeHandleSize
      )
      let rect = transform.viewRect(for: handle)
      guard rect.intersects(bounds) else { continue }
      addCursorRect(rect, cursor: resizeCursor)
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
    redrawRegions()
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

  /// Moves a node to the end of the draw order, which is also the order tiles
  /// are persisted in, so the change sticks.
  private func raiseToFront(_ id: CanvasNodeID) {
    guard let index = snapshot.nodes.firstIndex(where: { $0.id == id }),
      index != snapshot.nodes.count - 1
    else { return }
    let node = snapshot.nodes.remove(at: index)
    snapshot.nodes.append(node)
    rebuildSpatialIndex()
    if let host = hostViews[id] {
      // AppKit draws later subviews on top.
      host.removeFromSuperview()
      addSubview(host)
    }
    callbacks.nodesReordered(snapshot.nodes.map(\.id))
  }

  /// Same for regions: the focused one draws over its neighbours, which also
  /// makes it win membership for overlapping tiles.
  private func raiseRegionToFront(_ id: UUID) {
    guard let index = snapshot.workspaces.firstIndex(where: { $0.id == id }),
      index != snapshot.workspaces.count - 1
    else { return }
    let region = snapshot.workspaces.remove(at: index)
    snapshot.workspaces.append(region)
    redrawRegions()
    callbacks.regionsReordered(snapshot.workspaces)
  }

  /// Called when the sidebar focuses a workspace.
  public func bringRegionToFront(_ id: UUID) {
    raiseRegionToFront(id)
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
    if let factory = contentFactory as? DefaultCanvasNodeContentFactory {
      factory.selection = snapshot.selection
    }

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
        host.update(node: node, tier: tier, isSelected: isSelected, zoom: transform.zoom)
      } else {
        let host = CanvasNodeHostView(node: node, tier: tier, contentFactory: contentFactory)
        host.frame = viewRect
        // Into the window *before* the update, so content views see a real
        // window and can restore state that only exists there — first responder.
        addSubview(host)
        host.update(node: node, tier: tier, isSelected: isSelected, zoom: transform.zoom)
        hostViews[id] = host
      }
    }

    // Tiles moved, so the resize handles did too.
    window?.invalidateCursorRects(for: self)
  }

  /// Draws each workspace as a labelled plate under the tiles, so it reads as a
  /// region of the canvas rather than a separate page.
  private func redrawRegions() {
    regionLayer.frame = bounds
    guard bounds.width > 0, bounds.height > 0 else {
      regionLayer.sublayers = nil
      return
    }

    withEffectiveAppearance {
      let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
      let fill = theme.colors.accent.withAlphaComponent(0.06).cgColor
      let stroke = theme.colors.accent.withAlphaComponent(0.34).cgColor
      let dropFill = theme.colors.accent.withAlphaComponent(0.18).cgColor
      let dropStroke = theme.colors.accent.cgColor
      let labelColor = theme.colors.grayText.cgColor

      regionLayer.sublayers = snapshot.workspaces.flatMap { region -> [CALayer] in
        let rect = transform.viewRect(for: region.frame)
        guard rect.intersects(bounds.insetBy(dx: -200, dy: -200)) else { return [] }

        let isDropTarget = region.id == dropTargetRegionID
        let plate = CAShapeLayer()
        plate.frame = bounds
        plate.path = CGPath(
          roundedRect: rect,
          cornerWidth: 12,
          cornerHeight: 12,
          transform: nil
        )
        // A tile dragged over the region lights it up, so the drop is not a
        // guess.
        plate.fillColor = isDropTarget ? dropFill : fill
        plate.strokeColor = isDropTarget ? dropStroke : stroke
        plate.lineWidth = isDropTarget ? 2 : 1
        plate.contentsScale = scale

        let label = CATextLayer()
        label.string = region.name.isEmpty ? "Untitled Workspace" : region.name
        label.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        label.fontSize = 11 * max(0.6, min(1.6, transform.zoom))
        label.foregroundColor = labelColor
        label.contentsScale = scale
        label.truncationMode = .end
        label.frame = CGRect(
          x: rect.minX + 10,
          y: rect.minY + 6,
          width: max(0, rect.width - 20),
          height: label.fontSize * 1.4
        )
        return [plate, label]
      }
    }
  }

  private func redrawBackground() {
    transform.viewSize = CanvasSize(width: bounds.width, height: bounds.height)
    guard bounds.width > 0, bounds.height > 0 else {
      backgroundLayer.sublayers = nil
      return
    }

    withEffectiveAppearance {
      switch snapshot.backgroundStyle {
      case .blank:
        backgroundLayer.sublayers = nil
      case .grid:
        backgroundLayer.sublayers = [makeGridShapeLayer()]
      case .dots:
        backgroundLayer.sublayers = [makeDotsShapeLayer()]
      }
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
