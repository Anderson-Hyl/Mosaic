import AppKit
import MosaicComponents
import MosaicCore

public struct WorkspaceHarnessWireCommand: Equatable {
  public var segments: [CubicBezier]
  public var color: CGColor
  public var lineWidth: CGFloat
  public var knockoutColor: CGColor?
  public var knockoutWidth: CGFloat
  public var isWaiting: Bool
  public var isElevated: Bool

  public init(
    segments: [CubicBezier],
    color: CGColor,
    lineWidth: CGFloat,
    knockoutColor: CGColor? = nil,
    knockoutWidth: CGFloat = 4,
    isWaiting: Bool = false,
    isElevated: Bool = false
  ) {
    self.segments = segments
    self.color = color
    self.lineWidth = lineWidth
    self.knockoutColor = knockoutColor
    self.knockoutWidth = knockoutWidth
    self.isWaiting = isWaiting
    self.isElevated = isElevated
  }

  public static func == (lhs: WorkspaceHarnessWireCommand, rhs: WorkspaceHarnessWireCommand) -> Bool {
    lhs.segments == rhs.segments
      && lhs.lineWidth == rhs.lineWidth
      && lhs.knockoutWidth == rhs.knockoutWidth
      && lhs.isWaiting == rhs.isWaiting
      && lhs.isElevated == rhs.isElevated
      && lhs.color == rhs.color
      && lhs.knockoutColor == rhs.knockoutColor
  }
}

/// Batch wire renderer. The layer owns no per-wire layer/view objects: each
/// projection is a value command list rendered in one Core Graphics display.
public final class WorkspaceHarnessLayer: CALayer {
  private var commands: [WorkspaceHarnessWireCommand] = []
  private var drawingScale: CGFloat = 2
  private(set) public var displayPassCount = 0
  private(set) public var lastDrawStrokeCount = 0
  private(set) var lastDrawStrokes: [(knockout: Bool, waiting: Bool, elevated: Bool)] = []

  public override init() {
    super.init()
    contentsScale = drawingScale
    needsDisplayOnBoundsChange = true
    name = "mosaic.workspaceHarness.wires"
  }

  public override init(layer: Any) {
    if let other = layer as? WorkspaceHarnessLayer {
      commands = other.commands
      drawingScale = other.drawingScale
      displayPassCount = other.displayPassCount
      lastDrawStrokeCount = other.lastDrawStrokeCount
      lastDrawStrokes = other.lastDrawStrokes
    }
    super.init(layer: layer)
  }

  @available(*, unavailable)
  public required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public func setCommands(_ commands: [WorkspaceHarnessWireCommand], scale: CGFloat) {
    self.commands = commands
    drawingScale = max(1, scale)
    contentsScale = drawingScale
    setNeedsDisplay()
  }

  public func clearCommands() {
    guard !commands.isEmpty else { return }
    commands.removeAll(keepingCapacity: true)
    setNeedsDisplay()
  }

  public var commandCount: Int { commands.count }
  public var commandsForTesting: [WorkspaceHarnessWireCommand] { commands }

  public override func draw(in context: CGContext) {
    displayPassCount += 1
    lastDrawStrokeCount = 0
    lastDrawStrokes = []
    context.saveGState()
    defer { context.restoreGState() }
    context.setAllowsAntialiasing(true)
    context.setShouldAntialias(true)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    func stroke(_ command: WorkspaceHarnessWireCommand, color: CGColor, width: CGFloat, knockout: Bool) {
      guard let first = command.segments.first else { return }
      let path = CGMutablePath()
      path.move(to: cgPoint(first.start))
      for segment in command.segments {
        path.addCurve(
          to: cgPoint(segment.end),
          control1: cgPoint(segment.control1),
          control2: cgPoint(segment.control2)
        )
      }
      context.addPath(path)
      context.setStrokeColor(color)
      context.setLineWidth(max(1, width))
      context.strokePath()
      lastDrawStrokeCount += 1
      lastDrawStrokes.append((knockout: knockout, waiting: command.isWaiting, elevated: command.isElevated))
    }
    for command in commands {
      if let knockout = command.knockoutColor {
        stroke(command, color: knockout, width: command.knockoutWidth, knockout: true)
      }
    }
    for command in commands {
      stroke(command, color: command.color, width: command.lineWidth, knockout: false)
    }
  }

  private func cgPoint(_ point: CanvasPoint) -> CGPoint {
    CGPoint(x: point.x, y: point.y)
  }
}

/// Runtime owner for cached world harness geometry and its view projection.
@MainActor
public final class WorkspaceHarnessController {
  public struct Metrics: Equatable, Sendable {
    public var worldRecomputeCount: Int
    public var projectionPassCount: Int
    public var visibleHubCount: Int
    public var visibleWireCount: Int

    public init(
      worldRecomputeCount: Int = 0,
      projectionPassCount: Int = 0,
      visibleHubCount: Int = 0,
      visibleWireCount: Int = 0
    ) {
      self.worldRecomputeCount = worldRecomputeCount
      self.projectionPassCount = projectionPassCount
      self.visibleHubCount = visibleHubCount
      self.visibleWireCount = visibleWireCount
    }

    public var worldRecomputes: Int { worldRecomputeCount }
    public var projections: Int { projectionPassCount }
    public var visibleHubs: Int { visibleHubCount }
    public var visibleWires: Int { visibleWireCount }
  }

  public let harnessLayer = WorkspaceHarnessLayer()
  let circlePreview = WorkspaceCirclePreviewView(frame: .zero)
  var circleAggregatedWorkspaceIDs: Set<UUID> = []
  private(set) var circleRouteCache = WorkspaceCircleRouteCache()
  private var circleRoutesDirty = true
  private var circleCommands: [WorkspaceHarnessWireCommand] = []
  private var circleCommandScale: CGFloat = 0
  private(set) var circleProjectionMilliseconds: [Double] = []
  public var wireLayer: WorkspaceHarnessLayer { harnessLayer }

  public var isEnabled = true {
    didSet {
      guard isEnabled != oldValue else { return }
      if !isEnabled { resetTransientPresentation() }
      if isEnabled, geometryFingerprint == nil {
        resolveCurrentGeometry()
      }
      projectCurrentFrame()
    }
  }

  public private(set) var worldScene = Scene.empty
  public private(set) var visibility = Visibility()
  public private(set) var metrics = Metrics()
  public private(set) var workspaceValues: [CanvasWorkspace] = []
  public private(set) var nodes: [CanvasNode] = []

  public var presentation: WorkspaceHubRuntimePresentation = .empty {
    didSet {
      guard presentation != oldValue else { return }
      dismissPreview()
      if presentation.expandedWorkspaceID != oldValue.expandedWorkspaceID {
        navigationCursor = nil
        if let id = hubDrag?.workspaceID { cancelHubDrag(id) }
      }
      projectCurrentFrame()
    }
  }

  public var scene: Scene { worldScene }
  public var worldGeometry: Scene { worldScene }

  public var theme: MosaicTheme = .standard {
    didSet {
      guard theme != oldValue else { return }
      restyleHubs()
    }
  }

  public var attention: TileAttentionStore? {
    didSet {
      if oldAttention === attention {
        projectCurrentFrame()
        return
      }
      if let oldAttentionObserver {
        oldAttention?.unobserveAll(oldAttentionObserver)
      }
      oldAttention = attention
      oldAttentionObserver = attention?.observeAll { [weak self] in
        self?.projectCurrentFrame()
      }
      projectCurrentFrame()
    }
  }

  deinit {
    MainActor.assumeIsolated {
      if let oldAttentionObserver {
        oldAttention?.unobserveAll(oldAttentionObserver)
      }
    }
  }

  public var onWorkspaceSelected: ((UUID) -> Void)?
  public var onWorkspaceNavigationRequested: ((UUID) -> Void)?
  public var onWorkspaceAnchorCommitted:
    ((UUID, CanvasPoint, [CanvasNodeFrameUpdate]) -> Void)?
  public var onWorkspaceFocusExitRequested: (() -> Void)?
  public var onFoldToggleRequested: ((UUID) -> Void)?
  public var onMemberNavigationRequested: ((UUID, CanvasNodeID) -> Void)?
  public var onMemberRevealToggleRequested: ((UUID, CanvasNodeID) -> Void)?
  public var onMemberMenuRequested: ((UUID, CanvasNodeID, NSEvent) -> Void)?
  public var onOverviewWorkspacePickRequested: ((UUID) -> Void)?
  public var onWorkspaceMembershipAssigned:
    (([CanvasNodeID], UUID?, [CanvasNodeFrameUpdate]) -> Void)?
  public var onTransientMemberFramesChanged: (([CanvasNodeFrameUpdate]) -> Void)?
  var wireShapeOverride: WorkspaceWireRouter.Shape?

  public private(set) var navigationCursor: CanvasNodeID?

  private weak var oldAttention: TileAttentionStore?
  private var oldAttentionObserver: UUID?
  private weak var installedIn: NSView?
  private var currentViewport = CanvasViewport.default
  private var currentViewSize = CanvasSize.zero
  private var currentSelection: Set<CanvasNodeID> = []
  private var currentFocusedNodeID: CanvasNodeID?
  private var currentOverviewing = false
  private var currentPresenting = false
  private var geometryFingerprint: GeometryFingerprint?
  private struct HubDrag {
    var workspaceID: UUID
    var sourceAnchor: CanvasPoint
    var latestAnchor: CanvasPoint
    var movesMembers: Bool
    var sourceMemberFrames: [CanvasNodeID: CanvasRect]
  }
  private var hubDrag: HubDrag?

  public init(theme: MosaicTheme = .standard) {
    self.theme = theme
  }

  /// Calling this repeatedly is harmless and never creates duplicate harness layers.
  public func install(in view: NSView) {
    if !view.wantsLayer { view.wantsLayer = true }
    installedIn = view
    if harnessLayer.superlayer !== view.layer {
      harnessLayer.removeFromSuperlayer()
      view.layer?.addSublayer(harnessLayer)
    }
    harnessLayer.zPosition = -0.5
    harnessLayer.frame = view.bounds
    if circlePreview.superview !== view { view.addSubview(circlePreview) }
    circlePreview.frame = view.bounds
    circlePreview.autoresizingMask = [.width, .height]
    circlePreview.wantsLayer = true
    circlePreview.layer?.zPosition = -0.4
    circlePreview.onAccessibilityActivate = { [weak self] id, navigate in
      self?.activateCircleHub(id, navigate: navigate)
      _ = self?.claimNavigationFocus()
    }
    circlePreview.onHoverChanged = { [weak self] _ in
      self?.projectCurrentFrame()
    }
    circlePreview.isHidden = true
  }

  public func uninstall() {
    circlePreview.removeFromSuperview()
    circleRouteCache = WorkspaceCircleRouteCache()
    circleRoutesDirty = true
    circleProjectionMilliseconds = []
    harnessLayer.removeFromSuperlayer()
    resetTransientPresentation()
    installedIn = nil
  }

  public func apply(
    workspaces: [CanvasWorkspace],
    nodes: [CanvasNode],
    diff: SceneDiff? = nil,
    forceGeometry: Bool = false
  ) {
    refreshGeometryIfNeeded(
      workspaces: workspaces,
      nodes: nodes,
      diff: diff,
      forceGeometry: forceGeometry
    )
    projectCurrentFrame()
  }

  /// Refreshes the source-side fingerprint without projecting another frame.
  /// The canvas calls this immediately before a camera projection so transient
  /// local tile frames (which exist before the store echo) move their cached
  /// endpoints too. A viewport-only call only compares the fingerprint and
  /// therefore does not walk the geometry.
  func refreshGeometryIfNeeded(
    workspaces: [CanvasWorkspace],
    nodes: [CanvasNode],
    diff: SceneDiff? = nil,
    forceGeometry: Bool = false
  ) {
    // Member preview updates re-enter through the canvas snapshot, whose
    // workspace anchor is still committed state. Keep the gesture-owned
    // anchor until commit/cancel; do not let that echo rewind the hub.
    let workspaces = workspaces.map { workspace in
      guard let drag = hubDrag, drag.workspaceID == workspace.id else { return workspace }
      var projected = workspace
      projected.anchor = drag.latestAnchor
      return projected
    }
    let priorFold = workspaceValues.reduce(into: [UUID: Bool]()) {
      if $0[$1.id] == nil { $0[$1.id] = $1.isFolded }
    }
    let nextFold = workspaces.reduce(into: [UUID: Bool]()) {
      if $0[$1.id] == nil { $0[$1.id] = $1.isFolded }
    }
    if priorFold != nextFold { dismissPreview() }
    let fingerprint = GeometryFingerprint(workspaces: workspaces, nodes: nodes)
    _ = diff
    let shouldResolve = forceGeometry || geometryFingerprint != fingerprint
    if shouldResolve { circleRoutesDirty = true }
    self.workspaceValues = workspaces
    self.nodes = nodes
    guard isEnabled else {
      geometryFingerprint = nil
      return
    }
    if shouldResolve {
      resolveCurrentGeometry(fingerprint: fingerprint)
    } else {
      let metadata = Dictionary(uniqueKeysWithValues: workspaces.map { ($0.id, $0) })
      worldScene.hubs = worldScene.hubs.map { hub in
        guard let workspace = metadata[hub.id] else { return hub }
        var updated = hub
        updated.name = workspace.name
        updated.accent = workspace.accent
        updated.shortcutDigit = workspace.shortcutDigit
        let subtitle = workspace.directoryPath ?? workspace.summary
        updated.subtitle = subtitle.isEmpty ? nil : String(subtitle.prefix(120))
        return updated
      }
    }
  }

  private func resolveCurrentGeometry(fingerprint: GeometryFingerprint? = nil) {
    circleRoutesDirty = true
    let fingerprint = fingerprint ?? GeometryFingerprint(
      workspaces: workspaceValues,
      nodes: nodes
    )
    let previous = Dictionary(uniqueKeysWithValues: worldScene.wires.map { ($0.id, $0.edge) })
    let previousFront = worldScene.expandedLayouts.mapValues(\.frontEdge)
    worldScene = WorkspaceHarnessGeometry.resolve(
      workspaces: workspaceValues,
      nodes: nodes,
      previousPortEdges: previous,
      previousFrontEdges: previousFront
    )
    geometryFingerprint = fingerprint
    metrics.worldRecomputeCount += 1
  }

  public func apply(
    snapshot: CanvasSceneSnapshot,
    diff: SceneDiff? = nil,
    forceGeometry: Bool = false
  ) {
    if currentOverviewing != snapshot.isOverviewing {
      if let id = hubDrag?.workspaceID { cancelHubDrag(id) }
      navigationCursor = nil
      dismissPreview()
    } else if currentFocusedNodeID != snapshot.focusedNodeID {
      dismissPreview()
    }
    currentViewport = snapshot.viewport
    currentSelection = snapshot.selection
    currentFocusedNodeID = snapshot.focusedNodeID
    currentOverviewing = snapshot.isOverviewing
    currentPresenting = snapshot.isPresentingMaximize
    apply(
      workspaces: snapshot.workspaces.map(\.workspace),
      nodes: snapshot.nodes,
      diff: diff,
      forceGeometry: forceGeometry
    )
    projectCurrentFrame()
  }

  public func project(
    viewport: CanvasViewport,
    viewSize: CanvasSize,
    selection: Set<CanvasNodeID> = [],
    focusedNodeID: CanvasNodeID? = nil,
    isOverviewing: Bool = false,
    isPresenting: Bool = false
  ) {
    let cameraOrModeChanged = currentViewport != viewport
      || currentViewSize != viewSize
      || currentOverviewing != isOverviewing
      || currentPresenting != isPresenting
    if cameraOrModeChanged {
      dismissPreview()
    }
    if currentOverviewing != isOverviewing || currentPresenting != isPresenting,
      let id = hubDrag?.workspaceID
    {
      cancelHubDrag(id)
    }
    currentViewport = viewport
    currentViewSize = viewSize
    currentSelection = selection
    currentFocusedNodeID = focusedNodeID
    currentOverviewing = isOverviewing
    currentPresenting = isPresenting
    projectCurrentFrame()
  }

  public func clearPresentation() {
    currentPresenting = true
    projectCurrentFrame()
  }

  public func setPresenting(_ presenting: Bool) {
    if currentPresenting != presenting {
      dismissPreview()
      if let id = hubDrag?.workspaceID { cancelHubDrag(id) }
    }
    currentPresenting = presenting
    projectCurrentFrame()
  }

  /// Claims keyboard ownership only when a circle hub can navigate.
  @discardableResult
  public func claimNavigationFocus() -> Bool {
    guard circleNavigationAvailable, let host = installedIn, let window = host.window else { return false }
    return window.makeFirstResponder(host)
  }

  /// A fresh canonical workspace focus/refit restarts traversal even when the
  /// same logical workspace was already expanded.
  public func prepareForWorkspaceFocus() {
    navigationCursor = nil
    dismissPreview()
  }

  private func projectCurrentFrame() {
    guard isEnabled, !currentViewSize.isEmpty else {
      clearProjectedPresentation()
      return
    }
    guard !currentPresenting else {
      metrics.projectionPassCount += 1
      clearProjectedPresentation()
      return
    }
    projectCirclePreview()
  }

  private func selectWorkspace(_ id: UUID) {
    dismissPreview()
    navigationCursor = nil
    onWorkspaceSelected?(id)
  }

  private func requestWorkspaceNavigation(_ id: UUID) {
    dismissPreview()
    navigationCursor = nil
    onWorkspaceNavigationRequested?(id)
  }

  private func navigate(_ workspaceID: UUID, to nodeID: CanvasNodeID) {
    guard worldScene.expandedLayouts[workspaceID]?.memberIDs.contains(nodeID) == true else {
      return
    }
    dismissPreview()
    navigationCursor = nodeID
    onMemberNavigationRequested?(workspaceID, nodeID)
    _ = claimNavigationFocus()
  }

  private func traverse(_ workspaceID: UUID, backwards: Bool) {
    guard presentation.expandedWorkspaceID == workspaceID,
      let order = worldScene.expandedLayouts[workspaceID]?.memberIDs,
      !order.isEmpty
    else { return }
    guard circleNavigationAvailable else { return }
    let target: CanvasNodeID
    let seed = navigationCursor ?? currentFocusedNodeID
    if let seed, let index = order.firstIndex(of: seed) {
      let delta = backwards ? -1 : 1
      target = order[(index + delta + order.count) % order.count]
    } else {
      target = backwards ? order[order.count - 1] : order[0]
    }
    navigate(workspaceID, to: target)
  }

  @discardableResult
  public func cancelActiveHubDrag() -> Bool {
    guard let id = hubDrag?.workspaceID else { return false }
    cancelHubDrag(id)
    return true
  }

  private func beginHubDrag(_ workspaceID: UUID, movesMembers: Bool) {
    guard hubDrag == nil,
      let workspace = uniqueWorkspace(workspaceID),
      let anchor = workspace.anchor,
      anchor.x.isFinite,
      anchor.y.isFinite
    else { return }
    dismissPreview()
    let memberFrames = Dictionary(
      uniqueKeysWithValues: nodes.compactMap { node -> (CanvasNodeID, CanvasRect)? in
        guard node.workspaceID == workspaceID, !node.frame.isEmpty else { return nil }
        return (node.id, node.frame)
      }
    )
    hubDrag = HubDrag(
      workspaceID: workspaceID,
      sourceAnchor: anchor,
      latestAnchor: anchor,
      movesMembers: movesMembers,
      sourceMemberFrames: memberFrames
    )
  }

  private func updateHubDrag(_ workspaceID: UUID, delta: CGPoint) {
    guard var drag = hubDrag, drag.workspaceID == workspaceID else { return }
    let zoom = max(currentViewport.zoom, Double.leastNonzeroMagnitude)
    let worldDelta = CanvasPoint(x: Double(delta.x) / zoom, y: Double(delta.y) / zoom)
    let anchor = CanvasPoint(
      x: drag.sourceAnchor.x + worldDelta.x,
      y: drag.sourceAnchor.y + worldDelta.y
    )
    guard anchor.x.isFinite, anchor.y.isFinite else { return }
    drag.latestAnchor = anchor
    hubDrag = drag
    setLocalAnchor(anchor, workspaceID: workspaceID)
    if drag.movesMembers {
      let updates = drag.sourceMemberFrames.map { id, frame in
        CanvasNodeFrameUpdate(id: id, frame: frame.offset(by: worldDelta))
      }
      for update in updates {
        if let index = nodes.firstIndex(where: { $0.id == update.id }) {
          nodes[index].frame = update.frame
        }
      }
      resolveCurrentGeometry()
      projectCurrentFrame()
      onTransientMemberFramesChanged?(updates)
    }
  }

  private func finishHubDrag(_ workspaceID: UUID) {
    guard let drag = hubDrag, drag.workspaceID == workspaceID else { return }
    hubDrag = nil
    guard drag.latestAnchor.x.isFinite,
      drag.latestAnchor.y.isFinite
    else { return }
    let delta = CanvasPoint(
      x: drag.latestAnchor.x - drag.sourceAnchor.x,
      y: drag.latestAnchor.y - drag.sourceAnchor.y
    )
    let memberUpdates: [CanvasNodeFrameUpdate]
    if drag.movesMembers {
      memberUpdates = drag.sourceMemberFrames.map { id, frame in
        CanvasNodeFrameUpdate(id: id, frame: frame.offset(by: delta))
      }
    } else {
      memberUpdates = []
    }
    guard drag.latestAnchor != drag.sourceAnchor || memberUpdates.contains(where: {
      drag.sourceMemberFrames[$0.id] != $0.frame
    }) else { return }
    onWorkspaceAnchorCommitted?(workspaceID, drag.latestAnchor, memberUpdates)
  }

  private func cancelHubDrag(_ workspaceID: UUID) {
    guard let drag = hubDrag, drag.workspaceID == workspaceID else { return }
    hubDrag = nil
    setLocalAnchor(drag.sourceAnchor, workspaceID: workspaceID)
    if drag.movesMembers {
      let restores = drag.sourceMemberFrames.map {
        CanvasNodeFrameUpdate(id: $0.key, frame: $0.value)
      }
      for update in restores {
        if let index = nodes.firstIndex(where: { $0.id == update.id }) {
          nodes[index].frame = update.frame
        }
      }
      resolveCurrentGeometry()
      projectCurrentFrame()
      onTransientMemberFramesChanged?(restores)
    }
  }

  private func setLocalAnchor(_ anchor: CanvasPoint, workspaceID: UUID) {
    guard let index = workspaceValues.firstIndex(where: { $0.id == workspaceID }) else { return }
    workspaceValues[index].anchor = anchor
    resolveCurrentGeometry()
    projectCurrentFrame()
  }

  private func uniqueWorkspace(_ id: UUID) -> CanvasWorkspace? {
    let matches = workspaceValues.filter { $0.id == id }
    guard matches.count == 1 else { return nil }
    return matches[0]
  }

  private func dismissPreview() {}

  private func resetTransientPresentation() {
    if let id = hubDrag?.workspaceID { cancelHubDrag(id) }
    navigationCursor = nil
    dismissPreview()
  }

  private func clearProjectedPresentation() {
    circlePreview.isHidden = true
    circleCommands = []
    circleCommandScale = 0
    visibility = Visibility()
    harnessLayer.isHidden = true
    harnessLayer.clearCommands()
    metrics.visibleHubCount = 0
    metrics.visibleWireCount = 0
  }

  private var circleNavigationAvailable: Bool {
    guard isEnabled, !circlePreview.isHidden,
      !currentOverviewing, !currentPresenting,
      let id = presentation.expandedWorkspaceID else { return false }
    return circlePreview.items.contains {
      $0.workspaceID == id && $0.circle.width >= 36 && $0.circle.intersects(circlePreview.bounds)
    }
  }

  @discardableResult
  func traverseCircleHub(backwards: Bool) -> Bool {
    guard circleNavigationAvailable, let id = presentation.expandedWorkspaceID,
      worldScene.expandedLayouts[id]?.memberIDs.isEmpty == false else { return false }
    traverse(id, backwards: backwards)
    return true
  }

  func beginCircleHubDrag(_ id: UUID, movesMembers: Bool) -> Bool {
    guard isEnabled, !circlePreview.isHidden,
      !currentOverviewing, !currentPresenting else { return false }
    beginHubDrag(id, movesMembers: movesMembers)
    return hubDrag?.workspaceID == id
  }

  func updateCircleHubDrag(_ id: UUID, delta: CGPoint) {
    updateHubDrag(id, delta: delta)
  }

  func finishCircleHubDrag(_ id: UUID) {
    finishHubDrag(id)
  }

  func circleHubHit(at point: CGPoint) -> UUID? {
    hubHit(at: point, duringOverview: false)
  }

  func overviewCircleHubHit(at point: CGPoint) -> UUID? {
    hubHit(at: point, duringOverview: true)
  }

  private func hubHit(at point: CGPoint, duringOverview: Bool) -> UUID? {
    guard isEnabled, !circlePreview.isHidden,
      currentOverviewing == duringOverview,
      circlePreview.bounds.contains(point) else { return nil }
    return circlePreview.items.last { item in
      let radius = max(12, item.circle.width / 2)
      return hypot(point.x - item.circle.midX, point.y - item.circle.midY) <= radius
    }?.workspaceID
  }

  func activateCircleHub(_ id: UUID, navigate: Bool) {
    guard isEnabled, !circlePreview.isHidden, !currentOverviewing,
      workspaceValues.contains(where: { $0.id == id }) else { return }
    if navigate { requestWorkspaceNavigation(id) }
    else { selectWorkspace(id) }
  }

  func circleConnectionPreviewSegments(
    workspaceID: UUID, tile: CanvasRect, transform: CanvasTransform
  ) -> [CubicBezier] {
    guard let workspace = workspaceValues.first(where: { $0.id == workspaceID }),
      let anchor = workspace.anchor
    else { return [] }
    var parameters = WorkspaceWireRouter.Parameters.dragging
    parameters.titleBarHeight = min(Double(TileChrome.titleBarHeight(theme: theme)), tile.height)
    let result = WorkspaceWireRouter.route(
      id: ConnectionID(workspaceID: workspaceID, nodeID: CanvasNodeID(rawValue: workspaceID)),
      center: anchor,
      tile: tile,
      siblingIndex: 0,
      siblingCount: 1,
      previous: nil,
      shape: resolvedWireShape(),
      parameters: parameters)
    guard case let .routed(route) = result else { return [] }
    return route.segments.map { transform.curve(for: $0) }
  }

  private func resolvedWireShape() -> WorkspaceWireRouter.Shape {
    if let wireShapeOverride { return wireShapeOverride }
#if DEBUG
    if UserDefaults.standard.string(forKey: "MosaicDebugWireShape") == "curve" { return .curve }
#endif
    return .circuit
  }

  private func wireParameters(titleHeight: Double) -> WorkspaceWireRouter.Parameters {
    var parameters = WorkspaceWireRouter.Parameters.standard
    parameters.titleBarHeight = titleHeight
    return parameters
  }

  private func projectCirclePreview() {
    let started = CACurrentMediaTime()
    defer {
      circleProjectionMilliseconds.append((CACurrentMediaTime() - started) * 1000)
      if circleProjectionMilliseconds.count > 120 { circleProjectionMilliseconds.removeFirst() }
    }
    if circlePreview.isHidden { clearProjectedPresentation() }
    metrics.projectionPassCount += 1
    let titleHeight = Double(TileChrome.titleBarHeight(theme: theme))
    let shape = resolvedWireShape()
    if circleRoutesDirty || circleRouteCache.titleHeight != titleHeight || circleRouteCache.shape != shape {
      circleRouteCache.update(
        workspaces: workspaceValues, nodes: nodes, titleHeight: titleHeight, shape: shape,
        parameters: wireParameters(titleHeight: titleHeight))
      circleRoutesDirty = false
    }
    let transform = CanvasTransform(viewport: currentViewport, viewSize: currentViewSize)
    let viewport = CGRect(x: 0, y: 0, width: currentViewSize.width, height: currentViewSize.height)
    let hidden = WorkspaceHubProjection.hiddenMemberIDs(workspaces: workspaceValues, nodes: nodes,
      revealedIDs: presentation.revealedMemberIDs)
    var items: [WorkspaceCirclePreviewView.Item] = []
    var pending: [(workspace: CanvasWorkspace, node: CanvasNode)] = []
    let members = circleRouteCache.members
    let waiting = Set(attention?.allWaitingIDs() ?? [])
    for workspace in workspaceValues {
      guard let anchor = workspace.anchor else { continue }
      var circle = transform.viewRect(for: CanvasRect(x: anchor.x - 40, y: anchor.y - 40, width: 80, height: 80))
      let aggregated = circleAggregatedWorkspaceIDs.contains(workspace.id)
      if aggregated {
        let diameter = max(56, circle.width)
        circle = CGRect(x: circle.midX - diameter / 2, y: circle.midY - diameter / 2, width: diameter, height: diameter)
      }
      let workspaceMembers = members[workspace.id] ?? []
      let memberCounts = workspaceMembers.reduce(into: (waiting: 0, hidden: 0)) { counts, member in
        if waiting.contains(member.id) { counts.waiting += 1 }
        if hidden.contains(member.id) { counts.hidden += 1 }
      }
      let item = WorkspaceCirclePreviewView.Item(workspaceID: workspace.id, circle: circle, name: workspace.name,
          count: workspaceMembers.count,
          waitingCount: memberCounts.waiting,
          isSelected: presentation.expandedWorkspaceID == workspace.id,
          accent: workspace.accent,
          context: [workspace.summary.isEmpty ? workspace.directoryPath ?? "" : workspace.summary,
            workspace.shortcutDigit.map { "⌘⇧\($0)" } ?? ""]
            .filter { !$0.isEmpty }.joined(separator: " · "),
          isFolded: workspace.isFolded,
          hiddenCount: memberCounts.hidden)
      if WorkspaceCirclePreviewView.drawingBounds(for: item, theme: theme).intersects(viewport) {
        items.append(item)
      }
      guard !currentOverviewing, !aggregated else { continue }
      for node in workspaceMembers where !hidden.contains(node.id) {
        pending.append((workspace, node))
      }
    }
    circlePreview.accessibilityAvailable = !currentOverviewing && !currentPresenting
    circlePreview.apply(items: items, theme: theme)
    circlePreview.isHidden = false
    let hoveredID = circlePreview.hoveredWorkspaceID
    let knockout = theme.colors.canvasBackground.cgColor
    var commands: [WorkspaceHarnessWireCommand] = []
    for item in pending {
      let isWaiting = waiting.contains(item.node.id)
      let isImportant = hoveredID == item.workspace.id
        || currentSelection.contains(item.node.id)
        || currentFocusedNodeID == item.node.id
        || presentation.expandedWorkspaceID == item.workspace.id
        || isWaiting
      let opacity = max(0.14, WorkspaceRelationLOD.opacity(
        tileHeight: item.node.frame.height, zoom: currentViewport.zoom,
        isImportant: isImportant, isOverviewing: currentOverviewing))
      guard opacity > 0 else { continue }
      let result = circleRouteCache.entries[ConnectionID(workspaceID: item.workspace.id, nodeID: item.node.id)]?.result
      guard case let .routed(route) = result,
        transform.viewRect(for: route.bounds).insetBy(dx: -3, dy: -3).intersects(viewport)
      else { continue }
      commands.append(
        WorkspaceHarnessWireCommand(
          segments: route.segments.map { transform.curve(for: $0) },
          color: theme.colors.grayText.withAlphaComponent(opacity).cgColor,
          lineWidth: 1.5,
          knockoutColor: knockout,
          knockoutWidth: 4,
          isWaiting: isWaiting,
          isElevated: isImportant && !isWaiting))
    }
    commands.sort { lhs, rhs in
      func rank(_ command: WorkspaceHarnessWireCommand) -> Int {
        if command.isWaiting { return 2 }
        if command.isElevated { return 1 }
        return 0
      }
      return rank(lhs) < rank(rhs)
    }
    harnessLayer.frame = viewport
    harnessLayer.isHidden = false
    let scale = installedIn?.window?.backingScaleFactor ?? 2
    if scale != circleCommandScale || commands != circleCommands {
      harnessLayer.setCommands(commands, scale: scale)
      circleCommands = commands
      circleCommandScale = scale
    }
    metrics.visibleHubCount = items.count
    metrics.visibleWireCount = commands.count
  }

  private func restyleHubs() {
    guard !currentViewSize.isEmpty else { return }
    projectCurrentFrame()
  }
}

private struct GeometryFingerprint: Equatable {
  struct Workspace: Equatable {
    var id: UUID
    var anchor: CanvasPoint
    var members: [Node]
  }

  struct Node: Equatable {
    var id: CanvasNodeID
    var frame: CanvasRect
  }

  var workspaces: [Workspace]

  init(workspaces: [CanvasWorkspace], nodes: [CanvasNode]) {
    var seenWorkspaceIDs = Set<UUID>()
    self.workspaces = workspaces.compactMap { workspace in
      guard let anchor = workspace.anchor,
        anchor.x.isFinite,
        anchor.y.isFinite,
        seenWorkspaceIDs.insert(workspace.id).inserted
      else { return nil }

      var seenMemberIDs = Set<CanvasNodeID>()
      let members = nodes.compactMap { node -> Node? in
        guard node.workspaceID == workspace.id,
          node.frame.minX.isFinite,
          node.frame.minY.isFinite,
          node.frame.width.isFinite,
          node.frame.height.isFinite,
          !node.frame.isEmpty,
          seenMemberIDs.insert(node.id).inserted
        else { return nil }
        return Node(id: node.id, frame: node.frame)
      }
      .sorted { $0.id.rawValue.uuidString < $1.id.rawValue.uuidString }
      return Workspace(id: workspace.id, anchor: anchor, members: members)
    }
    .sorted { $0.id.uuidString < $1.id.uuidString }
  }
}

private extension CanvasTransform {
  func curve(for curve: CubicBezier) -> CubicBezier {
    let start = viewPoint(for: curve.start)
    let control1 = viewPoint(for: curve.control1)
    let control2 = viewPoint(for: curve.control2)
    let end = viewPoint(for: curve.end)
    return CubicBezier(
      start: CanvasPoint(x: start.x, y: start.y),
      control1: CanvasPoint(x: control1.x, y: control1.y),
      control2: CanvasPoint(x: control2.x, y: control2.y),
      end: CanvasPoint(x: end.x, y: end.y)
    )
  }
}
