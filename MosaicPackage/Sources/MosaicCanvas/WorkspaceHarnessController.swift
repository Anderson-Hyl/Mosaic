import AppKit
import MosaicComponents
import MosaicCore

/// Presentation-only rollout switch for the workspace canvas.
///
/// The legacy rectangle renderer remains the default. Harness mode does not
/// participate in hit testing or persistence; it is only a projection of the
/// explicit workspace membership already present in the scene snapshot.
public enum WorkspaceRendererMode: String, Equatable, Sendable {
  case legacyRegions
  case harness
}

/// One view-space command consumed by the harness' single Core Graphics pass.
public struct WorkspaceHarnessWireCommand {
  public var curve: CubicBezier
  public var color: CGColor
  public var lineWidth: CGFloat
  public var isWaiting: Bool

  public init(
    curve: CubicBezier,
    color: CGColor,
    lineWidth: CGFloat,
    isWaiting: Bool = false
  ) {
    self.curve = curve
    self.color = color
    self.lineWidth = lineWidth
    self.isWaiting = isWaiting
  }
}

/// Batch wire renderer. The layer owns no per-wire layer/view objects: each
/// projection is a value command list rendered in one Core Graphics display.
public final class WorkspaceHarnessLayer: CALayer {
  private var commands: [WorkspaceHarnessWireCommand] = []
  private var drawingScale: CGFloat = 2
  private(set) public var displayPassCount = 0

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

  public override func draw(in context: CGContext) {
    displayPassCount += 1
    context.saveGState()
    defer { context.restoreGState() }
    context.setAllowsAntialiasing(true)
    context.setShouldAntialias(true)
    context.setLineCap(.round)
    for command in commands {
      let path = CGMutablePath()
      path.move(to: cgPoint(command.curve.start))
      path.addCurve(
        to: cgPoint(command.curve.end),
        control1: cgPoint(command.curve.control1),
        control2: cgPoint(command.curve.control2)
      )
      context.addPath(path)
      context.setStrokeColor(command.color)
      context.setLineWidth(max(1, command.lineWidth))
      context.strokePath()
    }
  }

  private func cgPoint(_ point: CanvasPoint) -> CGPoint {
    CGPoint(x: point.x, y: point.y)
  }
}

/// A collapsed workspace hub. The view is deliberately pass-through: hub
/// navigation and drag/connect interactions are later stages, and S3 must not
/// create a hit target that competes with tiles or the canvas floor.
@MainActor
public final class WorkspaceHubView: NSView {
  public private(set) var hubID: UUID?
  public private(set) var waitingMemberCount = 0
  public private(set) var memberCount = 0

  private let pillLayer = CAShapeLayer()
  private let waitingRingLayer = CAShapeLayer()
  private let titleLabel = NSTextField(labelWithString: "")
  private let countLabel = NSTextField(labelWithString: "")
  private var preferredWidth: CGFloat = 96
  private var theme = MosaicTheme.standard

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.masksToBounds = false
    pillLayer.fillColor = nil
    pillLayer.strokeColor = nil
    // Keep the backing shape behind the AppKit text subviews. AppKit inserts
    // subview layers in its own ordering pass, so equal z positions can let a
    // custom sibling layer cover the labels on a layer-backed view.
    pillLayer.zPosition = -1
    waitingRingLayer.fillColor = nil
    waitingRingLayer.strokeColor = nil
    layer?.addSublayer(pillLayer)
    layer?.addSublayer(waitingRingLayer)
    pillLayer.name = "mosaic.workspaceHub.pill"
    waitingRingLayer.name = "mosaic.workspaceHub.waitingRing"

    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    countLabel.translatesAutoresizingMaskIntoConstraints = false
    // The pill measures its labels explicitly. Clipping (rather than AppKit's
    // ellipsis) keeps the member count textual and legible at the small,
    // screen-space hub size.
    titleLabel.lineBreakMode = .byClipping
    countLabel.lineBreakMode = .byClipping
    titleLabel.cell?.truncatesLastVisibleLine = false
    countLabel.cell?.truncatesLastVisibleLine = false
    titleLabel.maximumNumberOfLines = 1
    countLabel.maximumNumberOfLines = 1
    addSubview(titleLabel)
    addSubview(countLabel)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override var isFlipped: Bool { true }

  /// No hub action is installed in S3. Let the canvas below receive every
  /// pointer event so a collapsed hub cannot steal a tile drag or pan.
  public override func hitTest(_ point: NSPoint) -> NSView? { nil }

  public override func mouseDown(with event: NSEvent) {
    nextResponder?.mouseDown(with: event)
  }

  public override var intrinsicContentSize: NSSize {
    NSSize(width: preferredWidth, height: theme.controlHeight)
  }

  /// The same label measurement used by the view's layout, exposed to the
  /// geometry controller so hub culling can use the real screen-space pill
  /// width before deciding which views to materialize.
  public static func measuredWidth(
    for hub: Hub,
    waitingMemberCount: Int,
    theme: MosaicTheme = .standard
  ) -> CGFloat {
    let title = hub.name.isEmpty ? "Untitled Workspace" : hub.name
    let titleFont = NSFont.systemFont(ofSize: theme.fontSizeCaption, weight: .semibold)
    let titleWidth = ceil((title as NSString).size(withAttributes: [.font: titleFont]).width)
    let tileWord = hub.memberCount == 1 ? "tile" : "tiles"
    let count = waitingMemberCount > 0
      ? "\(hub.memberCount) \(tileWord) · waiting \(waitingMemberCount)"
      : "\(hub.memberCount) \(tileWord)"
    let countWidth = ceil((count as NSString).size(withAttributes: [.font: theme.fontCaption]).width)
    return min(
      360,
      max(84, ceil(titleWidth + countWidth + theme.spacingL * 2 + theme.spacingM))
    )
  }

  public func update(
    hub: Hub,
    waitingMemberCount: Int,
    theme: MosaicTheme = .standard
  ) {
    hubID = hub.id
    memberCount = hub.memberCount
    self.waitingMemberCount = waitingMemberCount
    self.theme = theme
    titleLabel.stringValue = hub.name.isEmpty ? "Untitled Workspace" : hub.name
    titleLabel.font = theme.fontCaption
    titleLabel.font = NSFont.systemFont(ofSize: theme.fontSizeCaption, weight: .semibold)
    titleLabel.textColor = MosaicPalette.ink(on: hub.accent.rgba)

    let tileWord = hub.memberCount == 1 ? "tile" : "tiles"
    countLabel.stringValue = waitingMemberCount > 0
      ? "\(hub.memberCount) \(tileWord) · waiting \(waitingMemberCount)"
      : "\(hub.memberCount) \(tileWord)"
    countLabel.font = theme.fontCaption
    countLabel.textColor = MosaicPalette.ink(on: hub.accent.rgba)

    preferredWidth = Self.measuredWidth(
      for: hub,
      waitingMemberCount: waitingMemberCount,
      theme: theme
    )
    needsLayout = true
    needsDisplay = true
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer?.backgroundColor = nil
    CATransaction.commit()
    applyShape(accent: hub.accent.rgba)
  }

  public func clear() {
    hubID = nil
    waitingMemberCount = 0
    memberCount = 0
    isHidden = true
  }

  public override func layout() {
    super.layout()
    let inset = theme.spacingM
    let gap = theme.spacingS
    let countWidth = min(
      max(0, bounds.width - inset * 2 - gap),
      max(theme.spacingL * 2, textWidth(of: countLabel))
    )
    let titleWidth = max(0, bounds.width - inset * 2 - gap - countWidth)
    titleLabel.frame = CGRect(x: inset, y: 0, width: titleWidth, height: bounds.height)
    countLabel.frame = CGRect(
      x: titleLabel.frame.maxX + gap,
      y: 0,
      width: countWidth,
      height: bounds.height
    )
    pillLayer.frame = bounds
    waitingRingLayer.frame = bounds
    pillLayer.path = CGPath(
      roundedRect: bounds,
      cornerWidth: theme.cornerRadiusLarge,
      cornerHeight: theme.cornerRadiusLarge,
      transform: nil
    )
    let spread: CGFloat = waitingMemberCount > 0 ? 2 : 0
    waitingRingLayer.path = CGPath(
      roundedRect: bounds.insetBy(dx: spread / 2, dy: spread / 2),
      cornerWidth: theme.cornerRadiusLarge,
      cornerHeight: theme.cornerRadiusLarge,
      transform: nil
    )
  }

  private func applyShape(accent: MosaicRGBA) {
    let accentColor = NSColor(
      srgbRed: accent.red,
      green: accent.green,
      blue: accent.blue,
      alpha: 1
    )
    // The ink colour is chosen against the absolute workspace accent. Keep
    // that accent opaque here; applying alphaSelected would composite the
    // label against the canvas and defeat MosaicPalette.ink's contrast rule.
    pillLayer.fillColor = accentColor.cgColor
    pillLayer.strokeColor = accentColor.withAlphaComponent(theme.alphaStroke).cgColor
    pillLayer.lineWidth = 1
    if waitingMemberCount > 0 {
      waitingRingLayer.strokeColor = theme.colors.waiting.cgColor
      waitingRingLayer.lineWidth = 2.5
    } else {
      waitingRingLayer.strokeColor = nil
      waitingRingLayer.lineWidth = 0
    }
  }

  private func textWidth(of label: NSTextField) -> CGFloat {
    let font = label.font ?? theme.fontCaption
    return ceil(
      (label.stringValue as NSString).size(withAttributes: [.font: font]).width
    )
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
    public var visiblePortCount: Int

    public init(
      worldRecomputeCount: Int = 0,
      projectionPassCount: Int = 0,
      visibleHubCount: Int = 0,
      visibleWireCount: Int = 0,
      visiblePortCount: Int = 0
    ) {
      self.worldRecomputeCount = worldRecomputeCount
      self.projectionPassCount = projectionPassCount
      self.visibleHubCount = visibleHubCount
      self.visibleWireCount = visibleWireCount
      self.visiblePortCount = visiblePortCount
    }

    public var worldRecomputes: Int { worldRecomputeCount }
    public var projections: Int { projectionPassCount }
    public var visibleHubs: Int { visibleHubCount }
    public var visibleWires: Int { visibleWireCount }
    public var visiblePorts: Int { visiblePortCount }
  }

  public let harnessLayer = WorkspaceHarnessLayer()
  public let hubOverlay = WorkspaceHubOverlayView(frame: .zero)
  public var wireLayer: WorkspaceHarnessLayer { harnessLayer }

  /// Standalone controller instances are enabled by default for focused
  /// renderer tests. The canvas switches this off while legacy regions are the
  /// active presentation, so attention callbacks never reveal hidden harness
  /// chrome during the rollout.
  public var isEnabled = true {
    didSet {
      guard isEnabled != oldValue else { return }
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
        guard let self else { return }
        self.projectCurrentFrame()
        self.onAttentionChanged?()
      }
      projectCurrentFrame()
    }
  }

  deinit {
    guard let attention = oldAttention, let oldAttentionObserver else { return }
    MainActor.assumeIsolated {
      attention.unobserveAll(oldAttentionObserver)
    }
  }

  public var onAttentionChanged: (() -> Void)?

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
  private var hubViews: [UUID: WorkspaceHubView] = [:]

  public init(theme: MosaicTheme = .standard) {
    self.theme = theme
    superInitOverlay()
  }

  /// Installs one wire layer and one pass-through hub overlay. Calling this
  /// repeatedly is harmless and never creates duplicate harness layers.
  public func install(in view: NSView) {
    if !view.wantsLayer { view.wantsLayer = true }
    installedIn = view
    if harnessLayer.superlayer !== view.layer {
      harnessLayer.removeFromSuperlayer()
      view.layer?.addSublayer(harnessLayer)
    }
    harnessLayer.zPosition = -0.5
    harnessLayer.frame = view.bounds
    if hubOverlay.superview !== view {
      hubOverlay.removeFromSuperview()
      view.addSubview(hubOverlay)
    }
    hubOverlay.frame = view.bounds
    hubOverlay.autoresizingMask = [.width, .height]
    hubOverlay.isHidden = true
  }

  public func uninstall() {
    hubOverlay.removeFromSuperview()
    harnessLayer.removeFromSuperlayer()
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
    let fingerprint = GeometryFingerprint(workspaces: workspaces, nodes: nodes)
    // SceneDiff is intentionally broad because legacy host/region animation
    // needs every model insertion/removal/move. Harness geometry has a
    // narrower canonical gate below: free/orphan nodes and source ordering do
    // not belong to the cached relation graph, so the blanket flag must never
    // force a world-path walk.
    _ = diff
    let shouldResolve = forceGeometry || geometryFingerprint != fingerprint
    self.workspaceValues = workspaces
    self.nodes = nodes
    guard isEnabled else {
      // Legacy presentation remains the default rollout. Keep the latest
      // source values, but defer the path walk until harness mode is enabled.
      geometryFingerprint = nil
      return
    }
    if shouldResolve {
      resolveCurrentGeometry(fingerprint: fingerprint)
    } else {
      // Names and accents are presentation values. Refresh them in-place so
      // a title/color edit does not masquerade as a path recompute.
      let metadata = Dictionary(uniqueKeysWithValues: workspaces.map { ($0.id, $0) })
      worldScene.hubs = worldScene.hubs.map { hub in
        guard let workspace = metadata[hub.id] else { return hub }
        var updated = hub
        updated.name = workspace.name
        updated.accent = workspace.accent
        return updated
      }
    }
  }

  private func resolveCurrentGeometry(fingerprint: GeometryFingerprint? = nil) {
    let fingerprint = fingerprint ?? GeometryFingerprint(
      workspaces: workspaceValues,
      nodes: nodes
    )
    let previous = Dictionary(uniqueKeysWithValues: worldScene.wires.map { ($0.id, $0.edge) })
    worldScene = WorkspaceHarnessGeometry.resolve(
      workspaces: workspaceValues,
      nodes: nodes,
      previousPortEdges: previous
    )
    geometryFingerprint = fingerprint
    metrics.worldRecomputeCount += 1
  }

  public func apply(
    snapshot: CanvasSceneSnapshot,
    diff: SceneDiff? = nil,
    forceGeometry: Bool = false
  ) {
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
    currentPresenting = presenting
    projectCurrentFrame()
  }

  public var visibleHubViews: [WorkspaceHubView] {
    hubViews.values.filter { !$0.isHidden }
  }

  private func projectCurrentFrame() {
    guard isEnabled, !currentViewSize.isEmpty else {
      visibility = Visibility()
      harnessLayer.isHidden = true
      harnessLayer.clearCommands()
      hubOverlay.isHidden = true
      clearHubViews()
      metrics.visibleHubCount = 0
      metrics.visibleWireCount = 0
      metrics.visiblePortCount = 0
      return
    }
    guard !currentPresenting else {
      visibility = Visibility()
      harnessLayer.isHidden = true
      harnessLayer.clearCommands()
      hubOverlay.isHidden = true
      clearHubViews()
      metrics.projectionPassCount += 1
      metrics.visibleHubCount = 0
      metrics.visibleWireCount = 0
      metrics.visiblePortCount = 0
      return
    }

    let waiting = Set(attention?.allWaitingIDs() ?? [])
    visibility = WorkspaceHarnessGeometry.visible(
      in: worldScene,
      nodes: nodes,
      viewport: currentViewport,
      viewSize: currentViewSize,
      selection: currentSelection,
      focusedNodeID: currentFocusedNodeID,
      waitingNodeIDs: waiting,
      isOverviewing: currentOverviewing,
      cullMargin: 64,
      hubWidths: measuredHubWidths(waiting: waiting)
    )
    let transform = CanvasTransform(viewport: currentViewport, viewSize: currentViewSize)
    var commands: [WorkspaceHarnessWireCommand] = []
    commands.reserveCapacity(visibility.wires.count)
    let workspaceByID = Dictionary(uniqueKeysWithValues: workspaceValues.map { ($0.id, $0) })
    for wire in visibility.wires {
      guard let workspace = workspaceByID[wire.workspaceID] else { continue }
      let waitingWire = waiting.contains(wire.nodeID)
      let color: CGColor
      if waitingWire {
        color = theme.colors.waiting.cgColor
      } else {
        let accent = workspace.accent.rgba
        color = NSColor(
          srgbRed: accent.red,
          green: accent.green,
          blue: accent.blue,
          alpha: theme.alphaStroke
        ).cgColor
      }
      commands.append(
        WorkspaceHarnessWireCommand(
          curve: transform.curve(for: wire.curve),
          color: color,
          lineWidth: waitingWire ? 3 : 1.5,
          isWaiting: waitingWire
        )
      )
    }
    harnessLayer.frame = installedIn?.bounds ?? harnessLayer.frame
    harnessLayer.isHidden = false
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    harnessLayer.setCommands(
      commands,
      scale: installedIn?.window?.backingScaleFactor ?? 2
    )
    CATransaction.commit()
    layoutHubViews(transform: transform, waiting: waiting)
    metrics.projectionPassCount += 1
    metrics.visibleHubCount = visibility.hubs.count
    metrics.visibleWireCount = visibility.wires.count
    metrics.visiblePortCount = visibility.portIDs.count
  }

  private func layoutHubViews(transform: CanvasTransform, waiting: Set<CanvasNodeID>) {
    hubOverlay.isHidden = false
    let visibleIDs = Set(visibility.hubs.map(\.id))
    for (id, view) in hubViews where !visibleIDs.contains(id) {
      view.isHidden = true
    }
    let backing = installedIn?.window?.backingScaleFactor ?? 2
    for hub in visibility.hubs {
      let view = hubViews[hub.id] ?? makeHubView(id: hub.id)
      let waitingCount = hub.memberIDs.filter { waiting.contains($0) }.count
      view.update(hub: hub, waitingMemberCount: waitingCount, theme: theme)
      view.isHidden = false
      view.frame = CGRect(
        x: transform.viewPoint(for: hub.anchor).x - view.intrinsicContentSize.width / 2,
        y: transform.viewPoint(for: hub.anchor).y - theme.controlHeight / 2,
        width: view.intrinsicContentSize.width,
        height: theme.controlHeight
      ).alignedToBackingScale(backing)
      // `update` marks the pill for layout before its frame is assigned. A
      // zero-sized first pass would otherwise leave both labels at their
      // fallback 4-point width in a newly created hub view.
      view.layoutSubtreeIfNeeded()
    }
  }

  private func measuredHubWidths(waiting: Set<CanvasNodeID>) -> [UUID: Double] {
    Dictionary(uniqueKeysWithValues: worldScene.hubs.map { hub in
      let waitingCount = hub.memberIDs.filter { waiting.contains($0) }.count
      return (
        hub.id,
        Double(
          WorkspaceHubView.measuredWidth(
            for: hub,
            waitingMemberCount: waitingCount,
            theme: theme
          )
        )
      )
    })
  }

  private func makeHubView(id: UUID) -> WorkspaceHubView {
    let view = WorkspaceHubView(frame: .zero)
    hubViews[id] = view
    hubOverlay.addSubview(view)
    return view
  }

  private func clearHubViews() {
    for view in hubViews.values { view.isHidden = true }
  }

  private func restyleHubs() {
    guard !currentViewSize.isEmpty else { return }
    projectCurrentFrame()
  }

  private func superInitOverlay() {
    hubOverlay.wantsLayer = false
    hubOverlay.autoresizingMask = [.width, .height]
  }
}

@MainActor
public final class WorkspaceHubOverlayView: NSView {
  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
  }

  @available(*, unavailable)
  public required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override var isFlipped: Bool { true }

  public override func hitTest(_ point: NSPoint) -> NSView? { nil }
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

private extension CGRect {
  func alignedToBackingScale(_ scale: CGFloat) -> CGRect {
    let scale = max(1, scale)
    return CGRect(
      x: (origin.x * scale).rounded() / scale,
      y: (origin.y * scale).rounded() / scale,
      width: max(1 / scale, (width * scale).rounded() / scale),
      height: max(1 / scale, (height * scale).rounded() / scale)
    )
  }
}
