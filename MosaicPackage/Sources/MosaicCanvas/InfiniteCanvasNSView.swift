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

  public var workspaceRendererMode: WorkspaceRendererMode = InfiniteCanvasNSView.defaultWorkspaceRendererMode {
    didSet {
      guard workspaceRendererMode != oldValue else { return }
      updateWorkspaceRendererMode()
      onWorkspaceRendererModeChanged?(workspaceRendererMode)
    }
  }

  public var onWorkspaceRendererModeChanged: ((WorkspaceRendererMode) -> Void)?

  private let workspaceHarness = WorkspaceHarnessController()
#if DEBUG
  private var zoomAggregation = WorkspaceZoomAggregation()
  private var zoomAggregatedWorkspaceIDs: Set<UUID> = []
  private var pendingCircleClick: (id: UUID, point: CGPoint, cancelled: Bool, dragging: Bool)?
  private var circleConnectionDragActive = false
  private var pendingCircleRadialClick: (id: UUID, start: CGPoint, cancelled: Bool)?
  private(set) var cameraUpdateMilliseconds: [Double] = []
#endif

  public var workspaceHarnessController: WorkspaceHarnessController {
    workspaceHarness
  }

  public var workspaceHubPresentation: WorkspaceHubRuntimePresentation = .empty {
    didSet {
      guard workspaceHubPresentation != oldValue else { return }
      workspaceHarness.presentation = workspaceHubPresentation
      refreshSuppressedWorkspaceMembers()
      releaseNewlySuppressedNodePresentation()
      syncWorkspaceHarnessProjection()
      syncHostViews()
      onSceneUpdated?(currentSnapshot)
    }
  }

  /// The session store backing terminal tiles, if the factory provides one.
  public var terminalSessions: TerminalSessionStore {
    (contentFactory as? DefaultCanvasNodeContentFactory)?.terminalSessions
      ?? TerminalSessionStore()
  }

  /// The capture store backing window-stream tiles, if the factory provides one.
  public var windowStreams: WindowStreamSessionStore {
    (contentFactory as? DefaultCanvasNodeContentFactory)?.windowStreams
      ?? WindowStreamSessionStore()
  }

  /// The page store backing web tiles, if the factory provides one.
  public var webSessions: WebSessionStore {
    (contentFactory as? DefaultCanvasNodeContentFactory)?.webSessions
      ?? WebSessionStore()
  }

  /// The expansion store backing files tiles, if the factory provides one.
  public var filesSessions: FilesSessionStore {
    (contentFactory as? DefaultCanvasNodeContentFactory)?.filesSessions
      ?? FilesSessionStore()
  }
  public var theme: MosaicTheme = .standard {
    didSet {
      guard theme != oldValue else { return }
      applyThemeColors()
      redrawBackground()
      redrawRegions()
      syncHostViews()
    }
  }

  public var soundtrackPoster: NSImage? {
    didSet {
      guard soundtrackPoster !== oldValue else { return }
      soundtrackPosterLayer.contents = soundtrackPoster.flatMap(Self.layerContents(from:))
      syncSoundtrackPoster()
    }
  }

  var isSoundtrackPosterVisible: Bool {
    !soundtrackPosterLayer.isHidden && soundtrackPosterLayer.contents != nil
  }

  /// The room's current workspace, so its region can draw a border distinct
  /// from the others. Set from above — `AppFeature` owns this, not the canvas —
  /// mirroring how `terminalSessions.useWorkingDirectory` is pushed down rather
  /// than duplicated into `CanvasFeature.State`.
  public var activeWorkspaceID: UUID? {
    didSet {
      guard activeWorkspaceID != oldValue else { return }
      redrawRegions()
      onSceneUpdated?(currentSnapshot)
    }
  }

  private var snapshot = CanvasSceneSnapshot()
  private var transform = CanvasTransform()
  private var spatialGrid = SpatialGrid(cellSize: 512)
  private var spatialIndex = SpatialGrid.Index()

  private var hostViews: [CanvasNodeID: CanvasNodeHostView] = [:]
  private var suppressedNodeIDs: Set<CanvasNodeID> = []
  /// Hosts fading out after a model delete — kept until the animation ends so
  /// they are not reaped mid-flight by a later cull pass.
  private var departingHostViews: [CanvasNodeID: CanvasNodeHostView] = [:]
  private var isInteracting = false
  private var cameraAnimation: Timer?
  private var spaceKeyDown = false

  /// Duration for snapshot-driven enter/exit/frame animations. Zero disables
  /// motion (useful in tests). Interactive gestures never use this path.
  public var sceneAnimationDuration: TimeInterval = 0.22

  var attachedHostCount: Int {
    cameraHostContainer.subviews.filter { $0 is CanvasNodeHostView }.count
  }

  var departingHostCount: Int { departingHostViews.count }

  func syncCameraHostsForTesting() {
    syncHostsForCamera()
  }

  private var panStartViewPoint: CGPoint?
  private var panStartViewport: CanvasViewport?

  private var dragNodeIDs: Set<CanvasNodeID> = []
  private var dragStartWorldPoint: CanvasPoint?
  private var dragStartFrames: [CanvasNodeID: CanvasRect] = [:]

  private var viewportSettleWorkItem: DispatchWorkItem?
  private let viewportSettleDelay: TimeInterval = 0.12
  private var interactiveScenePublishWorkItem: DispatchWorkItem?
  private let interactiveScenePublishInterval: TimeInterval = 1.0 / 20.0
  /// Zoom at the start of the current camera gesture. Settle only re-runs a
  /// full host sync when zoom actually changed — a pan-only pause must not
  /// thrash every tile's Auto Layout (that read as a big jolt when scrolling
  /// stopped, even with the button still held).
  private var cameraGestureStartZoom: Double?

  /// A control-click can arrive via both `menu(for:)` and `mouseDown`
  /// depending on how the window routes it; present once per event.
  private var lastContextMenuEvent: (timestamp: TimeInterval, number: Int)?

  /// Set on mouse-down over a tile, resolved on mouse-up: a click activates the
  /// tile, a drag moves it.
  private var pendingActivationNodeID: CanvasNodeID?
  private var mouseDownViewPoint: CGPoint?
  /// Set when the pending click was a shift-click. Extending a selection must
  /// never activate the tile: activation collapses the selection to one node,
  /// which would undo the extension the click just made.
  private var pendingActivationExtendsSelection = false
  private var pendingActivationWasAlreadySelected = false
  private var pendingCommandClickSelection: Set<CanvasNodeID>?
  private var mouseDownWasTitleBar = false
  /// Movement beyond this counts as a drag rather than a click.
  private let dragActivationSlop: CGFloat = 3
  private var pendingOverviewPickID: CanvasNodeID?

  /// Region under the tiles being dragged, highlighted as a drop target.
  private var dropTargetRegionID: UUID?
  private var wireDragActive = false
  private static let wireAgentPrefix = "mosaic.agent."

  private var resizeNodeID: CanvasNodeID?
  private var resizeStartFrame: CanvasRect?
  private var resizeStartWorldPoint: CanvasPoint?
  /// Bottom-right grab area, in world units so it scales with the tile.
  private let resizeHandleSize: Double = 16
  private let minimumNodeSize = CanvasNode.minimumSize

  /// View-level hooks for sibling chrome inside `CanvasWorkspaceNSView` —
  /// deliberately not part of `callbacks`, which belong to the feature layer.
  /// A click on the canvas (outside the chrome card) collapses the chrome
  /// card; scene updates keep the minimap in step, including mid-pan frames
  /// the store never sees. Esc asks `onEscapeChrome` first — true means the
  /// chrome consumed it.
  public var onCanvasFloorClick: (() -> Void)?
  public var onEscapeChrome: (() -> Bool)?
  public var onSceneUpdated: ((CanvasSceneSnapshot) -> Void)?

  /// A ⌘-drag in flight: the sketch of a new workspace.
  private var marqueeStartWorldPoint: CanvasPoint?
  private var marqueeWorldRect: CanvasRect?
  private var marqueeInitialSelection: Set<CanvasNodeID> = []

  /// Region being moved or resized. Regions are drawn under the tiles, so they
  /// only ever get a gesture no tile wanted.
  private var regionDragID: UUID?
  private var regionDragStartFrame: CanvasRect?
  private var regionDragStartWorldPoint: CanvasPoint?
  private var regionIsResizing = false
  /// Tiles a region move carries with it, and where each started.
  /// Bigger than a tile's: a region is bigger, and its corner is easier to miss.
  private let regionResizeHandleSize: Double = 20
  private let minimumRegionSize = CanvasSize(width: 240, height: 180)

  /// Height of the header bar a fullscreen workspace draws across the top of
  /// the viewport, in view points — presentation chrome, not world geometry.
  private let maximizeHeaderHeight: CGFloat = 38
  /// Chrome shown only while a maximize presentation is up. Always in the view
  /// tree, hidden when inactive, and kept above every tile host.
  private let maximizeHeader = MaximizeHeaderView(frame: .zero)

  private let regionButtonSize: Double = 18
  private let regionButtonGap: Double = 4
  private let regionButtonTrailingPadding: Double = 8

  /// Strip along the top of a region, which is its drag handle. It is the same
  /// band `WorkspaceLayout` keeps clear for the name, so grabbing a region never
  /// competes with a tile inside it.
  private func regionTitleBarRect(of region: CanvasWorkspaceRegion) -> CanvasRect {
    CanvasRect(
      x: region.frame.minX,
      y: region.frame.minY,
      width: region.frame.width,
      height: min(WorkspaceLayout.titleInset, region.frame.height)
    )
  }

  private func regionResizeHandleRect(of region: CanvasWorkspaceRegion) -> CanvasRect {
    CanvasRect(
      x: region.frame.maxX - regionResizeHandleSize,
      y: region.frame.maxY - regionResizeHandleSize,
      width: regionResizeHandleSize,
      height: regionResizeHandleSize
    )
  }

  /// Top-right of the title strip, mirroring where a tile's own buttons sit.
  private func regionCloseButtonRect(of region: CanvasWorkspaceRegion) -> CanvasRect {
    CanvasRect(
      x: region.frame.maxX - regionButtonTrailingPadding - regionButtonSize,
      y: region.frame.minY + (WorkspaceLayout.titleInset - regionButtonSize) / 2,
      width: regionButtonSize,
      height: regionButtonSize
    )
  }

  private func regionMaximizeButtonRect(of region: CanvasWorkspaceRegion) -> CanvasRect {
    let close = regionCloseButtonRect(of: region)
    return CanvasRect(
      x: close.minX - regionButtonGap - regionButtonSize,
      y: close.minY,
      width: regionButtonSize,
      height: regionButtonSize
    )
  }

  /// The gear: the region's right-click menu, one click away.
  private func regionSettingsButtonRect(of region: CanvasWorkspaceRegion) -> CanvasRect {
    let maximize = regionMaximizeButtonRect(of: region)
    return CanvasRect(
      x: maximize.minX - regionButtonGap - regionButtonSize,
      y: maximize.minY,
      width: regionButtonSize,
      height: regionButtonSize
    )
  }

  /// The grid: straight to the layout picker.
  private func regionLayoutButtonRect(of region: CanvasWorkspaceRegion) -> CanvasRect {
    let settings = regionSettingsButtonRect(of: region)
    return CanvasRect(
      x: settings.minX - regionButtonGap - regionButtonSize,
      y: settings.minY,
      width: regionButtonSize,
      height: regionButtonSize
    )
  }

  /// Topmost region whose resize corner contains `worldPoint`. Unplaced
  /// regions (zero frame) have no presence on the canvas, so they never hit.
  private func hitTestRegionResizeHandle(at worldPoint: CanvasPoint) -> CanvasWorkspaceRegion? {
    snapshot.workspaces.last {
      !$0.frame.isEmpty && regionResizeHandleRect(of: $0).contains(worldPoint)
    }
  }

  /// Topmost region whose title strip contains `worldPoint`.
  private func hitTestRegionTitleBar(at worldPoint: CanvasPoint) -> CanvasWorkspaceRegion? {
    snapshot.workspaces.last {
      !$0.frame.isEmpty && regionTitleBarRect(of: $0).contains(worldPoint)
    }
  }

  private func hitTestRegionButton(
    _ rect: (CanvasWorkspaceRegion) -> CanvasRect,
    at worldPoint: CanvasPoint
  ) -> CanvasWorkspaceRegion? {
    snapshot.workspaces.last { !$0.frame.isEmpty && rect($0).contains(worldPoint) }
  }

  /// The tile whose resize handle contains `worldPoint`, topmost first.
  private func hitTestResizeHandle(at worldPoint: CanvasPoint) -> CanvasNode? {
    snapshot.nodes.last { node in
      guard isNodePresented(node.id) else { return false }
      let handle = CanvasRect(
        x: node.frame.maxX - resizeHandleSize,
        y: node.frame.maxY - resizeHandleSize,
        width: resizeHandleSize,
        height: resizeHandleSize
      )
      return handle.contains(worldPoint)
    }
  }

  private let soundtrackPosterLayer = CALayer()
  private let backgroundLayer = CALayer()
  /// Workspace regions live between the background and the tiles.
  private let regionLayer = CALayer()
  private let guideLayer = CALayer()
  private let marqueeLayer = CAShapeLayer()
  private var alignmentGuides: [AlignmentGuide] = []
  /// Parent for tile hosts (keeps z-order above the region CALayer stack).
  private let cameraHostContainer = CameraHostContainerView(frame: .zero)

  private static var defaultWorkspaceRendererMode: WorkspaceRendererMode {
#if DEBUG
    let arguments = ProcessInfo.processInfo.arguments
    guard let flag = arguments.firstIndex(of: "-MosaicDebugWorkspaceRenderer") else {
      return .legacyRegions
    }
    let next = arguments.index(after: flag)
    guard next < arguments.endIndex else { return .legacyRegions }
    return arguments[next].lowercased() == "harness" ? .harness : .legacyRegions
#else
    return .legacyRegions
#endif
  }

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

    soundtrackPosterLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
    soundtrackPosterLayer.zPosition = -1.5
    soundtrackPosterLayer.contentsGravity = .resizeAspectFill
    soundtrackPosterLayer.opacity = 0.42
    soundtrackPosterLayer.masksToBounds = true
    soundtrackPosterLayer.isHidden = true
    layer?.addSublayer(soundtrackPosterLayer)
    backgroundLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
    backgroundLayer.zPosition = -1
    layer?.addSublayer(backgroundLayer)
    regionLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
    layer?.addSublayer(regionLayer)
    guideLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
    guideLayer.zPosition = 1
    layer?.addSublayer(guideLayer)

    marqueeLayer.lineWidth = 1
    marqueeLayer.lineDashPattern = [4, 3]
    marqueeLayer.isHidden = true
    layer?.addSublayer(marqueeLayer)

    cameraHostContainer.wantsLayer = true
    cameraHostContainer.layerUsesCoreImageFilters = false
    cameraHostContainer.autoresizingMask = [.width, .height]
    cameraHostContainer.frame = bounds
    addSubview(cameraHostContainer)

    workspaceHarness.theme = theme
    workspaceHarness.onAttentionChanged = { [weak self] in
      self?.syncWorkspaceHarnessPorts()
    }
    workspaceHarness.onWorkspaceSelected = { [weak self] id in
      self?.callbacks.workspaceHubSelected(id)
    }
    workspaceHarness.onWorkspaceNavigationRequested = { [weak self] id in
      self?.callbacks.workspaceHubNavigationRequested(id)
    }
    workspaceHarness.onWorkspaceAnchorCommitted = { [weak self] id, anchor, memberFrames in
      self?.callbacks.workspaceHubAnchorCommitted(id, anchor, memberFrames)
    }
    workspaceHarness.onWorkspaceFocusExitRequested = { [weak self] in
      self?.callbacks.workspaceHubFocusExitRequested()
    }
    workspaceHarness.onFoldToggleRequested = { [weak self] id in
      self?.callbacks.workspaceFoldToggleRequested(id)
    }
    workspaceHarness.onMemberNavigationRequested = { [weak self] id, nodeID in
      self?.callbacks.workspaceMemberNavigationRequested(id, nodeID)
    }
    workspaceHarness.onMemberRevealToggleRequested = { [weak self] id, nodeID in
      self?.callbacks.workspaceMemberRevealToggleRequested(id, nodeID)
    }
    workspaceHarness.onMemberMenuRequested = { [weak self] id, nodeID, event in
      self?.callbacks.workspaceMemberMenuRequested(id, nodeID, event)
    }
    workspaceHarness.onOverviewWorkspacePickRequested = { [weak self] id in
      self?.callbacks.overviewWorkspacePickRequested(id)
    }
    workspaceHarness.onWorkspaceMembershipAssigned = { [weak self] ids, workspaceID, frames in
      guard let self else { return }
      self.callbacks.workspaceDropCommitted(
        ids, workspaceID, frames, self.snapshot.workspaces
      )
      self.callbacks.workspaceMembershipChanged(ids, workspaceID, frames)
    }
    workspaceHarness.onWireCreateAtBlank = { [weak self] workspaceID, point, event in
      self?.presentWireCreateMenu(workspaceID: workspaceID, at: point, event: event)
    }
    workspaceHarness.onQuickAdd = { [weak self] workspaceID, kind, agent in
      guard let self else { return }
      if kind == .agent, agent == nil {
        self.presentHubAgentQuickAdd(workspaceID: workspaceID)
        return
      }
      self.callbacks.wireCreateTileRequested(kind, agent, .zero, workspaceID)
    }
    workspaceHarness.onTransientMemberFramesChanged = { [weak self] updates in
      guard let self else { return }
      let byID = Dictionary(uniqueKeysWithValues: updates.map { ($0.id, $0.frame) })
      self.snapshot.nodes = self.snapshot.nodes.map { node in
        guard let frame = byID[node.id] else { return node }
        var updated = node
        updated.frame = frame
        return updated
      }
      self.rebuildSpatialIndex()
      self.syncHostViews()
    }
    workspaceHarness.previewTextProvider = { [weak self] id in
      guard let self, let node = self.snapshot.nodes.first(where: { $0.id == id }) else {
        return nil
      }
      return self.passivePreviewText(for: node)
    }
    workspaceHarness.install(in: self)
    workspaceHarness.isEnabled = workspaceRendererMode == .harness

    maximizeHeader.isHidden = true
    addSubview(maximizeHeader)

    allowedTouchTypes = [.indirect]
    registerForDraggedTypes(CanvasFileDrop.acceptedTypes)
    applyThemeColors()
  }

  // MARK: - Dropping images in from outside

  public override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
    draggingUpdated(sender)
  }

  public override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
    guard CanvasFileDrop.canRead(sender.draggingPasteboard) else { return [] }
    highlightRegion(under: sender.draggingLocation)
    return .copy
  }

  public override func draggingExited(_ sender: (any NSDraggingInfo)?) {
    clearDropTarget()
  }

  public override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
    clearDropTarget()
    let viewPoint = convert(sender.draggingLocation, from: nil)
    switch CanvasFileDrop.classify(sender.draggingPasteboard) {
    case let .files(files), let .images(files):
      dropFiles(files, atViewPoint: viewPoint)
      return true
    case let .pages(pages):
      dropPages(pages, atViewPoint: viewPoint)
      return true
    case nil:
      return false
    }
  }

  /// Split out so the drop can be driven without synthesising an AppKit drag.
  func dropFiles(_ files: [DroppedFile], atViewPoint viewPoint: NSPoint) {
    callbacks.filesDropped(files, transform.worldPoint(for: viewPoint))
  }

  func dropPages(_ pages: [WebAddress], atViewPoint viewPoint: NSPoint) {
    callbacks.pagesDropped(pages, transform.worldPoint(for: viewPoint))
  }

  @objc
  public func paste(_ sender: Any?) {
    _ = applyPasteboard(NSPasteboard.general)
  }

  @discardableResult
  func applyPasteboard(_ pasteboard: NSPasteboard) -> Bool {
    let world = snapshot.viewport.center
    switch CanvasFileDrop.classify(pasteboard) {
    case let .files(files), let .images(files):
      callbacks.filesDropped(files, world)
      return true
    case let .pages(pages):
      callbacks.pagesDropped(pages, world)
      return true
    case nil:
      let text = pasteboard.string(forType: .string)?
        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      guard !text.isEmpty else { return false }
      callbacks.textPasted(text, world)
      return true
    }
  }

  private func highlightRegion(under windowPoint: NSPoint) {
    let world = transform.worldPoint(for: convert(windowPoint, from: nil))
    let target = snapshot.workspaces.region(
      containing: CanvasRect(x: world.x, y: world.y, width: 1, height: 1)
    )?.id
    guard target != dropTargetRegionID else { return }
    dropTargetRegionID = target
    redrawRegions()
  }

  private func clearDropTarget() {
    guard dropTargetRegionID != nil else { return }
    dropTargetRegionID = nil
    redrawRegions()
  }

  private func applyThemeColors() {
    workspaceHarness.theme = theme
    withEffectiveAppearance {
      layer?.backgroundColor = theme.colors.canvasBackground.cgColor
      marqueeLayer.fillColor = theme.colors.accentMuted.cgColor
      marqueeLayer.strokeColor = theme.colors.accent.cgColor
    }
    configureFactory()
  }

  private func configureFactory() {
    workspaceHarness.attention = (contentFactory as? DefaultCanvasNodeContentFactory)?.terminalSessions.attention
    workspaceHarness.onAttentionChanged = { [weak self] in
      self?.syncWorkspaceHarnessPorts()
    }
    guard let factory = contentFactory as? DefaultCanvasNodeContentFactory else { return }
    factory.theme = theme
    factory.selection = snapshot.selection
    factory.onNoteContentChange = { [weak self] id, content in
      guard let self else { return }
      // Keep the local snapshot in step so a later re-render doesn't resurrect
      // stale text under the caret — and hug a text tile now, without waiting
      // for the store echo that Observation can skip on in-place node writes.
      self.applyLocalNoteContent(id, content)
      self.callbacks.nodeContentChanged(id, content)
    }
    factory.onNoteEndEditing = { [weak self] _ in
      self?.endEditing()
    }
    factory.onStickyColorChange = { [weak self] id, color in
      guard let self else { return }
      // Same echo as note text: the swatch already shows the new color, and a
      // re-render must not flash the old one back while the store round-trips.
      if let index = self.snapshot.nodes.firstIndex(where: { $0.id == id }) {
        self.snapshot.nodes[index].stickyColor = color
      }
      self.callbacks.stickyColorChanged(id, color)
    }
    factory.onFilesStateChange = { [weak self] id, content in
      guard let self else { return }
      if let index = self.snapshot.nodes.firstIndex(where: { $0.id == id }) {
        self.snapshot.nodes[index].content = content
      }
      self.callbacks.nodeContentChanged(id, content)
    }
    factory.onPathFocused = { [weak self] id, path in
      self?.callbacks.pathFocused(id, path)
    }
    // A terminal inherits the explicit workspace folder; a free tile falls
    // back to the room's default.
    factory.workingDirectoryForNode = { [weak self] id in
      guard let self,
        let node = self.snapshot.nodes.first(where: { $0.id == id })
      else { return nil }
      return TileDirectory.inherited(
        node: node,
        workspaces: self.snapshot.workspaces.map(\.workspace),
        room: self.filesSessions.defaultDirectory
      )
    }
    factory.boundAgentSessionIDs = { [weak self] in
      guard let self else { return [] }
      return Set(self.snapshot.nodes.compactMap(\.agentConfiguration?.sessionID))
    }
    factory.gitPlacementContext = { [weak self] id in
      guard let self,
        let node = self.snapshot.nodes.first(where: { $0.id == id })
      else { return GitPlacementContext() }
      let region = node.workspaceID.flatMap { id in
        self.snapshot.workspaces.first(where: { $0.id == id })
      }
      let gitWorkspaces = self.snapshot.workspaces.compactMap { workspace -> GitWorkspaceCandidate? in
        guard let path = workspace.directoryPath, GitInspect.isRepository(at: path) else {
          return nil
        }
        return GitWorkspaceCandidate(id: workspace.id, name: workspace.name)
      }
      return GitPlacementContext(
        currentWorkspaceID: region?.id,
        gitWorkspaces: gitWorkspaces
      )
    }
    factory.onGitFollowContainer = { [weak self] id in
      self?.callbacks.gitFollowContainer(id)
    }
    factory.onGitMoveIntoWorkspace = { [weak self] id, workspaceID in
      self?.callbacks.gitMoveIntoWorkspace(id, workspaceID)
    }
    factory.onGitBindContainer = { [weak self] id in
      self?.callbacks.gitBindContainer(id)
    }
    factory.onNodeMaximizeToggleRequested = { [weak self] id in
      self?.callbacks.maximizeToggleRequested(id)
    }
    factory.onNodeCloseRequested = { [weak self] id in
      self?.callbacks.closeNodeRequested(id)
    }
    factory.onNodeSettingsRequested = { [weak self] id in
      self?.callbacks.nodeSettingsRequested(id)
    }
    factory.onNodeChooseWindowRequested = { [weak self] id in
      self?.callbacks.nodeChooseWindowRequested(id)
    }
    factory.onWebAddressSubmitted = { [weak self] id, address in
      guard let self else { return }
      // Keep the local snapshot in step so a re-render does not resurrect the
      // previous homepage under a page that just navigated.
      if let index = self.snapshot.nodes.firstIndex(where: { $0.id == id }) {
        self.snapshot.nodes[index].content = address.contentValue
      }
      self.callbacks.webAddressSubmitted(id, address)
    }
    factory.onWebEndEditing = { [weak self] _ in
      self?.endEditing()
    }
    factory.onCopiedToPasteboard = { [weak self] in
      self?.callbacks.copiedToPasteboard()
    }
    // Esc from a focused WKWebView is swallowed by WebKit; the store's local
    // monitor surfaces it here so fullscreen and focus exit still work.
    factory.webSessions.onEscape = { [weak self] id in
      guard let self, self.snapshot.focusedNodeID == id else { return }
      self.endEditing()
    }
  }

  private func updateWorkspaceRendererMode() {
    workspaceHarness.isEnabled = workspaceRendererMode == .harness
    refreshSuppressedWorkspaceMembers()
    releaseNewlySuppressedNodePresentation()
    workspaceHarness.theme = theme
    if workspaceRendererMode == .harness {
      workspaceHarness.install(in: self)
    }
    redrawRegions()
    syncWorkspaceHarnessProjection()
    if workspaceRendererMode != .harness {
      clearWorkspacePorts()
    }
    syncHostViews()
  }

  private func syncWorkspaceHarnessProjection() {
    guard workspaceRendererMode == .harness else {
      clearWorkspacePorts()
      return
    }
    transform.viewSize = CanvasSize(width: bounds.width, height: bounds.height)
#if DEBUG
    workspaceHarness.circleAggregatedWorkspaceIDs = zoomAggregatedWorkspaceIDs
#endif
    // During a local drag the canvas snapshot owns the transient frame until
    // mouse-up persistence. Compare that source fingerprint before projecting
    // so a wire follows the tile without making camera work rebuild content.
    workspaceHarness.refreshGeometryIfNeeded(
      workspaces: snapshot.workspaces.map(\.workspace),
      nodes: snapshot.nodes
    )
    workspaceHarness.project(
      viewport: transform.viewport,
      viewSize: transform.viewSize,
      selection: snapshot.selection,
      focusedNodeID: snapshot.focusedNodeID,
      isOverviewing: snapshot.isOverviewing,
      isPresenting: maximizePresentation() != nil
    )
    syncWorkspaceHarnessPorts()
  }

  private func syncWorkspaceHarnessPorts() {
    guard workspaceRendererMode == .harness, !workspaceHarness.isCirclePreview, maximizePresentation() == nil else {
      clearWorkspacePorts()
      return
    }
    let waiting = Set(workspaceHarness.attention?.allWaitingIDs() ?? [])
    let workspaceByID = Dictionary(uniqueKeysWithValues: snapshot.workspaces.map { ($0.id, $0) })
    let visiblePorts = workspaceHarness.visibility.portIDs
    for (id, host) in hostViews {
      guard let node = snapshot.nodes.first(where: { $0.id == id }),
        let workspaceID = node.workspaceID,
        let workspace = workspaceByID[workspaceID]
      else {
        host.updateWorkspacePort(nil)
        continue
      }
      let connection = ConnectionID(workspaceID: workspaceID, nodeID: id)
      guard visiblePorts.contains(connection),
        let edge = workspaceHarness.worldScene.portEdges[connection]
      else {
        host.updateWorkspacePort(nil)
        continue
      }
      let lagging = workspaceHubPresentation.laggingMemberIDs.contains(id)
      let status = workspaceHarness.attention?.status(for: id) ?? .quiet
      let lamp = WorkspacePortLamp.resolve(
        status: status,
        isDirectoryLagging: lagging,
        kind: node.kind
      )
      host.updateWorkspacePort(
        edge,
        accent: workspace.accent,
        waiting: waiting.contains(id),
        directoryLagging: lagging,
        lamp: lamp
      )
    }
  }

  private func clearWorkspacePorts() {
    for host in Array(hostViews.values) + Array(departingHostViews.values) {
      host.updateWorkspacePort(nil)
    }
  }

  private func hitTestWorkspaceTilePort(at viewPoint: CGPoint) -> (nodeID: CanvasNodeID, edge: PortEdge)? {
    guard !workspaceHarness.isCirclePreview else { return nil }
    var best: (CanvasNodeID, PortEdge, CGFloat)?
    for (id, host) in hostViews {
      guard let edge = host.workspacePortEdgeForHitTest,
        let center = host.workspacePortCenterInCanvas(self)
      else { continue }
      let distance = hypot(viewPoint.x - center.x, viewPoint.y - center.y)
      guard distance <= 12 else { continue }
      if best == nil || distance < best!.2 {
        best = (id, edge, distance)
      }
    }
    guard let best else { return nil }
    return (best.0, best.1)
  }

  private func presentHubAgentQuickAdd(workspaceID: UUID) {
    let entries: [MosaicContextMenuEntry] = AgentTool.allCases.map {
      .item(MosaicContextMenuItem(
        id: "\(Self.wireAgentPrefix)\($0.rawValue)",
        title: $0.title,
        systemImage: $0.systemImage
      ))
    }
    let locationInWindow =
      window?.convertPoint(fromScreen: NSEvent.mouseLocation)
      ?? convert(NSEvent.mouseLocation, from: nil)
    guard let event = NSEvent.mouseEvent(
      with: .leftMouseUp,
      location: locationInWindow,
      modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window?.windowNumber ?? 0,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: 1
    ) else { return }
    MosaicContextMenu.present(
      entries: entries,
      showsSearch: false,
      highlightsFirstItem: true,
      theme: theme,
      relativeTo: self,
      event: event,
      onSelect: { [weak self] id in
        guard let self,
          id.hasPrefix(Self.wireAgentPrefix),
          let tool = AgentTool(rawValue: String(id.dropFirst(Self.wireAgentPrefix.count)))
        else { return }
        self.callbacks.wireCreateTileRequested(.agent, tool, .zero, workspaceID)
      },
      onDismiss: nil
    )
  }

  private func presentWireCreateMenu(
    workspaceID: UUID,
    at point: CanvasPoint,
    event: NSEvent?,
    circleOrigin: Bool = false
  ) {
    let entries: [MosaicContextMenuEntry] = (circleOrigin ? [
      .item(MosaicContextMenuItem(id: CanvasNodeKind.note.rawValue, title: "Note", systemImage: CanvasNodeKind.note.systemImage)),
    ] : []) + [
      .item(MosaicContextMenuItem(
        id: CanvasNodeKind.terminal.rawValue,
        title: "Shell",
        systemImage: "terminal"
      )),
      .item(MosaicContextMenuItem(
        id: "wire.agent",
        title: "Agent",
        systemImage: "cpu",
        submenu: AgentTool.allCases.map {
          .item(MosaicContextMenuItem(
            id: "\(Self.wireAgentPrefix)\($0.rawValue)",
            title: $0.title,
            systemImage: $0.systemImage
          ))
        }
      )),
      .item(MosaicContextMenuItem(
        id: CanvasNodeKind.files.rawValue,
        title: "Files",
        systemImage: "folder"
      )),
      .item(MosaicContextMenuItem(
        id: CanvasNodeKind.git.rawValue,
        title: "Git",
        systemImage: "point.topleft.down.to.point.bottomright.curvepath"
      )),
    ]
    let anchorEvent = event ?? NSEvent.mouseEvent(
      with: .leftMouseUp,
      location: convert(transform.viewPoint(for: point), to: nil),
      modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window?.windowNumber ?? 0,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: 1
    )
    guard let anchorEvent else { return }
    MosaicContextMenu.present(
      entries: entries,
      showsSearch: false,
      highlightsFirstItem: true,
      theme: theme,
      relativeTo: self,
      event: anchorEvent,
      onSelect: { [weak self] id in
        guard let self else { return }
        if circleOrigin {
          self.selectCircleWireCreateItem(id, workspaceID: workspaceID, point: point)
          return
        }
        if id.hasPrefix(Self.wireAgentPrefix),
          let tool = AgentTool(rawValue: String(id.dropFirst(Self.wireAgentPrefix.count)))
        {
          self.callbacks.wireCreateTileRequested(.agent, tool, point, workspaceID)
          return
        }
        guard let kind = CanvasNodeKind(rawValue: id) else { return }
        self.callbacks.wireCreateTileRequested(kind, nil, point, workspaceID)
      },
      onDismiss: nil
    )
  }

  func selectCircleWireCreateItem(_ id: String, workspaceID: UUID, point: CanvasPoint) {
    guard workspaceRendererMode == .harness, !snapshot.isOverviewing, maximizePresentation() == nil,
      snapshot.workspaces.filter({ $0.workspace.id == workspaceID }).count == 1 else { return }
    if id.hasPrefix(Self.wireAgentPrefix),
      let tool = AgentTool(rawValue: String(id.dropFirst(Self.wireAgentPrefix.count))) {
      callbacks.circleWireCreateTileRequested(.agent, tool, point, workspaceID)
    } else if let kind = CanvasNodeKind(rawValue: id), [.note, .terminal, .files, .git].contains(kind) {
      callbacks.circleWireCreateTileRequested(kind, nil, point, workspaceID)
    }
  }

#if DEBUG
  enum CircleWireDrop: Equatable {
    case blank(workspaceID: UUID, point: CanvasPoint)
    case tile(workspaceID: UUID, nodeID: CanvasNodeID)
  }

  /// Only a presented tile that belongs to no workspace can be wired in; hubs
  /// and existing members are not targets, so the wire simply cancels there.
  func circleConnectionCandidate(at point: CGPoint) -> WorkspaceCirclePreviewView.ConnectionCandidate? {
    guard bounds.contains(point), workspaceHarness.circleHubHit(at: point) == nil,
      let node = hitTestNode(at: transform.worldPoint(for: point)), node.workspaceID == nil else { return nil }
    return .init(nodeID: node.id, frame: transform.viewRect(for: node.frame))
  }

  func finishCircleConnectionPreview(at point: CGPoint) -> CircleWireDrop? {
    let preview = workspaceHarness.circlePreview
    defer { preview.cancelConnectionPreview() }
    guard workspaceRendererMode == .harness, workspaceHarness.isCirclePreview,
      !snapshot.isOverviewing, maximizePresentation() == nil, bounds.contains(point),
      let session = preview.connectionPreview,
      let item = preview.items.first(where: { $0.workspaceID == session.workspaceID }),
      let handle = WorkspaceCirclePreviewView.connectionHandle(for: item),
      hypot(point.x - handle.midX, point.y - handle.midY) > dragActivationSlop,
      workspaceHarness.circleHubHit(at: point) == nil else { return nil }
    if let candidate = circleConnectionCandidate(at: point) {
      return .tile(workspaceID: session.workspaceID, nodeID: candidate.nodeID)
    }
    guard hitTestNode(at: transform.worldPoint(for: point)) == nil else { return nil }
    return .blank(workspaceID: session.workspaceID, point: transform.worldPoint(for: point))
  }
#endif

  private func refreshSuppressedWorkspaceMembers() {
#if DEBUG
    let previouslyAggregatedIDs = zoomAggregatedWorkspaceIDs
    zoomAggregatedWorkspaceIDs = []
#endif
    guard workspaceRendererMode == .harness else {
      suppressedNodeIDs = []
      return
    }
    if snapshot.isOverviewing {
      let workspaceIDs = Set(snapshot.workspaces.map(\.id))
      suppressedNodeIDs = Set(snapshot.nodes.compactMap { node in
        guard let workspaceID = node.workspaceID, workspaceIDs.contains(workspaceID) else {
          return nil
        }
        return node.id
      })
      return
    }
    suppressedNodeIDs = WorkspaceHubProjection.hiddenMemberIDs(
      workspaces: snapshot.workspaces.map(\.workspace),
      nodes: snapshot.nodes,
      revealedIDs: workspaceHubPresentation.revealedMemberIDs
    )
#if DEBUG
    if workspaceHarness.isCirclePreview, maximizePresentation() == nil {
      zoomAggregation.update(zoom: transform.viewport.zoom)
      var protected = workspaceHubPresentation.revealedMemberIDs
      if let focused = snapshot.focusedNodeID { protected.insert(focused) }
      zoomAggregatedWorkspaceIDs = zoomAggregation.workspaceIDs(
        workspaces: snapshot.workspaces.map(\.workspace), nodes: snapshot.nodes,
        visibleWorld: transform.viewport.visibleWorldRect(viewSize: CanvasSize(width: bounds.width, height: bounds.height)),
        protectedNodeIDs: protected, zoom: transform.viewport.zoom,
        previouslyAggregatedIDs: previouslyAggregatedIDs)
      suppressedNodeIDs.formUnion(snapshot.nodes.compactMap { node in
        node.workspaceID.map { zoomAggregatedWorkspaceIDs.contains($0) } == true ? node.id : nil
      })
    }
#endif
  }

  /// Shared presentation gate used by host materialization and every node hit
  /// walk. Spatial/occupancy data deliberately remains complete.
  public func isNodePresented(_ id: CanvasNodeID) -> Bool {
    !suppressedNodeIDs.contains(id)
  }

  func passivePreviewText(for node: CanvasNode) -> String {
    func nonEmptyLines(_ text: String) -> [String] {
      text.split(whereSeparator: \.isNewline)
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
    }
    if node.kind.carriesProcess, terminalSessions.hasSession(for: node.id),
      let screen = try? terminalSessions.readScreen(for: node.id, maxBytes: 2_048)
    {
      let recent = nonEmptyLines(screen.text).suffix(3)
      if !recent.isEmpty { return recent.joined(separator: "\n") }
    }
    if node.kind.hasEditableBody {
      let excerpt = nonEmptyLines(node.content).prefix(3)
      if !excerpt.isEmpty { return excerpt.joined(separator: "\n") }
    }
    let workspaceDirectory = snapshot.workspaces
      .first { $0.id == node.workspaceID }?
      .workspace.directoryPath
    let location: String?
    switch node.kind {
    case .code:
      location = node.content.isEmpty ? nil : node.content
    case .web:
      location = WebAddress(content: node.content)?.url.absoluteString
    case .files:
      location = FilesTileConfiguration.parse(content: node.content).rootPath ?? workspaceDirectory
    case .git:
      location = GitTileConfiguration.parse(content: node.content).rootPath ?? workspaceDirectory
    case .terminal, .agent:
      location = workspaceDirectory
    default:
      location = nil
    }
    let title = node.title.isEmpty ? node.kind.rawValue.capitalized : node.title
    var identity = node.kind.rawValue.capitalized
    if let digit = node.shortcutDigit { identity += " · ⌘\(digit)" }
    var lines = [title, identity]
    if let location, !location.isEmpty { lines.append(location) }
    return lines.joined(separator: "\n")
  }

  private func releaseNewlySuppressedNodePresentation() {
    guard workspaceRendererMode == .harness, !snapshot.isOverviewing else { return }
    // Camera aggregation preserves selection; only explicit folding releases it.
    let hidden = WorkspaceHubProjection.hiddenMemberIDs(workspaces: snapshot.workspaces.map(\.workspace),
      nodes: snapshot.nodes, revealedIDs: workspaceHubPresentation.revealedMemberIDs)
    guard !hidden.isEmpty else { return }
    if let focused = snapshot.focusedNodeID, hidden.contains(focused) {
      endEditing()
    }
    if let responder = window?.firstResponder as? NSView,
      hidden.contains(where: { id in
        hostViews[id].map { responder.isDescendant(of: $0) } ?? false
      })
    {
      window?.makeFirstResponder(self)
    }
    let selection = snapshot.selection.subtracting(hidden)
    if selection != snapshot.selection {
      snapshot.selection = selection
      callbacks.selectionChanged(selection)
    }
    if let maximized = snapshot.maximizedNodeID, hidden.contains(maximized) {
      snapshot.maximizedNodeID = nil
      callbacks.exitMaximizedRequested()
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

  /// Last size reported through `viewSizeChanged`, so resizes that don't
  /// change the size (every `layout()` pass) stay quiet.
  private var reportedViewSize: CanvasSize?

  public override func layout() {
    super.layout()
    transform.viewSize = CanvasSize(width: bounds.width, height: bounds.height)
    cameraHostContainer.frame = bounds
    soundtrackPosterLayer.frame = bounds
    backgroundLayer.frame = bounds
    regionLayer.frame = bounds
    guideLayer.frame = bounds
    workspaceHarness.harnessLayer.frame = bounds
    workspaceHarness.footprintLayer.frame = bounds
    workspaceHarness.hubOverlay.frame = bounds
#if DEBUG
    // The circle layer draws unclipped, so a stale frame still looks right
    // while hover and handles silently stop past the install-time size.
    if workspaceHarness.circlePreview.frame != bounds { workspaceHarness.circlePreview.frame = bounds }
#endif
    if reportedViewSize != transform.viewSize, !transform.viewSize.isEmpty {
      reportedViewSize = transform.viewSize
      callbacks.viewSizeChanged(transform.viewSize)
    }
    // Mid-gesture layout (scrollers, etc.) must not rebuild the whole scene —
    // that fought the camera path and made tiles stutter.
    if isInteracting {
      return
    }
    redrawBackground()
    redrawRegions()
    syncHostViews()
  }

  /// Glides the camera instead of cutting to it.
  ///
  /// The same move a pan-and-zoom gesture produces, interpolated: nothing about
  /// the scene changes, so this is purely how the canvas is being looked at.
  /// `viewportSettled` fires once at the end, as it does when a gesture stops.
  public func moveCamera(
    to target: CanvasViewport,
    duration: TimeInterval = 0.9,
    completion: (@MainActor () -> Void)? = nil
  ) {
    cameraAnimation?.invalidate()
    cameraAnimation = nil
    let start = transform.viewport
    let clamped = target.clamped()
    guard duration > 0 else {
      finishCameraMove(to: clamped, completion: completion)
      return
    }
    let began = Date()
    isInteracting = true
    let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        let progress = min(1, Date().timeIntervalSince(began) / duration)
        // Ease in and out, so the move starts and lands softly.
        let eased = progress < 0.5
          ? 4 * progress * progress * progress
          : 1 - pow(-2 * progress + 2, 3) / 2
        let zoom = start.zoom * pow(clamped.zoom / start.zoom, eased)
        let center = CanvasPoint(
          x: start.center.x + (clamped.center.x - start.center.x) * eased,
          y: start.center.y + (clamped.center.y - start.center.y) * eased
        )
        self.applyInteractiveViewport(CanvasViewport(center: center, zoom: zoom))
        if progress >= 1 {
          self.cameraAnimation?.invalidate()
          self.cameraAnimation = nil
          self.finishCameraMove(to: clamped, completion: completion)
        }
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    cameraAnimation = timer
  }

  private func finishCameraMove(
    to viewport: CanvasViewport,
    completion: (@MainActor () -> Void)?
  ) {
    transform.viewport = viewport.clamped()
    snapshot.viewport = transform.viewport
    cameraGestureStartZoom = nil
    isInteracting = false
    redrawBackground()
    redrawRegions()
    syncHostViews()
    flushInteractiveScenePublish()
    callbacks.viewportSettled(transform.viewport)
    completion?()
  }

  public var cameraViewport: CanvasViewport { transform.viewport }

  /// Tour driver: a pointer hover without a real cursor, so hub handles and
  /// summaries appear for a scripted take. Synthesized keys and clicks reach
  /// the window, but tracking-area hover never does. No-op outside Debug.
  @discardableResult
  public func synthesizePointerHover(at viewPoint: CGPoint) -> UUID? {
#if DEBUG
    guard let window else { return nil }
    guard let event = NSEvent.mouseEvent(with: .mouseMoved, location: convert(viewPoint, to: nil),
      modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)
    else { return nil }
    workspaceHarness.circlePreview.mouseMoved(with: event)
    return workspaceHarness.circlePreview.hoveredWorkspaceID
#else
    return nil
#endif
  }

  /// Why a hover did or did not light a hub, for the tour driver's error text.
  public func pointerHoverDiagnostics(at viewPoint: CGPoint) -> [String: Any] {
#if DEBUG
    let preview = workspaceHarness.circlePreview
    return [
      "point": [viewPoint.x, viewPoint.y],
      "previewBounds": [preview.bounds.width, preview.bounds.height],
      "hidden": preview.isHiddenOrHasHiddenAncestor,
      "available": preview.accessibilityAvailable,
      "circlePreview": workspaceHarness.isCirclePreview,
      "renderer": String(describing: workspaceRendererMode),
      "circles": preview.items.map { [$0.name, $0.circle.midX, $0.circle.midY, $0.circle.width] },
    ]
#else
    return [:]
#endif
  }
#if DEBUG
  /// Exercises the actual synchronous camera path without a displayed window.
  func applyCameraForTesting(_ viewport: CanvasViewport) {
    applyInteractiveViewport(viewport)
  }
#endif

  /// Where a point on the canvas currently sits on screen. A script composes in
  /// world coordinates — a layout of the canvas outlives any one framing — and
  /// converts here at the moment it acts.
  public func viewPoint(forWorld world: CanvasPoint) -> CGPoint {
    transform.viewPoint(for: world)
  }

  /// What a terminal or agent tile is showing, when it has a live shell and is
  /// rendered. `nil` covers every other case — off screen, thumbnail tier, not
  /// a terminal, shell not started — so a caller waiting on output keeps
  /// waiting instead of reading an answer into an empty string.
  public func terminalText(for id: CanvasNodeID) -> String? {
    hostViews[id]?.terminalText
  }

  /// What the canvas currently believes it is showing — the local snapshot the
  /// store's updates are merged into.
  var snapshotForTesting: CanvasSceneSnapshot { snapshot }

  /// Writes an in-progress body onto the local snapshot. A text tile also
  /// resizes to the new copy immediately so the host does not wait on a store
  /// echo that Observation can skip when only one node's fields change.
  func applyLocalNoteContent(_ id: CanvasNodeID, _ content: String) {
    guard let index = snapshot.nodes.firstIndex(where: { $0.id == id }) else { return }
    snapshot.nodes[index].content = content
    let node = snapshot.nodes[index]
    guard node.kind == .text else { return }
    let fitted = TextTileMetrics.fittedSize(for: content, width: node.frame.width)
    guard snapshot.nodes[index].frame.size != fitted else { return }
    snapshot.nodes[index].frame.size = fitted
    rebuildSpatialIndex()
    syncHostViews()
  }

  /// Drives the drag state without synthesising a mouse-down, so the merge
  /// rules can be tested without depending on tile geometry.
  func beginDragForTesting(_ ids: Set<CanvasNodeID>) {
    dragNodeIDs = ids
  }

  func moveDragForTesting(byWorldDelta delta: CanvasPoint) {
    for index in snapshot.nodes.indices where dragNodeIDs.contains(snapshot.nodes[index].id) {
      snapshot.nodes[index].frame.origin.x += delta.x
      snapshot.nodes[index].frame.origin.y += delta.y
    }
    rebuildSpatialIndex()
    syncHostViews()
  }

  /// Incoming tiles, with the frames of the ones being dragged or resized kept
  /// as the canvas has them. A focused text tile is held the same way: each
  /// keystroke resizes locally, and a store echo of the pre-type 38pt frame
  /// must not clip the lines already on screen.
  private func adoptingHeldGeometry(from nodes: [CanvasNode]) -> [CanvasNode] {
    var held = dragNodeIDs
    if let resizeNodeID { held.insert(resizeNodeID) }
    let focusedTextID = snapshot.focusedNodeID.flatMap { id in
      snapshot.nodes.contains(where: { $0.id == id && $0.kind == .text }) ? id : nil
    }
    guard !held.isEmpty || focusedTextID != nil else { return nodes }
    let localFrames = Dictionary(uniqueKeysWithValues: snapshot.nodes.map { ($0.id, $0.frame) })
    let localContent = Dictionary(uniqueKeysWithValues: snapshot.nodes.map { ($0.id, $0.content) })
    return nodes.map { node in
      var node = node
      if held.contains(node.id), let frame = localFrames[node.id] {
        node.frame = frame
      } else if node.id == focusedTextID, let frame = localFrames[node.id] {
        node.frame = frame
        if let content = localContent[node.id] {
          node.content = content
        }
      }
      return node
    }
  }

  /// The same for a region being dragged or resized.
  private func adoptingHeldGeometry(
    from regions: [CanvasWorkspaceRegion]
  ) -> [CanvasWorkspaceRegion] {
    guard let regionDragID else { return regions }
    let local = Dictionary(uniqueKeysWithValues: snapshot.workspaces.map { ($0.id, $0.frame) })
    return regions.map { region in
      guard region.id == regionDragID, let frame = local[region.id] else { return region }
      var region = region
      region.frame = frame
      return region
    }
  }

  public func apply(snapshot: CanvasSceneSnapshot, forceViewport: Bool = false) {
    // Mid-gesture the canvas owns the geometry of whatever is under the
    // pointer: the store is one step behind until the drag ends, so taking its
    // copy would snap that back to where it started. Everything *else* is still
    // adopted — a tile created while a drag is somehow live must still appear.
    let incomingNodes = adoptingHeldGeometry(from: snapshot.nodes)
    let incomingRegions = adoptingHeldGeometry(from: snapshot.workspaces)
    // Whether *any* geometry gesture is live, which is a coarser question than
    // which ids are held: it gates the structure diff below, and a marquee that
    // creates no diff at all still must not animate one.
    let isDraggingGeometry =
      !dragNodeIDs.isEmpty || resizeNodeID != nil || regionDragID != nil
      || marqueeStartWorldPoint != nil
    let selectionChanged = snapshot.selection != self.snapshot.selection
    let focusChanged = snapshot.focusedNodeID != self.snapshot.focusedNodeID
    let nodesChanged = incomingNodes != self.snapshot.nodes
    let backgroundChanged = snapshot.backgroundStyle != self.snapshot.backgroundStyle
    let regionsChanged = incomingRegions != self.snapshot.workspaces
    let maximizedChanged =
      snapshot.maximizedNodeID != self.snapshot.maximizedNodeID
      || snapshot.maximizedRegionID != self.snapshot.maximizedRegionID
    let viewportChanged =
      (forceViewport || !isInteracting) && snapshot.viewport != self.snapshot.viewport

    // Structure-only diff, computed against the pre-apply model so store echos
    // of a local drag (identical frames) produce an empty diff.
    let sceneDiff =
      (!isDraggingGeometry && (nodesChanged || regionsChanged))
      ? SceneDiff.diff(
        from: self.snapshot.nodes,
        to: snapshot.nodes,
        fromWorkspaces: self.snapshot.workspaces,
        toWorkspaces: snapshot.workspaces
      )
      : SceneDiff()

    self.snapshot.nodes = incomingNodes
    self.snapshot.workspaces = incomingRegions
    self.snapshot.selection = snapshot.selection
    self.snapshot.focusedNodeID = snapshot.focusedNodeID
    self.snapshot.maximizedNodeID = snapshot.maximizedNodeID
    self.snapshot.maximizedRegionID = snapshot.maximizedRegionID
    self.snapshot.backgroundStyle = snapshot.backgroundStyle
    let overviewChanged = snapshot.isOverviewing != self.snapshot.isOverviewing
    self.snapshot.isOverviewing = snapshot.isOverviewing

    if nodesChanged {
      rebuildSpatialIndex()
    }
    if regionsChanged {
      // Workspace directory lookup follows explicit node membership; a region
      // frame edit only changes its compatibility projection.
      configureFactory()
    }

    if forceViewport || !isInteracting {
      self.snapshot.viewport = snapshot.viewport
      transform.viewport = snapshot.viewport
    }
    refreshSuppressedWorkspaceMembers()
    releaseNewlySuppressedNodePresentation()

    // Harness geometry consumes the clean workspace membership/anchor model;
    // the compatibility regions above remain solely for the legacy renderer.
    workspaceHarness.apply(
      workspaces: incomingRegions.map(\.workspace),
      nodes: incomingNodes,
      diff: sceneDiff
    )

    // Snapshot-driven motion is for MCP/demo model changes only. Never animate
    // interactive geometry, forced viewport/room swaps, fullscreen enter/exit,
    // reduced-motion, or pure camera frames.
    let prefersReducedMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    let isFullSceneReplace = sceneDiff.isFullSceneReplace(
      incomingNodeIDs: Set(snapshot.nodes.map(\.id))
    )
    let shouldAnimate =
      !forceViewport
      && !isInteracting
      && !isDraggingGeometry
      && !maximizedChanged
      && !prefersReducedMotion
      && !isFullSceneReplace
      && sceneAnimationDuration > 0
      && !sceneDiff.isEmpty

    // Do not sync on every idle apply. Typing already wrote the body locally;
    // rebuilding every host restyles every editor.
    if nodesChanged || selectionChanged || focusChanged || regionsChanged || maximizedChanged
      || overviewChanged || forceViewport || viewportChanged
    {
      syncHostViews(diff: shouldAnimate ? sceneDiff : nil)
      redrawBackground()
      redrawRegions(animated: shouldAnimate && sceneDiff.hasWorkspaceGeometryChanges)
      needsDisplay = true
    } else if backgroundChanged || regionsChanged {
      redrawBackground()
      redrawRegions()
      needsDisplay = true
    }

    syncWorkspaceHarnessProjection()

    onSceneUpdated?(currentSnapshot)
  }

  public var currentSnapshot: CanvasSceneSnapshot {
    var current = snapshot
    current.viewport = transform.viewport
    return current
  }

  /// Title-bar Maximize / Restore / Close, or the fullscreen header's Exit.
  public func chromeButton(matching labels: [String], tileTitle: String?) -> NSView? {
    let needles = labels.map { $0.lowercased() }
    if let tileTitle {
      let needle = tileTitle.lowercased()
      for (id, host) in hostViews {
        guard let node = snapshot.nodes.first(where: { $0.id == id }) else { continue }
        guard node.title.lowercased().contains(needle) else { continue }
        if let button = firstChromeButton(matching: needles, in: host) { return button }
      }
    } else {
      for host in hostViews.values {
        if let button = firstChromeButton(matching: needles, in: host) { return button }
      }
    }
    if !maximizeHeader.isHidden,
      let button = firstChromeButton(matching: needles, in: maximizeHeader)
    {
      return button
    }
    return nil
  }

  public func regionMaximizeViewPoint(matching name: String) -> CGPoint? {
    let needle = name.lowercased()
    guard let region = snapshot.workspaces.first(where: { $0.name.lowercased().contains(needle) })
    else { return nil }
    return viewPoint(forWorld: regionMaximizeButtonRect(of: region).center)
  }

  /// The live content view of a tile, latest first, so a driver can reach
  /// controls that are tile content rather than chrome — a Files outline, a
  /// Git history table. Without a title the focused tile answers.
  public func nodeContentView(tileTitle: String?) -> NSView? {
    if let tileTitle, !tileTitle.isEmpty {
      let needle = tileTitle.lowercased()
      for node in snapshot.nodes.reversed()
      where node.title.lowercased().contains(needle) {
        if let content = hostViews[node.id]?.contentView { return content }
      }
      return nil
    }
    guard let focused = snapshot.focusedNodeID else { return nil }
    return hostViews[focused]?.contentView
  }

  /// A rain tile's weather-plate control: "light" / "medium" / "heavy" is an
  /// intensity segment, "thunder" the storm toggle. The toggle only exists on
  /// screen while the intensity is heavy, so callers switch to heavy first.
  public func rainPlateControl(matching id: String, tileTitle: String?) -> NSView? {
    let needle = tileTitle?.lowercased() ?? ""
    for node in snapshot.nodes.reversed() where node.kind == .drops {
      if !needle.isEmpty, !node.title.lowercased().contains(needle) { continue }
      guard let rain = hostViews[node.id]?.contentView as? ParticleNodeView else { continue }
      switch id.lowercased() {
      case "thunder", "storm", "thunderstorm":
        return rain.isStormToggleVisible ? rain.stormToggle : nil
      default:
        guard let intensity = RainIntensity(rawValue: id.lowercased()),
          rain.isIntensityPickerVisible
        else { return nil }
        return rain.intensityControl.segmentView(withTag: intensity.segmentTag)
      }
    }
    return nil
  }

  /// Window location of a chrome control as it is drawn. Hosts scale their
  /// content by stretching `bounds`, so `convert(_:to: nil)` on the button
  /// itself misses the glyph.
  public func windowPoint(forChrome view: NSView) -> NSPoint? {
    if let host = hostViews.values.first(where: { view.isDescendant(of: $0) }),
      let content = host.contentView
    {
      let buttonWorld = view.convert(view.bounds, to: content)
      let zoom = transform.viewport.zoom
      let local = NSPoint(
        x: host.frame.minX + buttonWorld.midX * zoom,
        y: host.frame.minY + buttonWorld.midY * zoom
      )
      return convert(local, to: nil)
    }
    return view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
  }

  /// Deliver a click to chrome that lives inside a scaled host. Window
  /// `sendEvent` re-hit-tests and often misses those glyphs.
  public func clickChrome(_ view: NSView) {
    guard let window, let point = windowPoint(forChrome: view) else { return }
    let down = NSEvent.mouseEvent(
      with: .leftMouseDown,
      location: point,
      modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: 1
    )
    let up = NSEvent.mouseEvent(
      with: .leftMouseUp,
      location: point,
      modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: 0
    )
    if let down { view.mouseDown(with: down) }
    if let up { view.mouseUp(with: up) }
  }

  private func firstChromeButton(matching needles: [String], in view: NSView) -> NSView? {
    if let button = view as? TileTitleBarButton, !button.isHiddenOrHasHiddenAncestor {
      let label = (button.accessibilityLabel() ?? "").lowercased()
      if needles.contains(where: { label.contains($0) }) { return button }
    }
    for child in view.subviews {
      if let found = firstChromeButton(matching: needles, in: child) { return found }
    }
    return nil
  }

  // MARK: - Input

  public override func mouseDown(with event: NSEvent) {
#if DEBUG
    circleConnectionDragActive = false
    pendingCircleRadialClick = nil
    workspaceHarness.circlePreview.cancelConnectionPreview()
    if pendingCircleClick?.dragging == true { _ = workspaceHarness.cancelActiveHubDrag() }
    pendingCircleClick = nil
#endif
    onCanvasFloorClick?()
    if event.modifierFlags.contains(.control) {
      // macOS convention: control-click is the context-menu gesture.
      presentContextMenu(for: event)
      return
    }

    window?.makeFirstResponder(self)
    let viewPoint = convert(event.locationInWindow, from: nil)
    mouseDownWasTitleBar = false

    if snapshot.isOverviewing {
      handleOverviewMouseDown(at: viewPoint)
      return
    }

    // Fullscreen presentation: the canvas underneath is not on screen. Tiles
    // stay fully usable through the projection's inverse; only the canvas's
    // own gestures (pan, region chrome) are gone.
    if let presentation = maximizePresentation() {
      maximizedMouseDown(at: viewPoint, presentation: presentation, event: event)
      return
    }

    let worldPoint = transform.worldPoint(for: viewPoint)

    // Harness selection starts on the floor, never over existing content or
    // interactive chrome. Legacy keeps its draft gesture until its own removal.
    if event.modifierFlags.contains(.command),
      workspaceRendererMode == .legacyRegions || isMarqueeFloor(at: viewPoint, worldPoint: worldPoint)
    {
      beginMarquee(at: worldPoint, additive: event.modifierFlags.contains(.shift))
      return
    }

    if spaceKeyDown {
      beginPan(at: viewPoint)
      return
    }

    if workspaceRendererMode == .harness,
      maximizePresentation() == nil,
      !snapshot.isOverviewing
    {
      if let segment = workspaceHarness.wireSegmentHitTest(
        atViewPoint: viewPoint,
        transform: transform
      ),
        let node = snapshot.nodes.first(where: { $0.id == segment.nodeID })
      {
        if event.clickCount >= 2 {
          if let frame = workspaceHarness.nextFrontColumnFrame(
            for: segment.workspaceID,
            nodeID: node.id,
            size: node.frame.size
          ) {
            snapshot.nodes = snapshot.nodes.map { candidate in
              guard candidate.id == node.id else { return candidate }
              var updated = candidate
              updated.frame = frame
              return updated
            }
            rebuildSpatialIndex()
            syncHostViews()
            callbacks.nodesMoved([CanvasNodeFrameUpdate(id: node.id, frame: frame)])
          }
          return
        }
        armTileGesture(node, at: worldPoint, viewPoint: viewPoint, event: event, limitedTo: [node.id])
        return
      }
      if let port = hitTestWorkspaceTilePort(at: viewPoint),
        let workspaceID = snapshot.nodes.first(where: { $0.id == port.nodeID })?.workspaceID
      {
        workspaceHarness.beginTilePortWire(
          nodeID: port.nodeID,
          workspaceID: workspaceID,
          atWorld: worldPoint
        )
        if workspaceHarness.isWiring {
          wireDragActive = true
          mouseDownViewPoint = viewPoint
          return
        }
      }
    }

    // Resize wins over move: the handle sits inside the tile's own bounds.
    if let node = hitTestResizeHandle(at: worldPoint) {
      armTileResize(node, at: worldPoint)
      return
    }

    if let node = hitTestNode(at: worldPoint) {
      armTileGesture(node, at: worldPoint, viewPoint: viewPoint, event: event, limitedTo: nil)
      return
    }

#if DEBUG
    if workspaceRendererMode == .harness, workspaceHarness.isCirclePreview,
      !snapshot.isOverviewing,
      event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty,
      let id = workspaceHarness.circlePreview.radialButtonHit(at: viewPoint) {
      pendingCircleRadialClick = (id, viewPoint, false)
      return
    }
    if workspaceRendererMode == .harness, workspaceHarness.isCirclePreview,
      !snapshot.isOverviewing,
      event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty,
      workspaceHarness.circlePreview.beginConnectionPreview(at: viewPoint) {
      circleConnectionDragActive = true
      return
    }
    if workspaceRendererMode == .harness, let id = workspaceHarness.circleHubHit(at: viewPoint) {
      pendingCircleClick = (id, viewPoint, false, false)
      return
    }
#endif

    if workspaceRendererMode == .legacyRegions,
      let region = hitTestRegionButton(regionCloseButtonRect, at: worldPoint)
    {
      // Closing destroys the workspace, so it only *asks* — the app layer
      // confirms and decides what happens to the tiles inside.
      callbacks.regionCloseRequested(region.id)
      return
    }
    if workspaceRendererMode == .legacyRegions,
      let region = hitTestRegionButton(regionMaximizeButtonRect, at: worldPoint)
    {
      // Filling the window with a workspace also makes it the active one,
      // just as clicking its title strip does.
      callbacks.regionSelected(region.id)
      callbacks.regionMaximizeToggleRequested(region.id)
      return
    }
    if workspaceRendererMode == .legacyRegions,
      let region = hitTestRegionButton(regionSettingsButtonRect, at: worldPoint)
    {
      // The gear IS the region's right-click: the same menu, anchored at the
      // cursor. The world point is the region's centre so that creating a
      // tile from it lands inside the workspace, not under the title strip.
      callbacks.regionSelected(region.id)
      callbacks.emptyCanvasContextMenu(region.frame.center, event)
      return
    }
    if workspaceRendererMode == .legacyRegions,
      let region = hitTestRegionButton(regionLayoutButtonRect, at: worldPoint)
    {
      callbacks.regionSelected(region.id)
      callbacks.regionLayoutMenuRequested(region.id, event)
      return
    }
    if workspaceRendererMode == .legacyRegions,
      let region = hitTestRegionResizeHandle(at: worldPoint)
    {
      beginRegionDrag(region, at: worldPoint, resizing: true)
      return
    }
    if workspaceRendererMode == .legacyRegions,
      let region = hitTestRegionTitleBar(at: worldPoint)
    {
      beginRegionDrag(region, at: worldPoint, resizing: false)
      return
    }

    if snapshot.focusedNodeID != nil {
      endEditing()
    }
    if !event.modifierFlags.contains(.shift) {
      updateSelection([])
    }
    // A workspace is activated by using it, not by aiming at its title strip:
    // any click inside its rectangle makes it the active one, and a click on
    // open canvas releases the focus. The gesture itself still pans either
    // way — activation is a mousedown effect, the drag stays free.
    let bodyRegion = workspaceRendererMode == .legacyRegions
      ? hitTestRegionBody(at: worldPoint)
      : nil
    if workspaceRendererMode == .legacyRegions {
      callbacks.regionSelected(bodyRegion?.id)
    } else if !event.modifierFlags.contains(.shift) {
      // A plain blank-floor selection leaves Hub focus, but retains the active
      // directory context. This also empties an already-open Inspector.
      callbacks.workspaceHubFocusExitRequested()
    }
    beginPan(at: viewPoint)
  }

  /// Topmost region whose rectangle contains `worldPoint`.
  private func hitTestRegionBody(at worldPoint: CanvasPoint) -> CanvasWorkspaceRegion? {
    snapshot.workspaces.last { !$0.frame.isEmpty && $0.frame.contains(worldPoint) }
  }

  // MARK: - Workspace marquee (⌘-drag)

  private func isMarqueeFloor(at viewPoint: CGPoint, worldPoint: CanvasPoint) -> Bool {
#if DEBUG
    if workspaceRendererMode == .harness, workspaceHarness.circleHubHit(at: viewPoint) != nil {
      return false
    }
#endif
    guard hitTestNode(at: worldPoint) == nil,
      hitTestResizeHandle(at: worldPoint) == nil,
      hitTestWorkspaceTilePort(at: viewPoint) == nil,
      workspaceHarness.hubOverlay.hitTest(viewPoint) == nil,
      workspaceHarness.wireSegmentHitTest(atViewPoint: viewPoint, transform: transform) == nil
    else { return false }
    return true
  }

  private func beginMarquee(at worldPoint: CanvasPoint, additive: Bool) {
    // Capture mouse-down intent; modifier changes during the drag do not
    // switch between replacement and union halfway through the gesture.
    marqueeInitialSelection = workspaceRendererMode == .harness && additive ? snapshot.selection : []
    if snapshot.focusedNodeID != nil {
      endEditing()
    }
    marqueeStartWorldPoint = worldPoint
    marqueeWorldRect = nil
    isInteracting = true
  }

  private func updateMarquee(to worldPoint: CanvasPoint) {
    guard let start = marqueeStartWorldPoint else { return }
    let rect = CanvasRect(
      x: min(start.x, worldPoint.x),
      y: min(start.y, worldPoint.y),
      width: abs(worldPoint.x - start.x),
      height: abs(worldPoint.y - start.y)
    )
    marqueeWorldRect = rect
    marqueeLayer.frame = bounds
    marqueeLayer.path = CGPath(
      roundedRect: transform.viewRect(for: rect),
      cornerWidth: theme.cornerRadiusLarge,
      cornerHeight: theme.cornerRadiusLarge,
      transform: nil
    )
    marqueeLayer.isHidden = false
  }

  /// Ends the ⌘-drag. Harness selects intersecting tiles; legacy sketches a
  /// workspace draft sized at least to the minimum a region can be.
  private func finishMarquee() {
    defer { clearMarquee() }
    guard var rect = marqueeWorldRect else { return }
    let viewRect = transform.viewRect(for: rect)
    guard viewRect.width >= 8, viewRect.height >= 8 else { return }

    if workspaceRendererMode == .harness {
      let selected = Set(
        snapshot.nodes.compactMap { node -> CanvasNodeID? in
          guard isNodePresented(node.id), !node.frame.isEmpty, node.frame.intersects(rect)
          else { return nil }
          return node.id
        }
      )
      let retained = snapshot.nodes.compactMap { node -> CanvasNodeID? in
        marqueeInitialSelection.contains(node.id) && isNodePresented(node.id) ? node.id : nil
      }
      updateSelection(selected.union(retained))
      return
    }

    if rect.width < minimumRegionSize.width || rect.height < minimumRegionSize.height {
      let width = max(rect.width, minimumRegionSize.width)
      let height = max(rect.height, minimumRegionSize.height)
      rect = CanvasRect(
        x: rect.center.x - width / 2,
        y: rect.center.y - height / 2,
        width: width,
        height: height
      )
    }
    callbacks.workspaceDraftRequested(rect)
  }

  /// Cancel the pending input as well as the drawing. A later mouse-up must
  /// not commit a selection or a legacy workspace draft after Escape.
  private func clearMarquee() {
    marqueeInitialSelection = []
    marqueeStartWorldPoint = nil
    marqueeWorldRect = nil
    marqueeLayer.isHidden = true
    marqueeLayer.path = nil
    isInteracting = false
  }

  /// DEBUG / demo: drive the real ⌘-drag marquee path without Accessibility.
  ///
  /// Synthesizes `leftMouseDown` → stepped `leftMouseDragged` → `leftMouseUp`
  /// with `.command` so the marquee is visible across multiple main-loop turns
  /// and `workspaceDraftRequested` fires exactly as a human Command-drag would.
  ///
  /// - Parameters:
  ///   - duration: wall time for the drag portion. Zero skips sleeps (tests);
  ///     product demos use ~0.85–1.1s so the marquee and system cursor read on camera.
  ///   - dragSteps: interpolated drag events between start and end (18–28 for
  ///     demos; tests may use 2).
  /// Not part of the normal agent tool surface.
  @discardableResult
  public func demoSynthesizeCommandDragMarquee(
    from startWorld: CanvasPoint,
    to endWorld: CanvasPoint,
    duration: TimeInterval = 0.9,
    dragSteps: Int = 22
  ) async -> Bool {
    guard window != nil, bounds.width > 0, bounds.height > 0 else { return false }
    let steps = max(1, dragSteps)
    let startView = transform.viewPoint(for: startWorld)
    let endView = transform.viewPoint(for: endWorld)
    // Approach the start corner briefly so the system cursor is on-screen
    // before the marquee begins (reads as a human aiming the pointer).
    demoWarpSystemCursor(to: startView)
    if duration > 0 {
      try? await Task.sleep(for: .milliseconds(180))
    }
    guard let down = demoMouseEvent(type: .leftMouseDown, at: startView, command: true)
    else { return false }
    mouseDown(with: down)

    let stepDuration = duration > 0 ? duration / Double(steps) : 0
    for step in 1...steps {
      let t = CGFloat(step) / CGFloat(steps)
      let point = CGPoint(
        x: startView.x + (endView.x - startView.x) * t,
        y: startView.y + (endView.y - startView.y) * t
      )
      guard let drag = demoMouseEvent(type: .leftMouseDragged, at: point, command: true)
      else { return false }
      mouseDragged(with: drag)
      if stepDuration > 0 {
        try? await Task.sleep(for: .seconds(stepDuration))
      } else {
        // Yield so observers can see intermediate marquee state even when the
        // demo duration is zero (unit tests).
        await Task.yield()
      }
    }

    guard let up = demoMouseEvent(type: .leftMouseUp, at: endView, command: true)
    else { return false }
    mouseUp(with: up)
    return true
  }

  private func demoMouseEvent(
    type: NSEvent.EventType,
    at viewPoint: CGPoint,
    command: Bool
  ) -> NSEvent? {
    guard let window else { return nil }
    let windowPoint = convert(viewPoint, to: nil)
    demoWarpSystemCursor(to: viewPoint)
    return NSEvent.mouseEvent(
      with: type,
      location: windowPoint,
      modifierFlags: command ? .command : [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: 1
    )
  }

  /// Move the real system cursor so screen recordings with the pointer on
  /// capture a human-looking Command-drag (NSEvent synthesis alone does not).
  private func demoWarpSystemCursor(to viewPoint: CGPoint) {
    guard let window else { return }
    let windowPoint = convert(viewPoint, to: nil)
    let screenPoint = window.convertPoint(toScreen: windowPoint)
    // Cocoa screen coords are bottom-left; CG global coords are top-left.
    let cgY: CGFloat
    if let screen = window.screen ?? NSScreen.main {
      cgY = screen.frame.maxY - screenPoint.y
    } else {
      cgY = screenPoint.y
    }
    CGWarpMouseCursorPosition(CGPoint(x: screenPoint.x, y: cgY))
  }

  // MARK: - Tile gestures (shared between the canvas and fullscreen)

  private func handleOverviewMouseDown(at viewPoint: CGPoint) {
    if spaceKeyDown {
      beginPan(at: viewPoint)
      return
    }
    let worldPoint = transform.worldPoint(for: viewPoint)
    guard let node = hitTestNode(at: worldPoint) else { return }
    pendingOverviewPickID = node.id
    mouseDownViewPoint = viewPoint
  }

  private func overviewAttentionStore() -> TileAttentionStore? {
    (contentFactory as? DefaultCanvasNodeContentFactory)?.terminalSessions.attention
  }

  private func armTileResize(_ node: CanvasNode, at worldPoint: CanvasPoint) {
    resizeNodeID = node.id
    resizeStartFrame = node.frame
    resizeStartWorldPoint = worldPoint
    isInteracting = true
  }

  /// Selection, activation arming, raise, and drag arming for a clicked tile —
  /// identical on the canvas and in a fullscreen workspace, which is the point:
  /// fullscreen is the same world through a different projection.
  ///
  /// - Parameter members: when non-nil, the drag may only carry these tiles —
  ///   fullscreen filters out selected tiles that are not presented, so an
  ///   invisible tile can never be dragged along.
  private func armTileGesture(
    _ node: CanvasNode,
    at worldPoint: CanvasPoint,
    viewPoint: CGPoint,
    event: NSEvent,
    limitedTo members: Set<CanvasNodeID>?
  ) {
    mouseDownWasTitleBar = isTitleBarClick(node, at: viewPoint)
    let commandToggle = workspaceRendererMode == .harness && mouseDownWasTitleBar
      && maximizePresentation() == nil && event.modifierFlags.contains(.command)
    if event.clickCount >= 2, mouseDownWasTitleBar, !commandToggle {
      if snapshot.focusedNodeID != nil, snapshot.focusedNodeID != node.id {
        endEditing()
      }
      updateSelection([node.id])
      raiseToFront(node.id)
      callbacks.maximizeToggleRequested(node.id)
      return
    }
    if snapshot.focusedNodeID != nil, snapshot.focusedNodeID != node.id {
      endEditing()
    }
    // A click activates the tile, but only once we know it was a click and not
    // the start of a drag — decided in `mouseUp`, so dragging never puts a
    // caret in a note or steals the keyboard into a shell.
    pendingActivationNodeID = node.id
    mouseDownViewPoint = viewPoint
    // Read from the mouse-down, not the mouse-up: the user may let go of
    // shift before releasing the button.
    pendingActivationExtendsSelection = event.modifierFlags.contains(.shift) || commandToggle
    pendingActivationWasAlreadySelected = snapshot.selection.contains(node.id)
    pendingCommandClickSelection = commandToggle ? snapshot.selection : nil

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
    if !commandToggle { updateSelection(selection) }

    // Bring the tile to the front so it is not left under its neighbours.
    if !commandToggle { raiseToFront(node.id) }
    var dragging = snapshot.selection.contains(node.id) ? snapshot.selection : [node.id]
    if let members {
      dragging = dragging.intersection(members)
    }
    dragNodeIDs = dragging
    dragStartWorldPoint = worldPoint
    dragStartFrames = Dictionary(
      uniqueKeysWithValues: snapshot.nodes
        .filter { dragNodeIDs.contains($0.id) }
        .map { ($0.id, $0.frame) }
    )
    isInteracting = true
  }

  // MARK: - Region move and resize

  private func beginRegionDrag(
    _ region: CanvasWorkspaceRegion,
    at worldPoint: CanvasPoint,
    resizing: Bool
  ) {
    if snapshot.focusedNodeID != nil {
      endEditing()
    }
    updateSelection([])
    // Same rule as tiles: touching it brings it to the front. For regions that
    // also decides membership where two of them overlap.
    raiseRegionToFront(region.id)
    // A click makes it the active workspace regardless of whether a drag
    // follows — selection is a mousedown effect, same as it is for tiles.
    callbacks.regionSelected(region.id)

    guard let current = snapshot.workspaces.first(where: { $0.id == region.id }) else { return }
    regionDragID = current.id
    regionDragStartFrame = current.frame
    regionDragStartWorldPoint = worldPoint
    regionIsResizing = resizing
    // A region gesture edits only the workspace's presentation anchor/size.
    // Explicit member tiles are independent canvas items: moving or resizing
    // this legacy rectangle must never translate, scale, or reclassify them.
    isInteracting = true
  }

  private func updateRegionDrag(from start: CanvasRect, by delta: CanvasPoint) {
    guard let regionDragID,
      let index = snapshot.workspaces.firstIndex(where: { $0.id == regionDragID })
    else { return }

    if regionIsResizing {
      // Bottom-right corner: the origin stays put, only the size follows.
      let resized = CanvasRect(
        origin: start.origin,
        size: CanvasSize(
          width: max(minimumRegionSize.width, start.width + delta.x),
          height: max(minimumRegionSize.height, start.height + delta.y)
        )
      )
      snapshot.workspaces[index].frame = resized
      clearAlignmentGuides()
      rebuildSpatialIndex()
    } else {
      let unconstrained = start.offset(by: delta)
      let match = alignmentMatch(
        moving: unconstrained,
        excludingNodeIDs: [],
        excludingRegionIDs: [regionDragID]
      )
      let extra = CanvasPoint(
        x: match.origin.x - unconstrained.origin.x,
        y: match.origin.y - unconstrained.origin.y
      )
      let snappedDelta = CanvasPoint(x: delta.x + extra.x, y: delta.y + extra.y)
      snapshot.workspaces[index].frame = start.offset(by: snappedDelta)
      showAlignmentGuides(match.guides)
      rebuildSpatialIndex()
    }

    redrawRegions()
    syncHostViews()
  }

  private func finishRegionDrag() {
    guard let regionDragID else { return }
    let startFrame = regionDragStartFrame
    let currentFrame = snapshot.workspaces.first(where: { $0.id == regionDragID })?.frame
    // A click on the title strip/corner is selection only. A real region drag
    // commits its anchor and compatibility size once; member tiles remain
    // untouched and do not receive a second history/persistence event.
    if startFrame != currentFrame {
      if let index = snapshot.workspaces.firstIndex(where: { $0.id == regionDragID }) {
        snapshot.workspaces[index].anchor = snapshot.workspaces[index].frame.center
      }
      callbacks.regionsChanged(snapshot.workspaces)
    }

    self.regionDragID = nil
    regionDragStartFrame = nil
    regionDragStartWorldPoint = nil
    regionIsResizing = false
    isInteracting = false
    clearAlignmentGuides()
    redrawRegions()
    syncHostViews()
    window?.invalidateCursorRects(for: self)
  }

  /// Re-flows a laid-out region's tiles into its current slots.
  ///
  /// A tile that fell outside the compatibility frame remains a member; only
  /// the canonical membership action may make it free.
  ///
  /// - Returns: the tiles that actually moved.
  @discardableResult
  private func reflow(_ region: CanvasWorkspaceRegion) -> Set<CanvasNodeID> {
    guard region.layout != .freeform else { return [] }
    let slots = region.layout.slots(in: region.frame)
    guard !slots.isEmpty else { return [] }

    var moved: Set<CanvasNodeID> = []
    var slotIndex = 0
    for index in snapshot.nodes.indices
    where snapshot.nodes[index].workspaceID == region.id
      && snapshot.nodes[index].kind.occupiesLayoutSlot
    {
      guard slotIndex < slots.count else { break }
      if snapshot.nodes[index].frame != slots[slotIndex] {
        snapshot.nodes[index].frame = slots[slotIndex]
        moved.insert(snapshot.nodes[index].id)
      }
      slotIndex += 1
    }
    if !moved.isEmpty {
      rebuildSpatialIndex()
    }
    return moved
  }

  // MARK: - Maximize presentation

  /// The affine map a fullscreen workspace draws itself with: the region's
  /// content area (below its title strip) onto the viewport below the header
  /// bar. It is a bijection, which is what makes fullscreen fully *usable* —
  /// every world-space gesture works verbatim through its inverse.
  private struct RegionProjection {
    var source: CanvasRect
    var content: CGRect
    var scaleX: CGFloat
    var scaleY: CGFloat

    func viewRect(for world: CanvasRect) -> CGRect {
      CGRect(
        x: content.minX + CGFloat(world.minX - source.minX) * scaleX,
        y: content.minY + CGFloat(world.minY - source.minY) * scaleY,
        width: CGFloat(world.width) * scaleX,
        height: CGFloat(world.height) * scaleY
      )
    }

    func worldPoint(for view: CGPoint) -> CanvasPoint {
      CanvasPoint(
        x: source.minX + Double((view.x - content.minX) / scaleX),
        y: source.minY + Double((view.y - content.minY) / scaleY)
      )
    }
  }

  /// Fullscreen takeover of the canvas viewport: which tiles are on screen and
  /// the view rect each one fills. The world is only ever *edited* through the
  /// same gestures and callbacks the canvas uses — the takeover itself never
  /// touches geometry, which is what makes restore free and exact.
  private struct MaximizePresentation {
    /// Non-nil when a whole workspace is presented; drives the header bar.
    var region: CanvasWorkspaceRegion?
    /// Non-nil exactly when `region` is: the window ↔ workspace mapping.
    var projection: RegionProjection?
    /// Presented tiles in draw order, each with the view rect it fills.
    var tiles: [(node: CanvasNode, frame: CGRect)]

    func frame(of id: CanvasNodeID) -> CGRect? {
      tiles.first { $0.node.id == id }?.frame
    }

    func hitTile(at point: CGPoint) -> CanvasNode? {
      tiles.last { $0.frame.contains(point) }?.node
    }

    var memberIDs: Set<CanvasNodeID> {
      Set(tiles.map(\.node.id))
    }
  }

  private func regionProjection(for region: CanvasWorkspaceRegion) -> RegionProjection? {
    // The band the region keeps clear for its name becomes the header bar, so
    // it is the *content* area that maps onto the space below it.
    let source = CanvasRect(
      x: region.frame.minX,
      y: region.frame.minY + WorkspaceLayout.titleInset,
      width: region.frame.width,
      height: region.frame.height - WorkspaceLayout.titleInset
    )
    let content = CGRect(
      x: 0,
      y: maximizeHeaderHeight,
      width: bounds.width,
      height: bounds.height - maximizeHeaderHeight
    )
    guard source.width > 0, source.height > 0, content.width > 0, content.height > 0 else {
      return nil
    }
    return RegionProjection(
      source: source,
      content: content,
      scaleX: content.width / CGFloat(source.width),
      scaleY: content.height / CGFloat(source.height)
    )
  }

  /// Nil when nothing is maximized. A maximized *tile* fills the viewport
  /// below the header bar; a maximized *region* projects each member tile
  /// onto that same space — the same arrangement, at window size. The header
  /// names the workspace either way. Content renders at 1:1, so a terminal
  /// reflows to more columns instead of showing bigger glyphs.
  ///
  /// Overview wins: glance cards need the room camera, not the fullscreen
  /// projection. The maximize window stays; only the projection steps aside.
  private func maximizePresentation() -> MaximizePresentation? {
    guard bounds.width > 0, bounds.height > 0 else { return nil }
    guard !snapshot.isOverviewing else { return nil }

    // A maximized tile wins over a maximized region: it is the inner level —
    // maximizing a tile from inside a fullscreen workspace covers it.
    if let node = snapshot.maximizedNode, isNodePresented(node.id) {
      let content = CGRect(
        x: 0,
        y: maximizeHeaderHeight,
        width: bounds.width,
        height: max(0, bounds.height - maximizeHeaderHeight)
      )
      return MaximizePresentation(region: nil, projection: nil, tiles: [(node, content)])
    }

    guard let region = snapshot.maximizedRegion,
      let projection = regionProjection(for: region)
    else { return nil }
    var tiles: [(node: CanvasNode, frame: CGRect)] = []
    for node in snapshot.nodes where node.workspaceID == region.id && isNodePresented(node.id) {
      tiles.append((node, projection.viewRect(for: node.frame)))
    }
    return MaximizePresentation(region: region, projection: projection, tiles: tiles)
  }

  /// Mouse-down while fullscreen. A fullscreen *workspace* is the canvas
  /// reprojected, and stays fully usable: the projection's inverse feeds the
  /// exact same world-space gestures — resize, select, drag, snap — with only
  /// the canvas-level ones (pan, region chrome) gone, because the canvas
  /// itself is not on screen. A fullscreen *tile* is the window: clicks can
  /// only activate it. Leaving is always explicit: buttons, preview, or Esc.
  private func maximizedMouseDown(
    at viewPoint: CGPoint,
    presentation: MaximizePresentation,
    event: NSEvent
  ) {
    guard let projection = presentation.projection else {
      guard let node = presentation.hitTile(at: viewPoint) else { return }
      mouseDownWasTitleBar = isTitleBarClick(node, at: viewPoint)
      if event.clickCount >= 2, mouseDownWasTitleBar {
        callbacks.maximizeToggleRequested(node.id)
        return
      }
      if snapshot.focusedNodeID != nil, snapshot.focusedNodeID != node.id {
        endEditing()
      }
      pendingActivationNodeID = node.id
      mouseDownViewPoint = viewPoint
      pendingActivationExtendsSelection = false
      pendingActivationWasAlreadySelected = snapshot.selection.contains(node.id)
      updateSelection([node.id])
      return
    }

    let worldPoint = projection.worldPoint(for: viewPoint)
    let members = presentation.memberIDs

    // Membership matters: a free tile can overlap the region's world rect
    // without being presented, and an invisible tile must not catch gestures.
    if let node = hitTestResizeHandle(at: worldPoint), members.contains(node.id) {
      armTileResize(node, at: worldPoint)
      return
    }
    if let node = hitTestNode(at: worldPoint), members.contains(node.id) {
      armTileGesture(node, at: worldPoint, viewPoint: viewPoint, event: event, limitedTo: members)
      return
    }

    // The workspace floor: ends editing and clears, like the canvas floor,
    // but never pans and never leaves fullscreen.
    if snapshot.focusedNodeID != nil {
      endEditing()
    }
    if !event.modifierFlags.contains(.shift) {
      updateSelection([])
    }
  }

  /// Keeps a fullscreen drag inside the workspace: what leaves the region
  /// leaves the presentation, and a pane must not be able to push itself off
  /// its own window. The clamp is applied to the shared delta, so a dragged
  /// group keeps its arrangement instead of piling up at an edge.
  private func clampedFullscreenDelta(
    _ delta: CanvasPoint,
    projection: RegionProjection
  ) -> CanvasPoint {
    let frames = Array(dragStartFrames.values)
    guard !frames.isEmpty else { return delta }
    let minX = frames.map(\.minX).min() ?? 0
    let maxX = frames.map(\.maxX).max() ?? 0
    let minY = frames.map(\.minY).min() ?? 0
    let maxY = frames.map(\.maxY).max() ?? 0

    func clamp(_ value: Double, low: Double, high: Double) -> Double {
      // A tile bigger than the workspace cannot fit; best effort is centering.
      guard low <= high else { return (low + high) / 2 }
      return min(max(value, low), high)
    }
    return CanvasPoint(
      x: clamp(delta.x, low: projection.source.minX - minX, high: projection.source.maxX - maxX),
      y: clamp(delta.y, low: projection.source.minY - minY, high: projection.source.maxY - maxY)
    )
  }

  /// The projection mid-gesture, when fullscreen: world-point conversions and
  /// clamping both go through it instead of the viewport transform.
  private func activeProjection() -> RegionProjection? {
    maximizePresentation()?.projection
  }

  /// Shows, places, and populates the fullscreen chrome — or hides it. Also
  /// keeps it above every tile host: hosts are re-added as they come and go,
  /// so the overlays re-assert their place at the top whenever they are not
  /// already there.
  private func syncMaximizeOverlays(_ presentation: MaximizePresentation?) {
    guard let presentation else {
      maximizeHeader.isHidden = true
      return
    }

    maximizeHeader.isHidden = false
    maximizeHeader.frame = CGRect(x: 0, y: 0, width: bounds.width, height: maximizeHeaderHeight)
    if let region = presentation.region {
      maximizeHeader.apply(
        name: region.name,
        summary: region.summary,
        directoryPath: region.directoryPath,
        theme: theme
      )
      maximizeHeader.onExit = { [weak self] in
        self?.callbacks.regionMaximizeToggleRequested(region.id)
      }
      maximizeHeader.onLayoutMenu = { [weak self] event in
        self?.callbacks.regionLayoutMenuRequested(region.id, event)
      }
      // The same menu the region's right-click offers, creating at the
      // workspace's centre.
      maximizeHeader.onSettingsMenu = { [weak self] event in
        self?.callbacks.emptyCanvasContextMenu(region.frame.center, event)
      }
    } else if let node = snapshot.maximizedNode {
      // A fullscreen tile carries its explicit workspace in the header. A free tile shows its own
      // title. Only the way out is offered: layout and settings act on a
      // region, and there is none to act on here.
      let home = node.workspaceID.flatMap { id in
        snapshot.workspaces.first(where: { $0.id == id })
      }
      maximizeHeader.apply(
        name: home?.name ?? node.title,
        summary: home?.summary,
        directoryPath: home?.directoryPath,
        showsRegionControls: false,
        // The tile's own Restore button sits right below where this would
        // be; one way out is enough.
        showsExit: false,
        theme: theme
      )
      maximizeHeader.onExit = nil
      maximizeHeader.onLayoutMenu = nil
      maximizeHeader.onSettingsMenu = nil
    } else {
      maximizeHeader.isHidden = true
    }

    if !maximizeHeader.isHidden, subviews.last !== maximizeHeader {
      maximizeHeader.removeFromSuperview()
      addSubview(maximizeHeader)
    }
  }

  // MARK: - Editing

  private func shouldBeginEditing(_ id: CanvasNodeID) -> Bool {
    guard let kind = snapshot.nodes.first(where: { $0.id == id })?.kind else { return false }
    if kind.activatesOnFirstClick { return true }
    return pendingActivationWasAlreadySelected
  }

  public func beginEditing(_ id: CanvasNodeID) {
    let alreadyFocused = snapshot.focusedNodeID == id
    if !alreadyFocused {
      snapshot.focusedNodeID = id
      snapshot.selection = [id]
      syncHostViews()
    }
    if let host = hostViews[id], let factory = contentFactory as? DefaultCanvasNodeContentFactory,
      let content = host.contentView
    {
      factory.beginEditing(content)
    }
    if !alreadyFocused {
      callbacks.selectionChanged(snapshot.selection)
      callbacks.focusChanged(id)
    }
  }

  public func endEditing() {
    guard let id = snapshot.focusedNodeID else { return }
    if let index = snapshot.nodes.firstIndex(where: { $0.id == id }),
      snapshot.nodes[index].kind == .text
    {
      // Persist the hugged size before focus clears. Otherwise the store echo
      // of a staged 500pt tour frame (or any other width) stretches the tile
      // and the wrap/height the user just typed is lost.
      let node = snapshot.nodes[index]
      let fitted = TextTileMetrics.fittedSize(for: node.content, width: node.frame.width)
      snapshot.nodes[index].frame.size = fitted
      callbacks.nodesMoved([
        CanvasNodeFrameUpdate(id: id, frame: snapshot.nodes[index].frame)
      ])
    }
    snapshot.focusedNodeID = nil
    window?.makeFirstResponder(self)
    syncHostViews()
    callbacks.focusChanged(nil)
  }

  public override func mouseDragged(with event: NSEvent) {
#if DEBUG
    if let pending = pendingCircleRadialClick {
      let point = convert(event.locationInWindow, from: nil)
      if hypot(point.x - pending.start.x, point.y - pending.start.y) > dragActivationSlop {
        pendingCircleRadialClick?.cancelled = true
      }
      return
    }
    if circleConnectionDragActive {
      let point = convert(event.locationInWindow, from: nil)
      workspaceHarness.circlePreview.updateConnectionPreview(at: point,
        candidate: circleConnectionCandidate(at: point))
      return
    }
    if let pending = pendingCircleClick {
      let point = convert(event.locationInWindow, from: nil)
      let delta = CGPoint(x: point.x - pending.point.x, y: point.y - pending.point.y)
      if !pending.cancelled, hypot(delta.x, delta.y) > dragActivationSlop {
        pendingCircleClick?.cancelled = true
        pendingCircleClick?.dragging = workspaceHarness.beginCircleHubDrag(pending.id,
          movesMembers: event.modifierFlags.contains(.option))
      }
      if pendingCircleClick?.dragging == true {
        workspaceHarness.updateCircleHubDrag(pending.id, delta: delta)
        scheduleInteractiveScenePublish()
      }
      return
    }
#endif
    let viewPoint = convert(event.locationInWindow, from: nil)
    // Fullscreen drags speak the projection's language; canvas drags speak the
    // viewport's. Everything downstream is world-space either way.
    let projection = activeProjection()

    if wireDragActive, workspaceHarness.isWiring {
      let world = transform.worldPoint(for: viewPoint)
      workspaceHarness.updateWirePointer(
        atWorld: world,
        viewPoint: viewPoint,
        transform: transform
      )
      return
    }

    if marqueeStartWorldPoint != nil {
      updateMarquee(to: transform.worldPoint(for: viewPoint))
      return
    }

    if let resizeNodeID, let resizeStartFrame, let resizeStartWorldPoint {
      let worldPoint = projection?.worldPoint(for: viewPoint) ?? transform.worldPoint(for: viewPoint)
      let minimum =
        snapshot.nodes.first { $0.id == resizeNodeID }?.kind.minimumSize ?? minimumNodeSize
      // Bottom-right handle: the origin stays put, only the size follows.
      var size = CanvasSize(
        width: max(
          minimum.width,
          resizeStartFrame.width + (worldPoint.x - resizeStartWorldPoint.x)
        ),
        height: max(
          minimum.height,
          resizeStartFrame.height + (worldPoint.y - resizeStartWorldPoint.y)
        )
      )
      if let projection {
        // A fullscreen pane cannot grow past its own window.
        size = CanvasSize(
          width: min(size.width, projection.source.maxX - resizeStartFrame.minX),
          height: min(size.height, projection.source.maxY - resizeStartFrame.minY)
        )
      }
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

    if let regionDragStartFrame, let regionDragStartWorldPoint {
      let worldPoint = transform.worldPoint(for: viewPoint)
      updateRegionDrag(
        from: regionDragStartFrame,
        by: CanvasPoint(
          x: worldPoint.x - regionDragStartWorldPoint.x,
          y: worldPoint.y - regionDragStartWorldPoint.y
        )
      )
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
      if pendingCommandClickSelection != nil, let start = mouseDownViewPoint {
        guard hypot(viewPoint.x - start.x, viewPoint.y - start.y) > dragActivationSlop else { return }
        pendingCommandClickSelection = nil
        updateSelection(dragNodeIDs)
        if let id = pendingActivationNodeID { raiseToFront(id) }
      }
      let worldPoint = projection?.worldPoint(for: viewPoint) ?? transform.worldPoint(for: viewPoint)
      var delta = CanvasPoint(
        x: worldPoint.x - dragStartWorldPoint.x,
        y: worldPoint.y - dragStartWorldPoint.y
      )
      if let projection {
        delta = clampedFullscreenDelta(delta, projection: projection)
      }
      if workspaceRendererMode == .harness {
        workspaceHarness.updateHubCardArming(
          atViewPoint: viewPoint,
          draggingNodeIDs: Array(dragNodeIDs)
        )
      }
      var unconstrained: [CanvasRect] = []
      unconstrained.reserveCapacity(dragStartFrames.count)
      for start in dragStartFrames.values {
        unconstrained.append(start.offset(by: delta))
      }
      var guides: [AlignmentGuide] = []
      if let moving = unconstrained.dropFirst().reduce(unconstrained.first, { $0?.union($1) }) {
        let match = alignmentMatch(
          moving: moving,
          excludingNodeIDs: dragNodeIDs,
          excludingRegionIDs: []
        )
        delta.x += match.origin.x - moving.origin.x
        delta.y += match.origin.y - moving.origin.y
        guides = match.guides
      }
      snapshot.nodes = snapshot.nodes.map { node in
        guard let start = dragStartFrames[node.id] else { return node }
        var updated = node
        updated.frame = start.offset(by: delta)
        return updated
      }
      rebuildSpatialIndex()
      if workspaceRendererMode == .legacyRegions {
        updateDropTarget()
      }
      showAlignmentGuides(guides)
      syncHostViews()
      return
    }
  }

  private func alignmentMatch(
    moving: CanvasRect,
    excludingNodeIDs: Set<CanvasNodeID>,
    excludingRegionIDs: Set<UUID>
  ) -> AlignmentMatch {
    var others: [CanvasRect] = []
    for node in snapshot.nodes where !excludingNodeIDs.contains(node.id) {
      others.append(node.frame)
    }
    for region in snapshot.workspaces where !excludingRegionIDs.contains(region.id) {
      others.append(region.frame)
    }
    return AlignmentGuides.match(moving: moving, against: others)
  }

  private func showAlignmentGuides(_ guides: [AlignmentGuide]) {
    alignmentGuides = guides
    paintAlignmentGuides()
  }

  private func clearAlignmentGuides() {
    guard !alignmentGuides.isEmpty || !(guideLayer.sublayers ?? []).isEmpty else { return }
    alignmentGuides = []
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    guideLayer.sublayers = nil
    CATransaction.commit()
  }

  private func paintAlignmentGuides() {
    guideLayer.frame = bounds
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    guard !alignmentGuides.isEmpty else {
      guideLayer.sublayers = nil
      return
    }
    let color = alignmentGuideColor()
    var layers: [CALayer] = []
    for guide in alignmentGuides {
      let start: CanvasPoint
      let end: CanvasPoint
      switch guide.axis {
      case .vertical:
        start = CanvasPoint(x: guide.position, y: guide.extentMin)
        end = CanvasPoint(x: guide.position, y: guide.extentMax)
      case .horizontal:
        start = CanvasPoint(x: guide.extentMin, y: guide.position)
        end = CanvasPoint(x: guide.extentMax, y: guide.position)
      }
      let path = CGMutablePath()
      path.move(to: transform.viewPoint(for: start))
      path.addLine(to: transform.viewPoint(for: end))
      let stroke = CAShapeLayer()
      stroke.frame = bounds
      stroke.path = path
      stroke.fillColor = nil
      stroke.strokeColor = color
      stroke.lineWidth = 1.5
      stroke.lineCap = .round
      layers.append(stroke)
    }
    guideLayer.sublayers = layers
  }

  private func alignmentGuideColor() -> CGColor {
    let accent: MosaicRGBA
    if let regionDragID, let region = snapshot.workspaces.first(where: { $0.id == regionDragID }) {
      accent = region.accent.rgba
    } else if let dropTargetRegionID,
      let region = snapshot.workspaces.first(where: { $0.id == dropTargetRegionID })
    {
      accent = region.accent.rgba
    } else if let first = snapshot.nodes.first(where: { dragNodeIDs.contains($0.id) }),
      let region = snapshot.workspaces.region(containing: first.frame)
    {
      accent = region.accent.rgba
    } else {
      accent = MosaicBrand.tint
    }
    return NSColor(srgbRed: accent.red, green: accent.green, blue: accent.blue, alpha: 0.92)
      .cgColor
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
  @discardableResult
  private func snapDroppedTilesIntoLayout() -> Bool {
    guard !dragNodeIDs.isEmpty else { return false }
    // Draw order rather than `dragNodeIDs`, which is a Set: dropping several
    // tiles at once has to be deterministic.
    let dropping = snapshot.nodes.map(\.id).filter { dragNodeIDs.contains($0) }
    let layoutChanged = promoteFillLayoutsForDrop(dropping)
    // Slots taken earlier in *this* drop. Without them every tile in the group
    // measures against the same free set and they all pick the same slot.
    var claimed: [UUID: [CanvasRect]] = [:]

    for id in dropping {
      guard let index = snapshot.nodes.firstIndex(where: { $0.id == id }),
        snapshot.nodes[index].kind.occupiesLayoutSlot,
        let region = snapshot.workspaces.region(containing: snapshot.nodes[index].frame),
        region.layout != .freeform
      else { continue }

      // Slots already taken by tiles that were not part of this drag, plus the
      // ones this drop has handed out so far.
      let settled = snapshot.nodes
        .filter {
          !dragNodeIDs.contains($0.id)
            && $0.workspaceID == region.id
            && $0.kind.occupiesLayoutSlot
        }
        .map(\.frame)
      guard
        let slot = region.layout.slot(
          forDropAt: snapshot.nodes[index].frame,
          in: region.frame,
          occupied: settled + (claimed[region.id] ?? [])
        )
      else { continue }
      snapshot.nodes[index].frame = slot
      claimed[region.id, default: []].append(slot)
    }
    rebuildSpatialIndex()
    return layoutChanged
  }

  @discardableResult
  private func promoteFillLayoutsForDrop(_ dropping: [CanvasNodeID]) -> Bool {
    var layoutChanged = false
    let regionIDs = Set(
      dropping.compactMap { id -> UUID? in
        guard let node = snapshot.nodes.first(where: { $0.id == id }),
          node.kind.occupiesLayoutSlot
        else { return nil }
        return snapshot.workspaces.region(containing: node.frame)?.id
      }
    )
    for regionID in regionIDs {
      guard let index = snapshot.workspaces.firstIndex(where: { $0.id == regionID }) else {
        continue
      }
      let region = snapshot.workspaces[index]
      guard region.layout == .fill else { continue }
      let settled = snapshot.nodes.filter {
        !dragNodeIDs.contains($0.id)
          && $0.workspaceID == region.id
          && $0.kind.occupiesLayoutSlot
      }.count
      let arriving = dropping.filter { id in
        guard let node = snapshot.nodes.first(where: { $0.id == id }) else { return false }
        return node.kind.occupiesLayoutSlot && snapshot.workspaces.region(containing: node.frame)?.id == region.id
      }.count
      let next = region.layout.adopting(occupied: settled, incoming: arriving)
      guard next != region.layout else { continue }
      snapshot.workspaces[index].layout = next
      _ = reflow(snapshot.workspaces[index])
      layoutChanged = true
    }
    // Do not publish a second callback here. The caller folds this projection
    // into the same mouse-up commit as membership and tile frames.
    return layoutChanged
  }

  public override func mouseUp(with event: NSEvent) {
#if DEBUG
    if let pending = pendingCircleRadialClick {
      pendingCircleRadialClick = nil
      let point = convert(event.locationInWindow, from: nil)
      if !pending.cancelled, workspaceRendererMode == .harness, !snapshot.isOverviewing,
        maximizePresentation() == nil,
        hypot(point.x - pending.start.x, point.y - pending.start.y) <= dragActivationSlop,
        workspaceHarness.circlePreview.radialButtonHit(at: point) == pending.id {
        callbacks.workspaceArrangementMenuRequested(pending.id, event)
      }
      return
    }
    if circleConnectionDragActive {
      circleConnectionDragActive = false
      switch finishCircleConnectionPreview(at: convert(event.locationInWindow, from: nil)) {
      case let .blank(workspaceID, point):
        presentWireCreateMenu(workspaceID: workspaceID, at: point, event: event, circleOrigin: true)
      case let .tile(workspaceID, nodeID):
        callbacks.circleWireConnectTileRequested(nodeID, workspaceID)
      case nil:
        break
      }
      return
    }
#endif
#if DEBUG
    if let pending = pendingCircleClick {
      pendingCircleClick = nil
      let point = convert(event.locationInWindow, from: nil)
      if pending.dragging {
        workspaceHarness.updateCircleHubDrag(pending.id,
          delta: CGPoint(x: point.x - pending.point.x, y: point.y - pending.point.y))
        workspaceHarness.finishCircleHubDrag(pending.id)
        flushInteractiveScenePublish()
        return
      }
      if workspaceRendererMode == .harness, !snapshot.isOverviewing, maximizePresentation() == nil,
        !pending.cancelled,
        hypot(point.x - pending.point.x, point.y - pending.point.y) <= dragActivationSlop,
        workspaceHarness.circleHubHit(at: point) == pending.id,
        hitTestNode(at: transform.worldPoint(for: point)) == nil,
        event.clickCount == 1 || event.clickCount == 2 {
        workspaceHarness.activateCircleHub(pending.id, navigate: event.clickCount == 2)
      }
      return
    }
#endif
    if wireDragActive {
      let viewPoint = convert(event.locationInWindow, from: nil)
      let moved: CGFloat
      if let mouseDownViewPoint {
        moved = hypot(viewPoint.x - mouseDownViewPoint.x, viewPoint.y - mouseDownViewPoint.y)
      } else {
        moved = dragActivationSlop + 1
      }
      if moved <= dragActivationSlop {
        _ = workspaceHarness.cancelWireSession()
      } else {
        let world = transform.worldPoint(for: viewPoint)
        _ = workspaceHarness.finishWire(
          atWorld: world,
          viewPoint: viewPoint,
          transform: transform,
          event: event
        )
      }
      wireDragActive = false
      mouseDownViewPoint = nil
      return
    }

    if marqueeStartWorldPoint != nil {
      finishMarquee()
      return
    }

    if snapshot.isOverviewing, let pendingOverviewPickID, let mouseDownViewPoint {
      let end = convert(event.locationInWindow, from: nil)
      let moved = hypot(end.x - mouseDownViewPoint.x, end.y - mouseDownViewPoint.y)
      if moved <= dragActivationSlop {
        callbacks.overviewPickRequested(pendingOverviewPickID)
      }
      self.pendingOverviewPickID = nil
      self.mouseDownViewPoint = nil
      return
    }

    // Resolve click-vs-drag before the drag state is torn down below.
    if let original = pendingCommandClickSelection, let id = pendingActivationNodeID {
      let end = convert(event.locationInWindow, from: nil)
      if let start = mouseDownViewPoint,
        hypot(end.x - start.x, end.y - start.y) <= dragActivationSlop,
        isNodePresented(id)
      {
        var selection = original
        if selection.contains(id) { selection.remove(id) }
        else { selection.insert(id) }
        updateSelection(selection)
      }
      pendingCommandClickSelection = nil
      dragStartFrames = [:]
      dragNodeIDs = []
    }
    if let pendingActivationNodeID, let mouseDownViewPoint, !pendingActivationExtendsSelection {
      let end = convert(event.locationInWindow, from: nil)
      let moved = hypot(end.x - mouseDownViewPoint.x, end.y - mouseDownViewPoint.y)
      if moved <= dragActivationSlop,
        !mouseDownWasTitleBar,
        shouldBeginEditing(pendingActivationNodeID)
      {
        beginEditing(pendingActivationNodeID)
      }
    }
    pendingActivationNodeID = nil
    mouseDownViewPoint = nil
    pendingActivationExtendsSelection = false
    pendingActivationWasAlreadySelected = false

    if let resizeNodeID {
      if let node = snapshot.nodes.first(where: { $0.id == resizeNodeID }) {
        // Reuses the move path: both are just a new frame for the node.
        callbacks.nodesMoved([CanvasNodeFrameUpdate(id: node.id, frame: node.frame)])
      }
      self.resizeNodeID = nil
      resizeStartFrame = nil
      resizeStartWorldPoint = nil
      isInteracting = false
      clearAlignmentGuides()
      window?.invalidateCursorRects(for: self)
      return
    }

    if regionDragID != nil {
      finishRegionDrag()
      return
    }

    defer {
      panStartViewPoint = nil
      panStartViewport = nil
      dragStartWorldPoint = nil
      dragStartFrames = [:]
      dragNodeIDs = []
      isInteracting = false
      clearAlignmentGuides()
    }

    if !dragStartFrames.isEmpty {
      let framesBeforeDrop = Dictionary(
        uniqueKeysWithValues: snapshot.nodes.map { ($0.id, $0.frame) }
      )
      if workspaceRendererMode == .harness {
        if let armedID = workspaceHarness.consumeArmedHubCard(),
          dragNodeIDs.count == 1,
          let nodeID = dragNodeIDs.first,
          let node = snapshot.nodes.first(where: { $0.id == nodeID }),
          let dock = workspaceHarness.nextFrontColumnFrame(
            for: armedID,
            nodeID: node.id,
            size: node.frame.size
          )
        {
          let frameUpdate = CanvasNodeFrameUpdate(id: node.id, frame: dock)
          snapshot.nodes = snapshot.nodes.map { candidate in
            guard candidate.id == node.id else { return candidate }
            var updated = candidate
            updated.frame = dock
            return updated
          }
          rebuildSpatialIndex()
          callbacks.workspaceDropCommitted(
            [node.id], armedID, [frameUpdate], snapshot.workspaces
          )
          callbacks.workspaceMembershipChanged([node.id], armedID, [frameUpdate])
          dropTargetRegionID = nil
          syncHostViews()
          scheduleViewportSettle()
          return
        }
        workspaceHarness.disarmHubCard()
        let updates = snapshot.nodes.compactMap { node -> CanvasNodeFrameUpdate? in
          guard dragStartFrames[node.id] != nil, dragStartFrames[node.id] != node.frame else {
            return nil
          }
          return CanvasNodeFrameUpdate(id: node.id, frame: node.frame)
        }
        if !updates.isEmpty {
          callbacks.nodesMoved(updates)
        }
        dropTargetRegionID = nil
        syncHostViews()
        scheduleViewportSettle()
        return
      }
      let layoutChanged = snapDroppedTilesIntoLayout()
      let membershipTarget = dropTargetRegionID
      let membershipIDs = dragNodeIDs
        .filter { id in
          snapshot.nodes.first(where: { $0.id == id })?.workspaceID != membershipTarget
      }
      let updates = snapshot.nodes.compactMap { node -> CanvasNodeFrameUpdate? in
        guard let frameBefore = framesBeforeDrop[node.id] else { return nil }
        let changed = dragStartFrames[node.id] != nil
          ? dragStartFrames[node.id] != node.frame
          : frameBefore != node.frame
        guard changed else {
          return nil
        }
        return CanvasNodeFrameUpdate(id: node.id, frame: node.frame)
      }
      if !membershipIDs.isEmpty || layoutChanged {
        // One semantic batch for the whole drop. The feature layer validates
        // the target and records one undo/persistence unit, including the
        // resulting frames and fill promotion for every tile in the gesture.
        let ids = snapshot.nodes.map(\.id).filter { dragNodeIDs.contains($0) }
        callbacks.workspaceDropCommitted(
          ids, membershipTarget, updates, snapshot.workspaces
        )
        // Keep the old narrow callback alive for canvas-only clients. The
        // production controller installs only workspaceDropCommitted, so this
        // compatibility notification cannot create a second app edit.
        callbacks.workspaceMembershipChanged(ids, membershipTarget, updates)
      } else if !updates.isEmpty {
        // A move within the same explicit membership (or a free-tile move)
        // remains an ordinary geometry edit; pointer movement alone must not
        // become a membership transaction.
        callbacks.nodesMoved(updates)
      }
      dropTargetRegionID = nil
      redrawRegions()
      syncHostViews()
      scheduleViewportSettle()
      return
    }

    if panStartViewport != nil {
      scheduleViewportSettle()
    }
  }

  public override func scrollWheel(with event: NSEvent) {
    // Fullscreen has no viewport to pan or zoom; scrolling inside a presented
    // terminal or note never reaches here — their views take it first.
    guard maximizePresentation() == nil else { return }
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
    guard maximizePresentation() == nil else { return }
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
    onCanvasFloorClick?()
    presentContextMenu(for: event)
  }

  private func presentContextMenu(for event: NSEvent) {
    let presentation = maximizePresentation()
    // A fullscreen workspace is still the canvas — through the projection —
    // so the create menu works and its click lands inside the workspace. A
    // fullscreen *tile* has no canvas behind it to act on.
    if let presentation, presentation.projection == nil { return }
    let eventKey = (timestamp: event.timestamp, number: event.eventNumber)
    if let last = lastContextMenuEvent, last == eventKey { return }
    lastContextMenuEvent = eventKey

    window?.makeFirstResponder(self)
    let viewPoint = convert(event.locationInWindow, from: nil)
    let worldPoint =
      presentation?.projection?.worldPoint(for: viewPoint)
      ?? transform.worldPoint(for: viewPoint)

    canvasMenuLogger.notice(
      """
      context-menu gesture view=(\(viewPoint.x), \(viewPoint.y)) \
      world=(\(worldPoint.x), \(worldPoint.y))
      """
    )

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
#if DEBUG
    if event.keyCode == 53, pendingCircleRadialClick != nil {
      pendingCircleRadialClick?.cancelled = true
      return
    }
    if event.keyCode == 53, circleConnectionDragActive {
      workspaceHarness.circlePreview.cancelConnectionPreview()
      return
    }
    let circleKeyFlags = event.modifierFlags.intersection([.shift, .command, .option, .control])
    if event.keyCode == 48, circleKeyFlags.isEmpty || circleKeyFlags == .shift,
      pendingCircleClick == nil, workspaceRendererMode == .harness,
      !snapshot.isOverviewing, maximizePresentation() == nil,
      workspaceHarness.traverseCircleHub(backwards: circleKeyFlags == .shift) {
      return
    }
    if event.keyCode == 53, pendingCircleClick != nil {
      if pendingCircleClick?.dragging == true { _ = workspaceHarness.cancelActiveHubDrag() }
      pendingCircleClick = nil
      return
    }
    if (event.keyCode == 36 || event.keyCode == 76),
      event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty,
      workspaceRendererMode == .harness, workspaceHarness.isCirclePreview,
      !snapshot.isOverviewing, maximizePresentation() == nil,
      let id = workspaceHubPresentation.expandedWorkspaceID {
      if !event.isARepeat { workspaceHarness.activateCircleHub(id, navigate: true) }
      return
    }
#endif
    if event.keyCode == 49 {
      // Space-pan has nothing to pan while fullscreen.
      guard maximizePresentation() == nil else { return }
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
      if pendingCommandClickSelection != nil {
        pendingCommandClickSelection = nil
        pendingActivationNodeID = nil
        pendingActivationExtendsSelection = false
        pendingActivationWasAlreadySelected = false
        mouseDownViewPoint = nil
        dragStartWorldPoint = nil
        dragStartFrames = [:]
        dragNodeIDs = []
        isInteracting = false
        return
      }
      if marqueeStartWorldPoint != nil {
        clearMarquee()
        return
      }
      if onEscapeChrome?() == true { return }
      if workspaceHarness.cancelWireSession() {
        wireDragActive = false
        return
      }
      if workspaceHarness.cancelActiveHubDrag() {
        return
      }
      if workspaceHarness.armedHubCardID != nil {
        workspaceHarness.disarmHubCard()
        return
      }
      // Innermost out: first the editing session, then the presentation. A
      // second press with nothing focused leaves fullscreen or harness focus.
      if snapshot.focusedNodeID != nil {
        endEditing()
      } else if maximizePresentation() != nil {
        callbacks.exitMaximizedRequested()
      } else if workspaceRendererMode == .harness,
        workspaceHubPresentation.expandedWorkspaceID != nil
      {
        callbacks.workspaceHubFocusExitRequested()
      }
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
    // Fullscreen: the canvas's world-derived rects are meaningless, but the
    // presented tiles' resize corners are real — project them.
    if let presentation = maximizePresentation() {
      addCursorRect(bounds, cursor: .arrow)
      guard let projection = presentation.projection else { return }
      let resizeCursor = NSCursor.frameResize(position: .bottomRight, directions: .all)
      for (node, _) in presentation.tiles {
        let handle = CanvasRect(
          x: node.frame.maxX - resizeHandleSize,
          y: node.frame.maxY - resizeHandleSize,
          width: resizeHandleSize,
          height: resizeHandleSize
        )
        let rect = projection.viewRect(for: handle)
        if rect.intersects(bounds) {
          addCursorRect(rect, cursor: resizeCursor)
        }
      }
      return
    }
    if spaceKeyDown {
      addCursorRect(bounds, cursor: .openHand)
      return
    }
    addCursorRect(bounds, cursor: .arrow)

    let resizeCursor = NSCursor.frameResize(position: .bottomRight, directions: .all)

    // Regions first, so the tile rects added below win where they overlap —
    // a later cursor rect takes precedence, and tiles are drawn on top.
    guard workspaceRendererMode == .legacyRegions else {
      for node in snapshot.nodes where isNodePresented(node.id) {
        let handle = CanvasRect(
          x: node.frame.maxX - resizeHandleSize,
          y: node.frame.maxY - resizeHandleSize,
          width: resizeHandleSize,
          height: resizeHandleSize
        )
        let rect = transform.viewRect(for: handle)
        if rect.intersects(bounds) {
          addCursorRect(rect, cursor: resizeCursor)
        }
      }
      return
    }
    for region in snapshot.workspaces {
      let title = transform.viewRect(for: regionTitleBarRect(of: region))
      if title.intersects(bounds) {
        addCursorRect(title, cursor: .openHand)
      }
      let handle = transform.viewRect(for: regionResizeHandleRect(of: region))
      if handle.intersects(bounds) {
        addCursorRect(handle, cursor: resizeCursor)
      }
      // Added after the title strip's `.openHand`, so these small rects
      // inside it win rather than promising a drag the click won't start.
      let buttonRects = [
        regionCloseButtonRect(of: region),
        regionMaximizeButtonRect(of: region),
        regionSettingsButtonRect(of: region),
        regionLayoutButtonRect(of: region),
      ]
      for buttonRect in buttonRects {
        let rect = transform.viewRect(for: buttonRect)
        if rect.intersects(bounds) {
          addCursorRect(rect, cursor: .arrow)
        }
      }
    }

    // Diagonal resize cursor over each tile's bottom-right handle.
    for node in snapshot.nodes where isNodePresented(node.id) {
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
#if DEBUG
    let started = CACurrentMediaTime()
    defer {
      cameraUpdateMilliseconds.append((CACurrentMediaTime() - started) * 1000)
      if cameraUpdateMilliseconds.count > 120 { cameraUpdateMilliseconds.removeFirst() }
    }
#endif
    isInteracting = true
    if cameraGestureStartZoom == nil {
      cameraGestureStartZoom = transform.viewport.zoom
    }
    transform.viewSize = CanvasSize(width: bounds.width, height: bounds.height)
    cameraHostContainer.frame = bounds
    transform.viewport = viewport.clamped()
    snapshot.viewport = transform.viewport
    if workspaceHarness.isCirclePreview { refreshSuppressedWorkspaceMembers() }

    // Single coordinate path for tiles + plates: recompute view geometry every
    // frame with implicit CA actions disabled.
    redrawBackground()
    redrawRegions()
    syncHostsForCamera()
    scheduleInteractiveScenePublish()
  }

  /// Move/cull tile hosts for the live camera without re-running content apply
  /// (that is what made dense rooms sticky). New hosts still get a full update.
  private func syncHostsForCamera() {
    transform.viewSize = CanvasSize(width: bounds.width, height: bounds.height)
    guard bounds.width > 0, bounds.height > 0 else { return }
    if maximizePresentation() != nil {
      syncHostViews()
      return
    }
    let visible = transform.viewport.visibleWorldRect(viewSize: transform.viewSize)
      .expanded(by: 64)
    let visibleIDs = spatialIndex.nodeIDs(intersecting: visible, grid: spatialGrid)
      .filter(isNodePresented)
    let nodesByID = Dictionary(uniqueKeysWithValues: snapshot.nodes.map { ($0.id, $0) })

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }

    for (id, host) in hostViews where !visibleIDs.contains(id) {
      hostViews.removeValue(forKey: id)
      removeHost(host)
    }
    for (id, host) in departingHostViews {
      removeHost(host)
      departingHostViews.removeValue(forKey: id)
    }

    let backing = window?.backingScaleFactor ?? 2
    for id in visibleIDs {
      guard let node = nodesByID[id] else { continue }
      // Pixel-align so subpixel view rects do not thrash layout every mousemove.
      let viewRect = alignedRect(transform.viewRect(for: node.frame), scale: backing)
      if let host = hostViews[id] {
        if !rectsNearlyEqual(host.frame, viewRect) {
          host.setCameraFrame(viewRect)
        }
        continue
      }
      let isSelected = snapshot.selection.contains(id)
      let isFocused = snapshot.focusedNodeID == id
      let tier = NodeRenderTierResolver.tier(
        for: node,
        viewport: transform.viewport,
        isSelected: isSelected,
        isFocused: isFocused
      )
      if let departing = departingHostViews.removeValue(forKey: id) {
        removeHost(departing)
      }
      let host = CanvasNodeHostView(node: node, tier: tier, contentFactory: contentFactory, deferContent: true)
      host.frame = viewRect
      cameraHostContainer.addSubview(host)
      host.update(
        node: node,
        tier: tier,
        isSelected: isSelected,
        zoom: transform.zoom,
        theme: theme,
        deferContent: true
      )
      hostViews[id] = host
    }
    pruneOrphanedHosts()
    syncWorkspaceHarnessProjection()
  }

  private func alignedRect(_ rect: CGRect, scale: CGFloat) -> CGRect {
    let s = max(scale, 1)
    return CGRect(
      x: (rect.origin.x * s).rounded() / s,
      y: (rect.origin.y * s).rounded() / s,
      width: max(1 / s, (rect.size.width * s).rounded() / s),
      height: max(1 / s, (rect.size.height * s).rounded() / s)
    )
  }

  private func rectsNearlyEqual(_ a: CGRect, _ b: CGRect) -> Bool {
    abs(a.origin.x - b.origin.x) < 0.01
      && abs(a.origin.y - b.origin.y) < 0.01
      && abs(a.size.width - b.size.width) < 0.01
      && abs(a.size.height - b.size.height) < 0.01
  }

  private func scheduleInteractiveScenePublish() {
    guard interactiveScenePublishWorkItem == nil else { return }
    let work = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.interactiveScenePublishWorkItem = nil
      self.onSceneUpdated?(self.currentSnapshot)
    }
    interactiveScenePublishWorkItem = work
    DispatchQueue.main.asyncAfter(
      deadline: .now() + interactiveScenePublishInterval,
      execute: work
    )
  }

  private func flushInteractiveScenePublish() {
    interactiveScenePublishWorkItem?.cancel()
    interactiveScenePublishWorkItem = nil
    onSceneUpdated?(currentSnapshot)
  }

  private func scheduleViewportSettle() {
    viewportSettleWorkItem?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self else { return }
      let startZoom = self.cameraGestureStartZoom
      self.cameraGestureStartZoom = nil
      // Push the landed camera before dropping the interacting flag so a stale
      // store echo cannot snap the viewport sideways.
      self.callbacks.viewportSettled(self.transform.viewport)
      self.isInteracting = false
      // Scroll/magnify schedule settle after ~0.12s of *no movement* — not only
      // on mouse-up. A full syncHostViews here re-applied every tile and looked
      // like a hard jolt when the finger paused. Pan-only can keep the frames
      // already set by syncHostsForCamera; zoom still needs a content pass.
      let zoomChanged =
        startZoom.map { abs($0 - self.transform.viewport.zoom) > 0.02 } ?? true
      if zoomChanged || self.hostViews.values.contains(where: { $0.needsContentMaterialization }) {
        self.syncHostViews()
      } else {
        self.window?.invalidateCursorRects(for: self)
      }
      self.flushInteractiveScenePublish()
    }
    viewportSettleWorkItem = work
    DispatchQueue.main.asyncAfter(deadline: .now() + viewportSettleDelay, execute: work)
  }

  private func updateSelection(_ selection: Set<CanvasNodeID>) {
    let selection = selection.filter(isNodePresented)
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
      cameraHostContainer.addSubview(host)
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
    callbacks.regionsChanged(snapshot.workspaces)
  }

  private func hitTestNode(at worldPoint: CanvasPoint) -> CanvasNode? {
    let query = CanvasRect(x: worldPoint.x, y: worldPoint.y, width: 0.001, height: 0.001)
      .expanded(by: 1)
    let candidates = spatialIndex.nodeIDs(intersecting: query, grid: spatialGrid)
    return snapshot.nodes.last {
      isNodePresented($0.id) && candidates.contains($0.id) && $0.frame.contains(worldPoint)
    }
  }

  private func isTitleBarClick(_ node: CanvasNode, at viewPoint: CGPoint) -> Bool {
    guard node.kind != .text else { return false }
    return hostViews[node.id]?.isTitleBar(atCanvasPoint: viewPoint, from: self) ?? false
  }

  private func rebuildSpatialIndex() {
    spatialIndex = spatialGrid.index(nodes: snapshot.nodes)
  }

  private func syncHostViews(diff: SceneDiff? = nil) {
    transform.viewSize = CanvasSize(width: bounds.width, height: bounds.height)
    guard bounds.width > 0, bounds.height > 0 else { return }
    if let factory = contentFactory as? DefaultCanvasNodeContentFactory {
      factory.selection = snapshot.selection
      factory.maximizedNodeID = snapshot.maximizedNodeID
    }

    let presentation = maximizePresentation()
    let animate = diff != nil
    let duration = sceneAnimationDuration

    // Fullscreen shows exactly the presented tiles; the canvas shows whatever
    // the viewport reaches. Everything else loses its host — sessions and
    // content live above the view layer, so this is the same teardown culling
    // already does.
    let visibleIDs: Set<CanvasNodeID>
    if let presentation {
      visibleIDs = Set(presentation.tiles.map(\.node.id)).filter(isNodePresented)
    } else {
      let visible = transform.viewport.visibleWorldRect(viewSize: transform.viewSize)
        .expanded(by: 64)
      visibleIDs = spatialIndex.nodeIDs(intersecting: visible, grid: spatialGrid)
        .filter(isNodePresented)
    }

    let nodesByID = Dictionary(uniqueKeysWithValues: snapshot.nodes.map { ($0.id, $0) })
    let removedModelIDs = diff?.removedNodeIDs ?? []
    purgeStaleDepartingHosts(keeping: animate ? removedModelIDs : [])

    // Model deletes that still have a host: depart with a fade. Culling a host
    // whose node still exists is never animated.
    for (id, host) in hostViews where !visibleIDs.contains(id) || removedModelIDs.contains(id) {
      hostViews.removeValue(forKey: id)
      // A deleted host may remain visible during its fade. Clear the
      // presentation-only workspace relation before it enters the departing
      // collection, so the departing view cannot retain a stale port.
      host.updateWorkspacePort(nil)
      if animate, removedModelIDs.contains(id), duration > 0, !host.prefersImmediateRemoval {
        beginDepartingHost(host, id: id, duration: duration)
      } else {
        removeHost(host)
        departingHostViews.removeValue(forKey: id)
      }
    }

    for id in visibleIDs {
      guard let node = nodesByID[id] else { continue }
      let isSelected = snapshot.selection.contains(id)
      let isFocused = snapshot.focusedNodeID == id
      let viewRect: CGRect
      let zoom: Double
      var layoutNode = node
      if let presented = presentation?.frame(of: id) {
        // Presented 1:1: the node is laid out *at* its on-screen size, so its
        // content reflows to genuinely use the space — a terminal picks up
        // more rows and columns — rather than being the small tile scaled up.
        viewRect = presented
        zoom = 1
        layoutNode.frame = CanvasRect(
          x: 0, y: 0,
          width: presented.width, height: presented.height
        )
      } else {
        let backing = window?.backingScaleFactor ?? 2
        viewRect = alignedRect(transform.viewRect(for: node.frame), scale: backing)
        zoom = transform.zoom
      }
      // The tier follows what is on screen: presented tiles are window-sized
      // at zoom 1, so none of them demote to thumbnails no matter how far the
      // canvas underneath happens to be zoomed out.
      let tier = NodeRenderTierResolver.tier(
        for: layoutNode,
        viewport: presentation == nil ? transform.viewport : CanvasViewport(center: .zero, zoom: 1),
        isSelected: isSelected,
        isFocused: isFocused
      )

      let isModelInsert = diff?.insertedNodeIDs.contains(id) == true
      let isModelMove = diff?.movedNodeIDs.contains(id) == true
      let deferNewContent = cameraGestureStartZoom != nil && presentation == nil

      if let host = hostViews[id] {
        host.update(
          node: layoutNode,
          tier: tier,
          isSelected: isSelected,
          zoom: zoom,
          theme: theme,
          isOverviewing: snapshot.isOverviewing,
          attention: overviewAttentionStore(),
          deferContent: deferNewContent
        )
        if animate, isModelMove, duration > 0, !rectsNearlyEqual(host.frame, viewRect) {
          NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            context.allowsImplicitAnimation = true
            host.animator().frame = viewRect
          }
        } else if !rectsNearlyEqual(host.frame, viewRect) {
          host.frame = viewRect
        }
      } else {
        // Cancel a pending depart if the same id is re-inserted immediately.
        if let departing = departingHostViews.removeValue(forKey: id) {
          removeHost(departing)
        }
        let host = CanvasNodeHostView(node: layoutNode, tier: tier, contentFactory: contentFactory,
          deferContent: deferNewContent)
        host.frame = viewRect
        // Into the window *before* the update, so content views see a real
        // window and can restore state that only exists there — first responder.
        cameraHostContainer.addSubview(host)
        host.update(
          node: layoutNode,
          tier: tier,
          isSelected: isSelected,
          zoom: zoom,
          theme: theme,
          isOverviewing: snapshot.isOverviewing,
          attention: overviewAttentionStore(),
          deferContent: deferNewContent
        )
        hostViews[id] = host
        // Culling attach (node already in the model) must not fade in — only
        // a true model insert does.
        if animate, isModelInsert, duration > 0 {
          host.alphaValue = 0
          // Affine scale parks NSOutlineView chrome at the pre-animation rect.
          if !host.prefersImmediateRemoval {
            host.layer?.setAffineTransform(CGAffineTransform(scaleX: 0.96, y: 0.96))
          }
          NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            context.allowsImplicitAnimation = true
            host.animator().alphaValue = 1
          }
          if !host.prefersImmediateRemoval {
            CATransaction.begin()
            CATransaction.setAnimationDuration(duration)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
            host.layer?.setAffineTransform(.identity)
            CATransaction.commit()
          }
        }
      }
    }

    pruneOrphanedHosts()
    syncMaximizeOverlays(presentation)

    // Tiles moved, so the resize handles did too.
    window?.invalidateCursorRects(for: self)
    syncWorkspaceHarnessProjection()
  }

  private func purgeStaleDepartingHosts(keeping ids: Set<CanvasNodeID>) {
    for (id, host) in departingHostViews where !ids.contains(id) {
      removeHost(host)
      departingHostViews.removeValue(forKey: id)
    }
  }

  private func removeHost(_ host: CanvasNodeHostView) {
    host.prepareForRemoval()
    host.removeFromSuperview()
  }

  private func pruneOrphanedHosts() {
    let live = Set(
      (Array(hostViews.values) + Array(departingHostViews.values)).map { ObjectIdentifier($0) }
    )
    for subview in cameraHostContainer.subviews {
      guard let host = subview as? CanvasNodeHostView else { continue }
      if !live.contains(ObjectIdentifier(host)) {
        removeHost(host)
      }
    }
  }

  private func beginDepartingHost(
    _ host: CanvasNodeHostView,
    id: CanvasNodeID,
    duration: TimeInterval
  ) {
    host.isDeparting = true
    departingHostViews[id] = host
    NSAnimationContext.runAnimationGroup({ context in
      context.duration = duration
      context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      context.allowsImplicitAnimation = true
      host.animator().alphaValue = 0
    }, completionHandler: { [weak self, weak host] in
      MainActor.assumeIsolated {
        guard let self else { return }
        if self.departingHostViews[id] === host {
          if let host {
            self.removeHost(host)
          }
          self.departingHostViews.removeValue(forKey: id)
        }
      }
    })
  }

  /// Draws each workspace as a labelled plate under the tiles, so it reads as a
  /// region of the canvas rather than a separate page.
  private func redrawRegions(animated: Bool = false) {
    regionLayer.frame = bounds
    // Fullscreen leaves nothing of the canvas on screen; the plates come back
    // with the next redraw after the presentation ends.
    let presenting = maximizePresentation() != nil
    let harnessActive = workspaceRendererMode == .harness && !presenting
    regionLayer.isHidden = presenting || harnessActive
    guard !presenting, !harnessActive, bounds.width > 0, bounds.height > 0 else {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      regionLayer.sublayers = nil
      CATransaction.commit()
      return
    }

    // Explicit crossfade only for model-driven layout changes. Pan/zoom rebuilds
    // these layers every frame; Core Animation's default implicit fade is what
    // left a second accent band ghosting over the title strip.
    let useCrossfade = animated && sceneAnimationDuration > 0
    if useCrossfade {
      let transition = CATransition()
      transition.type = .fade
      transition.duration = sceneAnimationDuration
      transition.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      regionLayer.add(transition, forKey: "regionCrossfade")
    } else {
      regionLayer.removeAnimation(forKey: "regionCrossfade")
    }

    withEffectiveAppearance {
      let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2

      // Tile membership is explicit, so each header's count is derived from
      // the node workspace id rather than from the compatibility frame.
      var tileCounts: [UUID: Int] = [:]
      for node in snapshot.nodes {
        if let workspaceID = node.workspaceID,
          snapshot.workspaces.contains(where: { $0.id == workspaceID })
        {
          tileCounts[workspaceID, default: 0] += 1
        }
      }

      // Do not cull by the live viewport: interactive camera slides these
      // layers with an affine transform, so plates just off-screen still need
      // to exist or they pop in on settle only.
      let layers = snapshot.workspaces.flatMap { region -> [CALayer] in
        guard !region.frame.isEmpty else { return [] }
        let rect = transform.viewRect(for: region.frame)

        // Each workspace paints with its own accent, deliberately absolute —
        // the color is a label the user picked, the same in either appearance.
        // Since the chip redesign the colour is an identity mark only; being
        // *selected* speaks the system accent, like every other surface.
        let accent = NSColor(
          srgbRed: region.accent.rgba.red,
          green: region.accent.rgba.green,
          blue: region.accent.rgba.blue,
          alpha: 1
        )
        let fill = accent.withAlphaComponent(theme.alphaSubtle).cgColor
        let stroke = accent.withAlphaComponent(theme.alphaStroke).cgColor
        let dropFill = accent.withAlphaComponent(theme.alphaPressed).cgColor
        let dropStroke = accent.cgColor
        // Header ink sits on the neutral plate now, not on a saturated band.
        // Wallpapers are absolute fills, so their ink resolves by luma the
        // same way the chip's does instead of following the appearance.
        let controlsInk: CGColor
        let countInk: CGColor
        if let wallpaper = region.wallpaper.rgba {
          let ink = MosaicPalette.ink(on: wallpaper)
          controlsInk = ink.withAlphaComponent(0.92).cgColor
          countInk = ink.withAlphaComponent(0.65).cgColor
        } else {
          controlsInk = theme.colors.grayText.cgColor
          countInk = theme.colors.tertiaryText.cgColor
        }

        let isDropTarget = region.id == dropTargetRegionID
        let isSelected = region.id == activeWorkspaceID
        var layers: [CALayer] = []

        // Selected reads as everywhere else since step 3: 2px accent border
        // plus the outer halo. The halo ring starts at the border's outside
        // edge, so its stroke is centred half a border plus half a spread out.
        if isSelected && !isDropTarget {
          let spread = MosaicSelectionChrome.haloSpread
          let haloInset = (MosaicSelectionChrome.selectedBorderWidth + spread) / 2
          let halo = CAShapeLayer()
          halo.name = MosaicSelectionChrome.haloLayerName
          halo.frame = bounds
          halo.path = CGPath(
            roundedRect: rect.insetBy(dx: -haloInset, dy: -haloInset),
            cornerWidth: theme.cornerRadiusLarge + haloInset,
            cornerHeight: theme.cornerRadiusLarge + haloInset,
            transform: nil
          )
          halo.fillColor = nil
          halo.strokeColor = theme.colors.accentMuted.cgColor
          halo.lineWidth = spread
          halo.contentsScale = scale
          layers.append(halo)
        }

        let plate = CAShapeLayer()
        plate.frame = bounds
        plate.path = CGPath(
          roundedRect: rect,
          cornerWidth: theme.cornerRadiusLarge,
          cornerHeight: theme.cornerRadiusLarge,
          transform: nil
        )
        // A tile dragged over the region lights it up, so the drop is not a
        // guess.
        if let color = region.wallpaper.rgba {
          plate.fillColor = NSColor(
            srgbRed: color.red,
            green: color.green,
            blue: color.blue,
            alpha: isDropTarget ? 0.92 : 1
          ).cgColor
        } else {
          plate.fillColor = isDropTarget ? dropFill : fill
        }
        if isDropTarget {
          plate.strokeColor = dropStroke
          plate.lineWidth = MosaicSelectionChrome.selectedBorderWidth
          plate.lineDashPattern = [6, 4]
        } else if isSelected {
          plate.strokeColor = theme.colors.accent.cgColor
          plate.lineWidth = MosaicSelectionChrome.selectedBorderWidth
        } else {
          plate.strokeColor = stroke
          plate.lineWidth = MosaicSelectionChrome.idleBorderWidth
        }
        plate.contentsScale = scale
        layers.append(plate)

        // The name rides in a chip of the user's colour on the neutral strip —
        // identity shrinks to a label instead of a full-strength band, and the
        // ink flips black/white with the tint so any accent stays readable.
        let zoom = CGFloat(transform.zoom)
        let stripHeight = min(
          rect.height,
          CGFloat(WorkspaceLayout.titleInset) * zoom
        )
        let chipFontSize = theme.fontSizeCaption * zoom
        let chipLabelHeight = chipFontSize * 1.4
        let chipPadding = theme.spacingS * zoom
        let showsName = zoom >= 0.45
        let buttonRow = transform.viewRect(for: regionCloseButtonRect(of: region))
        let chipHeight = min(max(buttonRow.height, 4), max(4, stripHeight - 2 * zoom))
        let chipLeading = theme.cornerRadiusLarge * zoom
        let chipX = rect.minX + chipLeading
        let controlsMinX = transform.viewRect(for: regionLayoutButtonRect(of: region)).minX
        let chipMaxWidth = max(0, controlsMinX - chipPadding - chipX)

        let name = region.name.isEmpty ? "Untitled Workspace" : region.name
        let chipFont = NSFont.systemFont(ofSize: theme.fontSizeCaption, weight: .semibold)
        let measuredName = NSAttributedString(
          string: name,
          attributes: [.font: NSFont.systemFont(ofSize: chipFontSize, weight: .semibold)]
        ).size().width
        let chipWidth = showsName
          ? min(chipMaxWidth, ceil(measuredName) + 2 * chipPadding)
          : min(chipMaxWidth, chipHeight * 2.6)

        let chipRect = CGRect(
          x: chipX,
          y: buttonRow.midY - chipHeight / 2,
          width: chipWidth,
          height: chipHeight
        )
        if chipRect.width > 4 {
          let chip = CAShapeLayer()
          chip.frame = bounds
          chip.path = CGPath(
            roundedRect: chipRect,
            cornerWidth: min(theme.cornerRadiusSmall * zoom, chipHeight / 2),
            cornerHeight: min(theme.cornerRadiusSmall * zoom, chipHeight / 2),
            transform: nil
          )
          chip.fillColor = accent.cgColor
          chip.contentsScale = scale
          layers.append(chip)
        }

        if showsName, chipRect.width > 2 * chipPadding {
          let label = CATextLayer()
          label.string = name
          label.font = chipFont
          label.fontSize = chipFontSize
          label.foregroundColor = MosaicPalette.ink(on: region.accent.rgba).cgColor
          label.contentsScale = scale
          label.truncationMode = .end
          label.frame = CGRect(
            x: chipRect.minX + chipPadding,
            y: chipRect.midY - chipLabelHeight / 2,
            width: max(0, chipRect.width - 2 * chipPadding),
            height: chipLabelHeight
          )
          layers.append(label)

          // "N tiles" keeps the header honest about what the region holds;
          // it yields silently when the strip runs out of room.
          let count = tileCounts[region.id] ?? 0
          let countString = count == 1 ? "1 tile" : "\(count) tiles"
          let countX = chipRect.maxX + chipPadding
          let countWidth = min(
            ceil(
              NSAttributedString(
                string: countString,
                attributes: [.font: NSFont.systemFont(ofSize: chipFontSize)]
              ).size().width
            ),
            controlsMinX - chipPadding - countX
          )
          if countWidth > 24 {
            let countLabel = CATextLayer()
            countLabel.string = countString
            countLabel.font = NSFont.systemFont(ofSize: theme.fontSizeCaption)
            countLabel.fontSize = chipFontSize
            countLabel.foregroundColor = countInk
            countLabel.contentsScale = scale
            countLabel.truncationMode = .end
            countLabel.frame = CGRect(
              x: countX,
              y: chipRect.midY - chipLabelHeight / 2,
              width: countWidth,
              height: chipLabelHeight
            )
            layers.append(countLabel)
          }
        }

        // Corner mark for the resize handle: an arc concentric with the plate's
        // own rounded corner, a little inside it, so it reads as an echo of the
        // border's curve rather than an unrelated bracket dropped on top.
        let grip = CAShapeLayer()
        grip.frame = bounds
        let gripInset: CGFloat = 2
        let gripRadius = max(4, min(12, min(rect.width, rect.height) / 4) - gripInset)
        let cornerCenter = CGPoint(x: rect.maxX - 12, y: rect.maxY - 12)
        let gripPath = CGMutablePath()
        gripPath.addArc(
          center: cornerCenter,
          radius: gripRadius,
          startAngle: 0,
          endAngle: .pi / 2,
          clockwise: false
        )
        grip.path = gripPath
        grip.fillColor = nil
        // The grip echoes the border's curve, so it takes the border's colour.
        grip.strokeColor = plate.strokeColor
        grip.lineWidth = 2
        grip.lineCap = .round
        grip.contentsScale = scale
        layers.append(grip)

        let isMaximized = region.id == snapshot.maximizedRegionID
        layers.append(
          closeButtonLayer(
            rect: transform.viewRect(for: regionCloseButtonRect(of: region)),
            tint: controlsInk,
            scale: scale
          )
        )
        layers.append(
          maximizeButtonLayer(
            rect: transform.viewRect(for: regionMaximizeButtonRect(of: region)),
            isMaximized: isMaximized,
            tint: controlsInk,
            scale: scale
          )
        )
        layers.append(
          symbolButtonLayer(
            "gearshape",
            rect: transform.viewRect(for: regionSettingsButtonRect(of: region)),
            tint: controlsInk,
            scale: scale
          )
        )
        layers.append(
          symbolButtonLayer(
            "square.grid.2x2",
            rect: transform.viewRect(for: regionLayoutButtonRect(of: region)),
            tint: controlsInk,
            scale: scale
          )
        )

        return layers
      }

      if useCrossfade {
        regionLayer.sublayers = layers
      } else {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        regionLayer.sublayers = layers
        CATransaction.commit()
      }
    }
  }

  /// A small rounded chip with a hand-drawn glyph, matching the grip mark's
  /// technique rather than pulling in `NSImage` — these are drawn straight into
  /// a `CALayer`, which has no tinting story for template images as simple as a
  /// couple of `CAShapeLayer` strokes.
  private func buttonChip(rect: CGRect, tint: CGColor, scale: CGFloat) -> CAShapeLayer {
    let chip = CAShapeLayer()
    chip.frame = bounds
    chip.path = CGPath(
      roundedRect: rect,
      cornerWidth: theme.cornerRadiusNested,
      cornerHeight: theme.cornerRadiusNested,
      transform: nil
    )
    chip.fillColor = tint.copy(alpha: 0.12)
    chip.contentsScale = scale
    return chip
  }

  private func closeButtonLayer(rect: CGRect, tint: CGColor, scale: CGFloat) -> CALayer {
    let container = CALayer()
    container.frame = bounds
    container.addSublayer(buttonChip(rect: rect, tint: tint, scale: scale))

    let glyph = CAShapeLayer()
    glyph.frame = bounds
    let inset = rect.insetBy(dx: 6, dy: 6)
    let path = CGMutablePath()
    path.move(to: CGPoint(x: inset.minX, y: inset.minY))
    path.addLine(to: CGPoint(x: inset.maxX, y: inset.maxY))
    path.move(to: CGPoint(x: inset.minX, y: inset.maxY))
    path.addLine(to: CGPoint(x: inset.maxX, y: inset.minY))
    glyph.path = path
    glyph.strokeColor = tint
    glyph.fillColor = nil
    glyph.lineWidth = 1.4
    glyph.lineCap = .round
    glyph.contentsScale = scale
    container.addSublayer(glyph)
    return container
  }

  /// A small square outline; the maximized state shows a second, smaller
  /// square tucked inside it — the same "two overlapping rects" shorthand
  /// macOS has used for its own window zoom control.
  private func maximizeButtonLayer(
    rect: CGRect,
    isMaximized: Bool,
    tint: CGColor,
    scale: CGFloat
  ) -> CALayer {
    let container = CALayer()
    container.frame = bounds
    container.addSublayer(buttonChip(rect: rect, tint: tint, scale: scale))

    let glyph = CAShapeLayer()
    glyph.frame = bounds
    let path = CGMutablePath()
    let outer = rect.insetBy(dx: 6, dy: 6)
    path.addRect(outer)
    if isMaximized {
      let inner = outer.insetBy(dx: outer.width * 0.28, dy: outer.height * 0.28)
      path.addRect(inner)
    }
    glyph.path = path
    glyph.strokeColor = tint
    glyph.fillColor = nil
    glyph.lineWidth = 1.4
    glyph.contentsScale = scale
    container.addSublayer(glyph)
    return container
  }

  /// A chip with an SF Symbol image, tinted by hand — `CALayer.contents` has
  /// no template-image story, so the tint is baked into a copy. Used for the
  /// glyphs too fiddly to stroke out of path segments (the gear, the grid).
  private func symbolButtonLayer(
    _ symbolName: String,
    rect: CGRect,
    tint: CGColor,
    scale: CGFloat
  ) -> CALayer {
    let container = CALayer()
    container.frame = bounds
    container.addSublayer(buttonChip(rect: rect, tint: tint, scale: scale))

    guard
      let base = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 32, weight: .semibold)),
      let color = NSColor(cgColor: tint)
    else { return container }
    let tinted = NSImage(size: base.size, flipped: false) { drawRect in
      base.draw(in: drawRect)
      color.set()
      drawRect.fill(using: .sourceAtop)
      return true
    }

    let glyph = CALayer()
    glyph.frame = rect.insetBy(dx: 3.5, dy: 3.5)
    glyph.contents = tinted
    glyph.contentsGravity = .resizeAspect
    glyph.contentsScale = scale
    container.addSublayer(glyph)
    return container
  }

  private static func layerContents(from image: NSImage) -> CGImage? {
    var rect = CGRect(origin: .zero, size: image.size)
    if let cgImage = image.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
      return cgImage
    }
    return image.representations.lazy.compactMap { representation in
      (representation as? NSBitmapImageRep)?.cgImage
    }.first
  }

  private func syncSoundtrackPoster() {
    let presenting = maximizePresentation() != nil
    soundtrackPosterLayer.frame = bounds
    soundtrackPosterLayer.isHidden =
      presenting || soundtrackPoster == nil || soundtrackPosterLayer.contents == nil
  }

  private func redrawBackground() {
    transform.viewSize = CanvasSize(width: bounds.width, height: bounds.height)
    // The grid or dots are canvas floor; a fullscreen workspace stands on the
    // plain background colour instead.
    let presenting = maximizePresentation() != nil
    backgroundLayer.isHidden = presenting
    syncSoundtrackPoster()
    guard !presenting, bounds.width > 0, bounds.height > 0 else {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      backgroundLayer.sublayers = nil
      CATransaction.commit()
      return
    }

    withEffectiveAppearance {
      let next: [CALayer]? =
        switch snapshot.backgroundStyle {
        case .blank: nil
        case .grid: [makeGridShapeLayer()]
        case .dots: [makeDotsShapeLayer()]
        }
      // Same as regions: pan/zoom replaces these every frame — implicit
      // actions would smear the grid under the plates.
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      backgroundLayer.sublayers = next
      CATransaction.commit()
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

/// Hosts for canvas tiles. Flipped to match the canvas; layer-backed so the
/// interactive camera can slide the whole set with one affine transform.
@MainActor
private final class CameraHostContainerView: NSView {
  override var isFlipped: Bool { true }
}
