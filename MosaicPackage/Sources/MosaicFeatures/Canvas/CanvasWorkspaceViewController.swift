import AppKit
import ComposableArchitecture
import MosaicCanvas
import MosaicComponents
import MosaicCore
import os

private let menuLogger = Logger(
  subsystem: "com.stareraadaspace.mosaic",
  category: "ContextMenu"
)

/// What the tile settings menu needs to know about a window-stream tile: which
/// wording its picker row takes, and whether there is an app to raise.
public struct WindowStreamMenuState: Equatable, Sendable {
  public var isBound: Bool
  public var canFocusSource: Bool

  public init(isBound: Bool, canFocusSource: Bool) {
    self.isBound = isBound
    self.canFocusSource = canFocusSource
  }
}

/// What the tile settings menu needs to know about a web tile.
public struct WebMenuState: Equatable, Sendable {
  public var hasPage: Bool
  public var canGoBack: Bool
  public var canGoForward: Bool

  public init(hasPage: Bool, canGoBack: Bool, canGoForward: Bool) {
    self.hasPage = hasPage
    self.canGoBack = canGoBack
    self.canGoForward = canGoForward
  }
}

/// Screen-filling window a maximized workspace or tile moves into.
///
/// Not pure `.borderless`: WindowServer often snapshots those as an empty
/// black plate with only the window title (Mission Control shows a dark card
/// and a 「Mosaic」 pill). A titled window with a transparent titlebar still
/// covers the screen, still takes the keyboard, and still samples content.
@MainActor
private final class MaximizeWindow: NSWindow {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }

  /// Default titled-window constraints keep the frame below the menu bar.
  /// Maximize deliberately covers that band (menu bar auto-hides) and the
  /// usable screen only — accept the frame we set.
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }
}

@MainActor
public final class CanvasWorkspaceViewController: NSViewController {
  private let store: StoreOf<CanvasFeature>
  private var theme: MosaicTheme
  private var workspaceView: CanvasWorkspaceNSView?
  /// Owned above this controller — terminal sessions outlive it.
  private let terminalSessions: TerminalSessionStore
  /// Owned above this controller too, so a window-stream tile keeps its binding
  /// and its last frame across a canvas rebuild.
  private let windowStreams: WindowStreamSessionStore
  /// Owned above this controller so a web tile's page outlives a rebuild.
  private let webSessions: WebSessionStore
  /// Owned above this controller so a files tile's expansion outlives a rebuild.
  private let filesSessions: FilesSessionStore
  /// Owned above this controller so white noise keeps playing off-screen.
  private let noiseSessions: NoiseSessionStore
  /// The dedicated window a maximize moves the workspace view into. Nil while
  /// the workspace lives in its normal split pane.
  private var maximizeWindow: NSWindow?
  /// Container that is the maximize window's content view: the workspace fills
  /// it, and modal sheets attach on top. Nil while the workspace lives in the
  /// split pane. Exposed so root-level sheets (rename, picker, …) can present
  /// on the visible window instead of the orderOut'd host shell.
  public private(set) var sheetPresentationHost: NSView?
  /// Fired after the workspace enters or leaves the maximize window — sheets
  /// that were installed on the other host need to reattach.
  public var onMaximizePresentationChanged: (() -> Void)?
  /// The split-pane window the workspace came from. Held across maximize so
  /// exit can restore it after `orderOut` (and so Mission Control does not
  /// keep showing an empty shell next to the maximize window).
  private var maximizeHostWindow: NSWindow?
  private var presentationOptionsBeforeMaximize: NSApplication.PresentationOptions?
  /// Creating a workspace belongs to the app feature, not the canvas one.
  /// A non-nil frame comes from the ⌘-drag marquee.
  public var onCreateWorkspace: ((CanvasRect?) -> Void)?
  public var onChooseAgentIdentity: ((CanvasPoint) -> Void)?
  public var onFilesDropped: (([DroppedFile], CanvasPoint, Bool) -> Void)?
  /// A glance card was clicked in room overview.
  public var onOverviewPick: ((CanvasNodeID) -> Void)?
  public var onOverviewWorkspacePick: ((UUID) -> Void)?
  public var onWorkspaceHubSelected: ((UUID) -> Void)?
  public var onWorkspaceHubNavigationRequested: ((UUID) -> Void)?
  public var onWorkspaceHubAnchorCommitted: ((UUID, CanvasPoint, [CanvasNodeFrameUpdate]) -> Void)?
  public var onCircleWireCreateTileRequested: ((CanvasNodeKind, AgentTool?, CanvasPoint, UUID) -> Void)?
  public var onCircleWireConnectTileRequested: ((CanvasNodeID, UUID) -> Void)?
  public var onCircleHubDropConnectRequested: (([CanvasNodeID], UUID, [CanvasNodeFrameUpdate]) -> Void)?
  public var onWorkspaceRadialArrangementRequested: ((UUID) -> Void)?
  public var onWorkspaceArrangementRequested: ((UUID, WorkspaceArrangement) -> Void)?
  public var onWorkspaceHubFocusExitRequested: (() -> Void)?
  public var onWorkspaceFoldToggleRequested: ((UUID) -> Void)?
  public var onWorkspaceMemberNavigationRequested: ((UUID, CanvasNodeID) -> Void)?
  public var onWorkspaceMemberRevealToggleRequested: ((UUID, CanvasNodeID) -> Void)?
  /// A region was clicked — nil for a click on open canvas, which releases
  /// the active workspace. Which workspace is "active" belongs to the app
  /// feature — it drives the sidebar highlight and the terminal default
  /// directory, neither of which `CanvasFeature` knows about.
  public var onRegionSelected: ((UUID?) -> Void)?
  /// Workspace membership is a room-level fact. The canvas reports a completed
  /// drop, but the app feature owns the single canonical mutation route.
  public var onWorkspaceMembershipChanged:
    (([CanvasNodeID], UUID?, [CanvasNodeFrameUpdate]) -> Void)?
  /// Production drop route. It carries the compatibility projection changed
  /// by a `.fill` promotion so AppFeature can commit the whole gesture once.
  public var onWorkspaceDropCommitted:
    (([CanvasNodeID], UUID?, [CanvasNodeFrameUpdate], [CanvasWorkspacePresentation]) -> Void)?
  public var onWorkspaceMembershipAssigned: (([CanvasNodeID], UUID?) -> Void)?
  /// The rename sheet lives with the other sheets, above this controller.
  public var onRenameWorkspace: ((UUID) -> Void)?
  /// Same for a tile's rename sheet — the gear menu only names the tile.
  public var onRenameTile: ((CanvasNodeID) -> Void)?
  public var onChooseTileProfile: ((CanvasNodeID) -> Void)?
  /// Apply / Clear in a files tile's configuration card — durable tile state,
  /// which belongs to the app feature.
  public var onFilesConfigurationSubmitted: ((CanvasNodeID, FilesTileConfiguration) -> Void)?
  public var onGitFollowContainer: ((CanvasNodeID) -> Void)?
  public var onPathFocused: ((CanvasNodeID, String) -> Void)?
  public var onGitMoveIntoWorkspace: ((CanvasNodeID, UUID) -> Void)?
  public var onGitBindContainer: ((CanvasNodeID, String) -> Void)?
  /// The window picker is a sheet over the whole window, so like the others it
  /// is presented above this controller.
  public var onChooseWindow: ((CanvasNodeID) -> Void)?
  /// "Disconnect" in a window-stream tile's settings menu. The binding is
  /// durable tile state, which belongs to the app feature.
  public var onUnbindWindow: ((CanvasNodeID) -> Void)?
  /// Address-bar Return on a web tile: durable homepage rewrite.
  public var onWebAddressSubmitted: ((CanvasNodeID, WebAddress) -> Void)?
  /// Create-menu Web… / Window…: the sheet lives above this controller.
  public var onBindSurfaceRequested: ((CanvasNodeKind, CanvasPoint) -> Void)?
  public var onStartTask: ((CanvasNodeID) -> Void)?
  /// Open in New Window / Return to Canvas, from the title bar or the menu.
  public var onTogglePopOut: ((CanvasNodeID) -> Void)?
  /// The placeholder of a popped-out tile asks for its window.
  public var onShowPopOut: ((CanvasNodeID) -> Void)?
  /// Whether a tile may go into its own window right now.
  public var canPopOut: ((CanvasNodeID) -> Bool)?
  /// Bind the tile's own running conversation as a Task, no form.
  public var onContinueInTask: ((CanvasNodeID) -> Void)?
  /// Whether the tile's running agent shows an exact conversation to continue.
  public var canContinueInTask: ((CanvasNodeID) -> Bool)?
  public var onStartTaskAtPoint: ((CanvasPoint, CanvasViewport) -> Void)?
  public var onEnterTask: ((CanvasNodeID, CanvasViewport) -> Void)?
  public var onReconnectTask: ((CanvasNodeID) -> Void)?
  public var onReviewPrimeTask: ((CanvasNodeID) -> Void)?
  /// A session the user picked for an unbound Prime tile; the app feature
  /// validates and records it.
  public var onBindPrimeSession: ((CanvasNodeID, PrimeSessionDiscovery.ListedSession) -> Void)?
  public var onClearPrimeSession: ((CanvasNodeID) -> Void)?
  /// Test seam for the picker's session source. Blocking; runs off the main thread.
  public var primeSessionSource: @Sendable () -> [PrimeSessionDiscovery.ListedSession]? = {
    PrimeSessionLister.list()
  }
  /// A page dragged onto the canvas — bind it as a web tile.
  public var onPagesDropped: (([WebAddress], CanvasPoint) -> Void)?
  /// Create-menu Worktree…: the sheet lives above this controller.
  public var onCreateWorktree: ((CanvasPoint) -> Void)?
  /// Short status for the root toast (e.g. "Copied").
  public var onStatusMessage: ((String) -> Void)?
  /// The region's close button — deletion is confirmed above this controller.
  public var onCloseWorkspace: ((UUID) -> Void)?
  /// The room pill on the canvas.
  public var onRoomSettings: (() -> Void)? {
    didSet { workspaceView?.onRoomSettings = onRoomSettings }
  }

  public var onSoundtrackPicker: (() -> Void)? {
    didSet { workspaceView?.onSoundtrackPicker = onSoundtrackPicker }
  }

  public var onSoundtrackToggle: (() -> Void)? {
    didSet { workspaceView?.onSoundtrackToggle = onSoundtrackToggle }
  }

  public var onSoundtrackSkipNext: (() -> Void)? {
    didSet { workspaceView?.onSoundtrackSkipNext = onSoundtrackSkipNext }
  }

  public var onSoundtrackSkipPrevious: (() -> Void)? {
    didSet { workspaceView?.onSoundtrackSkipPrevious = onSoundtrackSkipPrevious }
  }

  public var onSoundtrackSeek: ((TimeInterval) -> Void)? {
    didSet { workspaceView?.onSoundtrackSeek = onSoundtrackSeek }
  }

  public var onJumpNextWaiting: (() -> Void)? {
    didSet { workspaceView?.onJumpNextWaiting = onJumpNextWaiting }
  }

  public var onPathFocusActivate: (() -> Void)? {
    didSet { workspaceView?.onPathFocusActivate = onPathFocusActivate }
  }

  public var onJumpPalette: (() -> Void)? {
    didSet { workspaceView?.onJumpPalette = onJumpPalette }
  }

  public var navigationIsInWindowToolbar = false {
    didSet { workspaceView?.navigationIsInWindowToolbar = navigationIsInWindowToolbar }
  }

  public var onGoHome: (() -> Void)? {
    didSet { workspaceView?.onGoHome = onGoHome }
  }

  public var onOpenRecentRoom: ((UUID) -> Void)?

  public var lobbyRecentRooms: [LobbyQuickStartRoom] = [] {
    didSet {
      guard lobbyRecentRooms != oldValue else { return }
      workspaceView?.applyQuickStart(rooms: lobbyRecentRooms)
    }
  }

  public var isLobby: Bool = false {
    didSet {
      guard isLobby != oldValue else { return }
      workspaceView?.isLobby = isLobby
    }
  }

  public var onMoveWorkspaceToRoom: ((UUID, UUID) -> Void)?
  public var onMoveTilesToRoom: (([CanvasNodeID], UUID) -> Void)?
  public var onSplitToNewRoom: (([CanvasNodeID]) -> Void)?
  public var onEncloseWorkspace: (() -> Void)?
  public var onWallpaperRequested: ((UUID) -> Void)?
  public var onLockMosaic: ((LockVisual) -> Void)?

  /// Other rooms a tile or workspace can be carried to. Empty hides the item.
  public var moveDestinations: [(id: UUID, name: String)] = []

  /// The sidebar toggle pill on the canvas. The split item it collapses lives
  /// above this controller.
  public var onToggleSidebar: (() -> Void)? {
    didSet { workspaceView?.onToggleSidebar = onToggleSidebar }
  }

  /// When the sidebar is pinned, the canvas toggle reflects that and no-ops.
  public var isSidebarPinned: Bool = false {
    didSet {
      guard isSidebarPinned != oldValue else { return }
      workspaceView?.isSidebarPinned = isSidebarPinned
    }
  }

  public var roomTint: MosaicRGBA? {
    didSet {
      guard roomTint != oldValue else { return }
      workspaceView?.roomTint = roomTint
    }
  }

  public var onExpandSidebarOverlay: (() -> Void)? {
    didSet { workspaceView?.onExpandSidebarOverlay = onExpandSidebarOverlay }
  }

  public var onDismissSidebarOverlay: (() -> Void)? {
    didSet { workspaceView?.onDismissSidebarOverlay = onDismissSidebarOverlay }
  }

  /// Shown on the room pill; pushed down from the app feature.
  public var roomName: String? {
    didSet {
      guard roomName != oldValue else { return }
      workspaceView?.roomName = roomName
    }
  }

  /// The room's active workspace, pushed down from the app feature so its
  /// region can draw a border the others don't get. Not part of
  /// `CanvasFeature.State`: it is app-level context, not canvas geometry.
  public var activeWorkspaceID: UUID? {
    didSet {
      guard activeWorkspaceID != oldValue else { return }
      workspaceView?.canvasView.activeWorkspaceID = activeWorkspaceID
    }
  }

  public var soundtrackPoster: NSImage? {
    didSet {
      workspaceView?.canvasView.soundtrackPoster = soundtrackPoster
    }
  }

  public func applySoundtrackTransport(
    soundtrack: RoomSoundtrack?,
    artwork: NSImage?,
    phase: SoundtrackPlaybackPhase,
    progress: SoundtrackPlaybackProgress = .empty
  ) {
    workspaceView?.applySoundtrackTransport(
      soundtrack: soundtrack,
      artwork: artwork,
      phase: phase,
      progress: progress
    )
  }

  public func applyAttention(count: Int, titles: [String], nextProfile: AgentProfile? = nil,
    nextTitle: String? = nil) {
    workspaceView?.applyAttention(count: count, titles: titles, nextProfile: nextProfile, nextTitle: nextTitle)
  }

  public func applyPathFocus(_ focus: RoomPathFocus?) {
    workspaceView?.applyPathFocus(focus)
  }

  func focusCanvas() {
    guard let canvas = workspaceView?.canvasView else { return }
    canvas.window?.makeFirstResponder(canvas)
  }

  public init(
    store: StoreOf<CanvasFeature>,
    theme: MosaicTheme = .standard,
    terminalSessions: TerminalSessionStore,
    windowStreams: WindowStreamSessionStore = WindowStreamSessionStore(),
    webSessions: WebSessionStore = WebSessionStore(),
    filesSessions: FilesSessionStore = FilesSessionStore(),
    noiseSessions: NoiseSessionStore = NoiseSessionStore()
  ) {
    self.store = store
    self.theme = theme
    self.terminalSessions = terminalSessions
    self.windowStreams = windowStreams
    self.webSessions = webSessions
    self.filesSessions = filesSessions
    self.noiseSessions = noiseSessions
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override func loadView() {
    let workspace = CanvasWorkspaceNSView(
      frame: .zero,
      terminalSessions: terminalSessions,
      windowStreams: windowStreams,
      webSessions: webSessions,
      filesSessions: filesSessions
    )
    workspace.theme = theme
    workspace.canvasView.callbacks = CanvasSceneCallbacks(
      viewportSettled: { [weak self] viewport in
        self?.store.send(.viewportSettled(viewport))
      },
      selectionChanged: { [weak self] selection in
        self?.store.send(.selectionChanged(selection))
      },
      nodesMoved: { [weak self] updates in
        self?.store.send(.nodesMoved(updates))
      },
      emptyCanvasContextMenu: { [weak self] worldPoint, event in
        self?.presentCreateMenu(at: worldPoint, event: event)
      },
      focusChanged: { [weak self] id in
        self?.store.send(.focusNode(id))
      },
      nodeContentChanged: { [weak self] id, content in
        self?.store.send(.nodeContentChanged(id, content))
      },
      deleteSelectionRequested: { [weak self] in
        self?.deleteSelection()
      },
      nodesReordered: { [weak self] order in
        self?.store.send(.nodesReordered(order))
      },
      regionsChanged: { [weak self] regions in
        self?.store.send(.regionsChanged(regions.map(\.presentation)))
      },
      regionSelected: { [weak self] id in
        self?.onRegionSelected?(id)
      },
      viewSizeChanged: { [weak self] size in
        self?.store.send(.viewSizeChanged(size))
      },
      regionCloseRequested: { [weak self] id in
        self?.onCloseWorkspace?(id)
      },
      workspaceDraftRequested: { _ in },
      filesDropped: { [weak self] files, point in
        if let onFilesDropped = self?.onFilesDropped {
          onFilesDropped(files, point, NSEvent.modifierFlags.contains(.option))
        } else {
          self?.store.send(.filesDropped(files, at: point))
        }
      },
      pagesDropped: { [weak self] addresses, point in
        self?.onPagesDropped?(addresses, point)
      },
      textPasted: { [weak self] text, point in
        self?.store.send(
          .createTile(
            kind: .note,
            at: point,
            content: text
          )
        )
      },
      maximizeToggleRequested: { [weak self] id in
        self?.store.send(.toggleMaximized(id))
      },
      closeNodeRequested: { [weak self] id in
        self?.closeNode(id)
      },
      nodeSettingsRequested: { [weak self] id in
        self?.presentTileSettingsMenu(forNode: id)
      },
      nodeChooseWindowRequested: { [weak self] id in
        self?.onChooseWindow?(id)
      },
      nodePopOutToggleRequested: { [weak self] id in
        self?.onTogglePopOut?(id)
      },
      nodePopOutWindowRequested: { [weak self] id in
        self?.onShowPopOut?(id)
      },
      webAddressSubmitted: { [weak self] id, address in
        self?.onWebAddressSubmitted?(id, address)
      },
      stickyColorChanged: { [weak self] id, color in
        self?.store.send(.stickyColorChanged(id, color))
      },
      copiedToPasteboard: { [weak self] in
        // TODO: localize once a String Catalog is in place.
        self?.onStatusMessage?("Copied")
      },
      regionMaximizeToggleRequested: { _ in },
      regionLayoutMenuRequested: { _, _ in },
      exitMaximizedRequested: { [weak self] in
        self?.store.send(.exitMaximized)
      },
      overviewPickRequested: { [weak self] id in
        self?.onOverviewPick?(id)
      },
      workspaceDropCommitted: { [weak self] nodeIDs, workspaceID, frameUpdates, workspaces in
        self?.onWorkspaceDropCommitted?(
          nodeIDs,
          workspaceID,
          frameUpdates,
          workspaces.map(\.presentation)
        )
      }
    )
    // `workspaceMembershipChanged` is intentionally left as the canvas-only
    // compatibility callback. AppFeature receives the richer production route
    // above, which also includes any fill-layout projection.
    workspace.canvasView.callbacks.taskImmersionRequested = { [weak self] id in
      guard let self else { return }
      self.onEnterTask?(id, self.cameraViewport ?? self.store.viewport)
    }
    workspace.canvasView.callbacks.taskImmersionExitRequested = { [weak self] in
      self?.store.send(.taskImmersionExited)
    }
    workspace.canvasView.callbacks.taskImmersionSurfaceRequested = { [weak self] id in
      self?.store.send(.taskImmersionSurfaceRequested(id))
    }
    workspace.canvasView.callbacks.taskImmersionJumpRequested = { [weak self] in
      self?.onJumpPalette?()
    }
    workspace.canvasView.callbacks.pathFocused = { [weak self] id, path in
      self?.onPathFocused?(id, path)
    }
    workspace.canvasView.callbacks.gitFollowContainer = { [weak self] id in
      self?.onGitFollowContainer?(id)
    }
    workspace.canvasView.callbacks.gitMoveIntoWorkspace = { [weak self] id, workspaceID in
      self?.onGitMoveIntoWorkspace?(id, workspaceID)
    }
    workspace.canvasView.callbacks.gitBindContainer = { [weak self] id in
      self?.presentGitDirectoryPicker(for: id)
    }
    workspace.canvasView.callbacks.workspaceHubSelected = { [weak self] id in
      self?.onWorkspaceHubSelected?(id)
    }
    workspace.canvasView.callbacks.workspaceHubNavigationRequested = { [weak self] id in
      self?.onWorkspaceHubNavigationRequested?(id)
    }
    workspace.canvasView.callbacks.workspaceHubAnchorCommitted = { [weak self] id, anchor, frames in
      self?.onWorkspaceHubAnchorCommitted?(id, anchor, frames)
    }
    workspace.canvasView.callbacks.circleWireCreateTileRequested = { [weak self] kind, agent, point, workspaceID in
      self?.onCircleWireCreateTileRequested?(kind, agent, point, workspaceID)
    }
    workspace.canvasView.callbacks.circleWireConnectTileRequested = { [weak self] nodeID, workspaceID in
      self?.onCircleWireConnectTileRequested?(nodeID, workspaceID)
    }
    workspace.canvasView.callbacks.circleHubDropConnectRequested = { [weak self] nodeIDs, workspaceID, frames in
      self?.onCircleHubDropConnectRequested?(nodeIDs, workspaceID, frames)
    }
    workspace.canvasView.callbacks.workspaceRadialArrangementRequested = { [weak self] workspaceID in
      self?.onWorkspaceRadialArrangementRequested?(workspaceID)
    }
    workspace.canvasView.callbacks.workspaceArrangementMenuRequested = { [weak self] workspaceID, event in
      self?.presentWorkspaceArrangementMenu(workspaceID: workspaceID, event: event)
    }
    workspace.canvasView.callbacks.workspaceIdentityEditRequested = { [weak self] workspaceID in
      self?.onRenameWorkspace?(workspaceID)
    }
    workspace.canvasView.callbacks.workspaceHubFocusExitRequested = { [weak self] in
      self?.onWorkspaceHubFocusExitRequested?()
    }
    workspace.canvasView.callbacks.workspaceFoldToggleRequested = { [weak self] id in
      self?.onWorkspaceFoldToggleRequested?(id)
    }
    workspace.canvasView.callbacks.workspaceMemberNavigationRequested = { [weak self] id, nodeID in
      self?.onWorkspaceMemberNavigationRequested?(id, nodeID)
    }
    workspace.canvasView.callbacks.workspaceMemberRevealToggleRequested = { [weak self] id, nodeID in
      self?.onWorkspaceMemberRevealToggleRequested?(id, nodeID)
    }
    workspace.canvasView.callbacks.workspaceMemberMenuRequested = { [weak self] id, nodeID, event in
      self?.presentPortMemberMenu(workspaceID: id, nodeID: nodeID, event: event)
    }
    workspace.canvasView.callbacks.overviewWorkspacePickRequested = { [weak self] id in
      self?.onOverviewWorkspacePick?(id)
    }
    configureCanvasControls(workspace.chromeView)
    workspace.onRoomSettings = onRoomSettings
    workspace.onSoundtrackPicker = onSoundtrackPicker
    workspace.onSoundtrackToggle = onSoundtrackToggle
    workspace.onSoundtrackSkipNext = onSoundtrackSkipNext
    workspace.onSoundtrackSkipPrevious = onSoundtrackSkipPrevious
    workspace.onSoundtrackSeek = onSoundtrackSeek
    workspace.onJumpNextWaiting = onJumpNextWaiting
    workspace.onPathFocusActivate = onPathFocusActivate
    workspace.onJumpPalette = onJumpPalette
    workspace.navigationIsInWindowToolbar = navigationIsInWindowToolbar
    workspace.onGoHome = onGoHome
    workspace.onQuickStartAction = { [weak self] id in
      self?.handleQuickStartAction(id)
    }
    workspace.onOpenRecentRoom = { [weak self] id in
      self?.onOpenRecentRoom?(id)
    }
    workspace.applyQuickStart(rooms: lobbyRecentRooms)
    workspace.isLobby = isLobby
    workspace.onToggleSidebar = onToggleSidebar
    workspace.onExpandSidebarOverlay = onExpandSidebarOverlay
    workspace.onDismissSidebarOverlay = onDismissSidebarOverlay
    workspace.roomName = roomName
    workspace.roomTint = roomTint
    workspace.isSidebarPinned = isSidebarPinned
    workspace.canvasView.soundtrackPoster = soundtrackPoster
    workspaceView = workspace

    // The workspace view moves between this container and the dedicated
    // fullscreen window, so the controller's own view is a stable shell the
    // split view keeps holding either way.
    let container = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    workspace.translatesAutoresizingMaskIntoConstraints = true
    workspace.frame = container.bounds
    workspace.autoresizingMask = [.width, .height]
    container.addSubview(workspace)
    view = container
  }

  /// Both canvas fallback and toolbar popover use these existing operations.
  func configureCanvasControls(_ controls: CanvasChromeView) {
    controls.onBackgroundStyleChange = { [weak self] style in
      self?.store.send(.backgroundStyleChanged(style))
    }
    controls.onZoomIn = { [weak self] in
      self?.performSteppedZoom(direction: .inward)
    }
    controls.onZoomOut = { [weak self] in
      self?.performSteppedZoom(direction: .outward)
    }
    controls.onResetZoom = { [weak self] in
      self?.performResetZoom()
    }
    controls.onFitAll = { [weak self] in
      self?.performFitAllTiles()
    }
  }

  public override func viewDidLoad() {
    super.viewDidLoad()
    workspaceView?.canvasView.activeWorkspaceID = activeWorkspaceID
    observe { [weak self] in
      guard let self else { return }
      self.workspaceView?.theme = self.theme
      // Apply before any window move: entering fullscreen captures the canvas
      // for the return thumbnail from the view as it still looks now.
      self.workspaceView?.apply(snapshot: self.store.sceneSnapshot)
      self.updateMaximizeWindow()
    }
  }

  // MARK: - Fullscreen window

  /// Moves the workspace view into a screen-filling window while something is
  /// maximized, and back into the split pane when it ends. The view tree moves
  /// intact — running terminals, first responders and all — so fullscreen is a
  /// re-homing, never a rebuild.
  private func updateMaximizeWindow() {
    let presenting = store.isPresentingMaximize
    if presenting, maximizeWindow == nil {
      enterMaximizeWindow()
    } else if !presenting, maximizeWindow != nil {
      exitMaximizeWindow()
    }
  }

  private func enterMaximizeWindow() {
    guard let workspaceView,
      let hostWindow = view.window,
      let screen = hostWindow.screen ?? NSScreen.main
    else { return }

    // The size of the screen, deliberately not the system's fullscreen Space
    // and not the zoom button: a plain window over everything, gone the
    // moment the presentation ends. Minus the top safe area — on a notched
    // Mac that band belongs to the camera housing and the menu bar, and a
    // header drawn under it is a header nobody can see or click.
    let topInset = screen.safeAreaInsets.top
    let contentRect = NSRect(
      x: screen.frame.minX,
      y: screen.frame.minY,
      width: screen.frame.width,
      height: screen.frame.height - topInset
    )
    let window = MaximizeWindow(
      contentRect: contentRect,
      styleMask: [.titled, .fullSizeContentView, .resizable],
      backing: .buffered,
      defer: false
    )
    window.title = hostWindow.title.isEmpty ? "Mosaic" : hostWindow.title
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.titlebarSeparatorStyle = .none
    window.isMovable = false
    window.isMovableByWindowBackground = false
    window.isReleasedWhenClosed = false
    window.hasShadow = false
    window.animationBehavior = .none
    window.isOpaque = true
    window.backgroundColor = theme.colors.canvasBackground
    // Managed participation so Mission Control can list and snapshot it;
    // fullScreenAuxiliary keeps it on this desktop rather than inventing a
    // system fullscreen Space.
    window.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
    for buttonType: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
      window.standardWindowButton(buttonType)?.isHidden = true
    }
    // The initializer treats contentRect as the *content* area and expands the
    // frame for a titlebar. We want the outer frame to be the usable screen,
    // with fullSizeContentView drawing under the transparent chrome.
    window.setFrame(contentRect, display: false)

    // Container (not the workspace alone) so modal sheets can sit above the
    // canvas while the host shell is orderOut'd for Mission Control.
    let chrome = NSView(frame: NSRect(origin: .zero, size: contentRect.size))
    chrome.wantsLayer = true
    chrome.autoresizingMask = [.width, .height]
    workspaceView.removeFromSuperview()
    workspaceView.translatesAutoresizingMaskIntoConstraints = true
    workspaceView.autoresizingMask = [.width, .height]
    workspaceView.frame = chrome.bounds
    chrome.addSubview(workspaceView)
    window.contentView = chrome
    window.layoutIfNeeded()

    // Hide the empty shell so Mission Control only shows the maximize window
    // (with real content), not a black plate titled 「Mosaic」.
    maximizeHostWindow = hostWindow
    // Host is orderOut'd, so the menu's nil-targeted ⇧⌘M would otherwise
    // walk only this window and miss MosaicRootViewController. Chain the
    // host back in so View ▸ Toggle Maximize still validates and fires.
    window.nextResponder = hostWindow
    hostWindow.orderOut(nil)
    window.makeKeyAndOrderFront(nil)

    // The menu bar and Dock step aside — returning on hover — so the
    // workspace really does cover the screen. Presentation options belong to
    // the *active* app; AppKit reserves the right to balk otherwise (which is
    // also why a headless test process must not flip them).
    if NSApp.isActive {
      presentationOptionsBeforeMaximize = NSApp.presentationOptions
      NSApp.presentationOptions = [.autoHideMenuBar, .autoHideDock]
    }
    maximizeWindow = window
    sheetPresentationHost = chrome
    onMaximizePresentationChanged?()
  }

  private func exitMaximizeWindow() {
    guard let window = maximizeWindow, let workspaceView else { return }
    maximizeWindow = nil
    // Drop the host first so callers that reattach sheets do not pin them
    // back onto a window that is about to go away.
    sheetPresentationHost = nil
    if let options = presentationOptionsBeforeMaximize {
      NSApp.presentationOptions = options
      presentationOptionsBeforeMaximize = nil
    }

    // Overlay siblings (sheets) are owned by their view controllers; peel them
    // off before the chrome is released so they can reattach on the main shell.
    if let chrome = window.contentView {
      for subview in chrome.subviews where subview !== workspaceView {
        subview.removeFromSuperview()
      }
    }
    workspaceView.removeFromSuperview()
    window.nextResponder = nil
    window.contentView = nil
    workspaceView.frame = view.bounds
    workspaceView.autoresizingMask = [.width, .height]
    view.addSubview(workspaceView)
    window.orderOut(nil)

    let host = maximizeHostWindow
    maximizeHostWindow = nil
    host?.makeKeyAndOrderFront(nil)
    if let immersion = store.taskImmersion, store.focusedNodeID == immersion.presentedNodeID {
      workspaceView.canvasView.beginEditing(immersion.presentedNodeID)
    }
    onMaximizePresentationChanged?()
  }

  public func refreshTerminalSession(for id: CanvasNodeID) {
    workspaceView?.canvasView.refreshTerminalSession(for: id)
  }

  public func apply(theme: MosaicTheme) {
    self.theme = theme
    workspaceView?.theme = theme
    workspaceView?.apply(snapshot: store.sceneSnapshot)
  }

  /// Live camera, including mid-animation frames. Nil when the canvas is not mounted.
  public var cameraViewport: CanvasViewport? {
    workspaceView?.canvasView.cameraViewport
  }

  public func applyWorkspaceHubPresentation(
    _ presentation: WorkspaceHubRuntimePresentation,
    claimNavigationFocus: Bool = false
  ) {
    workspaceView?.canvasView.workspaceHubPresentation = presentation
    if claimNavigationFocus {
      _ = workspaceView?.canvasView.workspaceHarnessController.claimNavigationFocus()
    }
  }

  /// Consumes feature-owned camera intent using live AppKit camera context.
  /// False means the view has no dimensions yet and the request must remain
  /// pending. A target already on screen is consumed without a settle/write.
  @discardableResult
  public func consumeWorkspaceCameraRequest(_ request: WorkspaceCameraRequest) -> Bool {
    guard let canvas = workspaceView?.canvasView else { return false }
    let viewSize = CanvasSize(width: canvas.bounds.width, height: canvas.bounds.height)
    guard !viewSize.isEmpty else { return false }
    let start = canvas.cameraViewport
    let target: CanvasViewport?
    switch request.target {
    case let .fitWorkspace(bounds):
      target = CanvasViewport(
        center: bounds.center,
        zoom: CanvasFeature.fitZoom(
          for: bounds,
          in: viewSize,
          fallback: start.zoom
        )
      ).clamped()
    case let .revealMember(frame, insetPoints):
      target = WorkspaceHubProjection.revealViewport(
        for: frame,
        viewport: start,
        viewSize: viewSize,
        insetPoints: insetPoints
      )
    }

    canvas.workspaceHarnessController.prepareForWorkspaceFocus()
    guard let target, target != start else {
      _ = canvas.workspaceHarnessController.claimNavigationFocus()
      return true
    }
    let duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      ? 0
      : CanvasFeature.keyboardZoomDuration
    canvas.moveCamera(to: target, duration: duration) { [weak canvas] in
      _ = canvas?.workspaceHarnessController.claimNavigationFocus()
    }
    return true
  }

  /// Animated camera move (keyboard zoom, scripted focus). Settles into the
  /// store via `viewportSettled` when the glide ends — same path as gestures.
  public func attachSidebarOverlay(_ overlay: NSView, animated: Bool) {
    workspaceView?.attachSidebarOverlay(overlay, animated: animated)
  }

  public func detachSidebarOverlay(_ overlay: NSView, animated: Bool) {
    workspaceView?.detachSidebarOverlay(overlay, animated: animated)
  }

  public func flashRoomPill() {
    workspaceView?.flashRoomPill()
  }

  public func moveCamera(
    to target: CanvasViewport,
    duration: TimeInterval = 0.9,
    completion: (@MainActor () -> Void)? = nil
  ) {
    workspaceView?.canvasView.moveCamera(to: target, duration: duration, completion: completion)
  }

  public func performSteppedZoom(direction: CanvasFeature.ZoomStepDirection) {
    guard !store.isPresentingMaximize, !store.isPresentingTask else { return }
    let start = cameraViewport ?? store.viewport
    let target = CanvasFeature.viewportBySettingZoom(
      current: start,
      zoom: CanvasFeature.nextZoomStop(from: start.zoom, direction: direction),
      subject: zoomSubject()
    )
    guard target != start else { return }
    moveCamera(to: target, duration: CanvasFeature.keyboardZoomDuration)
  }

  public func performResetZoom() {
    guard !store.isPresentingMaximize, !store.isPresentingTask else { return }
    let start = cameraViewport ?? store.viewport
    let target = CanvasFeature.viewportBySettingZoom(current: start, zoom: 1, subject: nil)
    guard target != start else { return }
    moveCamera(to: target, duration: CanvasFeature.keyboardZoomDuration)
  }

  public func performFitAllTiles() {
    guard !store.isPresentingMaximize, !store.isPresentingTask else { return }
    guard let frame = CanvasFeature.nodesFrame(nodes: store.nodes) else { return }
    let start = cameraViewport ?? store.viewport
    let target = CanvasViewport(
      center: frame.center,
      zoom: CanvasFeature.fitZoom(for: frame, in: store.viewSize, fallback: start.zoom)
    ).clamped()
    guard target != start else { return }
    moveCamera(to: target, duration: CanvasFeature.keyboardZoomDuration)
  }

  private func zoomSubject() -> CanvasRect? {
    CanvasFeature.zoomSubject(
      nodes: store.nodes,
      selection: store.selection,
      workspaces: store.workspaces,
      activeWorkspaceID: activeWorkspaceID
    )
  }

  /// The declutter choreography, in three acts: pull back until both the old
  /// and the new ground are on screen, carry the subject over (the scene's own
  /// 0.22s glide), then push in on where it landed. Sequenced strictly —
  /// `moveCamera` holds `isInteracting` for its whole glide, and a model move
  /// sent during one snaps instead of gliding.
  static let openSpaceOverviewDuration: TimeInterval = 0.45
  /// Covers the scene's carry animation plus a beat to read it.
  static let openSpaceSettleDelay: TimeInterval = 0.5
  static let openSpaceFitDuration: TimeInterval = 0.5
  /// The overview never drops below the thumbnail tier's floor (0.35): a wide
  /// shot of blanked-out terminal tiles reads as broken, not as travel.
  static let openSpaceMinimumOverviewZoom: Double = 0.36

  static func openSpaceTarget(_ target: OpenSpaceTarget) -> OpenSpaceTarget {
    if case let .region(id) = target { return .workspace(id) }
    return target
  }

  public func performMoveToOpenSpace(_ requestedTarget: OpenSpaceTarget) {
    guard !store.isPresentingMaximize, !store.isPresentingTask else { return }
    let target = Self.openSpaceTarget(requestedTarget)
    if CanvasFeature.isAlreadyInOpenSpace(
      nodes: store.nodes,
      workspaces: store.workspaces,
      target: target
    ) {
      onStatusMessage?("Already in open space")
      return
    }
    guard
      let relocation = CanvasFeature.openSpaceRelocation(
        nodes: store.nodes,
        workspaces: store.workspaces,
        target: target
      )
    else {
      onStatusMessage?("Couldn't find open space")
      return
    }
    let viewSize = store.viewSize
    let currentZoom = (cameraViewport ?? store.viewport).zoom
    let overviewRect = relocation.oldBounds.union(relocation.newBounds)
    let overview = CanvasViewport(
      center: overviewRect.center,
      zoom: max(
        Self.openSpaceMinimumOverviewZoom,
        CanvasFeature.fitZoom(for: overviewRect, in: viewSize, fallback: currentZoom)
      )
    ).clamped()
    let settle = CanvasViewport(
      center: relocation.newBounds.center,
      zoom: CanvasFeature.fitZoom(for: relocation.newBounds, in: viewSize, fallback: currentZoom)
    ).clamped()

    if case .workspace = target {
      store.send(.moveToOpenSpace(target))
      moveCamera(to: settle, duration: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        ? 0 : Self.openSpaceFitDuration)
      return
    }
    if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      store.send(.moveToOpenSpace(target))
      moveCamera(to: settle, duration: 0)
      return
    }
    moveCamera(to: overview, duration: Self.openSpaceOverviewDuration) { [weak self] in
      guard let self else { return }
      self.store.send(.moveToOpenSpace(target))
      DispatchQueue.main.asyncAfter(deadline: .now() + Self.openSpaceSettleDelay) { [weak self] in
        self?.moveCamera(to: settle, duration: Self.openSpaceFitDuration)
      }
    }
  }

  /// DEBUG/demo: drive the real ⌘-drag marquee on the canvas for the given
  /// world rect. Returns false when the canvas is not mounted.
  @discardableResult
  public func demoSynthesizeCommandDragMarquee(
    frame: CanvasRect,
    duration: TimeInterval = 0.9,
    dragSteps: Int = 22
  ) async -> Bool {
    guard let canvas = workspaceView?.canvasView else { return false }
    let start = CanvasPoint(x: frame.minX, y: frame.minY)
    let end = CanvasPoint(x: frame.maxX, y: frame.maxY)
    return await canvas.demoSynthesizeCommandDragMarquee(
      from: start,
      to: end,
      duration: duration,
      dragSteps: dragSteps
    )
  }

  /// Ends the sessions of the tiles being removed, then deletes them.
  ///
  /// Deliberately explicit rather than garbage-collecting sessions against the
  /// current snapshot: switching Room also empties the snapshot, and that must
  /// not kill anybody's shell.
  private func deleteSelection() {
    let doomed = store.selection
    guard confirmEndingLiveShells(in: doomed) else { return }
    terminalSessions.closeSessions(for: doomed)
    windowStreams.closeSessions(for: doomed)
    webSessions.closeSessions(for: doomed)
    filesSessions.closeSessions(for: doomed)
    noiseSessions.closeSessions(for: doomed)
    store.send(.deleteSelection)
  }

  public func closeTile(_ id: CanvasNodeID) {
    closeNode(id)
  }

  /// The title bar's close button — one specific tile, regardless of whatever
  /// else is selected.
  private func closeNode(_ id: CanvasNodeID) {
    guard confirmEndingLiveShells(in: [id]) else { return }
    terminalSessions.closeSession(for: id)
    windowStreams.close(id)
    webSessions.close(id)
    filesSessions.close(id)
    noiseSessions.close(id)
    store.send(.closeNode(id))
  }

  /// Asks before killing a shell that is still running (including an agent).
  /// Returns false when the user cancels.
  private func confirmEndingLiveShells(in ids: some Collection<CanvasNodeID>) -> Bool {
    let live = ids.filter { terminalSessions.isRunning($0) }
    guard !live.isEmpty else { return true }

    let agents = live.filter { store.nodes[id: $0]?.kind == .agent }.count
    let shells = live.count - agents
    let alert = NSAlert()
    // TODO: localize once a String Catalog is in place.
    if live.count == 1, let only = live.first, let node = store.nodes[id: only] {
      let name = node.title.isEmpty ? defaultTitle(for: node.kind) : node.title
      alert.messageText = "Close “\(name)”?"
      alert.informativeText =
        node.kind == .agent
        ? "An agent is still running in this tile. Closing it ends the session."
        : "A terminal is still running in this tile. Closing it ends the session."
    } else {
      alert.messageText = "Close \(live.count) tiles with running sessions?"
      var parts: [String] = []
      if agents > 0 {
        parts.append(agents == 1 ? "1 agent" : "\(agents) agents")
      }
      if shells > 0 {
        parts.append(shells == 1 ? "1 terminal" : "\(shells) terminals")
      }
      alert.informativeText =
        "\(parts.joined(separator: " and ")) still running. Closing ends those sessions."
    }
    alert.alertStyle = .warning
    alert.addButton(withTitle: "Close")
    alert.addButton(withTitle: "Cancel")
    return alert.runModal() == .alertFirstButtonReturn
  }

  private func presentCreateMenu(at worldPoint: CanvasPoint, event: NSEvent) {
    guard let canvasView = workspaceView?.canvasView else {
      menuLogger.error("presentCreateMenu: no canvas view; menu not shown")
      return
    }
    menuLogger.notice("presentCreateMenu world=(\(worldPoint.x), \(worldPoint.y))")

    if !store.isOverviewing, let hit = hitTile(at: worldPoint) {
      presentGraduateMenu(hit: hit, at: worldPoint, event: event, relativeTo: canvasView)
      return
    }

    contextRegionID = nil
    let entries = Self.createMenuEntries(
      region: nil,
      isPresentingMaximize: store.isPresentingMaximize,
      destinations: moveDestinations
    )

    MosaicContextMenu.present(
      entries: entries,
      showsSearch: false,
      theme: theme,
      relativeTo: canvasView,
      event: event,
      onSelect: { [weak self] id in
        self?.handleCreateMenuSelection(id, at: worldPoint)
      }
    )
  }

  private func hitTile(at worldPoint: CanvasPoint) -> CanvasNode? {
    store.nodes.last { $0.frame.contains(worldPoint) }
  }

  private func presentGraduateMenu(
    hit: CanvasNode,
    at worldPoint: CanvasPoint,
    event: NSEvent,
    relativeTo canvasView: NSView
  ) {
    contextRegionID = nil
    if !store.selection.contains(hit.id) {
      store.send(.selectionChanged([hit.id]))
      store.send(.focusNode(hit.id))
    }
    let selectedIDs = Array(store.selection)
    let selectedMemberships = selectedIDs.map { store.nodes[id: $0]?.workspaceID }
    let entries = Self.graduateMenuEntries(
      destinations: moveDestinations,
      selectedMemberships: selectedMemberships,
      workspaceDestinations: workspaceMenuDestinations
    )
    MosaicContextMenu.present(
      entries: entries,
      showsSearch: false,
      theme: theme,
      relativeTo: canvasView,
      event: event,
      onSelect: { [weak self] id in
        self?.handleCreateMenuSelection(id, at: worldPoint)
      }
    )
  }

  private var workspaceMenuDestinations: [(id: UUID, name: String)] {
    store.workspaceDomains.map { ($0.id, $0.name) }
  }

  private func presentPortMemberMenu(
    workspaceID: UUID,
    nodeID: CanvasNodeID,
    event: NSEvent
  ) {
    guard let canvasView = workspaceView?.canvasView,
      let node = store.nodes[id: nodeID],
      node.workspaceID == workspaceID
    else { return }
    let workspaceDirectory = store.workspaceDomains.first(where: { $0.id == workspaceID })?
      .directoryPath
    let entries = WorkspaceMembershipMenu.portEntries(
      workspaces: workspaceMenuDestinations,
      currentWorkspaceID: workspaceID,
      kind: node.kind,
      workspaceDirectory: workspaceDirectory,
      isTerminalRunning: terminalSessions.isRunning(nodeID)
    )
    MosaicContextMenu.present(
      entries: entries,
      showsSearch: false,
      theme: theme,
      relativeTo: canvasView,
      event: event,
      onSelect: { [weak self] selected in
        self?.handlePortMemberMenuSelection(
          selected,
          workspaceID: workspaceID,
          nodeID: nodeID
        )
      }
    )
  }

  private func handlePortMemberMenuSelection(
    _ selected: String,
    workspaceID: UUID,
    nodeID: CanvasNodeID
  ) {
    if selected == WorkspaceMembershipMenu.restartHereID {
      guard let node = store.nodes[id: nodeID], node.kind == .terminal else { return }
      let directory = TileDirectory.inherited(
        workspace: store.workspaceDomains.first(where: { $0.id == workspaceID })?.directoryPath,
        room: nil
      )
      guard let directory else { return }
      _ = terminalSessions.restart(for: nodeID, workingDirectory: directory)
      return
    }
    if selected == WorkspaceMembershipMenu.sendCdID {
      guard let node = store.nodes[id: nodeID],
        node.kind == .terminal,
        terminalSessions.isRunning(nodeID)
      else { return }
      let directory = TileDirectory.inherited(
        workspace: store.workspaceDomains.first(where: { $0.id == workspaceID })?.directoryPath,
        room: nil
      )
      guard let directory,
        let command = WorkspaceMembershipMenu.cdCommand(for: directory)
      else { return }
      _ = try? terminalSessions.sendInput(for: nodeID, text: command, submit: true)
      return
    }
    if let membership = WorkspaceMembershipMenu.membershipTarget(from: selected) {
      onWorkspaceMembershipAssigned?([nodeID], membership)
    }
  }

  func handleQuickStartAction(_ id: String) {
    let point = cameraViewport?.center ?? store.viewport.center
    if id == LobbyQuickStart.agentActionID {
      presentQuickStartAgentMenu()
      return
    }
    handleCreateMenuSelection(id, at: point)
  }

  private func presentQuickStartAgentMenu() {
    guard let workspaceView, let event = NSApp.currentEvent else { return }
    MosaicContextMenu.present(
      entries: AgentTool.tileChoices.map { .item(Self.agentItem($0)) },
      showsSearch: false,
      theme: theme,
      relativeTo: workspaceView.quickStartAnchor,
      event: event,
      onSelect: { [weak self] id in
        let point = self?.cameraViewport?.center ?? self?.store.viewport.center ?? .zero
        self?.handleCreateMenuSelection(id, at: point)
      }
    )
  }

  /// Shared by the right-click menu and the ⌘N sheet.
  public func handleCreateMenuSelection(_ id: String, at worldPoint: CanvasPoint) {
    if id == Self.splitToNewRoomItemID {
      let tileIDs = Array(store.selection)
      guard !tileIDs.isEmpty else { return }
      onSplitToNewRoom?(tileIDs)
      return
    }
    if id == Self.encloseWorkspaceItemID {
      onEncloseWorkspace?()
      return
    }
    if contextRegionID == nil,
      let membership = WorkspaceMembershipMenu.membershipTarget(from: id)
    {
      let tileIDs = Array(store.selection)
      guard !tileIDs.isEmpty else { return }
      onWorkspaceMembershipAssigned?(tileIDs, membership)
      return
    }
    if let destination = Self.moveDestination(from: id), contextRegionID == nil {
      let tileIDs = Array(store.selection)
      guard !tileIDs.isEmpty else { return }
      onMoveTilesToRoom?(tileIDs, destination)
      return
    }
    if id == Self.newWorkspaceItemID {
      onCreateWorkspace?(nil)
      return
    }
    if id == Self.worktreeItemID {
      onCreateWorktree?(worldPoint)
      return
    }
    if id == "task.start" {
      onStartTaskAtPoint?(worldPoint, cameraViewport ?? store.viewport)
      return
    }
    if id == Self.fitWorkspaceItemID {
      if let regionID = contextRegionID,
        let region = store.workspaces.first(where: { $0.id == regionID })
      {
        store.send(.focusRegion(region, fit: true))
      }
      return
    }
    if id == Self.renameWorkspaceItemID {
      if let regionID = contextRegionID {
        onRenameWorkspace?(regionID)
      }
      return
    }
    if id == Self.radialArrangementItemID {
      guard !store.isPresentingMaximize,
        let workspaceID = contextRegionID,
        store.workspaceDomains.contains(where: { $0.id == workspaceID }) else { return }
      onWorkspaceRadialArrangementRequested?(workspaceID)
      return
    }
    if id == Self.openSpaceWorkspaceItemID {
      if let regionID = contextRegionID {
        performMoveToOpenSpace(.region(regionID))
      }
      return
    }
    if let destination = Self.moveDestination(from: id),
      let regionID = contextRegionID
    {
      onMoveWorkspaceToRoom?(regionID, destination)
      return
    }
    if id.hasPrefix(Self.accentPrefix),
      let regionID = contextRegionID,
      let accent = WorkspaceAccent(rawValue: String(id.dropFirst(Self.accentPrefix.count)))
    {
      store.send(.regionAccentChanged(id: regionID, accent: accent))
      return
    }
    if id.hasPrefix(Self.agentPrefix),
      let tool = AgentTool(rawValue: String(id.dropFirst(Self.agentPrefix.count)))
    {
      if tool == .claude, let onChooseAgentIdentity {
        onChooseAgentIdentity(worldPoint)
        return
      }
      store.send(
        .createTile(
          kind: .agent,
          at: worldPoint,
          agent: tool
        )
      )
      return
    }
    guard let kind = CanvasNodeKind(rawValue: id) else { return }
    if kind == .web || kind == .windowStream {
      onBindSurfaceRequested?(kind, worldPoint)
      return
    }
    store.send(
      .createTile(
        kind: kind,
        at: worldPoint
      )
    )
  }

  /// Tile kinds and New workspace — the create half of the right-click menu.
  /// The ⌘N sheet uses `newItemSheetSections` so Agent / Fun can sit expanded.
  static func newItemEntries(isPresentingMaximize: Bool) -> [MosaicContextMenuEntry] {
    var entries: [MosaicContextMenuEntry] = [
      .item(
        MosaicContextMenuItem(
          id: CanvasNodeKind.note.rawValue,
          title: "Note",
          systemImage: "note.text"
        )
      ),
      .item(
        MosaicContextMenuItem(
          id: CanvasNodeKind.sticky.rawValue,
          title: "Sticky note",
          systemImage: "note"
        )
      ),
      .item(
        MosaicContextMenuItem(
          id: CanvasNodeKind.text.rawValue,
          title: "Text",
          systemImage: "textformat"
        )
      ),
      .item(
        MosaicContextMenuItem(
          id: CanvasNodeKind.terminal.rawValue,
          title: "Terminal",
          systemImage: "terminal"
        )
      ),
      .separator,
    ]
    if !isPresentingMaximize {
      entries.append(.item(MosaicContextMenuItem(
        id: "task.start", title: "Start Task…", systemImage: "checklist"
      )))
    }
    entries.append(contentsOf: AgentTool.promoted.map { .item(agentItem($0)) })
    entries.append(
      .item(
        MosaicContextMenuItem(
          id: Self.agentMenuID,
          title: "Agent",
          systemImage: "cpu",
          submenu: AgentTool.tileChoices.map { .item(agentItem($0)) }
        )
      )
    )
    entries.append(
      .item(
        MosaicContextMenuItem(
          id: CanvasNodeKind.web.rawValue,
          title: "Web…",
          systemImage: "globe"
        )
      )
    )
    entries.append(
      .item(
        MosaicContextMenuItem(
          id: CanvasNodeKind.files.rawValue,
          title: "Files",
          systemImage: "folder"
        )
      )
    )
    entries.append(
      .item(
        MosaicContextMenuItem(
          id: CanvasNodeKind.git.rawValue,
          title: "Git",
          systemImage: "arrow.triangle.branch"
        )
      )
    )
    entries.append(
      .item(
        MosaicContextMenuItem(
          id: Self.worktreeItemID,
          title: "Worktree…",
          systemImage: "plus.rectangle.on.folder"
        )
      )
    )
    entries.append(
      .item(
        MosaicContextMenuItem(
          id: CanvasNodeKind.windowStream.rawValue,
          title: "Window…",
          systemImage: "macwindow.on.rectangle"
        )
      )
    )
    entries.append(
      .item(
        MosaicContextMenuItem(
          id: Self.funMenuID,
          title: "Fun",
          systemImage: "face.smiling",
          submenu: Self.funItems().map { .item($0) }
        )
      )
    )
    entries.append(.separator)
    entries.append(
      .item(
        MosaicContextMenuItem(
          id: CanvasNodeKind.placeholder.rawValue,
          title: "Placeholder",
          systemImage: "rectangle.dashed"
        )
      )
    )

    // Not a tile: creating a workspace is how the canvas offers the same
    // action the sidebar does. Not offered fullscreen — a new region needs
    // the open canvas to place it, and that surface is not on screen.
    if !isPresentingMaximize {
      entries.append(.separator)
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: Self.newWorkspaceItemID,
            title: "New workspace…",
            systemImage: "folder.badge.plus"
          )
        )
      )
    }
    return entries
  }

  /// ⌘N sheet groups. Agent and Fun are expanded; Claude/Codex are listed
  /// once. Write / Run / Project / Fun / More.
  static func newItemSheetSections(isPresentingMaximize: Bool) -> [NewItemSheetSection] {
    var sections: [NewItemSheetSection] = [
      NewItemSheetSection(
        title: "Write",
        items: [
          MosaicContextMenuItem(
            id: CanvasNodeKind.note.rawValue,
            title: "Note",
            systemImage: "note.text"
          ),
          MosaicContextMenuItem(
            id: CanvasNodeKind.sticky.rawValue,
            title: "Sticky Note",
            systemImage: "note"
          ),
          MosaicContextMenuItem(
            id: CanvasNodeKind.text.rawValue,
            title: "Text",
            systemImage: "textformat"
          ),
        ]
      ),
      NewItemSheetSection(
        title: "Run",
        items: [
          MosaicContextMenuItem(
            id: CanvasNodeKind.terminal.rawValue,
            title: "Terminal",
            systemImage: "terminal"
          ),
        ] + (isPresentingMaximize ? [] : [MosaicContextMenuItem(
          id: "task.start", title: "Start Task…", systemImage: "checklist"
        )]) + AgentTool.tileChoices.map(agentItem)
      ),
      NewItemSheetSection(
        title: "Project",
        items: [
          MosaicContextMenuItem(
            id: CanvasNodeKind.files.rawValue,
            title: "Files",
            systemImage: "folder"
          ),
          MosaicContextMenuItem(
            id: CanvasNodeKind.git.rawValue,
            title: "Git",
            systemImage: "arrow.triangle.branch"
          ),
          MosaicContextMenuItem(
            id: Self.worktreeItemID,
            title: "Worktree",
            systemImage: "plus.rectangle.on.folder"
          ),
          MosaicContextMenuItem(
            id: CanvasNodeKind.web.rawValue,
            title: "Web Page",
            systemImage: "globe"
          ),
          MosaicContextMenuItem(
            id: CanvasNodeKind.windowStream.rawValue,
            title: "Window",
            systemImage: "macwindow.on.rectangle"
          ),
        ]
      ),
      NewItemSheetSection(title: "Fun", items: funItems()),
    ]

    var more: [MosaicContextMenuItem] = [
      MosaicContextMenuItem(
        id: CanvasNodeKind.placeholder.rawValue,
        title: "Placeholder",
        systemImage: "rectangle.dashed"
      )
    ]
    if !isPresentingMaximize {
      more.append(
        MosaicContextMenuItem(
          id: Self.newWorkspaceItemID,
          title: "New workspace…",
          systemImage: "folder.badge.plus"
        )
      )
    }
    sections.append(NewItemSheetSection(title: "More", items: more))
    return sections
  }

  /// The right-click create menu: tile kinds first, then the workspace actions
  /// that apply where the click landed.
  static func createMenuEntries(
    region: CanvasWorkspacePresentation?,
    isPresentingMaximize: Bool,
    destinations: [(id: UUID, name: String)] = []
  ) -> [MosaicContextMenuEntry] {
    var entries = newItemEntries(isPresentingMaximize: isPresentingMaximize)
    guard let region else { return entries }
    entries.append(.separator)
    if !isPresentingMaximize {
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: Self.fitWorkspaceItemID,
            title: "Fit workspace",
            systemImage: "rectangle.center.inset.filled"
          )
        )
      )
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: Self.openSpaceWorkspaceItemID,
            title: "Move to open space",
            systemImage: "arrow.up.and.down.and.arrow.left.and.right"
          )
        )
      )
    }
    if let move = Self.moveToRoomMenu(destinations: destinations) {
      entries.append(move)
    }
    entries.append(
      .item(
        MosaicContextMenuItem(
          id: Self.renameWorkspaceItemID,
          title: "Rename workspace…",
          systemImage: "pencil"
        )
      )
    )
    entries.append(
      .item(
        MosaicContextMenuItem(
          id: Self.radialArrangementItemID,
          title: "Arrange Radially",
          systemImage: "square.grid.2x2"
        )
      )
    )
    entries.append(
      .item(
        MosaicContextMenuItem(
          id: Self.accentMenuID,
          title: "Color",
          systemImage: "paintpalette",
          submenu: Self.accentEntries(current: region.accent)
        )
      )
    )
    return entries
  }

  private static func funItems() -> [MosaicContextMenuItem] {
    [
      MosaicContextMenuItem(
        id: CanvasNodeKind.rain.rawValue,
        title: "Digital Rain",
        systemImage: "cloud.heavyrain"
      ),
      MosaicContextMenuItem(
        id: CanvasNodeKind.drops.rawValue,
        title: "Rain",
        systemImage: "cloud.rain"
      ),
      MosaicContextMenuItem(
        id: CanvasNodeKind.noise.rawValue,
        title: "White Noise",
        systemImage: "waveform"
      ),
    ]
  }

  /// Same row wherever an agent is offered: promoted to the top level, and
  /// again inside the Agent submenu.
  private static func agentItem(_ tool: AgentTool) -> MosaicContextMenuItem {
    MosaicContextMenuItem(
      id: "\(Self.agentPrefix)\(tool.rawValue)",
      title: tool.title,
      systemImage: tool.systemImage
    )
  }

  private static func accentEntries(current: WorkspaceAccent) -> [MosaicContextMenuEntry] {
    WorkspaceAccent.allCases.map { accent in
      .item(
        MosaicContextMenuItem(
          id: "\(Self.accentPrefix)\(accent.rawValue)",
          title: accent.title,
          swatch: accent.rgba,
          isChecked: accent == current
        )
      )
    }
  }

  /// Whether the tile menu offers Open in New Window or Return to Canvas.
  enum PopOutMenuState: Equatable {
    case onCanvas
    case poppedOut
  }

  static let popOutItemID = "tile.popOut"

  static func tileSettingsEntries(
    kind: CanvasNodeKind,
    currentDigit: Int?,
    usedDigits: Set<Int>,
    windowStream: WindowStreamMenuState? = nil,
    web: WebMenuState? = nil,
    isPiTaskSession: Bool = false,
    isPrimeTaskSession: Bool = false,
    canBindPrimeSession: Bool = false,
    canClearPrimeSession: Bool = false,
    isTaskSession: Bool = false,
    canContinueInTask: Bool = false,
    popOut: PopOutMenuState? = nil,
    isPresentingMaximize: Bool = false,
    destinations: [(id: UUID, name: String)] = [],
    workspaceMembership: UUID? = nil,
    workspaceDestinations: [(id: UUID, name: String)] = []
  ) -> [MosaicContextMenuEntry] {
    var entries: [MosaicContextMenuEntry] = []
    entries.append(.section("Tile"))
    if kind == .terminal || kind == .agent {
      if isTaskSession {
        entries.append(.item(MosaicContextMenuItem(
          id: "task.enter", title: "Enter Task", systemImage: "arrow.up.left.and.down.right.and.arrow.up.right.and.down.left"
        )))
      } else {
        if canContinueInTask {
          entries.append(.item(MosaicContextMenuItem(
            id: "task.continue", title: "Continue in Task", systemImage: "arrow.right.circle",
            accessibilityHelp: "Make this conversation a Task, without a form. The agent restarts on the same session."
          )))
        }
        entries.append(.item(MosaicContextMenuItem(
          id: "task.start", title: "Start Task…", systemImage: "checklist"
        )))
      }
      if isPiTaskSession {
        entries.append(.item(MosaicContextMenuItem(
          id: "task.reconnect", title: "Reconnect Task", systemImage: "arrow.clockwise"
        )))
      }
      if isPrimeTaskSession {
        entries.append(.item(MosaicContextMenuItem(
          id: "task.review.prime", title: "Review Markdown…", systemImage: "doc.text.magnifyingglass"
        )))
      }
      if canBindPrimeSession {
        entries.append(.item(MosaicContextMenuItem(
          id: Self.primeBindItemID, title: "Bind Prime Session…", systemImage: "link",
          accessibilityHelp: "Choose a live Prime session for this tile. Nothing is picked automatically."
        )))
      }
      if canClearPrimeSession {
        entries.append(.item(MosaicContextMenuItem(
          id: Self.primeClearItemID, title: "Unbind Prime Session", systemImage: "link.badge.minus"
        )))
      }
      switch popOut {
      case .onCanvas:
        entries.append(.item(MosaicContextMenuItem(
          id: Self.popOutItemID, title: "Open in New Window", systemImage: "macwindow.badge.plus",
          accessibilityHelp: "Show this terminal in its own window. The tile keeps its place. ⌥⌘N"
        )))
      case .poppedOut:
        entries.append(.item(MosaicContextMenuItem(
          id: Self.popOutItemID, title: "Return to Canvas", systemImage: "arrow.uturn.backward",
          accessibilityHelp: "Close the window and show the terminal on the canvas again. ⌥⌘N"
        )))
      case nil:
        break
      }
    }
    // A menu row speaks its neighbours' glyph language. The face itself is the
    // content where a profile *is* the subject — the tile's title chrome, the
    // picker's lineup and its header mark — not in a list of commands.
    entries.append(.item(MosaicContextMenuItem(
      id: Self.profileTileItemID, title: "Profile…", systemImage: "face.dashed")))
    // A self-titling tile names itself from its first line; offering a rename
    // would write a title the next keystroke overwrites.
    if !kind.isSelfTitling {
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: Self.renameTileItemID,
            title: "Rename tile…",
            systemImage: "pencil"
          )
        )
      )
    }
    if !isPresentingMaximize {
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: Self.fitTileItemID,
            title: "Fit tile",
            systemImage: "rectangle.center.inset.filled"
          )
        )
      )
    }
    entries.append(
      .item(
        MosaicContextMenuItem(
          id: Self.openSpaceTileItemID,
          title: "Move to open space",
          systemImage: "arrow.up.and.down.and.arrow.left.and.right"
        )
      )
    )
    entries.append(
      contentsOf: WorkspaceMembershipMenu.entries(
        selectedMemberships: [workspaceMembership],
        workspaces: workspaceDestinations
      )
    )
    if let move = Self.moveToRoomMenu(destinations: destinations) {
      entries.append(move)
    }
    if kind.offersLockMosaic {
      entries.append(.separator)
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: Self.lockMosaicItemID,
            title: "Lock Mosaic",
            systemImage: "lock.fill"
          )
        )
      )
    }
    entries.append(.separator)
    if let windowStream {
      entries.append(.section("Window"))
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: Self.chooseWindowItemID,
            title: windowStream.isBound ? "Change window…" : "Bind window…",
            systemImage: "macwindow.on.rectangle"
          )
        )
      )
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: Self.focusWindowSourceItemID,
            title: "Bring app to front",
            systemImage: "arrow.up.forward.app",
            isEnabled: windowStream.canFocusSource,
            accessory: .external
          )
        )
      )
      if windowStream.isBound {
        entries.append(
          .item(
            MosaicContextMenuItem(
              id: Self.unbindWindowItemID,
              title: "Disconnect",
              systemImage: "xmark.circle",
              isDestructive: true
            )
          )
        )
      }
      entries.append(.separator)
    }
    if let web {
      entries.append(.section("Page"))
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: Self.webReloadItemID,
            title: "Reload",
            systemImage: "arrow.clockwise",
            isEnabled: web.hasPage
          )
        )
      )
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: Self.webBackItemID,
            title: "Back",
            systemImage: "chevron.left",
            isEnabled: web.canGoBack
          )
        )
      )
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: Self.webForwardItemID,
            title: "Forward",
            systemImage: "chevron.right",
            isEnabled: web.canGoForward
          )
        )
      )
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: Self.webOpenExternallyItemID,
            title: "Open in browser",
            systemImage: "safari",
            isEnabled: web.hasPage,
            accessory: .external
          )
        )
      )
      entries.append(.separator)
    }
    entries.append(.section("Clone"))
    entries.append(
      .item(
        MosaicContextMenuItem(
          id: Self.cloneRightItemID,
          title: "Clone right",
          systemImage: "arrow.right.to.line"
        )
      )
    )
    entries.append(
      .item(
        MosaicContextMenuItem(
          id: Self.cloneBottomItemID,
          title: "Clone below",
          systemImage: "arrow.down.to.line"
        )
      )
    )
    entries.append(.separator)
    entries.append(.section("Camera shortcut"))
    if let currentDigit {
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: Self.shortcutRemoveItemID,
            title: "Remove ⌘\(currentDigit)",
            systemImage: "command",
            isDestructive: true
          )
        )
      )
    } else if let free = CanvasNode.shortcutDigits.first(where: { !usedDigits.contains($0) }) {
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: "\(Self.shortcutAssignPrefix)\(free)",
            title: "Add ⌘\(free)",
            systemImage: "command"
          )
        )
      )
    } else {
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: "mosaic.shortcut.full",
            title: "All shortcuts in use",
            systemImage: "command",
            isEnabled: false
          )
        )
      )
    }
    return entries
  }

  /// The tile's rect on screen, when it is visible.
  public func screenFrame(ofNode id: CanvasNodeID) -> NSRect? {
    workspaceView?.canvasView.screenFrame(ofNode: id)
  }

  /// The gear on a tile's title bar. Anchored at the click that pressed it —
  /// `NSApp.currentEvent` at callback time is that mouse-up.
  private func presentTileSettingsMenu(forNode id: CanvasNodeID) {
    guard let canvasView = workspaceView?.canvasView,
      let event = NSApp.currentEvent,
      let node = store.nodes[id: id]
    else { return }
    // A files tile's gear opens Campus-style stacked cards: it is the one
    // kind with real configuration, and a text field does not fit a menu row.
    if node.kind == .files {
      presentFilesSettingsCards(forNode: node, relativeTo: canvasView, event: event)
      return
    }
    if node.kind == .git {
      presentGitSettingsCards(forNode: node, relativeTo: canvasView, event: event)
      return
    }
    let usedByOthers = Set(
      store.nodes.compactMap { $0.id == id ? nil : $0.shortcutDigit }
    )
    let windowStream: WindowStreamMenuState? =
      node.kind == .windowStream
      ? WindowStreamMenuState(
        isBound: WindowStreamBinding(content: node.content) != nil,
        // Only a resolved source has a process to raise; a binding whose window
        // is not open has nothing to bring forward.
        canFocusSource: windowStreams.status(for: id) != .unbound
          && windowStreams.status(for: id) != .sourceMissing
      )
      : nil
    let web: WebMenuState? =
      node.kind == .web
      ? WebMenuState(
        hasPage: webSessions.hasLoadedPage(for: id),
        canGoBack: webSessions.state(for: id).canGoBack,
        canGoForward: webSessions.state(for: id).canGoForward
      )
      : nil
    MosaicContextMenu.present(
      entries: Self.tileSettingsEntries(
        kind: node.kind,
        currentDigit: node.shortcutDigit,
        usedDigits: usedByOthers,
        windowStream: windowStream,
        web: web,
        isPiTaskSession: node.agentTool?.taskCapability != nil && node.agentConfiguration?.requiresExplicitResume == true,
        isPrimeTaskSession: node.agentTool == .prime && store.taskSessionTileIDs.contains(node.id),
        canBindPrimeSession: PrimeManualBinding.isBindable(node, taskOwners: store.taskSessionTileIDs),
        canClearPrimeSession: PrimeManualBinding.isClearable(node, taskOwners: store.taskSessionTileIDs),
        isTaskSession: store.taskSessionTileIDs.contains(node.id),
        canContinueInTask: canContinueInTask?(node.id) ?? false,
        popOut: store.poppedOutTileIDs.contains(node.id)
          ? .poppedOut
          : (canPopOut?(node.id) == true ? .onCanvas : nil),
        isPresentingMaximize: store.isPresentingMaximize,
        destinations: moveDestinations,
        workspaceMembership: node.workspaceID,
        workspaceDestinations: workspaceMenuDestinations
      ),
      showsSearch: false,
      theme: theme,
      relativeTo: canvasView,
      event: event,
      onSelect: { [weak self] selected in
        guard let self else { return }
        switch selected {
        case "task.enter":
          self.onEnterTask?(id, self.cameraViewport ?? self.store.viewport)
        case "task.start":
          self.onStartTask?(id)
          return
        case "task.continue":
          self.onContinueInTask?(id)
          return
        case Self.popOutItemID:
          self.onTogglePopOut?(id)
          return
        case "task.reconnect":
          self.onReconnectTask?(id)
          return
        case "task.review.prime":
          self.onReviewPrimeTask?(id)
          return
        case Self.primeBindItemID:
          self.presentPrimeSessionPicker(for: id, event: event)
          return
        case Self.primeClearItemID:
          self.onClearPrimeSession?(id)
          return
        case Self.chooseWindowItemID:
          self.onChooseWindow?(id)
          return
        case Self.focusWindowSourceItemID:
          self.windowStreams.focusSource(for: id)
          return
        case Self.unbindWindowItemID:
          self.windowStreams.unbind(id)
          self.onUnbindWindow?(id)
          return
        case Self.webReloadItemID:
          self.webSessions.reload(id)
          return
        case Self.webBackItemID:
          self.webSessions.goBack(id)
          return
        case Self.webForwardItemID:
          self.webSessions.goForward(id)
          return
        case Self.webOpenExternallyItemID:
          _ = self.webSessions.openExternally(id)
          return
        case Self.renameTileItemID:
          self.onRenameTile?(id)
          return
        case Self.profileTileItemID:
          self.onChooseTileProfile?(id)
          return
        case Self.fitTileItemID:
          self.store.send(.focusTile(id, fit: true))
          return
        case Self.openSpaceTileItemID:
          self.performMoveToOpenSpace(.nodes([id]))
          return
        case Self.lockMosaicItemID:
          let visual = self.store.nodes[id: id]?.kind.lockVisual ?? .digitalRain
          self.onLockMosaic?(visual)
          return
        case Self.cloneRightItemID:
          self.store.send(.cloneTile(id, edge: .right))
          return
        case Self.cloneBottomItemID:
          self.store.send(.cloneTile(id, edge: .bottom))
          return
        case Self.shortcutRemoveItemID:
          self.store.send(.setTileShortcut(id, digit: nil))
          return
        default:
          if let membership = WorkspaceMembershipMenu.membershipTarget(from: selected) {
            self.onWorkspaceMembershipAssigned?([id], membership)
            return
          }
          if let destination = Self.moveDestination(from: selected) {
            self.onMoveTilesToRoom?([id], destination)
            return
          }
        }
        if selected.hasPrefix(Self.shortcutAssignPrefix),
          let digit = Int(selected.dropFirst(Self.shortcutAssignPrefix.count))
        {
          self.store.send(.setTileShortcut(id, digit: digit))
        }
      }
    )
  }

  /// Lists live Prime sessions (read-only `prime-agent list --json`) and lets
  /// the user pick one. Rows held by another tile or a task are shown disabled.
  private func presentPrimeSessionPicker(for nodeID: CanvasNodeID, event: NSEvent) {
    let source = primeSessionSource
    Task { [weak self] in
      let listed = await Task.detached(priority: .userInitiated) { source() }.value
      guard let self, store.nodes[id: nodeID] != nil, let anchor = workspaceView?.canvasView else { return }
      guard let listed else {
        onStatusMessage?("Could not read Prime sessions. Is prime-agent installed?")
        return
      }
      let sessions = listed.filter { !$0.isChild && $0.lifecycle == "live" }
      guard !sessions.isEmpty else {
        onStatusMessage?("No live Prime sessions to bind.")
        return
      }
      let entries = Self.primeSessionPickerEntries(
        sessions: sessions, tileID: nodeID, nodes: Array(store.nodes), taskOwners: store.taskSessionTileIDs)
      MosaicContextMenu.present(
        entries: entries, showsSearch: sessions.count > 8, theme: theme,
        relativeTo: anchor, event: event,
        onSelect: { [weak self] selected in
          guard selected.hasPrefix(Self.primePickPrefix),
            let uuid = UUID(uuidString: String(selected.dropFirst(Self.primePickPrefix.count))),
            let session = sessions.first(where: { $0.sessionID == uuid })
          else { return }
          self?.onBindPrimeSession?(nodeID, session)
        })
    }
  }

  static func primeSessionPickerEntries(
    sessions: [PrimeSessionDiscovery.ListedSession], tileID: CanvasNodeID,
    nodes: [CanvasNode], taskOwners: Set<CanvasNodeID>
  ) -> [MosaicContextMenuEntry] {
    var entries: [MosaicContextMenuEntry] = [.section("Live Prime sessions")]
    for session in sessions {
      let held = PrimeManualBinding.holder(
        of: session.sessionID, excluding: tileID, nodes: nodes, taskOwners: taskOwners)
      let message = (session.firstMessage ?? "(no message)")
        .split(whereSeparator: \.isNewline).first.map(String.init) ?? "(no message)"
      let shortMessage = message.count > 48 ? String(message.prefix(48)) + "…" : message
      let folder = URL(fileURLWithPath: session.workingDirectory).lastPathComponent
      let heldNote = held == nil ? "" : " (in use)"
      entries.append(.item(MosaicContextMenuItem(
        id: primePickPrefix + session.sessionID.uuidString.lowercased(),
        title: "\(shortMessage) · \(folder) · \(session.sessionID.uuidString.lowercased().prefix(8))\(heldNote)",
        systemImage: "terminal",
        isEnabled: held == nil,
        accessibilityHelp: "\(session.workingDirectory)\n\(session.sessionID.uuidString.lowercased())"
      )))
    }
    return entries
  }

  private func presentGitDirectoryPicker(for nodeID: CanvasNodeID) {
    guard let node = store.nodes[id: nodeID], node.kind == .git else { return }
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.canCreateDirectories = false
    panel.prompt = "Choose"
    panel.message =
      node.workspaceID == nil
      ? "This folder becomes the room directory. New tiles inherit it."
      : "This folder becomes the workspace directory. Tiles in this area inherit it."
    let current =
      GitTileConfiguration.parse(content: node.content).rootPath
      ?? node.workspaceID.flatMap { id in
        store.workspaces.first(where: { $0.id == id })?.directoryPath
      }
      ?? filesSessions.defaultDirectory
    if let current, !current.isEmpty {
      panel.directoryURL = URL(fileURLWithPath: current)
    }
    guard let window = view.window else { return }
    panel.beginSheetModal(for: window) { [weak self] response in
      guard response == .OK, let url = panel.url else { return }
      MainActor.assumeIsolated {
        do {
          let root = try GitWorktree.repositoryRoot(at: url.path)
          self?.onGitBindContainer?(nodeID, root)
        } catch {
          let message =
            (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
          self?.onStatusMessage?(message)
        }
      }
    }
  }

  // MARK: - Files settings cards

  /// The Campus-style gear presentation for a files tile: a Files
  /// configuration card over the tile-settings card, floating at the click.
  // TODO: localize once a String Catalog is in place.
  private func presentFilesSettingsCards(
    forNode node: CanvasNode,
    relativeTo view: NSView,
    event: NSEvent
  ) {
    let id = node.id
    let configuration = FilesTileConfiguration.parse(content: node.content)
    MosaicCardStack.present(
      cards: [
        MosaicCard(
          title: "Files configuration",
          content: makeFilesConfigurationContent(nodeID: id, configuration: configuration)
        ),
        MosaicCard(
          title: "Tile settings",
          content: makeFilesTileSettingsContent(node: node)
        ),
      ],
      theme: theme,
      relativeTo: view,
      event: event
    )
  }

  private func makeFilesConfigurationContent(
    nodeID: CanvasNodeID,
    configuration: FilesTileConfiguration
  ) -> NSView {
    let container = NSView()

    let caption = NSTextField(labelWithString: "Root subdirectory")
    caption.font = .systemFont(ofSize: 12, weight: .medium)
    caption.textColor = theme.colors.grayText

    let field = MosaicTextField(frame: .zero)
    field.theme = theme
    field.placeholder = "src/lib"
    field.text = configuration.rootSubdirectory

    let helper = NSTextField(
      wrappingLabelWithString: configuration.rootPath.map {
        "Relative to this tile's pinned folder (\(($0 as NSString).lastPathComponent)). "
          + "Leave empty to use the folder itself."
      }
        ?? "Relative to the workspace or room directory. "
        + "Leave empty to use that directory itself."
    )
    helper.font = .systemFont(ofSize: 11, weight: .regular)
    helper.textColor = theme.colors.tertiaryText

    let submit: (String) -> Void = { [weak self] subdirectory in
      guard let self else { return }
      var next = FilesTileConfiguration.parse(
        content: self.store.nodes[id: nodeID]?.content ?? ""
      )
      next.rootSubdirectory = subdirectory.trimmingCharacters(in: .whitespacesAndNewlines)
      // The old selection is somewhere the new root may not reach.
      next.selectedPath = nil
      self.onFilesConfigurationSubmitted?(nodeID, next)
      MosaicCardStack.dismiss()
    }

    let clear = MosaicButton(title: "Clear", style: .secondary)
    clear.theme = theme
    clear.onActivate = { submit("") }

    let apply = MosaicButton(title: "Apply", style: .primary)
    apply.theme = theme
    apply.onActivate = { [weak field] in submit(field?.text ?? "") }
    field.onCommit = { submit($0) }

    let buttons = NSStackView(views: [clear, NSView(), apply])
    buttons.orientation = .horizontal
    buttons.distribution = .fill
    (buttons.views[1]).setContentHuggingPriority(.init(1), for: .horizontal)

    let column = NSStackView(views: [caption, field, helper, buttons])
    column.orientation = .vertical
    column.alignment = .leading
    column.spacing = 6
    column.setCustomSpacing(10, after: helper)
    for view in [field, helper, buttons] {
      view.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
    }

    container.addSubview(column)
    column.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      column.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      column.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      column.topAnchor.constraint(equalTo: container.topAnchor),
      column.bottomAnchor.constraint(equalTo: container.bottomAnchor),
    ])
    return container
  }

  private func makeFilesTileSettingsContent(node: CanvasNode) -> NSView {
    let id = node.id
    let container = NSView()

    let caption = NSTextField(labelWithString: "Camera shortcut")
    caption.font = .systemFont(ofSize: 12, weight: .medium)
    caption.textColor = theme.colors.grayText

    let description = NSTextField(
      wrappingLabelWithString: "Jump to this tile with a key chord."
    )
    description.font = .systemFont(ofSize: 11, weight: .regular)
    description.textColor = theme.colors.tertiaryText

    let usedByOthers = Set(
      store.nodes.compactMap { $0.id == id ? nil : $0.shortcutDigit }
    )
    let shortcut: MosaicButton
    if let digit = node.shortcutDigit {
      shortcut = MosaicButton(title: "Remove ⌘\(digit)", style: .destructive)
      shortcut.onActivate = { [weak self] in
        self?.store.send(.setTileShortcut(id, digit: nil))
        MosaicCardStack.dismiss()
      }
    } else if let free = CanvasNode.shortcutDigits.first(where: { !usedByOthers.contains($0) }) {
      shortcut = MosaicButton(title: "Add ⌘\(free)", style: .secondary)
      shortcut.onActivate = { [weak self] in
        self?.store.send(.setTileShortcut(id, digit: free))
        MosaicCardStack.dismiss()
      }
    } else {
      shortcut = MosaicButton(title: "All shortcuts in use", style: .secondary)
    }
    shortcut.theme = theme

    let rename = MosaicButton(title: "Rename tile…", style: .secondary)
    rename.theme = theme
    rename.onActivate = { [weak self] in
      MosaicCardStack.dismiss()
      self?.onRenameTile?(id)
    }

    let openSpace = MosaicButton(title: "Move to open space", style: .secondary)
    openSpace.theme = theme
    openSpace.onActivate = { [weak self] in
      MosaicCardStack.dismiss()
      self?.performMoveToOpenSpace(.nodes([id]))
    }

    let profile = MosaicButton(
      title: "Profile…", systemImage: "face.dashed", style: .secondary)
    profile.theme = theme
    profile.onActivate = { [weak self] in
      MosaicCardStack.dismiss()
      self?.onChooseTileProfile?(id)
    }
    var settingsViews: [NSView] = [profile, caption, description, shortcut, rename]
    if !store.isPresentingMaximize {
      let fit = MosaicButton(title: "Fit tile", style: .secondary)
      fit.theme = theme
      fit.onActivate = { [weak self] in
        MosaicCardStack.dismiss()
        self?.store.send(.focusTile(id, fit: true))
      }
      settingsViews.append(fit)
    }
    settingsViews.append(openSpace)
    for dest in moveDestinations {
      let name = dest.name.isEmpty ? "Untitled Room" : dest.name
      let move = MosaicButton(title: "Move to \(name)", style: .secondary)
      move.theme = theme
      move.onActivate = { [weak self] in
        MosaicCardStack.dismiss()
        self?.onMoveTilesToRoom?([id], dest.id)
      }
      settingsViews.append(move)
    }
    let column = NSStackView(views: settingsViews)
    column.orientation = .vertical
    column.alignment = .leading
    column.spacing = 6
    column.setCustomSpacing(10, after: description)

    container.addSubview(column)
    column.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      column.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      column.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      column.topAnchor.constraint(equalTo: container.topAnchor),
      column.bottomAnchor.constraint(equalTo: container.bottomAnchor),
    ])
    return container
  }

  private func presentGitSettingsCards(
    forNode node: CanvasNode,
    relativeTo view: NSView,
    event: NSEvent
  ) {
    MosaicCardStack.present(
      cards: [
        MosaicCard(
          title: "Git",
          content: makeGitConfigurationContent(node: node)
        ),
        MosaicCard(
          title: "Tile settings",
          content: makeFilesTileSettingsContent(node: node)
        ),
      ],
      theme: theme,
      relativeTo: view,
      event: event
    )
  }

  private func makeGitConfigurationContent(node: CanvasNode) -> NSView {
    let container = NSView()
    let configuration = GitTileConfiguration.parse(content: node.content)
    let workspace = node.workspaceID.flatMap { id in
      store.workspaces.first(where: { $0.id == id })?.directoryPath
    }
    let room = filesSessions.defaultDirectory
    let source = GitDirectorySource.resolve(
      isPinned: configuration.isPinned,
      workspaceDirectory: workspace,
      roomDirectory: room
    )
    let probe = configuration.resolvedProbePath(
      base: TileDirectory.inherited(workspace: workspace, room: room)
        ?? FileManager.default.homeDirectoryForCurrentUser.path
    )

    let caption = NSTextField(labelWithString: "Directory")
    caption.font = .systemFont(ofSize: 12, weight: .medium)
    caption.textColor = theme.colors.grayText

    let path = NSTextField(wrappingLabelWithString: probe)
    path.font = .systemFont(ofSize: 11, weight: .regular)
    path.textColor = theme.colors.text
    path.lineBreakMode = .byTruncatingMiddle

    let helper = NSTextField(wrappingLabelWithString: Self.gitDirectoryHelper(source: source))
    helper.font = .systemFont(ofSize: 11, weight: .regular)
    helper.textColor = theme.colors.tertiaryText

    var views: [NSView] = [caption, path, helper]
    if configuration.isPinned {
      let follow = MosaicButton(
        title: GitPlacementAction.followContainer(
          node.workspaceID == nil ? .room : .workspace
        ).title,
        style: .secondary
      )
      follow.theme = theme
      follow.onActivate = { [weak self] in
        MosaicCardStack.dismiss()
        self?.onGitFollowContainer?(node.id)
      }
      views.append(follow)
    }

    let column = NSStackView(views: views)
    column.orientation = .vertical
    column.alignment = .leading
    column.spacing = 6
    column.setCustomSpacing(10, after: helper)
    for item in [path, helper] {
      item.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
    }

    container.addSubview(column)
    column.translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      column.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      column.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      column.topAnchor.constraint(equalTo: container.topAnchor),
      column.bottomAnchor.constraint(equalTo: container.bottomAnchor),
    ])
    return container
  }

  static func gitDirectoryHelper(source: GitDirectorySource) -> String {
    switch source {
    case .pin:
      "Pinned after a move between rooms. The tile will not follow a workspace or room folder until you clear the pin."
    case .workspace:
      "This tile follows the workspace folder."
    case .room:
      "This tile follows the room folder."
    case .home:
      "This tile follows the home folder."
    }
  }

  /// The title strip's layout button: straight to the picker, no create menu
  /// around it. Works the same on the canvas and in the fullscreen header.
  static var workspaceArrangementEntries: [MosaicContextMenuEntry] {
    WorkspaceArrangement.allCases.map {
      .item(MosaicContextMenuItem(id: $0.rawValue, title: $0.title, systemImage: $0.systemImage))
    }
  }

  private func presentWorkspaceArrangementMenu(workspaceID: UUID, event: NSEvent) {
    guard !store.isPresentingMaximize, !store.isOverviewing,
      let canvasView = workspaceView?.canvasView,
      store.workspaceDomains.contains(where: { $0.id == workspaceID }) else { return }
    MosaicContextMenu.present(entries: Self.workspaceArrangementEntries, showsSearch: false,
      theme: theme, relativeTo: canvasView, event: event,
      onSelect: { [weak self] id in
        self?.selectWorkspaceArrangement(id, workspaceID: workspaceID)
      })
  }

  func selectWorkspaceArrangement(_ id: String, workspaceID: UUID) {
    guard !store.isPresentingMaximize, !store.isOverviewing,
      let arrangement = WorkspaceArrangement(rawValue: id),
      store.workspaceDomains.filter({ $0.id == workspaceID }).count == 1 else { return }
    onWorkspaceArrangementRequested?(workspaceID, arrangement)
  }


  static let newWorkspaceItemID = "mosaic.new-workspace"
  static let worktreeItemID = "mosaic.worktree"
  static let fitWorkspaceItemID = "mosaic.fit-workspace"
  static let renameWorkspaceItemID = "mosaic.rename-workspace"
  static let layoutMenuID = "mosaic.layout"
  static let radialArrangementItemID = "mosaic.arrange-radially"
  static let layoutPrefix = "mosaic.layout."
  static let accentMenuID = "mosaic.accent"
  static let accentPrefix = "mosaic.accent."
  static let shortcutAssignPrefix = "mosaic.shortcut.add."
  static let shortcutRemoveItemID = "mosaic.shortcut.remove"
  static let chooseWindowItemID = "mosaic.window.choose"
  static let focusWindowSourceItemID = "mosaic.window.focus-source"
  static let unbindWindowItemID = "mosaic.window.unbind"
  static let webReloadItemID = "mosaic.web.reload"
  static let webBackItemID = "mosaic.web.back"
  static let webForwardItemID = "mosaic.web.forward"
  static let webOpenExternallyItemID = "mosaic.web.open-externally"
  static let cloneRightItemID = "mosaic.clone.right"
  static let cloneBottomItemID = "mosaic.clone.bottom"
  static let renameTileItemID = "mosaic.tile.rename"
  static let profileTileItemID = "mosaic.tile.profile"
  static let primeBindItemID = "mosaic.tile.prime.bind"
  static let primeClearItemID = "mosaic.tile.prime.clear"
  static let primePickPrefix = "mosaic.tile.prime.pick."
  static let fitTileItemID = "mosaic.fit-tile"
  static let openSpaceTileItemID = "mosaic.tile.open-space"
  static let openSpaceWorkspaceItemID = "mosaic.open-space-workspace"
  static let wallpaperItemID = "mosaic.wallpaper"
  static let wallpaperMenuID = "mosaic.wallpaper.menu"
  static let wallpaperPrefix = "mosaic.wallpaper."
  static let lockMosaicItemID = "mosaic.lock"
  static let moveToRoomMenuID = "mosaic.move-room"
  static let moveToRoomPrefix = "mosaic.move-room."
  static let splitToNewRoomItemID = LobbyGraduate.splitRoomItemID
  static let encloseWorkspaceItemID = LobbyGraduate.encloseWorkspaceItemID

  static func graduateMenuEntries(
    destinations: [(id: UUID, name: String)],
    selectedMemberships: [UUID?] = [],
    workspaceDestinations: [(id: UUID, name: String)] = []
  ) -> [MosaicContextMenuEntry] {
    var entries: [MosaicContextMenuEntry] = [
      .item(
        MosaicContextMenuItem(
          id: splitToNewRoomItemID,
          title: "Split to New Room…",
          systemImage: "square.split.2x1"
        )
      ),
      .item(
        MosaicContextMenuItem(
          id: encloseWorkspaceItemID,
          title: "Connect as New Workspace…",
          systemImage: "rectangle.dashed"
        )
      ),
    ]
    entries.append(
      contentsOf: WorkspaceMembershipMenu.entries(
        selectedMemberships: selectedMemberships,
        workspaces: workspaceDestinations
      )
    )
    if let move = moveToRoomMenu(destinations: destinations) {
      entries.append(move)
    }
    return entries
  }

  static func moveDestination(from selected: String) -> UUID? {
    guard selected.hasPrefix(moveToRoomPrefix) else { return nil }
    return UUID(uuidString: String(selected.dropFirst(moveToRoomPrefix.count)))
  }

  static func moveToRoomMenu(
    destinations: [(id: UUID, name: String)]
  ) -> MosaicContextMenuEntry? {
    guard !destinations.isEmpty else { return nil }
    if destinations.count == 1, let dest = destinations.first {
      let name = dest.name.isEmpty ? "Untitled Room" : dest.name
      return .item(
        MosaicContextMenuItem(
          id: moveToRoomPrefix + dest.id.uuidString,
          title: "Move to \(name)",
          systemImage: "arrow.right.square"
        )
      )
    }
    return .item(
      MosaicContextMenuItem(
        id: moveToRoomMenuID,
        title: "Move to room…",
        systemImage: "arrow.right.square",
        submenu: destinations.map { dest in
          let name = dest.name.isEmpty ? "Untitled Room" : dest.name
          return .item(
            MosaicContextMenuItem(
              id: moveToRoomPrefix + dest.id.uuidString,
              title: name,
              systemImage: "square.grid.2x2"
            )
          )
        }
      )
    )
  }
  static let agentMenuID = "mosaic.agent"
  static let agentPrefix = "mosaic.agent."
  static let funMenuID = "mosaic.fun"
  /// Region the open context menu belongs to, so a layout pick knows its target.
  private var contextRegionID: UUID?
}
