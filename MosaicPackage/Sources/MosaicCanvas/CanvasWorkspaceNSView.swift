import AppKit
import MosaicComponents
import MosaicCore

@MainActor
public final class CanvasWorkspaceNSView: NSView {
  public let canvasView = InfiniteCanvasNSView(frame: .zero)
  public let chromeView = CanvasChromeView(frame: .zero)
  /// Bottom-right overview of the whole canvas.
  public let minimapView = CanvasMinimapView(frame: .zero)
  /// Top-right: the room this canvas belongs to, and its settings.
  private let roomButton = CanvasRoomButton(frame: .zero)
  /// Left of the room pill: now-playing for the app soundtrack.
  public let soundtrackTransport = SoundtrackTransportView(frame: .zero)
  /// Left of the soundtrack pill: who is waiting on you.
  public let attentionPill = AttentionPillView(frame: .zero)
  /// Left of the waiting pill: the file just pointed at in Files or Git.
  let pathFocusPill = PathFocusPillView(frame: .zero)
  /// Top-left, before the chrome pill: collapses or reveals the sidebar. The
  /// sidebar lives outside this view, so the action only travels up.
  let sidebarButton = MosaicGlyphButton(
    systemImage: "sidebar.leading",
    accessibilityLabel: "Toggle Sidebar",
    size: .large,
    chrome: .floating,
    toolTip: "Show or hide the sidebar"
  )
  /// Unpinned-and-collapsed chrome: the current room, where the overlay grows.
  let roomPill = CurrentRoomPill(frame: .zero)
  /// Left of the room name: go to the lobby.
  let lobbyButton = MosaicGlyphButton(
    systemImage: "house",
    accessibilityLabel: "Go to Lobby",
    size: .large,
    chrome: .floating,
    toolTip: "Go to Lobby"
  )
  /// After the canvas controls: open the jump palette.
  let jumpPaletteButton = MosaicGlyphButton(
    systemImage: "magnifyingglass",
    accessibilityLabel: "Jump to",
    size: .large,
    chrome: .floating,
    toolTip: "Jump to a tile, room, or action"
  )

  public var onRoomSettings: (() -> Void)? {
    didSet { roomButton.onActivate = onRoomSettings }
  }

  public var onSoundtrackPicker: (() -> Void)? {
    didSet { soundtrackTransport.onOpenPicker = onSoundtrackPicker }
  }

  public var onSoundtrackToggle: (() -> Void)? {
    didSet { soundtrackTransport.onTogglePlayback = onSoundtrackToggle }
  }

  public var onSoundtrackSkipNext: (() -> Void)? {
    didSet { soundtrackTransport.onSkipNext = onSoundtrackSkipNext }
  }

  public var onSoundtrackSkipPrevious: (() -> Void)? {
    didSet { soundtrackTransport.onSkipPrevious = onSoundtrackSkipPrevious }
  }

  public var onSoundtrackSeek: ((TimeInterval) -> Void)? {
    didSet { soundtrackTransport.onSeek = onSoundtrackSeek }
  }

  public var onJumpNextWaiting: (() -> Void)? {
    didSet { attentionPill.onJump = onJumpNextWaiting }
  }

  public var onPathFocusActivate: (() -> Void)? {
    didSet { pathFocusPill.onActivate = onPathFocusActivate }
  }

  public var onJumpPalette: (() -> Void)? {
    didSet { jumpPaletteButton.onActivate = onJumpPalette }
  }

  /// Standalone canvases retain navigation; a host with a visible native
  /// toolbar can provide it once at window level instead.
  public var navigationIsInWindowToolbar = false {
    didSet {
      guard navigationIsInWindowToolbar != oldValue else { return }
      refreshNavigationChrome()
      refreshSidebarChrome()
      refreshRoomInfoChrome()
      renderSoundtrackTransport()
      renderAttentionPill()
      chromeView.isHidden = isPresentingMaximize || navigationIsInWindowToolbar
      if navigationIsInWindowToolbar { chromeView.setExpanded(false, animated: false) }
    }
  }

  public var onToggleSidebar: (() -> Void)? {
    didSet { sidebarButton.onActivate = onToggleSidebar }
  }

  /// When true the canvas sidebar control cannot collapse the column (pin is
  /// active). Glyph and enablement update so the pin state is visible.
  public var isSidebarPinned: Bool = false {
    didSet { refreshSidebarChrome() }
  }

  /// Unpinned overlay is open over the canvas.
  public var isSidebarOverlayExpanded: Bool = false {
    didSet { refreshSidebarChrome() }
  }

  public var onExpandSidebarOverlay: (() -> Void)? {
    didSet { roomPill.onActivate = onExpandSidebarOverlay }
  }

  public var onGoHome: (() -> Void)? {
    didSet { lobbyButton.onActivate = onGoHome }
  }

  public var onQuickStartAction: ((String) -> Void)?
  public var onOpenRecentRoom: ((UUID) -> Void)?

  public var isLobby: Bool = false {
    didSet {
      guard isLobby != oldValue else { return }
      refreshLobbyButton()
      refreshQuickStart()
    }
  }

  public var onDismissSidebarOverlay: (() -> Void)?

  /// Shown on the room button. Pushed down from the app layer — the canvas
  /// only knows tiles and regions, not which room it is.
  public var roomName: String? {
    didSet {
      roomButton.title = roomName ?? "Room"
      roomPill.title = roomName ?? "Room"
    }
  }

  public var roomTint: MosaicRGBA? {
    didSet { roomPill.tint = roomTint }
  }

  public var theme: MosaicTheme = .standard {
    didSet {
      guard theme != oldValue else { return }
      applyTheme()
    }
  }

  private var isPresentingMaximize = false
  private var isPresentingTask = false
  private var isOverviewing = false
  private var nodeCount = 0
  private var workspaceCount = 0
  private var recentRooms: [LobbyQuickStartRoom] = []
  private let atmosphereView = LobbyAtmosphereView(frame: .zero)
  private let quickStartView = LobbyQuickStartView(frame: .zero)
  private var atmosphereConstraints: [NSLayoutConstraint] = []
  private var quickStartConstraints: [NSLayoutConstraint] = []
  private var transportSoundtrack: RoomSoundtrack?
  private var transportArtwork: NSImage?
  private var transportPhase: SoundtrackPlaybackPhase = .idle
  private var transportProgress = SoundtrackPlaybackProgress.empty
  private var attentionCount = 0
  private var attentionTitles: [String] = []
  private var attentionNextProfile: AgentProfile?
  private var attentionNextTitle: String?
  private var attentionToSoundtrack: NSLayoutConstraint?
  private var attentionTop: NSLayoutConstraint?
  private lazy var attentionAtTrailing = attentionPill.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12)
  private var pathFocus: RoomPathFocus?

  /// Injected from above the canvas so sessions survive this view being rebuilt.
  public var terminalSessions: TerminalSessionStore {
    canvasView.terminalSessions
  }

  /// Injected from above for the same reason: a window-stream tile's binding
  /// and last frame must outlive a canvas rebuild.
  public var windowStreams: WindowStreamSessionStore {
    canvasView.windowStreams
  }

  /// Injected from above so a web tile's page outlives a canvas rebuild.
  public var webSessions: WebSessionStore {
    canvasView.webSessions
  }

  /// Injected from above so a files tile's expansion outlives a canvas rebuild.
  public var filesSessions: FilesSessionStore {
    canvasView.filesSessions
  }

  public convenience init(
    frame frameRect: NSRect,
    terminalSessions: TerminalSessionStore,
    windowStreams: WindowStreamSessionStore = WindowStreamSessionStore(),
    webSessions: WebSessionStore = WebSessionStore(),
    filesSessions: FilesSessionStore = FilesSessionStore()
  ) {
    self.init(frame: frameRect)
    canvasView.contentFactory = DefaultCanvasNodeContentFactory(
      theme: theme,
      terminalSessions: terminalSessions,
      windowStreams: windowStreams,
      webSessions: webSessions,
      filesSessions: filesSessions
    )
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
    canvasView.translatesAutoresizingMaskIntoConstraints = false
    chromeView.translatesAutoresizingMaskIntoConstraints = false
    minimapView.translatesAutoresizingMaskIntoConstraints = false
    roomButton.translatesAutoresizingMaskIntoConstraints = false
    soundtrackTransport.translatesAutoresizingMaskIntoConstraints = false
    attentionPill.translatesAutoresizingMaskIntoConstraints = false
    pathFocusPill.translatesAutoresizingMaskIntoConstraints = false
    sidebarButton.translatesAutoresizingMaskIntoConstraints = false
    roomPill.translatesAutoresizingMaskIntoConstraints = false
    lobbyButton.translatesAutoresizingMaskIntoConstraints = false
    jumpPaletteButton.translatesAutoresizingMaskIntoConstraints = false
    addSubview(canvasView)
    quickStartView.onAction = { [weak self] id in
      self?.onQuickStartAction?(id)
    }
    quickStartView.onOpenRoom = { [weak self] id in
      self?.onOpenRecentRoom?(id)
    }
    addSubview(chromeView)
    addSubview(minimapView)
    addSubview(roomButton)
    addSubview(soundtrackTransport)
    addSubview(attentionPill)
    addSubview(pathFocusPill)
    addSubview(sidebarButton)
    addSubview(lobbyButton)
    addSubview(roomPill)
    addSubview(jumpPaletteButton)

    chromeAfterSidebar = chromeView.leadingAnchor.constraint(
      equalTo: sidebarButton.trailingAnchor,
      constant: 8
    )
    chromeAfterRoomPill = chromeView.leadingAnchor.constraint(
      equalTo: roomPill.trailingAnchor,
      constant: 8
    )
    chromeAfterLobby = chromeView.leadingAnchor.constraint(
      equalTo: lobbyButton.trailingAnchor,
      constant: 8
    )
    chromeAtLeading = chromeView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12)
    roomAfterLobby = roomPill.leadingAnchor.constraint(equalTo: lobbyButton.trailingAnchor, constant: 8)
    roomAtLeading = roomPill.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12)

    attentionTop = attentionPill.topAnchor.constraint(equalTo: topAnchor, constant: 12)
    attentionTop?.isActive = true
    NSLayoutConstraint.activate([
      canvasView.leadingAnchor.constraint(equalTo: leadingAnchor),
      canvasView.trailingAnchor.constraint(equalTo: trailingAnchor),
      canvasView.topAnchor.constraint(equalTo: topAnchor),
      canvasView.bottomAnchor.constraint(equalTo: bottomAnchor),

      sidebarButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
      sidebarButton.topAnchor.constraint(equalTo: topAnchor, constant: 12),

      lobbyButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
      lobbyButton.topAnchor.constraint(equalTo: topAnchor, constant: 12),

      roomPill.topAnchor.constraint(equalTo: topAnchor, constant: 12),

      chromeView.topAnchor.constraint(equalTo: topAnchor, constant: 12),

      jumpPaletteButton.leadingAnchor.constraint(equalTo: chromeView.trailingAnchor, constant: 8),
      jumpPaletteButton.centerYAnchor.constraint(equalTo: sidebarButton.centerYAnchor),

      roomButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
      roomButton.topAnchor.constraint(equalTo: topAnchor, constant: 12),

      soundtrackTransport.topAnchor.constraint(equalTo: topAnchor, constant: 12),

      pathFocusPill.trailingAnchor.constraint(equalTo: attentionPill.leadingAnchor, constant: -8),
      pathFocusPill.topAnchor.constraint(equalTo: topAnchor, constant: 12),

      minimapView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
      minimapView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
      minimapView.widthAnchor.constraint(equalToConstant: 190),
      minimapView.heightAnchor.constraint(equalToConstant: 132),
    ])

    refreshRoomInfoChrome()
    canvasView.onCanvasFloorClick = { [weak self] in
      self?.chromeView.setExpanded(false)
      self?.onDismissSidebarOverlay?()
    }
    canvasView.onEscapeChrome = { [weak self] in
      guard let self else { return false }
      if self.chromeView.isExpanded {
        self.chromeView.setExpanded(false)
        return true
      }
      if self.isSidebarOverlayExpanded {
        self.onDismissSidebarOverlay?()
        return true
      }
      return false
    }
    minimapView.onJumpToWorld = { [weak self] point in
      self?.canvasView.centerCamera(on: point, animated: true)
    }
    minimapView.onScrubToWorld = { [weak self] point in
      self?.canvasView.centerCamera(on: point, animated: false)
    }
    minimapView.onScrubEnded = { [weak self] in
      self?.canvasView.finishInteractiveCamera()
    }
    // Mid-gesture frames (pans, zooms) never reach the store; the minimap
    // follows the canvas directly.
    canvasView.onSceneUpdated = { [weak self] snapshot in
      guard let self else { return }
      let hubs = self.canvasView.workspaceHarnessController.workspaceValues
      self.minimapView.apply(
        snapshot: snapshot,
        canvasViewSize: CanvasSize(
          width: self.canvasView.bounds.width,
          height: self.canvasView.bounds.height
        ),
        theme: self.theme,
        activeWorkspaceID: self.canvasView.workspaceHubPresentation.expandedWorkspaceID,
        hubWorkspaces: hubs,
        revealedMemberIDs: self.canvasView.workspaceHubPresentation.revealedMemberIDs
      )
    }

    attentionToSoundtrack = attentionPill.trailingAnchor.constraint(
      equalTo: soundtrackTransport.leadingAnchor,
      constant: -8
    )
    attentionToSoundtrack?.isActive = true

    applyTheme()
    refreshLobbyButton()
    refreshSidebarChrome()
    refreshQuickStart()
  }

  private var chromeAfterSidebar: NSLayoutConstraint?
  private var chromeAfterRoomPill: NSLayoutConstraint?
  private var chromeAfterLobby: NSLayoutConstraint?
  private var chromeAtLeading: NSLayoutConstraint?
  private lazy var soundtrackAfterRoom = soundtrackTransport.trailingAnchor.constraint(equalTo: roomButton.leadingAnchor, constant: -8)
  private lazy var soundtrackAtTrailing = soundtrackTransport.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12)

  private func refreshRoomInfoChrome() {
    roomButton.isHidden = isPresentingMaximize || navigationIsInWindowToolbar
    soundtrackAfterRoom.isActive = false
    soundtrackAtTrailing.isActive = false
    if navigationIsInWindowToolbar { soundtrackAtTrailing.isActive = true }
    else { soundtrackAfterRoom.isActive = true }
  }

  private var roomAfterLobby: NSLayoutConstraint?
  private var roomAtLeading: NSLayoutConstraint?
  private var overlayConstraints: [NSLayoutConstraint] = []
  private var isAnimatingOverlay = false
  private let overlayExpansionDuration: TimeInterval = 0.12
  private var pendingGrownConstraints: [NSLayoutConstraint] = []
  private var pendingSettledConstraints: [NSLayoutConstraint] = []
  private var pendingOverlayCompletion: (() -> Void)?
  private weak var animatingOverlay: NSView?

  private func refreshSidebarChrome() {
    sidebarButton.isHidden = true
    chromeAfterSidebar?.isActive = false
    chromeAfterRoomPill?.isActive = false
    chromeAfterLobby?.isActive = false
    chromeAtLeading?.isActive = false
    roomAfterLobby?.isActive = false
    roomAtLeading?.isActive = false
    if navigationIsInWindowToolbar { roomAtLeading?.isActive = true }
    else { roomAfterLobby?.isActive = true }
    if isSidebarPinned {
      roomPill.isHidden = true
      if navigationIsInWindowToolbar { chromeAtLeading?.isActive = true }
      else { chromeAfterLobby?.isActive = true }
      return
    }
    roomPill.isHidden = isPresentingMaximize || navigationIsInWindowToolbar
    chromeAfterRoomPill?.isActive = true
    if !isAnimatingOverlay {
      roomPill.alphaValue = isSidebarOverlayExpanded ? 0 : 1
    }
  }

  private func refreshNavigationChrome() {
    jumpPaletteButton.isHidden = isPresentingMaximize || navigationIsInWindowToolbar
    lobbyButton.isHidden = isPresentingMaximize || navigationIsInWindowToolbar
  }

  private func refreshLobbyButton() {
    lobbyButton.setSystemImage(
      isLobby ? "house.fill" : "house",
      accessibilityLabel: "Go to Lobby",
      toolTip: "Go to Lobby"
    )
    lobbyButton.apply(tint: isLobby ? theme.colors.accent : theme.colors.grayText)
  }

  public func attachSidebarOverlay(_ overlay: NSView, animated: Bool) {
    overlay.translatesAutoresizingMaskIntoConstraints = false
    overlay.wantsLayer = true
    if overlay.superview !== self {
      addSubview(overlay)
    }
    NSLayoutConstraint.deactivate(overlayConstraints)
    overlay.isHidden = false
    isAnimatingOverlay = true
    isSidebarOverlayExpanded = true

    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    let shouldAnimate = animated && !navigationIsInWindowToolbar && !reduceMotion && window != nil
    if shouldAnimate {
      growOverlay(overlay, expanding: true)
    } else {
      overlayConstraints = settledOverlayConstraints(for: overlay)
      NSLayoutConstraint.activate(overlayConstraints)
      overlay.alphaValue = 1
      roomPill.alphaValue = 0
      isAnimatingOverlay = false
      layoutSubtreeIfNeeded()
    }
  }

  public func detachSidebarOverlay(_ overlay: NSView, animated: Bool) {
    let finish = { [weak self] in
      overlay.removeFromSuperview()
      overlay.alphaValue = 1
      overlay.clipsToBounds = false
      self?.isAnimatingOverlay = false
      self?.isSidebarOverlayExpanded = false
      self?.roomPill.alphaValue = 1
    }
    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    if animated, !navigationIsInWindowToolbar, !reduceMotion, overlay.superview === self, window != nil {
      growOverlay(overlay, expanding: false, completion: finish)
    } else {
      finish()
    }
  }

  private func settledOverlayConstraints(for overlay: NSView) -> [NSLayoutConstraint] {
    [
      overlay.leadingAnchor.constraint(equalTo: roomPill.leadingAnchor),
      overlay.topAnchor.constraint(equalTo: roomPill.topAnchor),
      overlay.widthAnchor.constraint(equalToConstant: 248),
      overlay.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -8),
    ]
  }

  private func pillOverlayConstraints(for overlay: NSView) -> [NSLayoutConstraint] {
    let size = roomPill.fittingSize
    let width = size.width > 1 ? size.width : roomPill.bounds.width
    let height = size.height > 1 ? size.height : MosaicTheme.standard.controlHeight
    return [
      overlay.leadingAnchor.constraint(equalTo: roomPill.leadingAnchor),
      overlay.topAnchor.constraint(equalTo: roomPill.topAnchor),
      overlay.widthAnchor.constraint(equalToConstant: width),
      overlay.heightAnchor.constraint(equalToConstant: height),
    ]
  }

  private func growOverlay(
    _ overlay: NSView,
    expanding: Bool,
    completion: (() -> Void)? = nil
  ) {
    isAnimatingOverlay = true
    roomPill.isHidden = false
    overlay.clipsToBounds = true

    let pill = pillOverlayConstraints(for: overlay)
    let targetHeight: CGFloat
    if expanding {
      NSLayoutConstraint.deactivate(overlayConstraints)
      let measure = settledOverlayConstraints(for: overlay)
      NSLayoutConstraint.activate(measure)
      layoutSubtreeIfNeeded()
      targetHeight = measuredOverlayHeight(overlay)
      NSLayoutConstraint.deactivate(measure)
      overlayConstraints = pill
      NSLayoutConstraint.activate(pill)
      overlay.alphaValue = 0
      roomPill.alphaValue = 1
      layoutSubtreeIfNeeded()
    } else {
      targetHeight = overlay.bounds.height
    }
    let grown = [
      overlay.leadingAnchor.constraint(equalTo: roomPill.leadingAnchor),
      overlay.topAnchor.constraint(equalTo: roomPill.topAnchor),
      overlay.widthAnchor.constraint(equalToConstant: 248),
      overlay.heightAnchor.constraint(equalToConstant: targetHeight),
    ]

    let next = expanding ? grown : pill
    pendingGrownConstraints = next
    pendingSettledConstraints = expanding ? settledOverlayConstraints(for: overlay) : []
    pendingOverlayCompletion = completion
    animatingOverlay = overlay
    NSAnimationContext.runAnimationGroup(
      { context in
        context.duration = overlayExpansionDuration
        context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        context.allowsImplicitAnimation = true
        NSLayoutConstraint.deactivate(overlayConstraints)
        overlayConstraints = next
        NSLayoutConstraint.activate(next)
        overlay.alphaValue = expanding ? 1 : 0
        roomPill.alphaValue = expanding ? 0 : 1
        layoutSubtreeIfNeeded()
      },
      completionHandler: { [weak self] in
        self?.finishOverlayGrowth(expanding: expanding)
      }
    )
  }

  private func finishOverlayGrowth(expanding: Bool) {
    let overlay = animatingOverlay
    overlay?.clipsToBounds = false
    isAnimatingOverlay = false
    if expanding {
      NSLayoutConstraint.deactivate(pendingGrownConstraints)
      overlayConstraints = pendingSettledConstraints
      NSLayoutConstraint.activate(pendingSettledConstraints)
      overlay?.alphaValue = 1
      roomPill.alphaValue = 0
      layoutSubtreeIfNeeded()
    }
    let done = pendingOverlayCompletion
    pendingOverlayCompletion = nil
    pendingGrownConstraints = []
    pendingSettledConstraints = []
    animatingOverlay = nil
    done?()
  }

  private func measuredOverlayHeight(_ overlay: NSView) -> CGFloat {
    let maxHeight = max(MosaicTheme.standard.controlHeight, bounds.height - 16)
    let fitted = overlay.fittingSize.height
    if fitted > 1 { return min(maxHeight, fitted) }
    return min(maxHeight, 180)
  }

  public func flashRoomPill() {
    roomPill.flash()
  }

  private func applyTheme() {
    canvasView.theme = theme
    chromeView.apply(theme: theme)
    roomPill.apply(theme: theme)
    roomButton.apply(theme: theme)
    soundtrackTransport.apply(theme: theme)
    attentionPill.apply(theme: theme)
    pathFocusPill.apply(theme: theme)
    sidebarButton.apply(theme: theme)
    lobbyButton.apply(theme: theme)
    jumpPaletteButton.apply(theme: theme)
    atmosphereView.apply(theme: theme)
    quickStartView.apply(theme: theme)
    refreshLobbyButton()
  }

  public func applyQuickStart(rooms: [LobbyQuickStartRoom]) {
    recentRooms = rooms
    quickStartView.apply(rooms: rooms, theme: theme)
    refreshQuickStart()
  }

  public var isQuickStartVisibleForTesting: Bool {
    quickStartView.superview === self && !quickStartView.isHidden
  }

  public var quickStartAnchor: NSView { quickStartView }

  public func quickStartViewForTesting() -> LobbyQuickStartView { quickStartView }

  public func applySoundtrackTransport(
    soundtrack: RoomSoundtrack?,
    artwork: NSImage?,
    phase: SoundtrackPlaybackPhase,
    progress: SoundtrackPlaybackProgress = .empty
  ) {
    transportSoundtrack = soundtrack
    transportArtwork = artwork
    transportPhase = phase
    transportProgress = progress
    renderSoundtrackTransport()
  }

  public func apply(snapshot: CanvasSceneSnapshot, forceViewport: Bool = false) {
    canvasView.apply(snapshot: snapshot, forceViewport: forceViewport)
    isPresentingTask = snapshot.isPresentingTask
    isPresentingMaximize = snapshot.isPresentingMaximize || isPresentingTask
    if isPresentingMaximize {
      onDismissSidebarOverlay?()
    }
    chromeView.isHidden = isPresentingMaximize || navigationIsInWindowToolbar
    minimapView.isHidden = isPresentingMaximize
    refreshRoomInfoChrome()
    refreshNavigationChrome()
    sidebarButton.isHidden = true
    if isPresentingMaximize {
      roomPill.isHidden = true
    } else {
      refreshSidebarChrome()
    }
    nodeCount = snapshot.nodes.count
    workspaceCount = snapshot.workspaces.count
    isOverviewing = snapshot.isOverviewing
    renderSoundtrackTransport()
    renderAttentionPill()
    renderPathFocus()
    refreshQuickStart()
    chromeView.update(
      backgroundStyle: snapshot.backgroundStyle,
      zoom: snapshot.viewport.zoom,
      nodeCount: snapshot.nodes.count,
      selectionCount: snapshot.selection.count
    )
  }

  private func renderSoundtrackTransport() {
    if isPresentingMaximize || navigationIsInWindowToolbar {
      soundtrackTransport.isHidden = true
      return
    }
    soundtrackTransport.isHidden = false
    soundtrackTransport.apply(
      soundtrack: transportSoundtrack,
      artwork: transportArtwork,
      phase: transportPhase,
      theme: theme,
      progress: transportProgress
    )
  }

  public func applyAttention(count: Int, titles: [String], nextProfile: AgentProfile? = nil,
    nextTitle: String? = nil) {
    attentionCount = count
    attentionTitles = titles
    attentionNextProfile = nextProfile
    attentionNextTitle = nextTitle
    renderAttentionPill()
  }

  public func applyPathFocus(_ focus: RoomPathFocus?) {
    pathFocus = focus
    renderPathFocus()
  }

  private func renderPathFocus() {
    if isPresentingMaximize {
      pathFocusPill.isHidden = true
      return
    }
    pathFocusPill.apply(focus: pathFocus, theme: theme)
  }

  private func renderAttentionPill() {
    attentionToSoundtrack?.isActive = !navigationIsInWindowToolbar && !isPresentingTask
    attentionAtTrailing.isActive = navigationIsInWindowToolbar || isPresentingTask
    attentionTop?.constant = isPresentingTask ? 52 : 12
    if isPresentingMaximize && !isPresentingTask {
      attentionPill.isHidden = true
      pathFocusPill.isHidden = true
      attentionToSoundtrack?.constant = 0
      return
    }
    attentionPill.apply(count: attentionCount, titles: attentionTitles, theme: theme,
      nextProfile: isPresentingTask ? nil : attentionNextProfile, nextTitle: attentionNextTitle)
    attentionToSoundtrack?.constant = attentionCount > 0 ? -8 : 0
  }

  private func refreshQuickStart() {
    let show = LobbyQuickStart.shouldShow(
      isLobby: isLobby,
      nodeCount: nodeCount,
      workspaceCount: workspaceCount,
      isPresentingMaximize: isPresentingMaximize,
      isOverviewing: isOverviewing
    )
    if show {
      attachQuickStart()
      atmosphereView.apply(theme: theme)
      quickStartView.apply(rooms: recentRooms, theme: theme)
      atmosphereView.isHidden = false
      quickStartView.isHidden = false
    } else {
      detachQuickStart()
    }
  }

  private func attachQuickStart() {
    if atmosphereView.superview !== self {
      atmosphereView.translatesAutoresizingMaskIntoConstraints = false
      addSubview(atmosphereView, positioned: .above, relativeTo: canvasView)
      NSLayoutConstraint.deactivate(atmosphereConstraints)
      atmosphereConstraints = [
        atmosphereView.leadingAnchor.constraint(equalTo: leadingAnchor),
        atmosphereView.trailingAnchor.constraint(equalTo: trailingAnchor),
        atmosphereView.topAnchor.constraint(equalTo: topAnchor),
        atmosphereView.bottomAnchor.constraint(equalTo: bottomAnchor),
      ]
      NSLayoutConstraint.activate(atmosphereConstraints)
    }
    guard quickStartView.superview !== self else { return }
    quickStartView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(quickStartView, positioned: .above, relativeTo: atmosphereView)
    NSLayoutConstraint.deactivate(quickStartConstraints)
    quickStartConstraints = [
      quickStartView.centerXAnchor.constraint(equalTo: centerXAnchor),
      quickStartView.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 16),
      quickStartView.leadingAnchor.constraint(
        greaterThanOrEqualTo: leadingAnchor,
        constant: 48
      ),
      quickStartView.trailingAnchor.constraint(
        lessThanOrEqualTo: trailingAnchor,
        constant: -48
      ),
    ]
    NSLayoutConstraint.activate(quickStartConstraints)
  }

  private func detachQuickStart() {
    if quickStartView.superview != nil {
      NSLayoutConstraint.deactivate(quickStartConstraints)
      quickStartConstraints = []
      quickStartView.removeFromSuperview()
    }
    if atmosphereView.superview != nil {
      NSLayoutConstraint.deactivate(atmosphereConstraints)
      atmosphereConstraints = []
      atmosphereView.removeFromSuperview()
    }
  }
}

/// Collapsed unpinned sidebar: tint dot + room name, same plate as the zoom pill.
@MainActor
final class CurrentRoomPill: NSView {
  var onActivate: (() -> Void)?
  var title: String = "Room" {
    didSet { titleLabel.stringValue = title }
  }

  var tint: MosaicRGBA? {
    didSet { refresh() }
  }

  private let pinView = NSImageView(frame: .zero)
  private let titleLabel = NSTextField(labelWithString: "Room")
  private var pinWidth: NSLayoutConstraint!
  private var titleAfterPin: NSLayoutConstraint!
  private var heightConstraint: NSLayoutConstraint!
  private var theme = MosaicTheme.standard
  private var isHovered = false
  private var isPressed = false
  private var flashWork: DispatchWorkItem?

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    pinView.image = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: "Pinned")
    pinView.symbolConfiguration = .init(pointSize: 11, weight: .semibold)
    pinView.imageScaling = .scaleProportionallyDown
    pinView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(pinView)

    titleLabel.font = .systemFont(ofSize: 11, weight: .semibold)
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.maximumNumberOfLines = 1
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)

    pinWidth = pinView.widthAnchor.constraint(equalToConstant: 0)
    titleAfterPin = titleLabel.leadingAnchor.constraint(equalTo: pinView.trailingAnchor, constant: 0)
    heightConstraint = heightAnchor.constraint(equalToConstant: MosaicTheme.standard.controlHeight)

    NSLayoutConstraint.activate([
      pinView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
      pinView.centerYAnchor.constraint(equalTo: centerYAnchor),
      pinWidth,
      pinView.heightAnchor.constraint(equalToConstant: 11),

      titleAfterPin,
      titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
      titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
      titleLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 160),

      heightConstraint,
    ])
    setContentHuggingPriority(.required, for: .horizontal)
    setContentCompressionResistancePriority(.required, for: .horizontal)

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )
    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    setAccessibilityLabel("Current room")
    toolTip = "Show rooms"
    refresh()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  var showsPinForTesting: Bool { !pinView.isHidden }

  func apply(theme: MosaicTheme) {
    self.theme = theme
    titleLabel.font = .systemFont(ofSize: theme.fontSizeCaption, weight: .semibold)
    heightConstraint.constant = theme.controlHeight
    invalidateIntrinsicContentSize()
    refresh()
  }

  func flash() {
    flashWork?.cancel()
    isHovered = true
    refresh()
    let work = DispatchWorkItem { [weak self] in
      self?.isHovered = false
      self?.refresh()
    }
    flashWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
  }

  private func refresh() {
    let pinned = tint != nil
    pinView.isHidden = !pinned
    pinWidth.constant = pinned ? 11 : 0
    titleAfterPin.constant = pinned ? 6 : 0
    withEffectiveAppearance {
      theme.paintFloatingChrome(
        on: layer,
        plate: theme.colors.panelBackground,
        cornerRadius: theme.cornerRadiusLarge,
        shadow: theme.shadowSmall
      )
      if let tint {
        pinView.contentTintColor = NSColor(
          srgbRed: CGFloat(tint.red),
          green: CGFloat(tint.green),
          blue: CGFloat(tint.blue),
          alpha: 1
        )
      }
    }
    titleLabel.textColor = isHovered || isPressed ? theme.colors.text : theme.colors.grayText
    invalidateIntrinsicContentSize()
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refresh()
  }

  override func mouseEntered(with event: NSEvent) {
    isHovered = true
    refresh()
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    refresh()
  }

  override func mouseDown(with event: NSEvent) {
    isPressed = true
    refresh()
  }

  override func mouseUp(with event: NSEvent) {
    let wasPressed = isPressed
    isPressed = false
    refresh()
    guard wasPressed else { return }
    let local = convert(event.locationInWindow, from: nil)
    if bounds.contains(local) {
      onActivate?()
    }
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Top-right room pill: the room's name and the way to its settings sheet.
@MainActor
private final class CanvasRoomButton: NSView {
  var onActivate: (() -> Void)?
  var title: String = "Room" {
    didSet { titleLabel.stringValue = title }
  }

  private let iconView = NSImageView(frame: .zero)
  private let titleLabel = NSTextField(labelWithString: "Room")
  private var theme = MosaicTheme.standard
  private var isHovered = false
  private var isPressed = false

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true

    iconView.image = NSImage(
      systemSymbolName: "gearshape",
      accessibilityDescription: "Room Settings"
    )
    iconView.symbolConfiguration = .init(pointSize: 11, weight: .semibold)
    iconView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(iconView)

    titleLabel.font = .systemFont(ofSize: 12, weight: .medium)
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.maximumNumberOfLines = 1
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)

    NSLayoutConstraint.activate([
      titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
      titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
      titleLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 220),

      iconView.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 7),
      iconView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
      iconView.centerYAnchor.constraint(equalTo: centerYAnchor),

      heightAnchor.constraint(equalToConstant: MosaicTheme.standard.controlHeight),
    ])

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )

    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    setAccessibilityLabel("Room Settings")
    toolTip = "Room settings"
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(theme: MosaicTheme) {
    self.theme = theme
    refresh()
  }

  private func refresh() {
    withEffectiveAppearance {
      theme.paintFloatingChrome(
        on: layer,
        plate: theme.colors.panelBackground,
        cornerRadius: theme.cornerRadiusLarge,
        shadow: theme.shadowSmall
      )
    }
    let engaged = isHovered || isPressed
    titleLabel.textColor = engaged ? theme.colors.text : theme.colors.grayText
    iconView.contentTintColor = engaged ? theme.colors.text : theme.colors.grayText
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refresh()
  }

  override func hitTest(_ point: NSPoint) -> NSView? {
    guard !isHidden, frame.contains(point) else { return nil }
    return self
  }

  override func mouseEntered(with event: NSEvent) {
    isHovered = true
    refresh()
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    refresh()
  }

  override func mouseDown(with event: NSEvent) {
    // Absorbed: a press on the pill must not fall through to the canvas.
    isPressed = true
    refresh()
  }

  override func mouseUp(with event: NSEvent) {
    let wasPressed = isPressed
    isPressed = false
    refresh()
    guard wasPressed else { return }
    let local = convert(event.locationInWindow, from: nil)
    if bounds.contains(local) {
      onActivate?()
    }
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
