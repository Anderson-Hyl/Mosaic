import AppKit
import ComposableArchitecture
import Dependencies
import IdentifiedCollections
import MosaicCanvas
import MosaicComponents
import MosaicCore
import MosaicPersistence

@MainActor
public final class MosaicRootViewController: NSViewController {
  private let store: StoreOf<AppFeature>
  private var splitController: NSSplitViewController?
  private var sidebarController: SidebarViewController?
  private var canvasController: CanvasWorkspaceViewController?
  private var workspaceEditor: WorkspaceEditorViewController?
  private var workspaceRenameEditor: WorkspaceRenameViewController?
  private var tileRenameEditor: TileRenameViewController?
  private var workspaceDeleteConfirm: WorkspaceDeleteViewController?
  private var roomEditor: RoomEditorViewController?
  private var prReviewEditor: PRReviewEditorViewController?
  private var roomSettingsEditor: RoomSettingsViewController?
  private var soundtrackPicker: SoundtrackPickerViewController?
  private var windowPicker: WindowPickerViewController?
  private var webAddressSheet: WebAddressSheetViewController?
  private var worktreeSheet: WorktreeSheetViewController?
  private var roomCloseConfirm: RoomCloseViewController?
  private var wallpaperSheet: WallpaperSheetViewController?
  private var newItemSheet: NewItemSheetViewController?
  private var launchingView: NSView?
  /// The "Deleted … — Undo" card, bottom-center over the canvas.
  private var undoToastView: MosaicToastView?
  /// Times the card out; view-level so feature tests never wait on a clock.
  private var undoToastDismissWork: DispatchWorkItem?
  /// What the card currently shows — the observe loop refires on unrelated
  /// state changes, and only a *new* toast may restart the dismissal timer.
  private var renderedUndoToast: UndoToast?
  /// Short status (e.g. "Copied") — no action button, auto-dismisses.
  private var statusToastView: MosaicToastView?
  private var statusToastDismissWork: DispatchWorkItem?
  /// Owned here, above the canvas controller, which gets rebuilt on phase
  /// changes and (later) Room switches. Terminal sessions must outlive that.
  private let terminalSessions = TerminalSessionStore()
  /// Window captures, owned here for the same reason: a canvas rebuild must not
  /// drop a tile's binding, and the store is what re-opens the stream.
  private let windowStreams = WindowStreamSessionStore()
  /// Web pages, owned here so a canvas rebuild does not drop scroll position,
  /// form text, or a half-finished login.
  private let webSessions = WebSessionStore()
  /// Files-tile expansion state, owned here for the same reason.
  private let filesSessions = FilesSessionStore()
  /// White noise outlives the canvas: it keeps playing in another room or
  /// off-screen, and only pauses for Mosaic lock or a deleted tile.
  private let noiseSessions = NoiseSessionStore()
  private let musicSession = RoomMusicSession(player: MusicAppPlayback())
  private let posterLoader = SoundtrackPosterLoader()
  /// The in-process MCP surface; agents connect through the stdio shim.
  private var agentServer: MosaicAgentServer?
  /// ⌘1–⌘9 camera shortcuts. A monitor rather than `performKeyEquivalent`,
  /// because the fullscreen presentation lives in its own key window and the
  /// chord must keep working there.
  private var shortcutKeyMonitor: Any?
  /// Session-only: pinned sidebar cannot collapse. Persistence is a follow-up.
  private var isSidebarPinned = false
  private var lockOverlays: [MosaicLockOverlay] = []

  /// How long the undo card stays up before dismissing itself.
  static let undoToastDuration: TimeInterval = 6

  public convenience init() {
    self.init(
      store: Store(initialState: AppFeature.State()) {
        AppFeature()
      }
    )
  }

  public init(store: StoreOf<AppFeature>) {
    self.store = store
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override func loadView() {
    let root = NSView(frame: NSRect(x: 0, y: 0, width: 1_120, height: 760))
    root.wantsLayer = true
    view = root
  }

  public override func viewDidLoad() {
    super.viewDidLoad()
    view.wantsLayer = true

    musicSession.onPlaybackStateChange = { [weak self] in
      guard let self else { return }
      self.applySoundtrackTransport(self.musicSession.soundtrack)
    }

    observe { [weak self] in
      guard let self else { return }
      // The room's folder is the fallback for tiles outside every region; a
      // tile inside one overrides it per session. Set before render so a
      // newly built git / files tile does not probe $HOME on first paint.
      self.terminalSessions.useWorkingDirectory(self.store.roomDirectory)
      self.filesSessions.defaultDirectory = self.store.roomDirectory
      self.render(phase: self.store.phase, tint: self.store.tint)
      // Which region draws the "selected" title band — app-level context the
      // canvas does not track on its own.
      self.canvasController?.activeWorkspaceID = self.store.activeWorkspaceID
      self.canvasController?.roomName = self.store.roomName
      self.canvasController?.moveDestinations = self.store.outline.compactMap { room in
        guard room.id != self.store.roomID else { return nil }
        return (room.id, room.name)
      }
      self.presentWorkspaceEditorIfNeeded()
      self.renderUndoToast(self.store.undoToast, theme: MosaicTheme(tint: self.store.tint))
      self.noiseSessions.setLocked(self.store.isAppLocked)
      self.noiseSessions.observe(Array(self.store.canvas.nodes))
      self.musicSession.setLocked(self.store.isAppLocked)
      self.musicSession.observe(self.store.soundtrack)
      self.applySoundtrackPoster(self.store.soundtrack)
      self.applySoundtrackTransport(self.store.soundtrack)
      self.syncLockOverlay()
    }

    store.send(.viewAppeared)
    if MosaicLockFlag.isLocked {
      store.send(.lockMosaic())
    }
    restoreNoiseSessions()

    // Local, not view-based: chords must work from whichever of our windows
    // is key, including the maximize window (which is not the split pane).
    shortcutKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self else { return event }
      if self.handleCameraShortcut(event) { return nil }
      if self.handleCanvasKeyboardChrome(event) { return nil }
      return event
    }

    // Only the real app serves agents; previews and tests have no business
    // opening sockets.
    @Dependency(\.context) var context
    if context == .live {
      let agentServer = MosaicAgentServer(
        store: store,
        terminalRuntime: .live(terminalSessions),
        windowRuntime: .live(windowStreams),
        noiseSessions: noiseSessions,
        catalog: .live
      )
      agentServer.performCanvasUndoRedo = { [weak self] action in
        self?.performCanvasUndoRedo(action)
      }
      #if DEBUG
        agentServer.demoCommandDragWorkspace = { [weak self] frame, duration, dragSteps in
          await self?.canvasController?.demoSynthesizeCommandDragMarquee(
            frame: frame,
            duration: duration,
            dragSteps: dragSteps
          ) ?? false
        }
      #endif
      agentServer.start()
      self.agentServer = agentServer
    }
  }

  deinit {
    MainActor.assumeIsolated {
      if let shortcutKeyMonitor {
        NSEvent.removeMonitor(shortcutKeyMonitor)
      }
    }
  }

  /// ⌘1–⌘9 with no other modifiers, or nil for anything else.
  static func cameraShortcutDigit(from event: NSEvent) -> Int? {
    guard event.type == .keyDown,
      event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
      let characters = event.charactersIgnoringModifiers,
      characters.count == 1,
      let digit = Int(characters),
      CanvasNode.shortcutDigits.contains(digit)
    else { return nil }
    return digit
  }

  /// Consumes ⌘-digit when it names a tile in the loaded room and the canvas
  /// owns the screen — never while a sheet is capturing input, and never for
  /// somebody else's key window (the context menu panel, for one).
  private func handleCameraShortcut(_ event: NSEvent) -> Bool {
    guard let digit = Self.cameraShortcutDigit(from: event) else { return false }
    guard canvasKeyboardShortcutsAreAvailable() else { return false }
    guard store.canvas.nodes.contains(where: { $0.shortcutDigit == digit }) else {
      return false
    }
    store.send(.canvas(.shortcutTriggered(digit: digit)))
    return true
  }

  /// ⌘± zoom about selection / active workspace, ⌘0 fit, ⌘N new, ⇧⌘M maximize,
  /// and ⌘U soundtrack picker. Same window and sheet gates as camera shortcuts.
  ///
  /// Not gated on "is a text field first responder": selecting a tile always
  /// focuses its note/shell so typing works, and ⌘-chords never insert text.
  /// Blocking on FR made zoom require clicking the canvas first — wrong.
  private func handleCanvasKeyboardChrome(_ event: NSEvent) -> Bool {
    guard canvasKeyboardShortcutsAreAvailable() else { return false }
    guard let chord = Self.canvasChromeChord(from: event) else { return false }
    switch chord {
    case .zoomIn:
      performKeyboardZoom(factor: CanvasFeature.keyboardZoomFactor)
    case .zoomOut:
      performKeyboardZoom(factor: 1 / CanvasFeature.keyboardZoomFactor)
    case .toggleMaximize:
      toggleMaximizeFromKeyboard()
    case .moveToOpenSpace:
      performMoveToOpenSpaceFromKeyboard()
    case .fit:
      performFitFromKeyboard()
    case .newItem:
      openNewItemSheet()
    case .openSoundtrack:
      openSoundtrackPickerFromKeyboard()
    }
    return true
  }

  /// ⇧⌘E: carry the selected tiles — or, with nothing selected, the active
  /// workspace — to the nearest open ground, with the declutter choreography.
  private func performMoveToOpenSpaceFromKeyboard() {
    guard !store.canvas.isPresentingMaximize else { return }
    if !store.canvas.selection.isEmpty {
      canvasController?.performMoveToOpenSpace(.nodes(store.canvas.selection))
      return
    }
    if let regionID = store.activeWorkspaceID {
      canvasController?.performMoveToOpenSpace(.region(regionID))
    }
  }

  /// ⌘0: fit the selected tiles — or, with nothing selected, the active
  /// workspace — into the view. Same subject as keyboard zoom.
  private func performFitFromKeyboard() {
    guard !store.canvas.isPresentingMaximize else { return }
    guard let frame = keyboardZoomSubject() else { return }
    let start = canvasController?.cameraViewport ?? store.canvas.viewport
    let target = CanvasViewport(
      center: frame.center,
      zoom: CanvasFeature.fitZoom(for: frame, in: store.canvas.viewSize, fallback: start.zoom)
    ).clamped()
    guard target != start else { return }
    canvasController?.moveCamera(
      to: target,
      duration: CanvasFeature.keyboardZoomDuration
    )
  }

  /// Glides the camera via `moveCamera` (same easing as scripted focus). The
  /// store learns the final frame through `viewportSettled` when the glide ends.
  private func performKeyboardZoom(factor: Double) {
    guard !store.canvas.isPresentingMaximize, factor > 0, factor != 1 else { return }
    // Live camera so repeated ⌘± during a glide stacks on what is on screen.
    let start = canvasController?.cameraViewport ?? store.canvas.viewport
    let target = CanvasFeature.viewportAfterKeyboardZoom(
      current: start,
      factor: factor,
      subject: keyboardZoomSubject()
    )
    guard target != start else { return }
    canvasController?.moveCamera(
      to: target,
      duration: CanvasFeature.keyboardZoomDuration
    )
  }

  enum CanvasChromeChord: Equatable {
    case zoomIn
    case zoomOut
    case toggleMaximize
    case moveToOpenSpace
    case fit
    case newItem
    case openSoundtrack
  }

  /// Parses ⌘= / ⌘+ (zoom in), ⌘- (zoom out), ⌘0 (fit), ⌘N (new), ⇧⌘M (maximize), ⇧⌘E
  /// (move to open space), ⌘U (soundtrack picker). Nil for anything else.
  static func canvasChromeChord(from event: NSEvent) -> CanvasChromeChord? {
    guard event.type == .keyDown else { return nil }
    let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
    guard let characters = event.charactersIgnoringModifiers,
      characters.count == 1,
      let scalar = characters.unicodeScalars.first
    else { return nil }

    if flags == [.command, .shift], scalar == "m" || scalar == "M" {
      return .toggleMaximize
    }
    if flags == [.command, .shift], scalar == "e" || scalar == "E" {
      return .moveToOpenSpace
    }
    guard flags == .command else { return nil }
    switch scalar {
    case "=", "+":
      return .zoomIn
    case "-", "_":
      return .zoomOut
    case "0":
      return .fit
    case "n", "N":
      return .newItem
    case "u", "U":
      return .openSoundtrack
    default:
      return nil
    }
  }

  /// Union of selected tiles, else the active workspace region, else nil
  /// (zoom about the current camera center).
  private func keyboardZoomSubject() -> CanvasRect? {
    if let selection = CanvasFeature.selectionFrame(
      nodes: store.canvas.nodes,
      selection: store.canvas.selection
    ) {
      return selection
    }
    if let workspaceID = store.activeWorkspaceID,
      let region = store.canvas.workspaces.first(where: { $0.id == workspaceID }),
      region.frame.width > 0,
      region.frame.height > 0
    {
      return region.frame
    }
    return nil
  }

  /// Matches title-bar maximize: restore if already presenting; otherwise
  /// maximize the focused/selected tile, or the active workspace region.
  private func toggleMaximizeFromKeyboard() {
    if let nodeID = store.canvas.maximizedNodeID {
      store.send(.canvas(.toggleMaximized(nodeID)))
      return
    }
    if let regionID = store.canvas.maximizedRegionID {
      store.send(.canvas(.toggleRegionMaximized(regionID)))
      return
    }
    if let nodeID = store.canvas.focusedNodeID
      ?? store.canvas.selection.first
    {
      store.send(.canvas(.toggleMaximized(nodeID)))
      return
    }
    if let regionID = store.activeWorkspaceID {
      store.send(.canvas(.toggleRegionMaximized(regionID)))
    }
  }

  /// Sheets, foreign key windows, and missing canvas block every canvas chord.
  private func canvasKeyboardShortcutsAreAvailable() -> Bool {
    guard !store.isModalSheetPresented, wallpaperSheet == nil else { return false }
    guard let keyWindow = NSApp.keyWindow,
      Self.isCanvasShortcutKeyWindow(
        keyWindow,
        hostWindow: view.window,
        maximizeChrome: canvasController?.sheetPresentationHost
      )
    else { return false }
    return true
  }

  /// Host split pane, or the maximize window. Maximize wraps the workspace
  /// in a chrome container so sheets can sit above it — that container is
  /// not a `CanvasWorkspaceNSView`, and treating only that type as ours
  /// dropped ⌘1–9 / ⇧⌘M while fullscreen.
  static func isCanvasShortcutKeyWindow(
    _ keyWindow: NSWindow,
    hostWindow: NSWindow?,
    maximizeChrome: NSView?
  ) -> Bool {
    if keyWindow === hostWindow { return true }
    if keyWindow.contentView is CanvasWorkspaceNSView { return true }
    if let maximizeChrome, keyWindow.contentView === maximizeChrome { return true }
    return false
  }

  private func render(phase: AppFeature.State.Phase, tint: MosaicRGBA) {
    let theme = MosaicTheme(tint: tint)
    view.layer?.backgroundColor = theme.colors.elevatedBackground.cgColor

    switch phase {
    case .launching:
      showLaunching(theme: theme)
    case .ready:
      showCanvas(theme: theme)
    }
  }

  private func showLaunching(theme: MosaicTheme) {
    if let splitController {
      splitController.view.removeFromSuperview()
      splitController.removeFromParent()
      self.splitController = nil
      canvasController = nil
      sidebarController = nil
    }

    if launchingView == nil {
      let container = NSView(frame: .zero)
      container.translatesAutoresizingMaskIntoConstraints = false

      let icon = NSImageView()
      icon.image = NSImage(
        systemSymbolName: "square.grid.3x3.square",
        accessibilityDescription: "Mosaic"
      )
      icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 36, weight: .regular)
      icon.contentTintColor = theme.colors.accent
      icon.translatesAutoresizingMaskIntoConstraints = false

      let title = NSTextField(labelWithString: "Mosaic")
      title.font = .systemFont(ofSize: 22, weight: .semibold)
      title.textColor = theme.colors.text
      title.alignment = .center

      // TODO: localize once a String Catalog is in place.
      let subtitle = NSTextField(labelWithString: "Preparing your local workspace…")
      subtitle.font = theme.fontRegular
      subtitle.textColor = theme.colors.grayText
      subtitle.alignment = .center

      let stack = NSStackView(views: [icon, title, subtitle])
      stack.orientation = .vertical
      stack.alignment = .centerX
      stack.spacing = theme.spacingM
      stack.translatesAutoresizingMaskIntoConstraints = false
      container.addSubview(stack)

      NSLayoutConstraint.activate([
        stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
        stack.centerYAnchor.constraint(equalTo: container.centerYAnchor),
      ])
      launchingView = container
    }

    guard let launchingView else { return }
    if launchingView.superview !== view {
      view.subviews.forEach { $0.removeFromSuperview() }
      launchingView.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(launchingView)
      NSLayoutConstraint.activate([
        launchingView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
        launchingView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        launchingView.topAnchor.constraint(equalTo: view.topAnchor),
        launchingView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      ])
    }
  }

  private func showCanvas(theme: MosaicTheme) {
    launchingView?.removeFromSuperview()
    launchingView = nil

    if let canvasController {
      canvasController.apply(theme: theme)
      sidebarController?.apply(theme: theme)
      applySplitDivider(theme: theme)
      return
    }

    let sidebar = SidebarViewController(store: store, theme: theme)
    sidebar.liveShellWarning = { [weak self] id in
      guard let self, self.terminalSessions.isRunning(id) else { return nil }
      // TODO: localize once a String Catalog is in place.
      if self.store.canvas.nodes[id: id]?.kind == .agent {
        return "An agent is still running in this tile. Deleting it ends the session."
      }
      return "A terminal is still running in this tile. Deleting it ends the session."
    }
    sidebar.onWillDeleteTile = { [weak self] id in
      guard let self else { return }
      self.terminalSessions.closeSession(for: id)
      self.windowStreams.close(id)
      self.webSessions.close(id)
      self.filesSessions.close(id)
      self.noiseSessions.close(id)
    }
    let canvas = CanvasWorkspaceViewController(
      store: store.scope(state: \.canvas, action: \.canvas),
      theme: theme,
      terminalSessions: terminalSessions,
      windowStreams: windowStreams,
      webSessions: webSessions,
      filesSessions: filesSessions,
      noiseSessions: noiseSessions
    )
    canvas.onStatusMessage = { [weak self] message in
      guard let self else { return }
      self.showStatusToast(message, theme: MosaicTheme(tint: self.store.tint))
    }
    // Clicking anywhere in a region makes it the active workspace — the same
    // effect selecting it in the sidebar has, minus the camera move: the
    // region is already under the cursor. A click on open canvas releases it.
    canvas.onRegionSelected = { [weak self] workspaceID in
      guard let self else { return }
      guard let workspaceID else {
        self.store.send(.workspaceDeselected)
        return
      }
      guard let roomID = self.store.roomID else { return }
      self.store.send(
        .workspaceSelected(roomID: roomID, workspaceID: workspaceID, source: .canvas)
      )
    }
    // Right-clicking the canvas offers the same action the sidebar does; a
    // ⌘-drag marquee arrives here too, carrying the frame it sketched.
    canvas.onCreateWorkspace = { [weak self] frame in
      guard let roomID = self?.store.roomID else { return }
      self?.store.send(.createWorkspaceTapped(roomID: roomID, frame: frame))
    }
    canvas.onRenameWorkspace = { [weak self] workspaceID in
      self?.store.send(.renameWorkspaceTapped(workspaceID: workspaceID))
    }
    canvas.onRenameTile = { [weak self] nodeID in
      self?.store.send(.renameTileTapped(nodeID))
    }
    canvas.onMoveWorkspaceToRoom = { [weak self] workspaceID, roomID in
      self?.store.send(
        .moveWorkspaceToRoom(workspaceID: workspaceID, destinationRoomID: roomID)
      )
    }
    canvas.onMoveTilesToRoom = { [weak self] tileIDs, roomID in
      self?.store.send(.moveTilesToRoom(tileIDs: tileIDs, destinationRoomID: roomID))
    }
    canvas.onWallpaperRequested = { [weak self] workspaceID in
      self?.presentWallpaperSheet(workspaceID: workspaceID)
    }
    canvas.onLockMosaic = { [weak self] visual in
      MosaicLockFlag.isLocked = true
      self?.store.send(.lockMosaic(visual))
    }
    // Maximize re-homes the workspace into its own window and orderOut's this
    // shell; live sheets must move with it or they vanish under the host.
    canvas.onMaximizePresentationChanged = { [weak self] in
      self?.ensureSheetsAreHosted()
    }
    canvas.onFilesConfigurationSubmitted = { [weak self] nodeID, configuration in
      self?.store.send(
        .filesConfigurationSubmitted(nodeID: nodeID, configuration: configuration)
      )
    }
    canvas.onGitFollowContainer = { [weak self] nodeID in
      self?.store.send(.gitFollowContainer(nodeID))
    }
    canvas.onGitMoveIntoWorkspace = { [weak self] nodeID, workspaceID in
      self?.store.send(.gitMoveIntoWorkspace(nodeID: nodeID, workspaceID: workspaceID))
    }
    canvas.onGitBindContainer = { [weak self] nodeID, directoryPath in
      self?.store.send(
        .gitBindContainerSubmitted(nodeID: nodeID, directoryPath: directoryPath)
      )
    }
    canvas.onCloseWorkspace = { [weak self] workspaceID in
      self?.store.send(.closeWorkspaceTapped(workspaceID: workspaceID))
    }
    canvas.onChooseWindow = { [weak self] nodeID in
      self?.store.send(.windowPickerRequested(nodeID))
    }
    canvas.onUnbindWindow = { [weak self] nodeID in
      self?.store.send(.windowStreamUnbound(nodeID))
    }
    canvas.onWebAddressSubmitted = { [weak self] nodeID, address in
      self?.store.send(.webAddressSubmitted(nodeID: nodeID, address: address))
    }
    canvas.onBindSurfaceRequested = { [weak self] kind, point in
      self?.store.send(.bindSurfaceRequested(kind: kind, at: point))
    }
    canvas.onPagesDropped = { [weak self] addresses, point in
      self?.store.send(.pagesDropped(addresses: addresses, at: point))
    }
    canvas.onCreateWorktree = { [weak self] point in
      self?.store.send(.worktreeRequested(at: point))
    }
    canvas.onRoomSettings = { [weak self] in
      guard let self, let roomID = self.store.roomID else { return }
      self.store.send(.roomSettingsTapped(roomID: roomID))
    }
    canvas.onSoundtrackPicker = { [weak self] in
      self?.store.send(.soundtrackPickerTapped)
    }
    canvas.onSoundtrackToggle = { [weak self] in
      guard let self else { return }
      SoundtrackDebugLog.notice(
        "chrome toggle wantsPlayback=\(self.musicSession.wantsPlayback) title=\(self.musicSession.soundtrack?.title ?? "nil")"
      )
      self.musicSession.togglePlayback()
      self.applySoundtrackTransport(self.musicSession.soundtrack)
    }
    canvas.onToggleSidebar = { [weak self] in
      self?.toggleMosaicSidebar(nil)
    }
    sidebar.onToggleSidebarPin = { [weak self] in
      self?.toggleSidebarPin()
    }

    let split = NSSplitViewController()
    // A plain split item, not `sidebarWithViewController`: that one installs the
    // system's translucent sidebar material, which shows through as a grey
    // frame around our own panel. Owning the background is what lets the
    // sidebar float on the canvas colour.
    let sidebarItem = NSSplitViewItem(viewController: sidebar)
    sidebarItem.minimumThickness = 200
    sidebarItem.maximumThickness = 360
    sidebarItem.canCollapse = !isSidebarPinned
    sidebarItem.holdingPriority = .defaultLow
    if isSidebarPinned {
      sidebarItem.isCollapsed = false
    }
    split.addSplitViewItem(sidebarItem)
    split.addSplitViewItem(NSSplitViewItem(viewController: canvas))
    split.splitView.dividerStyle = .thin
    split.splitView.autosaveName = "Mosaic.Sidebar"

    addChild(split)
    split.view.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(split.view)
    NSLayoutConstraint.activate([
      split.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      split.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      split.view.topAnchor.constraint(equalTo: view.topAnchor),
      split.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      view.widthAnchor.constraint(greaterThanOrEqualToConstant: 900),
      view.heightAnchor.constraint(greaterThanOrEqualToConstant: 600),
    ])

    splitController = split
    sidebarController = sidebar
    canvasController = canvas
    applySidebarPinToChrome()
    applySplitDivider(theme: theme)
  }

  /// Presents sheets as child controllers covering the split, so they dim the
  /// whole window rather than sliding out of the title bar.
  private func presentWorkspaceEditorIfNeeded() {
    // Opening a sheet takes the "create controller" branch and never reads
    // the error field. Touch them every pass so Perception re-runs when git
    // fails — otherwise Create stays disabled and the form looks dead.
    _ = store.workspaceEditorError
    _ = store.worktreeSheetError
    _ = store.roomEditorError
    _ = store.prReviewEditorError

    if let target = store.workspaceEditor, workspaceEditor == nil {
      let editor = WorkspaceEditorViewController(
        theme: MosaicTheme(tint: store.tint),
        defaultDirectory: target.defaultDirectory,
        onSubmit: { [weak self] draft in
          self?.store.send(.workspaceEditorSubmitted(draft))
        },
        onCancel: { [weak self] in
          self?.store.send(.workspaceEditorCancelled)
        }
      )
      install(sheet: editor)
      workspaceEditor = editor
    } else if store.workspaceEditor != nil, let editor = workspaceEditor {
      if let message = store.workspaceEditorError {
        editor.presentWorktreeError(message)
        store.send(.workspaceEditorErrorConsumed)
      }
    } else if store.workspaceEditor == nil, let editor = workspaceEditor {
      dismiss(sheet: editor)
      workspaceEditor = nil
    }

    if let rename = store.workspaceRename, workspaceRenameEditor == nil {
      let editor = WorkspaceRenameViewController(
        theme: MosaicTheme(tint: store.tint),
        name: rename.name,
        summary: rename.summary,
        onSubmit: { [weak self] name, summary in
          self?.store.send(.workspaceRenameSubmitted(name: name, summary: summary))
        },
        onCancel: { [weak self] in
          self?.store.send(.workspaceRenameCancelled)
        }
      )
      install(sheet: editor)
      workspaceRenameEditor = editor
    } else if store.workspaceRename == nil, let editor = workspaceRenameEditor {
      dismiss(sheet: editor)
      workspaceRenameEditor = nil
    }

    if let rename = store.tileRename, tileRenameEditor == nil {
      let editor = TileRenameViewController(
        theme: MosaicTheme(tint: store.tint),
        title: rename.title,
        onSubmit: { [weak self] title in
          self?.store.send(.tileRenameSubmitted(title: title))
        },
        onCancel: { [weak self] in
          self?.store.send(.tileRenameCancelled)
        }
      )
      install(sheet: editor)
      tileRenameEditor = editor
    } else if store.tileRename == nil, let editor = tileRenameEditor {
      dismiss(sheet: editor)
      tileRenameEditor = nil
    }

    if let target = store.workspaceDelete, workspaceDeleteConfirm == nil {
      let confirm = WorkspaceDeleteViewController(
        theme: MosaicTheme(tint: store.tint),
        workspaceName: target.name,
        tileCount: target.tileCount,
        onConfirm: { [weak self] deleteTiles in
          guard let self else { return }
          if deleteTiles,
            let region = self.store.canvas.workspaces.first(where: {
              $0.id == target.workspaceID
            })
          {
            // Shells and captures die with their tiles — done here because the
            // session stores live at this level, above the canvas.
            let doomed = Set(
              self.store.canvas.nodes
                .filter { region.contains($0.frame) }
                .map(\.id)
            )
            self.terminalSessions.closeSessions(for: doomed)
            self.windowStreams.closeSessions(for: doomed)
            self.webSessions.closeSessions(for: doomed)
            self.filesSessions.closeSessions(for: doomed)
            self.noiseSessions.closeSessions(for: doomed)
          }
          self.store.send(.workspaceDeleteConfirmed(deleteTiles: deleteTiles))
        },
        onCancel: { [weak self] in
          self?.store.send(.workspaceDeleteCancelled)
        }
      )
      install(sheet: confirm)
      workspaceDeleteConfirm = confirm
    } else if store.workspaceDelete == nil, let confirm = workspaceDeleteConfirm {
      dismiss(sheet: confirm)
      workspaceDeleteConfirm = nil
    }

    if let target = store.windowPicker, windowPicker == nil {
      let picker = WindowPickerViewController(
        theme: MosaicTheme(tint: store.tint),
        windowStreams: windowStreams,
        currentBinding: target.binding,
        onPicked: { [weak self] source in
          guard let self else { return }
          if let nodeID = target.nodeID {
            self.windowStreams.bind(nodeID, to: source)
            self.store.send(
              .windowPickerSubmitted(nodeID: nodeID, binding: source.binding)
            )
            return
          }
          let id = CanvasNodeID()
          self.store.send(
            .createBoundSurface(
              id: id,
              surface: .window(source.binding),
              at: target.placement,
              workspaceID: nil,
              title: ""
            )
          )
          if self.store.canvas.nodes[id: id] != nil {
            self.windowStreams.bind(id, to: source)
          }
        },
        onCancel: { [weak self] in
          self?.store.send(.windowPickerCancelled)
        }
      )
      install(sheet: picker)
      windowPicker = picker
    } else if store.windowPicker == nil, let picker = windowPicker {
      dismiss(sheet: picker)
      windowPicker = nil
    }

    if let target = store.webAddressSheet, webAddressSheet == nil {
      let sheet = WebAddressSheetViewController(
        theme: MosaicTheme(tint: store.tint),
        address: target.address,
        onSubmit: { [weak self] address in
          guard let self else { return }
          if let nodeID = target.nodeID {
            self.store.send(.webAddressSubmitted(nodeID: nodeID, address: address))
            self.store.send(.webAddressSheetCancelled)
            return
          }
          let id = CanvasNodeID()
          self.store.send(
            .createBoundSurface(
              id: id,
              surface: .web(address),
              at: target.placement,
              workspaceID: nil,
              title: ""
            )
          )
        },
        onCancel: { [weak self] in
          self?.store.send(.webAddressSheetCancelled)
        }
      )
      install(sheet: sheet)
      webAddressSheet = sheet
    } else if store.webAddressSheet == nil, let sheet = webAddressSheet {
      dismiss(sheet: sheet)
      webAddressSheet = nil
    }

    if let target = store.worktreeSheet, worktreeSheet == nil {
      let sheet = WorktreeSheetViewController(
        theme: MosaicTheme(tint: store.tint),
        defaultDirectory: target.defaultDirectory,
        onSubmit: { [weak self] draft in
          self?.store.send(.worktreeSheetSubmitted(draft))
        },
        onCancel: { [weak self] in
          self?.store.send(.worktreeSheetCancelled)
        }
      )
      install(sheet: sheet)
      worktreeSheet = sheet
    } else if store.worktreeSheet != nil, let sheet = worktreeSheet {
      if let message = store.worktreeSheetError {
        sheet.presentWorktreeError(message)
        store.send(.worktreeErrorConsumed)
      }
    } else if store.worktreeSheet == nil, let sheet = worktreeSheet {
      dismiss(sheet: sheet)
      worktreeSheet = nil
    }

    if store.isSoundtrackPickerPresented, soundtrackPicker == nil {
      let picker = SoundtrackPickerViewController(
        theme: MosaicTheme(tint: store.tint),
        soundtrack: store.soundtrack,
        catalog: .live,
        onBind: { [weak self] soundtrack in
          guard let self else { return }
          let alreadyBound = soundtrack == self.musicSession.soundtrack
          SoundtrackDebugLog.notice(
            "picker bind alreadyBound=\(alreadyBound) id=\(soundtrack?.id ?? "nil") title=\(soundtrack?.displayName ?? "nil")"
          )
          self.store.send(.soundtrackSet(soundtrack))
          if alreadyBound, soundtrack != nil {
            self.musicSession.replay()
            self.applySoundtrackTransport(soundtrack)
          }
        },
        onDismiss: { [weak self] in
          self?.store.send(.soundtrackPickerDismissed)
        }
      )
      install(sheet: picker)
      soundtrackPicker = picker
    } else if !store.isSoundtrackPickerPresented, let picker = soundtrackPicker {
      dismiss(sheet: picker)
      soundtrackPicker = nil
    }

    if let target = store.roomSettings, roomSettingsEditor == nil {
      let editor = RoomSettingsViewController(
        theme: MosaicTheme(tint: store.tint),
        name: target.name,
        directoryPath: target.directoryPath,
        onSubmit: { [weak self] name, directoryPath in
          self?.store.send(
            .roomSettingsSubmitted(
              name: name,
              directoryPath: directoryPath
            )
          )
        },
        onCancel: { [weak self] in
          self?.store.send(.roomSettingsCancelled)
        }
      )
      install(sheet: editor)
      roomSettingsEditor = editor
    } else if store.roomSettings == nil, let editor = roomSettingsEditor {
      dismiss(sheet: editor)
      roomSettingsEditor = nil
    }

    if let target = store.roomClose, roomCloseConfirm == nil {
      let confirm = RoomCloseViewController(
        theme: MosaicTheme(tint: store.tint),
        roomName: target.name,
        workspaceCount: target.workspaceCount,
        tileCount: target.tileCount,
        onConfirm: { [weak self] in
          guard let self else { return }
          // Shells and pages for the room on screen die with it.
          Task { @MainActor in
            let noise = (try? await RoomStore.tileIDs(kind: .noise, roomID: target.roomID)) ?? []
            self.noiseSessions.closeSessions(for: Set(noise))
            if self.store.roomID == target.roomID {
              self.terminalSessions.closeAll()
              self.webSessions.closeAll()
              self.filesSessions.closeAll()
            }
            self.store.send(.roomCloseConfirmed)
          }
        },
        onCancel: { [weak self] in
          self?.store.send(.roomCloseCancelled)
        }
      )
      install(sheet: confirm)
      roomCloseConfirm = confirm
    } else if store.roomClose == nil, let confirm = roomCloseConfirm {
      dismiss(sheet: confirm)
      roomCloseConfirm = nil
    }

    if store.isRoomEditorPresented, roomEditor == nil {
      let editor = RoomEditorViewController(
        theme: MosaicTheme(tint: store.tint),
        defaultDirectory: store.roomDirectory ?? store.activeWorkspaceDirectory,
        onSubmit: { [weak self] draft in
          self?.store.send(.roomEditorSubmitted(draft))
        },
        onCancel: { [weak self] in
          self?.store.send(.roomEditorCancelled)
        }
      )
      install(sheet: editor)
      roomEditor = editor
    } else if store.isRoomEditorPresented, let editor = roomEditor {
      if let message = store.roomEditorError {
        editor.presentWorktreeError(message)
        store.send(.roomEditorErrorConsumed)
      }
    } else if !store.isRoomEditorPresented, let editor = roomEditor {
      dismiss(sheet: editor)
      roomEditor = nil
    }

    if let target = store.newItemSheet, newItemSheet == nil {
      let sheet = NewItemSheetViewController(
        theme: MosaicTheme(tint: store.tint),
        sections: CanvasWorkspaceViewController.newItemSheetSections(
          isPresentingMaximize: store.canvas.isPresentingMaximize
        ),
        onSelect: { [weak self] id in
          guard let self else { return }
          let placement = target.placement
          self.store.send(.newItemSheetCancelled)
          self.canvasController?.handleCreateMenuSelection(id, at: placement)
        },
        onCancel: { [weak self] in
          self?.store.send(.newItemSheetCancelled)
        }
      )
      install(sheet: sheet)
      newItemSheet = sheet
    } else if store.newItemSheet == nil, let sheet = newItemSheet {
      dismiss(sheet: sheet)
      newItemSheet = nil
    }

    if store.isPRReviewEditorPresented, prReviewEditor == nil {
      let editor = PRReviewEditorViewController(
        theme: MosaicTheme(tint: store.tint),
        defaultDirectory: store.activeWorkspaceDirectory ?? store.roomDirectory,
        onSubmit: { [weak self] draft in
          self?.store.send(.prReviewSubmitted(draft))
        },
        onCancel: { [weak self] in
          self?.store.send(.prReviewCancelled)
        }
      )
      install(sheet: editor)
      prReviewEditor = editor
    } else if store.isPRReviewEditorPresented, let editor = prReviewEditor {
      if let message = store.prReviewEditorError {
        editor.presentError(message)
        store.send(.prReviewErrorConsumed)
      }
    } else if !store.isPRReviewEditorPresented, let editor = prReviewEditor {
      dismiss(sheet: editor)
      prReviewEditor = nil
    }

    ensureSheetsAreHosted()
  }

  /// Brief status without an action (copy succeeded, etc.).
  private func showStatusToast(_ message: String, theme: MosaicTheme) {
    statusToastDismissWork?.cancel()
    if let existing = statusToastView {
      existing.message = message
      existing.apply(theme: theme)
    } else {
      let card = MosaicToastView(message: message)
      card.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(card)
      NSLayoutConstraint.activate([
        card.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        card.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -20),
      ])
      card.apply(theme: theme)
      statusToastView = card
    }
    // Lift above the undo card if both are up.
    if let status = statusToastView {
      view.addSubview(status, positioned: .above, relativeTo: undoToastView)
    }
    let work = DispatchWorkItem { [weak self] in
      self?.statusToastView?.removeFromSuperview()
      self?.statusToastView = nil
      self?.statusToastDismissWork = nil
    }
    statusToastDismissWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
  }

  /// Shows or hides the undo card to match the store. Every *new* toast —
  /// message or revision — restarts the dismissal timer, so a second deletion
  /// keeps the card up for a full round.
  private func renderUndoToast(_ toast: UndoToast?, theme: MosaicTheme) {
    guard let toast else {
      renderedUndoToast = nil
      undoToastDismissWork?.cancel()
      undoToastDismissWork = nil
      undoToastView?.removeFromSuperview()
      undoToastView = nil
      return
    }

    let card: MosaicToastView
    if let existing = undoToastView {
      card = existing
      existing.message = toast.message
    } else {
      // TODO: localize once a String Catalog is in place.
      card = MosaicToastView(message: toast.message, actionTitle: "Undo")
      card.onAction = { [weak self] in
        self?.performCanvasUndoRedo(.undoRequested)
      }
      card.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(card)
      NSLayoutConstraint.activate([
        card.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        card.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -20),
      ])
      undoToastView = card
    }
    card.apply(theme: theme)

    guard toast != renderedUndoToast else { return }
    renderedUndoToast = toast
    undoToastDismissWork?.cancel()
    let work = DispatchWorkItem { [weak self] in
      self?.store.send(.undoToastDismissed)
    }
    undoToastDismissWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.undoToastDuration, execute: work)
  }

  /// The visible surface for modals: the maximize chrome while fullscreen,
  /// otherwise this controller's view. The host shell is orderOut'd during
  /// maximize, so sheets pinned there never appear.
  private func hostViewForSheets() -> NSView {
    canvasController?.sheetPresentationHost ?? view
  }

  private func install(sheet: MosaicSheetViewController) {
    addChild(sheet)
    pin(sheet: sheet, to: hostViewForSheets())
    sheet.viewDidAppear()
  }

  private func pin(sheet: MosaicSheetViewController, to host: NSView) {
    sheet.view.translatesAutoresizingMaskIntoConstraints = false
    sheet.view.removeFromSuperview()
    host.addSubview(sheet.view)
    NSLayoutConstraint.activate([
      sheet.view.leadingAnchor.constraint(equalTo: host.leadingAnchor),
      sheet.view.trailingAnchor.constraint(equalTo: host.trailingAnchor),
      sheet.view.topAnchor.constraint(equalTo: host.topAnchor),
      sheet.view.bottomAnchor.constraint(equalTo: host.bottomAnchor),
    ])
    host.window?.makeFirstResponder(sheet)
  }

  /// Reattaches any live sheet after the maximize window appears or goes away.
  private func ensureSheetsAreHosted() {
    let host = hostViewForSheets()
    let sheets: [MosaicSheetViewController?] = [
      workspaceEditor,
      workspaceRenameEditor,
      tileRenameEditor,
      workspaceDeleteConfirm,
      windowPicker,
      webAddressSheet,
      worktreeSheet,
      soundtrackPicker,
      roomSettingsEditor,
      roomCloseConfirm,
      roomEditor,
      prReviewEditor,
      wallpaperSheet,
      newItemSheet,
    ]
    for sheet in sheets.compactMap({ $0 }) where sheet.view.superview !== host {
      pin(sheet: sheet, to: host)
    }
  }

  private func dismiss(sheet: MosaicSheetViewController) {
    sheet.view.removeFromSuperview()
    sheet.removeFromParent()
  }

  /// Edit ▸ Undo, reached through the responder chain. A text view being
  /// edited owns ⌘Z for its own typing — its undo manager runs first and the
  /// canvas history is not touched while a caret is active.
  @objc public func undo(_ sender: Any?) {
    if let text = view.window?.firstResponder as? NSTextView {
      text.undoManager?.undo()
      return
    }
    performCanvasUndoRedo(.undoRequested)
  }

  @objc public func redo(_ sender: Any?) {
    if let text = view.window?.firstResponder as? NSTextView {
      text.undoManager?.redo()
      return
    }
    performCanvasUndoRedo(.redoRequested)
  }

  func performCanvasUndoRedo(_ action: AppFeature.Action) {
    let before = Array(store.canvas.nodes)
    store.send(action)
    CanvasUndoSessionClose.closeRemoved(
      before: before,
      after: store.canvas.nodes,
      windowStreams: windowStreams,
      webSessions: webSessions
    )
  }

  /// Collapses or reveals the sidebar column. Not `toggleSidebar(_:)` — that
  /// only acts on an `NSSplitViewItem` with sidebar *behavior*, and ours is a
  /// plain item on purpose (the system sidebar material showed through as a
  /// grey frame around the floating panel). Reached from the View menu via
  /// the responder chain. No-ops while pinned.
  @objc public func toggleMosaicSidebar(_ sender: Any?) {
    guard !isSidebarPinned else { return }
    guard let item = splitController?.splitViewItems.first else { return }
    item.animator().isCollapsed = !item.isCollapsed
  }

  public func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
    switch menuItem.action {
    case #selector(toggleMosaicSidebar(_:)):
      // TODO: localize once a String Catalog is in place.
      menuItem.title = isSidebarPinned ? "Sidebar Pinned" : "Toggle Sidebar"
      return !isSidebarPinned
    case #selector(mosaicZoomIn(_:)), #selector(mosaicZoomOut(_:)),
      #selector(mosaicMoveToOpenSpace(_:)), #selector(mosaicFit(_:)):
      return !store.canvas.isPresentingMaximize
    case #selector(mosaicToggleMaximize(_:)):
      return true
    case #selector(mosaicNew(_:)):
      return store.phase == .ready
        && store.roomID != nil
        && !store.isAppLocked
        && !store.isModalSheetPresented
        && wallpaperSheet == nil
    default:
      return true
    }
  }

  /// Pin / unpin the sidebar for this session. Pinned: column stays open and
  /// cannot collapse via button, gesture, or menu.
  @objc public func toggleSidebarPin(_ sender: Any? = nil) {
    isSidebarPinned.toggle()
    applySidebarPinToSplit()
    applySidebarPinToChrome()
  }

  @objc public func mosaicZoomIn(_ sender: Any?) {
    performKeyboardZoom(factor: CanvasFeature.keyboardZoomFactor)
  }

  @objc public func mosaicZoomOut(_ sender: Any?) {
    performKeyboardZoom(factor: 1 / CanvasFeature.keyboardZoomFactor)
  }

  @objc public func mosaicToggleMaximize(_ sender: Any?) {
    toggleMaximizeFromKeyboard()
  }

  @objc public func mosaicOpenPRReview(_ sender: Any?) {
    store.send(.prReviewTapped)
  }

  @objc public func mosaicNew(_ sender: Any?) {
    guard canvasKeyboardShortcutsAreAvailable() else { return }
    openNewItemSheet()
  }

  private func openNewItemSheet() {
    guard store.phase == .ready, store.roomID != nil, !store.isAppLocked else { return }
    let point = canvasController?.cameraViewport?.center ?? store.canvas.viewport.center
    store.send(.newItemTapped(at: point))
  }

  @objc public func mosaicMoveToOpenSpace(_ sender: Any?) {
    performMoveToOpenSpaceFromKeyboard()
  }

  @objc public func mosaicFit(_ sender: Any?) {
    performFitFromKeyboard()
  }

  @objc public func mosaicSoundtrack(_ sender: Any?) {
    openSoundtrackPickerFromKeyboard()
  }

  private func openSoundtrackPickerFromKeyboard() {
    guard !store.isSoundtrackPickerPresented else { return }
    store.send(.soundtrackPickerTapped)
  }

  @objc public func mosaicWallpaper(_ sender: Any?) {
    if let workspaceID = store.activeWorkspaceID {
      presentWallpaperSheet(workspaceID: workspaceID)
    } else {
      NSSound.beep()
    }
  }

  private func presentWallpaperSheet(workspaceID: UUID) {
    guard wallpaperSheet == nil else { return }
    let current =
      store.canvas.workspaces.first(where: { $0.id == workspaceID })?.wallpaper ?? .none
    let sheet = WallpaperSheetViewController(
      theme: MosaicTheme(tint: store.tint),
      current: current,
      onSubmit: { [weak self] wallpaper in
        guard let self else { return }
        self.store.send(.canvas(.regionWallpaperChanged(id: workspaceID, wallpaper: wallpaper)))
        if let open = self.wallpaperSheet {
          self.dismiss(sheet: open)
        }
        self.wallpaperSheet = nil
      },
      onCancel: { [weak self] in
        guard let self, let open = self.wallpaperSheet else { return }
        self.dismiss(sheet: open)
        self.wallpaperSheet = nil
      }
    )
    install(sheet: sheet)
    wallpaperSheet = sheet
  }

  @objc public func mosaicLock(_ sender: Any?) {
    MosaicLockFlag.isLocked = true
    store.send(.lockMosaic())
  }

  public func pauseRoomMusic() {
    musicSession.pause()
  }

  private func applySoundtrackPoster(_ soundtrack: RoomSoundtrack?) {
    posterLoader.apply(soundtrack) { [weak self] image in
      self?.canvasController?.soundtrackPoster = image
    }
  }

  private func applySoundtrackTransport(_ soundtrack: RoomSoundtrack?) {
    posterLoader.applyThumb(soundtrack) { [weak self] image in
      guard let self else { return }
      guard self.store.soundtrack == soundtrack else { return }
      self.canvasController?.applySoundtrackTransport(
        soundtrack: soundtrack,
        artwork: image,
        isPlaying: self.musicSession.isPlaying
      )
    }
  }

  private func syncLockOverlay() {
    if store.isAppLocked {
      presentLockOverlay()
    } else {
      dismissLockOverlay()
    }
  }

  private func presentLockOverlay() {
    MosaicLockFlag.isLocked = true
    lockOverlays.removeAll { $0.superview == nil }
    let theme = MosaicTheme(tint: store.tint)
    var hosts = NSApp.windows.compactMap { window -> NSView? in
      guard window.isVisible, let content = window.contentView else { return nil }
      return content
    }
    if !hosts.contains(where: { $0 === view }) {
      hosts.insert(view, at: 0)
    }
    if hosts.isEmpty {
      hosts = [view]
    }
    let covered = Set(lockOverlays.compactMap { $0.superview.map { ObjectIdentifier($0) } })
    for host in hosts where !covered.contains(ObjectIdentifier(host)) {
      let overlay = MosaicLockOverlay(frame: host.bounds, theme: theme, visual: store.lockVisual)
      overlay.translatesAutoresizingMaskIntoConstraints = false
      overlay.onUnlock = { [weak self] in self?.store.send(.unlockMosaic) }
      host.addSubview(overlay)
      NSLayoutConstraint.activate([
        overlay.leadingAnchor.constraint(equalTo: host.leadingAnchor),
        overlay.trailingAnchor.constraint(equalTo: host.trailingAnchor),
        overlay.topAnchor.constraint(equalTo: host.topAnchor),
        overlay.bottomAnchor.constraint(equalTo: host.bottomAnchor),
      ])
      lockOverlays.append(overlay)
    }
    for overlay in lockOverlays {
      overlay.superview?.addSubview(overlay)
    }
    if let overlay = lockOverlays.first {
      overlay.window?.makeFirstResponder(overlay)
    }
  }

  private func dismissLockOverlay() {
    guard !lockOverlays.isEmpty else { return }
    for overlay in lockOverlays {
      overlay.removeFromSuperview()
    }
    lockOverlays = []
    MosaicLockFlag.isLocked = false
  }

  private func applySidebarPinToSplit() {
    guard let item = splitController?.splitViewItems.first else { return }
    if isSidebarPinned {
      item.animator().isCollapsed = false
      item.canCollapse = false
    } else {
      item.canCollapse = true
    }
  }

  private func applySidebarPinToChrome() {
    sidebarController?.isSidebarPinned = isSidebarPinned
    canvasController?.isSidebarPinned = isSidebarPinned
  }

  private func restoreNoiseSessions() {
    Task { @MainActor in
      let ids = (try? await RoomStore.tileIDs(kind: .noise)) ?? []
      noiseSessions.restore(ids)
    }
  }

  private func applySplitDivider(theme: MosaicTheme) {
    guard let splitController else { return }
    splitController.splitView.wantsLayer = true
    splitController.view.withEffectiveAppearance {
      // Same colour as the canvas, so the divider reads as a seam rather than a
      // grey band and the sidebar panel floats on it.
      splitController.splitView.layer?.backgroundColor = theme.colors.canvasBackground.cgColor
      splitController.view.layer?.backgroundColor = theme.colors.canvasBackground.cgColor
    }
  }
}
