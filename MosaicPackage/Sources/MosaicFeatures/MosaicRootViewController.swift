import AppKit
import os
import ComposableArchitecture
import Dependencies
import IdentifiedCollections
import MosaicCanvas
import MosaicComponents
import MosaicCore
import MosaicMCP
import MosaicPersistence
import UniformTypeIdentifiers

@MainActor
public final class MosaicRootViewController: NSViewController {
  public var onSendFeedback: (() -> Void)?
  private let store: StoreOf<AppFeature>
  private var splitController: NSSplitViewController?
  private var inspectorSplitController: InspectorSplitViewController?
  private var toolbarVisibilityObservation: NSKeyValueObservation?
  let canvasControlsPopover = CanvasControlsPopover()
  let soundtrackPopover = SoundtrackPopover()
  private var canvasPopoverRoomID: UUID?
  private var sidebarController: SidebarViewController?
  private var canvasController: CanvasWorkspaceViewController?
  private var workspaceEditor: WorkspaceEditorViewController?
  private var workspaceRenameEditor: WorkspaceRenameViewController?
  private var tileRenameEditor: TileRenameViewController?
  private var workspaceDeleteConfirm: WorkspaceDeleteViewController?
  private var roomEditor: RoomEditorViewController?
  private var roomSettingsEditor: RoomSettingsViewController?
  private var soundtrackPicker: SoundtrackPickerViewController?
  private var windowPicker: WindowPickerViewController?
  private var webAddressSheet: WebAddressSheetViewController?
  private var taskStartSheet: TaskStartViewController?
  /// Continue in Task is creating a Task for this tile through the Start
  /// Task actions; the form must not appear meanwhile.
  private var continuingTaskOwner: CanvasNodeID?
  private var taskChromeOrigin: (inspector: Bool, sidebarOverlay: Bool)?
  private var worktreeSheet: WorktreeSheetViewController?
  private var roomCloseConfirm: RoomCloseViewController?
  private var newItemSheet: NewItemSheetViewController?
  private var agentIdentityPicker: AgentIdentityPickerViewController?
  private var jumpPalette: JumpPaletteViewController?
  private var jumpPaletteElsewhere: [RoomStore.TileJumpRecord] = []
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
  /// Arrival notice for a newly generated explanation page — offers one-click jump without stealing focus.
  private var explanationToastView: MosaicToastView?
  private var explanationToastDismissWork: DispatchWorkItem?
  private var renderedContextNotice: WorkspaceContextNotice?
  /// Owned here, above the canvas controller, which gets rebuilt on phase
  /// changes and (later) Room switches. Terminal sessions must outlive that.
  private let terminalSessions = TerminalSessionStore()
  /// Windows of terminal tiles shown outside the canvas. Above the canvas
  /// controller for the same reason as the session store: it outlives rooms.
  private lazy var popOutWindows: TerminalPopOutWindows = {
    let windows = TerminalPopOutWindows(sessions: terminalSessions)
    windows.onClosed = { [weak self] id in
      self?.store.send(.tilePopInRequested(id))
    }
    windows.onAlwaysOnTopChanged = { [weak self] id, onTop in
      self?.store.send(.tilePopOutAlwaysOnTopChanged(id, onTop))
    }
    return windows
  }()
  /// Last known title of each popped-out tile, for a window whose tile is in
  /// a room that is not loaded.
  private var popOutTitles: [CanvasNodeID: String] = [:]
  /// Where a tile was on screen when it was popped out from the UI.
  private var popOutOrigins: [CanvasNodeID: NSRect] = [:]
  /// Pop-outs the user asked for: their new window takes the keyboard.
  private var popOutActivations: Set<CanvasNodeID> = []
  /// Window captures, owned here for the same reason: a canvas rebuild must not
  /// drop a tile's binding, and the store is what re-opens the stream.
  private let windowStreams = WindowStreamSessionStore()
  /// Web pages, owned here so a canvas rebuild does not drop scroll position,
  /// form text, or a half-finished login.
  private let webSessions = WebSessionStore()
  private let taskReviewRouter = TaskReviewRouter()
  private let explanationPages = ExplanationPageServer()
  private var pendingTaskReviewOpens: [UUID: (url: PlannotatorReviewURL, task: Task<CanvasNodeID, Error>)] = [:]
  private lazy var piTasks = PiTaskRuntime(
    terminals: terminalSessions,
    supportDirectory: URL(fileURLWithPath: MosaicSupport.path(of: ""))
  )
  private lazy var codexTasks = CodexTaskRuntime(
    terminals: terminalSessions,
    supportDirectory: URL(fileURLWithPath: MosaicSupport.path(of: ""))
  )
  private lazy var kiroTasks = KiroTaskRuntime(
    terminals: terminalSessions,
    supportDirectory: URL(fileURLWithPath: MosaicSupport.path(of: ""))
  )
  private lazy var genericTasks = GenericTaskRuntime(
    terminals: terminalSessions,
    supportDirectory: URL(fileURLWithPath: MosaicSupport.path(of: ""))
  )
  private lazy var claudeTasks = ClaudeTaskRuntime(
    terminals: terminalSessions,
    supportDirectory: URL(fileURLWithPath: MosaicSupport.path(of: ""))
  )
  private lazy var grokTasks = GrokTaskRuntime(
    terminals: terminalSessions,
    supportDirectory: URL(fileURLWithPath: MosaicSupport.path(of: ""))
  )
  private lazy var primeReviews: PrimeTaskReviewCoordinator = {
    let coordinator = PrimeTaskReviewCoordinator(
      router: taskReviewRouter,
      resultDirectory: URL(fileURLWithPath: MosaicSupport.path(of: "PrimeReviews")),
      host: { [weak self] id, capability, url in
        guard let self else { throw TaskReviewRouter.RouteError.unavailable }
        return try await self.openTaskReview(id: id, capability: capability, url: url)
      },
      delivery: PrimeAgentSendDelivery(
        runner: SystemPrimeAgentSendRunner(),
        ledger: PrimeDeliveryLedger(
          url: URL(fileURLWithPath: MosaicSupport.path(of: "PrimeReviews/delivered.json"))))
    )
    coordinator.onReceipt = { [weak self] receipt in
      self?.store.send(.taskPrimeReviewReceipt(taskID: receipt.taskID, summary: receipt.summary))
    }
    return coordinator
  }()
  /// Files-tile expansion state, owned here for the same reason.
  private let filesSessions = FilesSessionStore()
  /// White noise outlives the canvas: it keeps playing in another room or
  /// off-screen, and only pauses for Mosaic lock or a deleted tile.
  private let noiseSessions = NoiseSessionStore()
  private let musicSession = RoomMusicSession(player: MusicAppPlayback())
  private let posterLoader = SoundtrackPosterLoader()
  private var transportArtwork: NSImage?
  private var transportArtworkURL: URL?
  /// The in-process MCP surface; agents connect through the stdio shim.
  private var agentServer: MosaicAgentServer?
  /// ⌘1–⌘9 camera shortcuts. A monitor rather than `performKeyEquivalent`,
  /// because the fullscreen presentation lives in its own key window and the
  /// chord must keep working there.
  private var shortcutKeyMonitor: Any?
  private var isSidebarPinned = false
  private var isSidebarOverlayExpanded = false
  private var overlayDismissMonitor: Any?
  private var tileDeleteSheet: TileDeleteViewController?
  private var lastFlashedRoomID: UUID?
  private var lockOverlays: [MosaicLockOverlay] = []
  private var attentionObserver: UUID?
  private var lastFocusedForAttention: CanvasNodeID?
  private var waitingElsewhere: [RoomStore.TileJumpRecord] = []
  private let focusSwitchHUD = FocusSwitchHUD(frame: .zero)
  private var focusSwitchHoldWork: DispatchWorkItem?
  private var focusSwitchPending = false
  private var overviewPeeking = false
  private var overviewPeekBegan: TimeInterval = 0

  /// How long the undo card stays up before dismissing itself.
  static let undoToastDuration: TimeInterval = 6

  public convenience init() {
    self.init(
      store: Store(initialState: AppFeature.State()) {
        AppFeature()
      }
    )
  }

  /// The dependencies in effect when this controller was made. Observation
  /// callbacks and AppKit actions run outside any dependency scope, so app
  /// settings reads and writes go through this (a test's database, not the
  /// default one).
  private let settingsDependencies = withEscapedDependencies { $0 }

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
      if self.store.canvas.taskImmersion != nil, self.taskChromeOrigin == nil {
        self.taskChromeOrigin = (
          inspector: self.inspectorSplitController?.isInspectorPresented == true,
          sidebarOverlay: self.isSidebarOverlayExpanded
        )
      }
      self.render(phase: self.store.phase, tint: self.store.tint)
      // Which region draws the "selected" title band — app-level context the
      // canvas does not track on its own.
      self.canvasController?.activeWorkspaceID = self.store.activeWorkspaceID
      self.applyWorkspaceHubPresentation()
      self.refreshTaskChrome()
      self.refreshInspector()
      self.refreshToolbarContents()
      self.presentPendingContextNoticesIfNeeded()
      if let failure = self.store.workspaceRoomMoveFailure {
        let message = failure == .noAvailableSpace
          ? "Workspace was not moved. Could not find a safe position in the destination room."
          : "Workspace was not moved because its canvas geometry is invalid."
        self.showStatusToast(message, theme: MosaicTheme(tint: self.store.tint))
        self.store.send(.workspaceRoomMoveFailureConsumed(failure))
      }
      if let request = self.store.workspaceCameraRequest,
        self.canvasController?.consumeWorkspaceCameraRequest(request) == true
      {
        self.store.send(.workspaceCameraRequestConsumed(revision: request.revision))
      }
      self.canvasController?.roomName = self.store.roomName
      self.canvasController?.isLobby = self.store.isLobby
      self.canvasController?.roomTint = self.store.outline.first { $0.id == self.store.roomID }?.tint?
        .rgba
      if self.lastFlashedRoomID != self.store.roomID {
        self.lastFlashedRoomID = self.store.roomID
        if !self.isSidebarPinned, !self.isSidebarOverlayExpanded {
          self.canvasController?.flashRoomPill()
        }
      }
      self.canvasController?.moveDestinations = self.store.outline.compactMap { room in
        guard room.id != self.store.roomID else { return nil }
        return (room.id, room.name)
      }
      self.canvasController?.lobbyRecentRooms = LobbyQuickStartAssembly.recentRooms(
        from: self.store.outline
      )
      self.presentWorkspaceEditorIfNeeded()
      self.presentJumpPaletteIfNeeded()
      self.renderUndoToast(self.store.undoToast, theme: MosaicTheme(tint: self.store.tint))
      self.noiseSessions.setLocked(self.store.isAppLocked)
      self.noiseSessions.observe(Array(self.store.canvas.nodes))
      self.musicSession.setLocked(self.store.isAppLocked)
      self.musicSession.observe(self.store.soundtrack)
      self.applySoundtrackPoster(self.store.soundtrack)
      self.applySoundtrackTransport(self.store.soundtrack)
      self.syncAttentionFocus()
      self.refreshAttentionPill()
      self.syncPopOutWindows()
      self.canvasController?.applyPathFocus(self.store.pathFocus)
      if self.store.isModalSheetPresented || self.store.isAppLocked {
        self.dismissFocusSwitch(commit: false)
      }
      if self.store.isAppLocked, self.store.isJumpPalettePresented {
        self.store.send(.jumpPalette(.dismissed))
      }
      if self.store.isModalSheetPresented,
        !self.store.isJumpPalettePresented,
        self.store.overview != nil
      {
        self.store.send(.overview(.exitRestore))
      }
      self.refreshFocusSwitchHUD()
      self.syncLockOverlay()
    }

    attentionObserver = terminalSessions.attention.observeAll { [weak self] in
      self?.refreshAttentionPill()
      self?.refreshInspector()
    }
    terminalSessions.attention.onBecameWaiting = { _ in NSSound.beep() }
    terminalSessions.boundAgentSessionIDs = { [weak self] in
      guard let self else { return [] }
      return Set(self.store.canvas.nodes.compactMap(\.agentConfiguration?.sessionID))
    }
    terminalSessions.needsPrimeSession = { [weak self] id in
      guard let configuration = self?.store.canvas.nodes[id: id]?.agentConfiguration else { return false }
      return configuration.tool == .prime && configuration.sessionFile == nil
    }
    terminalSessions.isTaskSession = { [weak self] id in
      self?.store.tasks.contains(where: { $0.sessionTileID == id }) ?? false
    }
    terminalSessions.onHostedAgent = { [weak self] id, configuration in
      self?.store.send(.canvas(.bindHostedAgent(id, configuration)))
    }
    // A Codex Task owner that exits takes its blocking review with it: the
    // Plannotator page is dead, so mark it ended. The binding stays.
    terminalSessions.onProcessEnded = { [weak self] id in
      guard let self, let task = self.store.tasks.first(where: { $0.sessionTileID == id }) else { return }
      for tool in [AgentTool.codex, .grok, .claude, .kiro, .generic] {
        for tileID in self.taskReviewRouter.abandonOpenReviews(taskID: task.id, tool: tool) {
          self.webSessions.markReviewUnavailable(tileID)
        }
      }
      self.grokTasks.release(taskID: task.id)
    }

    store.send(.viewAppeared)
    if MosaicLockFlag.isLocked {
      store.send(.lockMosaic())
    }
    restoreNoiseSessions()

    // Local, not view-based: chords must work from whichever of our windows
    // is key, including the maximize window (which is not the split pane).
    shortcutKeyMonitor = NSEvent.addLocalMonitorForEvents(
      matching: [.keyDown, .keyUp, .flagsChanged]
    ) { [weak self] event in
      guard let self else { return event }
      if self.handleJumpPaletteEvent(event) { return nil }
      if self.handleOverviewEvent(event) { return nil }
      if self.handleFocusSwitchEvent(event) { return nil }
      guard event.type == .keyDown else { return event }
      if self.handleWorkspaceShortcut(event) { return nil }
      if self.handleWorkspaceFoldShortcut(event) { return nil }
      if self.handleCameraShortcut(event) { return nil }
      if self.handleCanvasKeyboardChrome(event) { return nil }
      return event
    }

    installFocusSwitchHUD()

    // Only the real app serves agents; previews and tests have no business
    // opening sockets.
    @Dependency(\.context) var context
    if context == .live {
      let agentServer = MosaicAgentServer(
        store: store,
        terminalRuntime: .live(terminalSessions),
        windowRuntime: .live(windowStreams),
        noiseSessions: noiseSessions,
        catalog: .live,
        attention: terminalSessions.attention
      )
      agentServer.performCanvasUndoRedo = { [weak self] action in
        self?.performCanvasUndoRedo(action)
      }
      agentServer.closeRoomSessions = { [weak self] roomID in
        await self?.closeSessions(forRoom: roomID)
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
      agentServer.startPiTask = { [weak self] sourceID, title, goal, directory in
        guard let self else { throw TaskReviewRouter.RouteError.unavailable }
        guard let source = self.store.canvas.nodes[id: sourceID],
          source.kind == .terminal || source.kind == .agent,
          self.store.taskStart == nil, self.store.pendingTaskOwner == nil
        else { throw TaskSessionError.sessionUnavailable }
        try self.piTasks.checkDependencies(directory: directory)
        let directory = try PiTaskRuntime.projectDirectory(directory)
        let existing = Set(self.store.tasks.map(\.id))
        self.store.send(.taskStartRequested(sourceID))
        await self.store.send(.taskPiSubmitted(title: title, goal: goal, workingDirectory: directory)).finish()
        guard let task = self.store.tasks.first(where: { !existing.contains($0.id) && $0.sourceTileID == sourceID })
        else { throw TaskSessionError.sessionUnavailable }
        self.launchPendingPiTask()
        return task.id
      }
      agentServer.reconnectPiTask = { [weak self] taskID in
        guard let self, let task = self.store.tasks.first(where: { $0.id == taskID }),
          let owner = self.store.canvas.nodes[id: task.sessionTileID]
        else { throw TaskSessionError.sessionUnavailable }
        try self.piTasks.start(task: task, owner: owner, recovering: true)
        self.canvasController?.refreshTerminalSession(for: owner.id)
      }
      agentServer.confirmTaskSession = { [weak self] taskID, capability, sessionID, file, directory, durable in
        guard let self, let task = self.store.tasks.first(where: { $0.id == taskID }) else {
          throw TaskReviewRouter.RouteError.invalidSource
        }
        let owner: CanvasNode?
        if let loaded = self.store.canvas.nodes[id: task.sessionTileID] {
          owner = loaded
        } else {
          owner = try await TaskStore.sessionOwner(taskID: task.id)
        }
        let ownerConfiguration = try TaskSessionBinding.configuration(for: owner)
        guard ownerConfiguration.tool == .pi, ownerConfiguration.sessionID == sessionID,
          ownerConfiguration.workingDirectory == directory,
          ownerConfiguration.sessionFile == nil || ownerConfiguration.sessionFile == file
        else { throw TaskSessionError.sessionUnavailable }
        try self.piTasks.confirm(
          task: task, capability: capability, sessionID: sessionID,
          sessionFile: file, directory: directory, durable: durable
        )
        if durable {
          let configuration = try await TaskStore.confirmSession(
            taskID: taskID, sessionID: sessionID, sessionFile: file, workingDirectory: directory
          )
          self.store.send(.taskSessionConfirmed(ownerID: task.sessionTileID, configuration: configuration))
        }
      }
      agentServer.prepareTaskReview = { [weak self] taskID, capability in
        guard let self, let task = self.store.tasks.first(where: { $0.id == taskID }) else {
          throw TaskReviewRouter.RouteError.invalidSource
        }
        let owner: CanvasNode?
        if let loaded = self.store.canvas.nodes[id: task.sessionTileID] {
          owner = loaded
        } else {
          owner = try await TaskStore.sessionOwner(taskID: task.id)
        }
        let configuration = try TaskSessionBinding.configuration(for: owner)
        switch configuration.tool {
        case .pi: try self.piTasks.requireConfirmed(task: task, owner: owner, capability: capability)
        case .codex: try self.codexTasks.requireBound(task: task, owner: owner, capability: capability)
        case .grok: try self.grokTasks.requireBound(task: task, owner: owner, capability: capability)
        case .claude: try self.claudeTasks.requireBound(task: task, owner: owner, capability: capability)
        case .kiro: try self.kiroTasks.requireBound(task: task, owner: owner, capability: capability)
        case .generic: try self.genericTasks.requireBound(task: task, owner: owner, capability: capability)
        default: throw TaskReviewRouter.RouteError.unsupportedSession(configuration.tool)
        }
        return try self.taskReviewRouter.prepare(task: task, owner: owner)
      }
      agentServer.openExplanation = { [weak self] taskID, capability, chart in
        guard let self else { throw TaskReviewRouter.RouteError.unavailable }
        return try await self.openExplanation(taskID: taskID, capability: capability, chartJSON: chart)
      }
      agentServer.openTaskReview = { [weak self] id, capability, url in
        guard let self else { throw TaskReviewRouter.RouteError.invalidSource }
        guard self.taskReviewRouter.taskID(for: id, capability: capability) != nil else {
          throw TaskReviewRouter.RouteError.invalidSource
        }
        if let pending = self.pendingTaskReviewOpens[id] {
          guard pending.url == url else { throw TaskReviewRouter.RouteError.conflict }
          return try await pending.task.value
        }
        let pending = Task { @MainActor in try await self.openTaskReview(id: id, capability: capability, url: url) }
        self.pendingTaskReviewOpens[id] = (url, pending)
        defer { self.pendingTaskReviewOpens.removeValue(forKey: id) }
        return try await pending.value
      }
      agentServer.completeTaskReview = { [weak self] handoff, sessionCapability, reviewCapability in
        guard let self,
          let task = self.store.tasks.first(where: { $0.id == handoff.taskID })
        else { throw TaskReviewRouter.RouteError.invalidSource }
        let owner: CanvasNode?
        if let loaded = self.store.canvas.nodes[id: task.sessionTileID] {
          owner = loaded
        } else {
          owner = try await TaskStore.sessionOwner(taskID: task.id)
        }
        let receipt = try self.piTasks.requireReviewHandoff(
          task: task, owner: owner, capability: sessionCapability, handoff: handoff
        )
        let completion = try self.taskReviewRouter.complete(
          handoff: handoff, capability: reviewCapability, task: task, owner: owner, receipt: receipt
        )
        await self.store.send(.taskReviewDelivered(completion)).finish()
        self.webSessions.close(completion.reviewTileID)
      }
      agentServer.bindCodexTask = { [weak self] taskID, capability, sessionID, configDirectory in
        guard let self, let task = self.store.tasks.first(where: { $0.id == taskID }) else {
          throw TaskReviewRouter.RouteError.invalidSource
        }
        let owner: CanvasNode?
        if let loaded = self.store.canvas.nodes[id: task.sessionTileID] {
          owner = loaded
        } else {
          owner = try await TaskStore.sessionOwner(taskID: task.id)
        }
        guard let ownerConfiguration = owner?.agentConfiguration,
          [.codex, .grok, .claude, .generic].contains(ownerConfiguration.tool),
          let directory = ownerConfiguration.workingDirectory,
          ownerConfiguration.sessionID == nil || ownerConfiguration.sessionID == sessionID
        else { throw TaskSessionError.sessionUnavailable }
        let sessionFile: String
        if ownerConfiguration.tool == .grok {
          sessionFile = try self.grokTasks.bind(task: task, capability: capability, sessionID: sessionID).sessionFile
        } else if ownerConfiguration.tool == .generic {
          sessionFile = try self.genericTasks.bind(task: task, capability: capability, sessionID: sessionID)
        } else if ownerConfiguration.tool == .claude {
          sessionFile = try self.claudeTasks.bind(
            task: task, capability: capability, sessionID: sessionID, configDirectory: configDirectory).sessionFile
        } else {
          sessionFile = try self.codexTasks.bind(task: task, capability: capability, sessionID: sessionID).sessionFile
        }
        if ownerConfiguration.sessionFile != sessionFile {
          let configuration = try await TaskStore.bindBridgeSession(
            tool: ownerConfiguration.tool, taskID: taskID, sessionID: sessionID,
            sessionFile: sessionFile, workingDirectory: directory
          )
          self.store.send(.taskSessionConfirmed(ownerID: task.sessionTileID, configuration: configuration))
        }
        return sessionFile
      }
      agentServer.bindKiroTask = { [weak self] taskID, capability, bridgePid in
        guard let self, let task = self.store.tasks.first(where: { $0.id == taskID }) else {
          throw TaskReviewRouter.RouteError.invalidSource
        }
        let owner: CanvasNode?
        if let loaded = self.store.canvas.nodes[id: task.sessionTileID] {
          owner = loaded
        } else {
          owner = try await TaskStore.sessionOwner(taskID: task.id)
        }
        guard let ownerConfiguration = owner?.agentConfiguration, ownerConfiguration.tool == .kiro,
          let directory = ownerConfiguration.workingDirectory
        else { throw TaskSessionError.sessionUnavailable }
        let reference = try self.kiroTasks.bind(task: task, capability: capability, bridgePid: bridgePid)
        if ownerConfiguration.sessionFile != reference.sessionFile {
          let configuration = try await TaskStore.bindBridgeSession(
            tool: .kiro, taskID: taskID, sessionID: reference.sessionID,
            sessionFile: reference.sessionFile, workingDirectory: directory
          )
          self.store.send(.taskSessionConfirmed(ownerID: task.sessionTileID, configuration: configuration))
        }
        return (reference.sessionFile, reference.sessionID)
      }
      agentServer.completeCodexReview = { [weak self] delivery, sessionCapability, reviewCapability in
        guard let self, let task = self.store.tasks.first(where: { $0.id == delivery.handoff.taskID }) else {
          throw TaskReviewRouter.RouteError.invalidSource
        }
        let owner: CanvasNode?
        if let loaded = self.store.canvas.nodes[id: task.sessionTileID] {
          owner = loaded
        } else {
          owner = try await TaskStore.sessionOwner(taskID: task.id)
        }
        let receipt: TaskReviewReceipt
        switch owner?.agentTool {
        case .grok:
          receipt = try self.grokTasks.requireReviewDelivery(
            task: task, owner: owner, capability: sessionCapability, delivery: delivery)
        case .claude:
          receipt = try self.claudeTasks.requireReviewDelivery(
            task: task, owner: owner, capability: sessionCapability, delivery: delivery)
        case .generic:
          receipt = try self.genericTasks.requireReviewDelivery(
            task: task, owner: owner, capability: sessionCapability, delivery: delivery)
        case .kiro:
          receipt = try self.kiroTasks.requireReviewDelivery(
            task: task, owner: owner, capability: sessionCapability, delivery: delivery)
        default:
          receipt = try self.codexTasks.requireReviewDelivery(
            task: task, owner: owner, capability: sessionCapability, delivery: delivery)
        }
        let completion = try self.taskReviewRouter.complete(
          handoff: delivery.handoff, capability: reviewCapability, task: task, owner: owner, receipt: receipt)
        await self.store.send(.taskReviewDelivered(completion)).finish()
        self.webSessions.close(completion.reviewTileID)
      }
      agentServer.abandonCodexReview = { [weak self] taskID, reviewID, sessionCapability, reviewCapability in
        guard let self, let task = self.store.tasks.first(where: { $0.id == taskID }) else {
          throw TaskReviewRouter.RouteError.invalidSource
        }
        let owner: CanvasNode?
        if let loaded = self.store.canvas.nodes[id: task.sessionTileID] {
          owner = loaded
        } else {
          owner = try await TaskStore.sessionOwner(taskID: task.id)
        }
        if owner?.agentTool == .grok {
          try self.grokTasks.requireBound(task: task, owner: owner, capability: sessionCapability)
        } else if owner?.agentTool == .claude {
          try self.claudeTasks.requireBound(task: task, owner: owner, capability: sessionCapability)
        } else if owner?.agentTool == .generic {
          try self.genericTasks.requireBound(task: task, owner: owner, capability: sessionCapability)
        } else if owner?.agentTool == .kiro {
          try self.kiroTasks.requireBound(task: task, owner: owner, capability: sessionCapability)
        } else {
          try self.codexTasks.requireBound(task: task, owner: owner, capability: sessionCapability)
        }
        if let tileID = try self.taskReviewRouter.abandon(
          id: reviewID, capability: reviewCapability, task: task, owner: owner) {
          self.webSessions.markReviewUnavailable(tileID)
        }
      }
      let endpoint = MCPEndpoint.socketPath()
      if agentServer.start(socketPath: endpoint),
        let helper = Bundle.main.url(forAuxiliaryExecutable: "mosaic-plannotator-browser"),
        FileManager.default.isExecutableFile(atPath: helper.path)
      {
        taskReviewRouter.enable(endpoint: endpoint, browser: helper.path)
        piTasks.endpoint = endpoint
        piTasks.browser = helper.path
        codexTasks.endpoint = endpoint
        codexTasks.browser = helper.path
        grokTasks.endpoint = endpoint
        grokTasks.browser = helper.path
        claudeTasks.endpoint = endpoint
        claudeTasks.browser = helper.path
        kiroTasks.endpoint = endpoint
        kiroTasks.browser = helper.path
        genericTasks.endpoint = endpoint
        genericTasks.browser = helper.path
      }
      let pages = explanationPages
      Task { try? await pages.restore() }
      self.agentServer = agentServer
    }
  }

  deinit {
    MainActor.assumeIsolated {
      if let shortcutKeyMonitor {
        NSEvent.removeMonitor(shortcutKeyMonitor)
      }
      if let attentionObserver {
        terminalSessions.attention.unobserveAll(attentionObserver)
      }
      focusSwitchHoldWork?.cancel()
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

  /// Exact ⌘⇧0…9 workspace chord. Keeping it beside the tile parser makes the
  /// two namespaces visibly disjoint and preserves ⌘0 Fit.
  static func workspaceShortcutDigit(from event: NSEvent) -> Int? {
    guard event.type == .keyDown,
      event.modifierFlags.intersection(.deviceIndependentFlagsMask) == [.command, .shift],
      let characters = event.charactersIgnoringModifiers,
      characters.count == 1,
      let digit = Int(characters) ?? event.characters(byApplyingModifiers: []).flatMap(Int.init),
      CanvasWorkspace.shortcutDigits.contains(digit)
    else { return nil }
    return digit
  }

  static func isWorkspaceFoldShortcut(_ event: NSEvent) -> Bool {
    guard event.type == .keyDown,
      event.modifierFlags.intersection(.deviceIndependentFlagsMask) == [.command, .shift]
    else { return false }
    return event.charactersIgnoringModifiers?.lowercased() == "h"
  }

  private func handleWorkspaceShortcut(_ event: NSEvent) -> Bool {
    guard let digit = Self.workspaceShortcutDigit(from: event) else { return false }
    return selectWorkspace(shortcutDigit: digit)
  }

  /// The ⌘⇧digit path, minus the key: the tour driver enters here too.
  private func selectWorkspace(shortcutDigit digit: Int) -> Bool {
    guard canvasKeyboardShortcutsAreAvailable(),
      let roomID = store.roomID
    else { return false }
    let matches = store.canvas.workspaceDomains.filter { $0.shortcutDigit == digit }
    guard matches.count == 1 else { return false }
    store.send(
      .workspaceSelected(
        roomID: roomID,
        workspaceID: matches[0].id,
        source: .sidebar
      )
    )
    return true
  }

  private func handleWorkspaceFoldShortcut(_ event: NSEvent) -> Bool {
    guard Self.isWorkspaceFoldShortcut(event),
      canvasKeyboardShortcutsAreAvailable(),
      store.overview == nil,
      let workspaceID = store.activeWorkspaceID,
      store.canvas.workspaceDomains.contains(where: { $0.id == workspaceID })
    else { return false }
    store.send(.workspaceFoldToggleRequested(workspaceID: workspaceID))
    return true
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

  /// ⌘± steps zoom along 25/50/75/100/150/200, ⌘0 fit, ⌘N new, ⌘W close tile,
  /// ⇧⌘M maximize, ⌘U soundtrack picker, ⌘K jump palette, ⌥` jump to the next
  /// waiting tile, ⌥Tab bounces focus, ⌥O toggles room overview, and ⌥H goes
  /// to the lobby. Same window and sheet gates as camera shortcuts.
  ///
  /// Not gated on "is a text field first responder": selecting a tile always
  /// focuses its note/shell so typing works, and ⌘-chords never insert text.
  /// Blocking on FR made zoom require clicking the canvas first — wrong.
  private func handleCanvasKeyboardChrome(_ event: NSEvent) -> Bool {
    guard canvasKeyboardShortcutsAreAvailable() else { return false }
    guard let chord = Self.canvasChromeChord(from: event) else { return false }
    switch chord {
    case .zoomIn:
      canvasController?.performSteppedZoom(direction: .inward)
    case .zoomOut:
      canvasController?.performSteppedZoom(direction: .outward)
    case .toggleMaximize:
      toggleMaximizeFromKeyboard()
    case .moveToOpenSpace:
      performMoveToOpenSpaceFromKeyboard()
    case .arrangeWorkspaceRadially:
      mosaicArrangeWorkspaceRadially(nil)
    case .fit:
      performFitFromKeyboard()
    case .newItem:
      openNewItemSheet()
    case .openSoundtrack:
      openSoundtrackPickerFromKeyboard()
    case .jumpNextWaiting:
      jumpNextWaiting()
    case .switchFocus:
      handleFocusSwitchKeyDown()
    case .toggleOverview:
      beginOverviewFromKeyboard()
    case .jumpPalette:
      toggleJumpPaletteFromKeyboard()
    case .goHome:
      goHomeFromChrome()
    case .closeTile:
      closeTileFromKeyboard()
    case .connectAsNewWorkspace:
      connectSelectionAsNewWorkspace()
    }
    return true
  }

  private func connectSelectionAsNewWorkspace() {
    guard store.phase == .ready,
      store.roomID != nil,
      !store.isAppLocked,
      !store.isModalSheetPresented,
      !store.canvas.selection.isEmpty
    else { return }
    store.send(.encloseSelectionAsWorkspace)
  }

  private func applyWorkspaceHubPresentation(claimNavigationFocus: Bool = false) {
    canvasController?.applyWorkspaceHubPresentation(
      WorkspaceHubRuntimePresentation(
        activeWorkspaceID: store.activeWorkspaceID,
        expandedWorkspaceID: store.expandedWorkspaceID,
        revealedMemberIDs: store.revealedWorkspaceMemberIDs,
        laggingMemberIDs: directoryLaggingMemberIDs()
      ),
      claimNavigationFocus: claimNavigationFocus
    )
  }

  private func refreshInspector() {
    guard let inspectorSplitController else { return }
    // Keep the native column's visibility stable through transient UI. Sheets
    // already cover the split; overview temporarily shows no inspected object.
    let subject: InspectorSubject = store.overview != nil || store.isAppLocked
      ? .empty : store.inspectorSubject
    let memberStatuses = InspectorViewController.memberAttention(for: subject) { [terminalSessions] in
      terminalSessions.attention.status(for: $0)
    }
    inspectorSplitController.inspector.apply(
      subject: subject,
      statusText: InspectorViewController.attentionText(for: subject) {
        memberStatuses[$0] ?? .quiet
      },
      theme: MosaicTheme(tint: store.tint), memberStatuses: memberStatuses
    )
  }

  func fitInspectedWorkspace(_ workspaceID: UUID) {
    guard store.overview == nil, !store.isAppLocked, !store.isModalSheetPresented,
      case let .workspace(subject) = store.inspectorSubject,
      subject.value.id == workspaceID else { return }
    store.send(.workspaceHubNavigationRequested(workspaceID: workspaceID))
  }

  func moveInspectedWorkspaceToOpenSpace(_ workspaceID: UUID) {
    guard store.overview == nil, !store.isAppLocked, !store.isModalSheetPresented,
      !store.canvas.isPresentingMaximize,
      case let .workspace(subject) = store.inspectorSubject,
      subject.value.id == workspaceID else { return }
    canvasController?.performMoveToOpenSpace(.workspace(workspaceID))
  }

  func arrangeInspectedWorkspaceRadially(_ workspaceID: UUID) {
    guard canArrangeInspectedWorkspaceRadially,
      case let .workspace(subject) = store.inspectorSubject,
      subject.value.id == workspaceID else { return }
    arrangeWorkspaceRadially(workspaceID)
  }

  func arrangeWorkspaceRadially(_ workspaceID: UUID, arrangement: WorkspaceArrangement = .radial) {
    guard store.phase == .ready, store.roomID != nil,      store.overview == nil, !store.isAppLocked, !store.isModalSheetPresented,
      !store.canvas.isPresentingMaximize else { return }
    guard let updates = WorkspaceRadialLayout.frames(workspaceID: workspaceID,
      nodes: Array(store.canvas.nodes), workspaces: store.canvas.workspaceDomains, arrangement: arrangement) else {
      showStatusToast("Could not find a safe arrangement for this workspace.", theme: MosaicTheme(tint: store.tint))
      return
    }
    guard !updates.isEmpty else { return }
    store.send(.canvas(.nodesMoved(updates)))
  }

  private var canArrangeInspectedWorkspaceRadially: Bool {
    guard store.phase == .ready, store.roomID != nil,      store.overview == nil, !store.isAppLocked, !store.isModalSheetPresented,
      !store.canvas.isPresentingMaximize,
      case let .workspace(subject) = store.inspectorSubject else { return false }
    return store.canvas.nodes.contains { $0.workspaceID == subject.value.id }
  }

  func requestInspectedWorkspaceDeletion(_ workspaceID: UUID) {
    guard store.overview == nil, !store.isAppLocked, !store.isModalSheetPresented,
      case let .workspace(subject) = store.inspectorSubject, subject.value.id == workspaceID,
      store.canvas.workspaceDomains.filter({ $0.id == workspaceID }).count == 1 else { return }
    store.send(.closeWorkspaceTapped(workspaceID: workspaceID))
  }

  func moveInspectedWorkspaceToRoom(_ workspaceID: UUID, destinationRoomID: UUID) {
    guard store.overview == nil, !store.isAppLocked, !store.isModalSheetPresented,
      !store.canvas.isPresentingMaximize,
      case let .workspace(subject) = store.inspectorSubject, subject.value.id == workspaceID,
      subject.roomDestinations.contains(where: { $0.id == destinationRoomID }),
      store.canvas.workspaceDomains.filter({ $0.id == workspaceID }).count == 1 else { return }
    store.send(.moveWorkspaceToRoom(workspaceID: workspaceID, destinationRoomID: destinationRoomID))
  }

  func editInspectedWorkspaceIdentity(_ workspaceID: UUID) {
    guard store.overview == nil, !store.isAppLocked, !store.isModalSheetPresented,
      case let .workspace(subject) = store.inspectorSubject,
      subject.value.id == workspaceID else { return }
    store.send(.renameWorkspaceTapped(workspaceID: workspaceID))
  }

  func setInspectedWorkspaceShortcut(_ workspaceID: UUID, digit: Int?) {
    guard store.overview == nil, !store.isAppLocked, !store.isModalSheetPresented,
      CanvasWorkspace.isValidShortcut(digit),
      case let .workspace(subject) = store.inspectorSubject,
      subject.value.id == workspaceID, subject.value.shortcutDigit != digit,
      digit.map({ subject.shortcutOwners[$0] == nil }) ?? true else { return }
    store.send(.setWorkspaceShortcut(workspaceID: workspaceID, digit: digit))
  }

  func setInspectedWorkspaceAccent(_ workspaceID: UUID, accent: WorkspaceAccent) {
    guard store.overview == nil, !store.isAppLocked, !store.isModalSheetPresented,
      case let .workspace(subject) = store.inspectorSubject,
      subject.value.id == workspaceID, subject.value.accent != accent else { return }
    store.send(.canvas(.regionAccentChanged(id: workspaceID, accent: accent)))
  }

  func setInspectedWorkspaceFolded(_ workspaceID: UUID, isFolded: Bool) {
    guard store.overview == nil, !store.isAppLocked, !store.isModalSheetPresented,
      case let .workspace(subject) = store.inspectorSubject,
      subject.value.id == workspaceID, subject.memberCount > 0,
      subject.value.isFolded != isFolded else { return }
    store.send(.workspaceFoldToggleRequested(workspaceID: workspaceID))
  }

  func navigateToInspectedMember(_ nodeID: CanvasNodeID, workspaceID: UUID) {
    guard store.overview == nil, !store.isAppLocked, !store.isModalSheetPresented,
      case let .workspace(subject) = store.inspectorSubject,
      subject.value.id == workspaceID,
      subject.members.contains(where: { $0.id == nodeID }) else { return }
    store.send(.workspaceMemberNavigationRequested(workspaceID: workspaceID, nodeID: nodeID))
  }

  func disconnectInspectedMember(_ nodeID: CanvasNodeID, workspaceID: UUID) {
    guard store.overview == nil, !store.isAppLocked, !store.isModalSheetPresented,
      case let .workspace(subject) = store.inspectorSubject,
      subject.value.id == workspaceID,
      subject.members.contains(where: { $0.id == nodeID }) else { return }
    store.send(.setWorkspaceMembership(nodeIDs: [nodeID], workspaceID: nil))
  }

  func hideInspectedMember(_ nodeID: CanvasNodeID, workspaceID: UUID) {
    guard store.overview == nil, !store.isAppLocked, !store.isModalSheetPresented,
      case let .workspace(subject) = store.inspectorSubject,
      subject.value.id == workspaceID, subject.value.isFolded,
      subject.members.contains(where: { $0.id == nodeID && !$0.isHidden }) else { return }
    store.send(.workspaceMemberRevealToggled(workspaceID: workspaceID, nodeID: nodeID))
  }

  func addInspectedTile(workspaceID: UUID, choice: WorkspaceMemberCreation.Choice) {
    guard store.overview == nil, !store.isAppLocked, !store.isModalSheetPresented,
      case let .workspace(subject) = store.inspectorSubject, subject.value.id == workspaceID,
      WorkspaceMemberCreation.choices.contains(choice) else { return }
    let count = store.canvas.nodes.count
    store.send(.inspectorAddTileTapped(workspaceID: workspaceID, kind: choice.kind, agent: choice.agent))
    if store.canvas.nodes.count == count {
      showStatusToast("Could not find a safe position for a new tile in this workspace.", theme: MosaicTheme(tint: store.tint))
    }
  }

  func moveInspectedMember(_ nodeID: CanvasNodeID, workspaceID: UUID, destinationID: UUID) {
    guard store.overview == nil, !store.isAppLocked, !store.isModalSheetPresented,
      case let .workspace(subject) = store.inspectorSubject,
      subject.value.id == workspaceID,
      subject.members.contains(where: { $0.id == nodeID }),
      subject.destinations.contains(where: { $0.id == destinationID }) else { return }
    store.send(.setWorkspaceMembership(nodeIDs: [nodeID], workspaceID: destinationID))
  }

  private func directoryLaggingMemberIDs() -> Set<CanvasNodeID> {
    let workspaces = store.canvas.workspaceDomains
    var lagging = Set<CanvasNodeID>()
    for node in store.canvas.nodes {
      guard let workspaceID = node.workspaceID,
        let workspace = workspaces.first(where: { $0.id == workspaceID }),
        let workspaceDirectory = TileDirectory.inherited(
          workspace: workspace.directoryPath,
          room: nil
        )
      else { continue }
      let launch: String?
      if node.kind == .terminal || node.kind == .agent,
        terminalSessions.isRunning(node.id)
      {
        launch = terminalSessions.workingDirectory(for: node.id)
          ?? TileDirectory.resolvedLaunch(
            node: node,
            workspaces: workspaces,
            room: store.roomDirectory
          )
      } else {
        launch = TileDirectory.resolvedLaunch(
          node: node,
          workspaces: workspaces,
          room: store.roomDirectory
        )
      }
      if TileDirectory.isDirectoryLagging(launch: launch, workspace: workspaceDirectory) {
        lagging.insert(node.id)
      }
    }
    return lagging
  }

  private func presentPendingContextNoticesIfNeeded() {
    if let probe = store.pendingContextNoticeProbe {
      store.send(.contextNoticeProbeConsumed)
      let notices = WorkspaceContextNotice.notices(
        connectedNodeIDs: probe.nodeIDs,
        workspaceID: probe.workspaceID,
        nodes: Array(store.canvas.nodes),
        workspaces: store.canvas.workspaceDomains,
        sessionDirectory: { [weak self] id in self?.terminalSessions.workingDirectory(for: id) },
        isRunning: { [weak self] id in self?.terminalSessions.isRunning(id) ?? false }
      )
      if let notice = notices.first {
        store.send(.contextNoticePresented(notice))
      }
    }
    guard let notice = store.contextNotice else {
      renderedContextNotice = nil
      return
    }
    guard notice != renderedContextNotice else { return }
    renderedContextNotice = notice
    showActionStatusToast(
      message: "\(notice.message) · \(notice.actionTitle)",
      actionTitle: notice.actionTitle,
      theme: MosaicTheme(tint: store.tint)
    ) { [weak self] in
      guard let self else { return }
      switch notice {
      case let .shellRestart(_, nodeID):
        let directory = self.store.canvas.nodes[id: nodeID].map {
          TileDirectory.inherited(
            node: $0,
            workspaces: self.store.canvas.workspaceDomains,
            room: self.store.roomDirectory
          )
        } ?? nil
        _ = self.terminalSessions.restart(for: nodeID, workingDirectory: directory)
        self.store.send(.contextNoticeConsumed)
      case .agentNew:
        self.store.send(.contextNoticeActionTapped)
      }
    }
  }

  private func showActionStatusToast(
    message: String,
    actionTitle: String,
    theme: MosaicTheme,
    action: @escaping () -> Void
  ) {
    statusToastDismissWork?.cancel()
    if let existing = statusToastView {
      existing.message = message
      existing.onAction = action
      existing.apply(theme: theme)
    } else {
      let card = MosaicToastView(message: message, actionTitle: actionTitle)
      card.onAction = action
      card.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(card)
      NSLayoutConstraint.activate([
        card.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        card.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -20),
      ])
      card.apply(theme: theme)
      statusToastView = card
    }
    let work = DispatchWorkItem { [weak self] in
      self?.statusToastView?.removeFromSuperview()
      self?.statusToastView = nil
      self?.statusToastDismissWork = nil
      self?.renderedContextNotice = nil
      self?.store.send(.contextNoticeConsumed)
    }
    statusToastDismissWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 4.0, execute: work)
  }

  /// ⇧⌘E: carry the selected tiles — or, with nothing selected, the active
  /// workspace — to the nearest open ground, with the declutter choreography.
  private func performMoveToOpenSpaceFromKeyboard() {
    guard !store.canvas.isPresentingMaximize, !store.canvas.isPresentingTask else { return }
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
    guard !store.canvas.isPresentingMaximize, !store.canvas.isPresentingTask else { return }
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

  enum CanvasChromeChord: Equatable {
    case zoomIn
    case zoomOut
    case toggleMaximize
    case moveToOpenSpace
    case arrangeWorkspaceRadially
    case fit
    case newItem
    case openSoundtrack
    case jumpNextWaiting
    case switchFocus
    case toggleOverview
    case jumpPalette
    case goHome
    case closeTile
    case connectAsNewWorkspace
  }

  /// Parses ⌘= / ⌘+ (zoom in), ⌘- (zoom out), ⌘0 (fit), ⌘N (new), ⌘W (close tile),
  /// ⇧⌘M (maximize), ⇧⌘E (move to open space), ⌘U (soundtrack picker), ⌘K (jump palette),
  /// ⌥` (next waiting), ⌥Tab (MRU bounce), ⌥O (overview), ⌥H (lobby). Nil for anything else.
  ///
  /// ⌘0 is Fit — lobby does not steal it.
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
    if flags == [.command, .option], scalar == "l" || scalar == "L" {
      return .arrangeWorkspaceRadially
    }
    if flags == .option, scalar == "`" {
      return .jumpNextWaiting
    }
    if flags == .option, (scalar == "\t" || event.keyCode == 48) {
      return .switchFocus
    }
    if flags == .option, scalar == "o" || scalar == "O" {
      return .toggleOverview
    }
    if flags == .option, scalar == "h" || scalar == "H" {
      return .goHome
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
    case "k", "K":
      return .jumpPalette
    case "w", "W":
      return .closeTile
    case "g", "G":
      return .connectAsNewWorkspace
    default:
      return nil
    }
  }

  private func keyboardZoomSubject() -> CanvasRect? {
    CanvasFeature.zoomSubject(
      nodes: store.canvas.nodes,
      selection: store.canvas.selection,
      workspaces: store.canvas.workspaces,
      activeWorkspaceID: store.activeWorkspaceID
    )
  }

  // MARK: - Pop-out windows

  /// Open in New Window, or Return to Canvas for a tile already out.
  private func togglePopOut(_ id: CanvasNodeID) {
    if store.poppedOutTiles[id] != nil {
      store.send(.tilePopInRequested(id))
      return
    }
    guard canPopOut(id) else {
      if AppFeature.canPopOut(id, state: store.state), !terminalSessions.isRunning(id) {
        showStatusToast("Start the shell first.", theme: MosaicTheme(tint: store.tint))
      }
      return
    }
    // A maximized tile fills the screen; its window opens at the tile's size.
    if !store.canvas.isPresentingMaximize {
      popOutOrigins[id] = canvasController?.screenFrame(ofNode: id)
    }
    popOutActivations.insert(id)
    store.send(.tilePopOutRequested(id))
  }

  /// A running terminal or agent tile that is not a Task owner.
  private func canPopOut(_ id: CanvasNodeID) -> Bool {
    AppFeature.canPopOut(id, state: store.state) && terminalSessions.isRunning(id)
  }

  private func syncPopOutWindows() {
    let popped = store.poppedOutTiles
    let taskOwners = Set(store.tasks.map(\.sessionTileID))
    var tiles: [TerminalPopOutWindows.Tile] = []
    for (id, entry) in popped.sorted(by: { $0.key.rawValue.uuidString < $1.key.rawValue.uuidString }) {
      // Became a Task owner while out (Start Task, Continue in Task): the Task
      // view shows its terminal, so it goes back.
      if taskOwners.contains(id) {
        store.send(.tilePopInRequested(id))
        continue
      }
      let node = store.canvas.nodes[id: id]
      if let node { popOutTitles[id] = node.profileTitle }
      tiles.append(
        TerminalPopOutWindows.Tile(
          id: id,
          title: popOutTitles[id] ?? "Terminal",
          isAlwaysOnTop: entry.isAlwaysOnTop,
          screenFrame: popOutOrigins.removeValue(forKey: id),
          canvasSize: node.map { NSSize(width: $0.frame.width, height: $0.frame.height) }
            ?? NSSize(width: 640, height: 400),
          activates: popOutActivations.contains(id)
        )
      )
    }
    popOutTitles = popOutTitles.filter { popped[$0.key] != nil }
    let opened = popOutWindows.openTileIDs
    popOutWindows.sync(tiles, theme: MosaicTheme(tint: store.tint), locked: store.isAppLocked)
    // Raise a window the user just opened once more on the next turn: leaving
    // maximize brings the main window forward in the same pass.
    for id in popOutActivations where popOutWindows.isOpen(id) && !opened.contains(id) {
      DispatchQueue.main.async { [weak self] in self?.popOutWindows.focus(id) }
    }
    popOutActivations = popOutActivations.filter { popped[$0] != nil && !popOutWindows.isOpen($0) }
    if let request = store.popOutFocusRequest {
      popOutWindows.focus(request.tileID)
      store.send(.popOutFocusRequestConsumed(revision: request.revision))
    }
  }

  @objc public func mosaicTogglePopOut(_ sender: Any?) {
    guard canvasKeyboardShortcutsAreAvailable(), !store.isAppLocked else { return }
    guard let id = store.canvas.focusedNodeID ?? store.canvas.selection.first else { return }
    togglePopOut(id)
  }

  /// Matches title-bar maximize: restore if already presenting; otherwise
  /// maximize the focused/selected tile, or the active workspace region.
  private func toggleMaximizeFromKeyboard() {
    if store.canvas.taskImmersion != nil {
      store.send(.canvas(.taskImmersionExited))
      return
    }
    if let nodeID = store.canvas.maximizedNodeID {
      store.send(.canvas(.toggleMaximized(nodeID)))
      return
    }
    if let nodeID = store.canvas.focusedNodeID
      ?? store.canvas.selection.first
    {
      store.send(.canvas(.toggleMaximized(nodeID)))
    }
  }

  private func closeTileFromKeyboard() {
    guard !store.isAppLocked else { return }
    guard let id = store.canvas.focusedNodeID ?? store.canvas.selection.first else { return }
    canvasController?.closeTile(id)
  }

  /// Sheets, foreign key windows, and missing canvas block every canvas chord.
  private func canvasKeyboardShortcutsAreAvailable() -> Bool {
    guard !store.isModalSheetPresented else { return false }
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
    canvasControlsPopover.close()
    soundtrackPopover.close()
    if let inspectorSplitController {
      removeOverlayDismissMonitor()
      sidebarController?.view.removeFromSuperview()
      sidebarController?.removeFromParent()
      inspectorSplitController.view.removeFromSuperview()
      inspectorSplitController.removeFromParent()
      self.splitController = nil
      self.inspectorSplitController = nil
      canvasController = nil
      sidebarController = nil
      isSidebarOverlayExpanded = false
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
      title.font = theme.fontDisplay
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
      installFocusSwitchHUD()
    }
  }

  private func showCanvas(theme: MosaicTheme) {
    launchingView?.removeFromSuperview()
    launchingView = nil

    if let canvasController {
      canvasController.apply(theme: theme)
      sidebarController?.apply(theme: theme)
      applySplitDivider(theme: theme)
      applySidebarPinToSplit()
      return
    }

    isSidebarPinned = settingsDependencies.yield { (try? AppSettingsStore.loadSidebarPinned()) ?? false }
    isSidebarOverlayExpanded = false

    let sidebar = SidebarViewController(store: store, theme: theme)
    sidebar.onSendFeedback = { [weak self] in self?.onSendFeedback?() }
    addChild(sidebar)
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
    sidebar.onConfirmDeleteTile = { [weak self] id, name, warning in
      self?.presentTileDeleteSheet(id: id, name: name, warning: warning)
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
    canvas.loadViewIfNeeded()
    canvas.onStartTask = { [weak self] id in
      self?.store.send(.taskStartRequested(id))
    }
    canvas.onContinueInTask = { [weak self] id in
      self?.continueInTask(from: id)
    }
    canvas.canContinueInTask = { [weak self] id in
      self?.canContinueInTask(id) ?? false
    }
    canvas.onTogglePopOut = { [weak self] id in
      self?.togglePopOut(id)
    }
    canvas.onShowPopOut = { [weak self] id in
      self?.popOutWindows.focus(id)
    }
    canvas.canPopOut = { [weak self] id in
      self?.canPopOut(id) ?? false
    }
    canvas.onStartTaskAtPoint = { [weak self] point, viewport in
      self?.store.send(.taskStartAtPointRequested(point, viewport: viewport))
    }
    canvas.onEnterTask = { [weak self] ownerID, viewport in
      self?.store.send(.taskImmersionRequested(ownerID: ownerID, viewport: viewport))
    }
    canvas.onReconnectTask = { [weak self] ownerID in
      guard let self, let task = self.store.tasks.first(where: { $0.sessionTileID == ownerID }),
        let owner = self.store.canvas.nodes[id: ownerID]
      else { return }
      // Never a second writer next to processes an earlier stop could not end.
      guard self.terminalSessions.lingeringProcesses(for: ownerID).isEmpty else {
        return self.showStatusToast(
          ContinueInTaskCoordinator.Refusal.lingering(owner.agentTool).localizedDescription,
          theme: MosaicTheme(tint: self.store.tint))
      }
      do {
        if owner.agentTool == .codex {
          try self.codexTasks.start(task: task, owner: owner, recovering: true)
        } else if owner.agentTool == .grok {
          try self.grokTasks.start(task: task, owner: owner, recovering: true)
        } else if owner.agentTool == .claude {
          try self.claudeTasks.start(task: task, owner: owner, recovering: true)
        } else if owner.agentTool == .generic {
          try self.genericTasks.start(task: task, owner: owner, recovering: true)
        } else if owner.agentTool == .kiro {
          try self.kiroTasks.start(task: task, owner: owner, recovering: true)
        } else {
          try self.piTasks.start(task: task, owner: owner, recovering: true)
        }
        self.canvasController?.refreshTerminalSession(for: ownerID)
      } catch { self.showStatusToast(error.localizedDescription, theme: MosaicTheme(tint: self.store.tint)) }
    }
    canvas.onReviewPrimeTask = { [weak self] ownerID in self?.chooseMarkdownForPrimeReview(ownerID) }
    canvas.onStatusMessage = { [weak self] message in
      guard let self else { return }
      self.showStatusToast(message, theme: MosaicTheme(tint: self.store.tint))
    }
    canvas.onWorkspaceDropCommitted = { [weak self] nodeIDs, workspaceID, frameUpdates, workspaces in
      self?.store.send(
        .setWorkspaceMembership(
          nodeIDs: nodeIDs,
          workspaceID: workspaceID,
          frameUpdates: frameUpdates,
          workspaceUpdates: workspaces
        )
      )
    }
    canvas.onWorkspaceMembershipAssigned = { [weak self] nodeIDs, workspaceID in
      self?.store.send(
        .setWorkspaceMembership(
          nodeIDs: nodeIDs,
          workspaceID: workspaceID
        )
      )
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
    canvas.onChooseAgentIdentity = { [weak self] point in
      self?.store.send(.agentIdentityRequested(at: point))
    }
    canvas.onBindPrimeSession = { [weak self] id, session in
      guard let self else { return }
      let owners = Set(self.store.tasks.map(\.sessionTileID))
      if case let .failure(failure) = PrimeManualBinding.validate(
        tileID: id, session: session, nodes: Array(self.store.canvas.nodes), taskOwners: owners)
      {
        self.showStatusToast(failure.localizedDescription, theme: MosaicTheme(tint: self.store.tint))
        return
      }
      self.store.send(.primeSessionBindRequested(id, session))
    }
    canvas.onClearPrimeSession = { [weak self] id in
      self?.store.send(.primeSessionCleared(id))
    }
    canvas.onChooseTileProfile = { [weak self] id in
      self?.store.send(.tileProfileRequested(id))
    }
    canvas.onOverviewPick = { [weak self] id in
      self?.pickOverviewTile(id)
    }
    canvas.onOverviewWorkspacePick = { [weak self] id in
      self?.store.send(.overview(.pickWorkspace(id)))
    }
    canvas.onWorkspaceHubSelected = { [weak self] workspaceID in
      guard let self, let roomID = self.store.roomID else { return }
      self.store.send(
        .workspaceSelected(roomID: roomID, workspaceID: workspaceID, source: .canvas)
      )
      // Apply synchronously so a newly expanded Hub can own Return/Tab without
      // waiting for a camera animation or a later observation turn.
      self.applyWorkspaceHubPresentation(claimNavigationFocus: true)
    }
    canvas.onWorkspaceHubNavigationRequested = { [weak self] workspaceID in
      self?.store.send(.workspaceHubNavigationRequested(workspaceID: workspaceID))
    }
    canvas.onCircleWireCreateTileRequested = { [weak self] kind, agent, point, workspaceID in
      self?.store.send(.workspaceWireCreateTileTapped(workspaceID: workspaceID, kind: kind, agent: agent, point: point))
    }
    canvas.onCircleWireConnectTileRequested = { [weak self] nodeID, workspaceID in
      self?.store.send(.workspaceWireConnectTileTapped(workspaceID: workspaceID, nodeID: nodeID))
    }
    canvas.onCircleHubDropConnectRequested = { [weak self] nodeIDs, workspaceID, frames in
      self?.store.send(
        .workspaceHubDropConnectTapped(workspaceID: workspaceID, nodeIDs: nodeIDs, frameUpdates: frames)
      )
    }
    canvas.onWorkspaceRadialArrangementRequested = { [weak self] workspaceID in
      self?.arrangeWorkspaceRadially(workspaceID)
    }
    canvas.onWorkspaceArrangementRequested = { [weak self] workspaceID, arrangement in
      self?.arrangeWorkspaceRadially(workspaceID, arrangement: arrangement)
    }
    canvas.onWorkspaceHubAnchorCommitted = { [weak self] workspaceID, anchor, memberFrames in
      self?.store.send(
        .workspaceHubMoveCommitted(
          workspaceID: workspaceID,
          anchor: anchor,
          memberFrameUpdates: memberFrames
        )
      )
    }
    canvas.onWorkspaceHubFocusExitRequested = { [weak self] in
      self?.store.send(.workspaceFocusExited)
    }
    canvas.onWorkspaceFoldToggleRequested = { [weak self] workspaceID in
      self?.store.send(.workspaceFoldToggleRequested(workspaceID: workspaceID))
    }
    canvas.onWorkspaceMemberNavigationRequested = { [weak self] workspaceID, nodeID in
      self?.store.send(
        .workspaceMemberNavigationRequested(workspaceID: workspaceID, nodeID: nodeID)
      )
    }
    canvas.onWorkspaceMemberRevealToggleRequested = { [weak self] workspaceID, nodeID in
      self?.store.send(
        .workspaceMemberRevealToggled(workspaceID: workspaceID, nodeID: nodeID)
      )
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
    canvas.onSplitToNewRoom = { [weak self] tileIDs in
      self?.store.send(.graduateSplitTapped(tileIDs: tileIDs))
    }
    canvas.onEncloseWorkspace = { [weak self] in
      self?.store.send(.encloseSelectionAsWorkspace)
    }
    canvas.onFilesDropped = { [weak self] files, point, optionHeld in
      self?.store.send(
        .canvasFilesDropped(files: files, at: point, optionHeld: optionHeld)
      )
    }
    canvas.onWallpaperRequested = { _ in }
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
      self?.mosaicRoomInfo(nil)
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
    canvas.onSoundtrackSkipNext = { [weak self] in
      guard let self else { return }
      self.musicSession.skipNext()
      self.applySoundtrackTransport(self.musicSession.soundtrack)
    }
    canvas.onSoundtrackSkipPrevious = { [weak self] in
      guard let self else { return }
      self.musicSession.skipPrevious()
      self.applySoundtrackTransport(self.musicSession.soundtrack)
    }
    canvas.onSoundtrackSeek = { [weak self] time in
      guard let self else { return }
      self.musicSession.seek(to: time)
      self.applySoundtrackTransport(self.musicSession.soundtrack)
    }
    soundtrackPopover.transport.onTogglePlayback = canvas.onSoundtrackToggle
    soundtrackPopover.transport.onSkipNext = canvas.onSoundtrackSkipNext
    soundtrackPopover.transport.onSkipPrevious = canvas.onSoundtrackSkipPrevious
    soundtrackPopover.transport.onSeek = canvas.onSoundtrackSeek
    soundtrackPopover.onChangeSoundtrack = { [weak self] in
      self?.openSoundtrackPickerFromKeyboard()
    }
    canvas.onJumpNextWaiting = { [weak self] in
      self?.jumpNextWaiting()
    }
    canvas.onPathFocusActivate = { [weak self] in
      self?.activatePathFocus()
    }
    canvas.onPathFocused = { [weak self] id, path in
      self?.store.send(.pathFocusSet(path: path, source: id))
    }
    canvas.onJumpPalette = { [weak self] in
      self?.toggleJumpPaletteFromKeyboard()
    }
    canvas.onGoHome = { [weak self] in
      self?.goHomeFromChrome()
    }
    canvas.onOpenRecentRoom = { [weak self] roomID in
      self?.store.send(
        .workspaceSelected(roomID: roomID, workspaceID: nil, source: .sidebar)
      )
    }
    canvas.onToggleSidebar = { [weak self] in
      self?.toggleMosaicSidebar(nil)
    }
    canvas.onExpandSidebarOverlay = { [weak self] in
      self?.setSidebarOverlayExpanded(true, animated: true)
    }
    canvas.onDismissSidebarOverlay = { [weak self] in
      self?.setSidebarOverlayExpanded(false, animated: true)
    }
    sidebar.onToggleSidebarPin = { [weak self] in
      self?.toggleSidebarPin()
    }
    sidebar.onChoseCanvasDestination = { [weak self] in
      self?.setSidebarOverlayExpanded(false, animated: true)
    }

    let split = NSSplitViewController()
    let inspectorSplit = InspectorSplitViewController(
      content: split, autosaveName: "Mosaic.MainWindow.Inspector"
    )
    inspectorSplit.returnFocusToContent = { [weak canvas] in canvas?.focusCanvas() }
    inspectorSplit.inspector.onFitWorkspace = { [weak self] id in
      self?.fitInspectedWorkspace(id)
    }
    inspectorSplit.inspector.onEditIdentity = { [weak self] id in
      self?.editInspectedWorkspaceIdentity(id)
    }
    inspectorSplit.inspector.onShortcutChanged = { [weak self] id, digit in
      self?.setInspectedWorkspaceShortcut(id, digit: digit)
    }
    inspectorSplit.inspector.onAccentChanged = { [weak self] id, accent in
      self?.setInspectedWorkspaceAccent(id, accent: accent)
    }
    inspectorSplit.inspector.onWorkspaceFoldChanged = { [weak self] id, folded in
      self?.setInspectedWorkspaceFolded(id, isFolded: folded)
    }
    inspectorSplit.inspector.onMemberNavigation = { [weak self] workspaceID, nodeID in
      self?.navigateToInspectedMember(nodeID, workspaceID: workspaceID)
    }
    inspectorSplit.inspector.onMemberDisconnect = { [weak self] workspaceID, nodeID in
      self?.disconnectInspectedMember(nodeID, workspaceID: workspaceID)
    }
    inspectorSplit.inspector.onMemberHide = { [weak self] workspaceID, nodeID in
      self?.hideInspectedMember(nodeID, workspaceID: workspaceID)
    }
    inspectorSplit.inspector.onAddTile = { [weak self] workspaceID, choice in
      self?.addInspectedTile(workspaceID: workspaceID, choice: choice)
    }
    inspectorSplit.inspector.onMoveToOpenSpace = { [weak self] workspaceID in
      self?.moveInspectedWorkspaceToOpenSpace(workspaceID)
    }
    inspectorSplit.inspector.onArrangeRadially = { [weak self] workspaceID in
      self?.arrangeInspectedWorkspaceRadially(workspaceID)
    }
    inspectorSplit.inspector.onDeleteWorkspace = { [weak self] workspaceID in
      self?.requestInspectedWorkspaceDeletion(workspaceID)
    }
    inspectorSplit.inspector.onMoveToRoom = { [weak self] workspaceID, roomID in
      self?.moveInspectedWorkspaceToRoom(workspaceID, destinationRoomID: roomID)
    }
    inspectorSplit.inspector.onMemberMove = { [weak self] workspaceID, nodeID, destinationID in
      self?.moveInspectedMember(nodeID, workspaceID: workspaceID, destinationID: destinationID)
    }
    let column = SidebarColumnController()
    let sidebarItem = NSSplitViewItem(viewController: column)
    sidebarItem.minimumThickness = 200
    sidebarItem.maximumThickness = 360
    sidebarItem.canCollapse = !isSidebarPinned
    sidebarItem.holdingPriority = .defaultLow
    sidebarItem.isCollapsed = !isSidebarPinned
    split.addSplitViewItem(sidebarItem)
    split.addSplitViewItem(NSSplitViewItem(viewController: canvas))
    split.splitView.dividerStyle = .thin
    split.splitView.autosaveName = "Mosaic.Sidebar"

    addChild(inspectorSplit)
    inspectorSplit.view.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(inspectorSplit.view)
    NSLayoutConstraint.activate([
      inspectorSplit.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      inspectorSplit.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      inspectorSplit.view.topAnchor.constraint(equalTo: view.topAnchor),
      inspectorSplit.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      view.widthAnchor.constraint(greaterThanOrEqualToConstant: 900),
      view.heightAnchor.constraint(greaterThanOrEqualToConstant: 600),
    ])
    installFocusSwitchHUD()

    splitController = split
    inspectorSplitController = inspectorSplit
    sidebarController = sidebar
    canvasController = canvas
    canvas.configureCanvasControls(canvasControlsPopover.controls)
    canvas.navigationIsInWindowToolbar = view.window?.toolbar?.isVisible == true
    if isSidebarPinned {
      embedSidebarInColumn()
    }
    applySidebarPinToSplit()
    applySidebarPinToChrome()
    applySplitDivider(theme: theme)
    DispatchQueue.main.async { [weak self] in
      self?.applySidebarPinToSplit()
    }
  }

  /// Presents sheets as child controllers covering the split, so they dim the
  /// whole window rather than sliding out of the title bar.
  private func openTaskReview(id: UUID, capability: String, url: PlannotatorReviewURL) async throws -> CanvasNodeID {
    guard let taskID = self.taskReviewRouter.taskID(for: id, capability: capability),
      let task = self.store.tasks.first(where: { $0.id == taskID })
    else { throw TaskReviewRouter.RouteError.invalidSource }
    let owner: CanvasNode?
    if let loaded = self.store.canvas.nodes[id: task.sessionTileID] {
      owner = loaded
    } else {
      owner = try await TaskStore.sessionOwner(taskID: task.id)
    }
    if owner?.agentTool == .pi {
      try self.piTasks.requireActive(task: task, owner: owner)
    } else if owner?.agentTool == .codex {
      try self.codexTasks.requireActive(task: task, owner: owner)
    } else if owner?.agentTool == .grok {
      try self.grokTasks.requireActive(task: task, owner: owner)
    } else if owner?.agentTool == .claude {
      try self.claudeTasks.requireActive(task: task, owner: owner)
    } else if owner?.agentTool == .generic {
      try self.genericTasks.requireActive(task: task, owner: owner)
    } else if owner?.agentTool == .kiro {
      try self.kiroTasks.requireActive(task: task, owner: owner)
    }
    let resolved = try self.taskReviewRouter.resolve(
      id: id, capability: capability, task: task, owner: owner, url: url
    )
    if let tileID = resolved.tileID {
      let matches: Bool
      if let loaded = self.store.canvas.nodes[id: tileID] {
        matches = loaded.taskReview?.taskID == taskID
      } else {
        matches = try await TaskStore.isReview(tileID, taskID: taskID)
      }
      guard matches else { throw TaskReviewRouter.RouteError.invalidSource }
      return tileID
    }
    let tileID = CanvasNodeID()
    if self.store.canvas.nodes[id: task.sessionTileID] != nil {
      self.store.send(.taskReviewReceived(id: tileID, taskID: taskID))
      guard self.store.canvas.nodes[id: tileID]?.taskReview?.taskID == taskID else {
        throw TaskReviewRouter.RouteError.invalidSource
      }
    } else {
      let context = try await TaskStore.reviewContext(taskID: taskID)
      guard let frame = TaskReviewPlacement.frame(
        nextTo: context.owner.frame, avoiding: context.nodes.map(\.frame)
      ) else { throw TaskSessionError.sessionUnavailable }
      let review = CanvasNode(id: tileID, kind: .web, title: "Review · " + task.title, frame: frame,
        workspaceID: context.owner.workspaceID, taskReview: TaskReviewBinding(taskID: task.id))
      try await TaskStore.insertReview(review, task: task, expectedOwner: context.owner)
      if self.store.canvas.nodes[id: task.sessionTileID] != nil {
        self.store.send(.taskReviewReceived(id: tileID, taskID: taskID))
      }
    }
    try self.webSessions.openReview(tileID, url: url)
    self.taskReviewRouter.commit(id: id, tileID: tileID, url: url)
    return tileID
  }

  private func openExplanation(taskID: UUID, capability: String, chartJSON: String) async throws -> (tileID: CanvasNodeID, url: String) {
    guard let task = store.tasks.first(where: { $0.id == taskID }) else {
      throw TaskReviewRouter.RouteError.invalidSource
    }
    let owner: CanvasNode?
    if let loaded = store.canvas.nodes[id: task.sessionTileID] {
      owner = loaded
    } else {
      owner = try await TaskStore.sessionOwner(taskID: task.id)
    }
    let configuration = try TaskSessionBinding.configuration(for: owner)
    switch configuration.tool {
    case .pi:
      try piTasks.requireConfirmed(task: task, owner: owner, capability: capability)
    case .codex:
      try codexTasks.requireBound(task: task, owner: owner, capability: capability)
    case .grok:
      try grokTasks.requireBound(task: task, owner: owner, capability: capability)
    case .claude:
      try claudeTasks.requireBound(task: task, owner: owner, capability: capability)
    case .kiro:
      try kiroTasks.requireBound(task: task, owner: owner, capability: capability)
    case .generic:
      try genericTasks.requireBound(task: task, owner: owner, capability: capability)
    default:
      throw TaskReviewRouter.RouteError.unsupportedSession(configuration.tool)
    }
    guard let directory = configuration.workingDirectory, !directory.isEmpty else {
      throw ExplanationChartError.missingDirectory
    }
    guard Data(chartJSON.utf8).count <= ExplanationChart.maxJSONBytes else {
      throw ExplanationChartError.chartTooLarge
    }
    let built = try await Task.detached { () throws -> (id: UUID, title: String, html: String) in
      let patch = try ExplanationDiff.capture(workingDirectory: directory)
      let prefix = ExplanationDiff.repositoryPrefix(workingDirectory: directory)
      let chart = try ExplanationChart.freeze(
        submission: Data(chartJSON.utf8),
        patch: patch,
        root: URL(fileURLWithPath: directory, isDirectory: true),
        repoPrefix: prefix
      )
      return (chart.id, chart.tileTitle, chart.pageHTML())
    }.value
    let page = try await explanationPages.publish(id: built.id, html: built.html)
    let tileID = CanvasNodeID()
    if store.canvas.nodes[id: task.sessionTileID] != nil {
      store.send(.explanationOpened(id: tileID, taskID: taskID, url: page.absoluteString, title: built.title))
      guard store.canvas.nodes[id: tileID] != nil else {
        explanationPages.remove(id: built.id)
        throw ExplanationChartError.placement(
          store.taskError ?? "No open space beside the task session.")
      }
      if let address = WebAddress(page.absoluteString) {
        webSessions.open(tileID, address: address)
      }
      if let roomID = store.roomID {
        showExplanationToast(title: built.title, roomID: roomID, tileID: tileID)
      }
    } else {
      do {
        let context = try await TaskStore.reviewContext(taskID: taskID)
        guard let frame = TaskReviewPlacement.frame(
          nextTo: context.owner.frame, avoiding: context.nodes.map(\.frame)
        ) else {
          throw ExplanationChartError.placement("No open space beside the task session.")
        }
        let node = CanvasNode(
          id: tileID, kind: .web, title: built.title, frame: frame,
          content: page.absoluteString, workspaceID: context.owner.workspaceID
        )
        try await TaskStore.insertExplanation(node, task: task, expectedOwner: context.owner)
        if store.canvas.nodes[id: task.sessionTileID] != nil {
          if store.canvas.nodes[id: tileID] == nil {
            store.send(.explanationOpened(id: tileID, taskID: taskID, url: page.absoluteString, title: built.title))
          }
          if store.canvas.nodes[id: tileID] != nil, let address = WebAddress(page.absoluteString) {
            webSessions.open(tileID, address: address)
          }
        }
        showExplanationToast(title: built.title, roomID: context.roomID, tileID: tileID)
      } catch {
        explanationPages.remove(id: built.id)
        throw error
      }
    }
    return (tileID, page.absoluteString)
  }

  /// Prime has no agent-side tool that names the plan, so the user picks the
  /// Markdown file. `plannotator-prime` then opens it against the Task's exact session.
  private func chooseMarkdownForPrimeReview(_ ownerID: CanvasNodeID) {
    guard let task = store.tasks.first(where: { $0.sessionTileID == ownerID }),
      let window = view.window
    else { return }
    let panel = NSOpenPanel()
    panel.canChooseFiles = true
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
    panel.prompt = "Review"
    if let directory = store.canvas.nodes[id: ownerID]?.agentConfiguration?.workingDirectory {
      panel.directoryURL = URL(fileURLWithPath: directory)
    }
    panel.beginSheetModal(for: window) { [weak self] response in
      guard response == .OK, let url = panel.url else { return }
      MainActor.assumeIsolated {
        guard let self else { return }
        do {
          try self.primeReviews.startReview(
            task: task, owner: self.store.canvas.nodes[id: ownerID], planPath: url.path)
        } catch {
          self.showStatusToast(error.localizedDescription, theme: MosaicTheme(tint: self.store.tint))
        }
      }
    }
  }

  private static let continueLog = Logger(subsystem: "com.stareraadaspace.mosaic", category: "ContinueInTask")

  /// See `ContinueInTaskCoordinator` for the order and why.
  private func continueInTask(from id: CanvasNodeID) {
    let coordinator = ContinueInTaskCoordinator(environment: continueInTaskEnvironment())
    Task { @MainActor in await coordinator.run(id) }
  }

  /// Cheap check for the tile menu: an agent runs in the tile and shows an
  /// exact conversation. Session files are only looked up on use.
  private func canContinueInTask(_ id: CanvasNodeID) -> Bool {
    guard let node = store.canvas.nodes[id: id], node.kind == .terminal || node.kind == .agent,
      !store.tasks.contains(where: { $0.sessionTileID == id }),
      let live = terminalSessions.liveAgent(for: id)
    else { return false }
    if let stored = node.agentConfiguration?.tool, stored != live.tool { return false }
    switch live.tool {
    case .grok, .codex, .claude, .pi: return live.sessionID != nil
    case .kiro: return true
    case .prime: return node.agentConfiguration.map { TaskSessionBinding.primeReference(for: $0) != nil } ?? false
    default: return false
    }
  }

  private func continueInTaskEnvironment() -> ContinueInTaskCoordinator.Environment {
    typealias Refusal = ContinueInTaskCoordinator.Refusal
    let theme = MosaicTheme(tint: store.tint)
    return .init(
      blocker: { [weak self] id in
        guard let self else { return .busy }
        if self.store.tasks.contains(where: { $0.sessionTileID == id }) { return .alreadyTask }
        if self.store.taskStart != nil || self.store.pendingTaskOwner != nil || self.continuingTaskOwner != nil {
          return .busy
        }
        if !self.terminalSessions.lingeringProcesses(for: id).isEmpty {
          return .lingering(self.store.canvas.nodes[id: id]?.agentTool)
        }
        return nil
      },
      conversation: { [weak self] id in
        guard let self else { return .failure(.noAgent) }
        return self.liveConversation(in: id)
      },
      preflight: { [weak self] configuration in
        guard let self, let directory = configuration.workingDirectory else { throw Refusal.changed }
        switch configuration.tool {
        case .grok: try self.grokTasks.checkDependencies(directory: directory)
        case .codex: try self.codexTasks.checkDependencies(directory: directory)
        case .claude: try self.claudeTasks.checkDependencies(directory: directory)
        case .kiro: try self.kiroTasks.checkDependencies(directory: directory)
        case .pi: try self.piTasks.checkDependencies(directory: directory)
        default: throw Refusal.unsupported(configuration.tool)
        }
      },
      confirm: { [weak self] tool in
        guard let self else { return false }
        let alert = NSAlert()
        alert.messageText = "Continue in Task?"
        alert.informativeText = "\(tool.title) restarts on this same conversation so Task reviews can reach it. "
          + "The conversation is kept; anything it is doing right now is stopped."
        alert.addButton(withTitle: "Restart and Enter Task")
        alert.addButton(withTitle: "Cancel")
        guard let window = self.view.window else { return alert.runModal() == .alertFirstButtonReturn }
        return await withCheckedContinuation { continuation in
          alert.beginSheetModal(for: window) { response in
            continuation.resume(returning: response == .alertFirstButtonReturn)
          }
        }
      },
      bind: { [weak self] id, configuration in
        guard let self else { return nil }
        self.store.send(.canvas(.bindHostedAgent(id, configuration)))
        guard let node = self.store.canvas.nodes[id: id],
          node.agentConfiguration?.sessionID == configuration.sessionID,
          node.agentConfiguration?.sessionFile == configuration.sessionFile
        else { return nil }
        return node
      },
      stop: { [weak self] id in
        guard let self else { return [] }
        return await self.terminalSessions.hangUp(for: id)
      },
      createTask: { [weak self] id, configuration in
        guard let self else { throw Refusal.changed }
        self.continuingTaskOwner = id
        defer { self.continuingTaskOwner = nil }
        // Binding renames a default "Terminal" tile after its agent; use that.
        let title = self.store.canvas.nodes[id: id]?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.store.send(.taskStartRequested(id))
        await self.store.send(.taskSubmitted(
          title: title.isEmpty ? configuration.tool.title : title,
          goal: "Continue this conversation as a Task.",
          sessionTileID: id, displayedConfiguration: configuration)).finish()
        if let task = self.store.tasks.first(where: { $0.sessionTileID == id }) { return task }
        let message = self.store.taskError ?? "The Task could not be created."
        self.store.send(.taskStartCancelled)
        throw TaskCreationFailure(message: message)
      },
      start: { [weak self] task, id in
        guard let self, let owner = self.store.canvas.nodes[id: id] else { throw Refusal.changed }
        switch owner.agentTool {
        case .grok: try self.grokTasks.start(task: task, owner: owner, recovering: true, continuing: true)
        case .codex: try self.codexTasks.start(task: task, owner: owner, recovering: true, continuing: true)
        case .claude: try self.claudeTasks.start(task: task, owner: owner, recovering: true, continuing: true)
        case .kiro: try self.kiroTasks.start(task: task, owner: owner, recovering: true, continuing: true)
        case .pi: try self.piTasks.start(task: task, owner: owner, recovering: true)
        default: throw Refusal.unsupported(owner.agentTool ?? .generic)
        }
        self.canvasController?.refreshTerminalSession(for: id)
      },
      rollBack: { [weak self] task, restored in
        await self?.store.send(.taskContinueRolledBack(task, restored: restored)).finish()
      },
      relaunch: { [weak self] id in
        guard let self, let node = self.store.canvas.nodes[id: id] else { return }
        let directory = node.agentConfiguration?.workingDirectory
        if let plan = AgentLaunch.plan(node: node, workingDirectory: directory) {
          self.terminalSessions.startOrReuse(for: id, workingDirectory: directory, startupCommand: plan.command)
        }
        self.canvasController?.refreshTerminalSession(for: id)
      },
      enter: { [weak self] id in
        guard let self else { return }
        let viewport = self.canvasController?.cameraViewport ?? self.store.canvas.viewport
        self.store.send(.taskImmersionRequested(ownerID: id, viewport: viewport))
      },
      setRestarting: { [weak self] id, restarting in
        self?.terminalSessions.setRestartingIntoTask(id, restarting)
        self?.canvasController?.refreshTerminalSession(for: id)
      },
      report: { [weak self] message in self?.showStatusToast(message, theme: theme) },
      log: { message in Self.continueLog.notice("\(message, privacy: .public)") }
    )
  }

  private struct TaskCreationFailure: LocalizedError {
    var message: String
    var errorDescription: String? { message }
  }

  /// The exact conversation running in a tile: the id the process shows, the
  /// session file that validates for it, and the folder. Never a stored
  /// guess: a stored id that the running process does not confirm is ignored.
  private func liveConversation(
    in id: CanvasNodeID
  ) -> Result<ContinueInTaskCoordinator.Conversation, ContinueInTaskCoordinator.Refusal> {
    guard let node = store.canvas.nodes[id: id], node.kind == .terminal || node.kind == .agent,
      let live = terminalSessions.liveAgent(for: id)
    else { return .failure(.noAgent) }
    let stored = node.agentConfiguration
    if let stored, stored.tool != live.tool { return .failure(.changed) }
    var configuration = stored ?? AgentTileConfiguration(tool: live.tool)
    let folders = [live.workingDirectory, stored?.workingDirectory].compactMap { $0 }
    switch live.tool {
    case .prime:
      guard let stored, TaskSessionBinding.primeReference(for: stored) != nil else {
        return .failure(.noExactID(.prime))
      }
      return .success(.init(configuration: stored, restarts: false))
    case .kiro:
      for folder in folders {
        if let reference = KiroTaskSessionReference.locate(pids: live.processIDs, workingDirectory: folder) {
          configuration.sessionID = reference.sessionID
          configuration.sessionFile = reference.sessionFile
          configuration.workingDirectory = folder
          return .success(.init(configuration: configuration, restarts: true))
        }
      }
      return .failure(.notOnDisk(.kiro))
    case .grok, .codex, .claude, .pi:
      guard let sessionID = live.sessionID else { return .failure(.noExactID(live.tool)) }
      for folder in folders {
        let file: String? = switch live.tool {
        case .grok: GrokTaskSessionReference.locate(sessionID: sessionID, workingDirectory: folder)?.sessionFile
        case .codex: CodexTaskSessionReference.locate(sessionID: sessionID, workingDirectory: folder)?.sessionFile
        case .claude: ClaudeTaskSessionReference.locate(sessionID: sessionID, workingDirectory: folder)?.sessionFile
        default: stored?.sessionID == sessionID ? stored?.sessionFile.flatMap { file in
          (try? PiTaskSessionReference(sessionID: sessionID, sessionFile: file, workingDirectory: folder)) != nil
            ? file : nil
        } : nil
        }
        if let file {
          configuration.sessionID = sessionID
          configuration.sessionFile = file
          configuration.workingDirectory = folder
          return .success(.init(configuration: configuration, restarts: true))
        }
      }
      return .failure(.notOnDisk(live.tool))
    default:
      return .failure(.unsupported(live.tool))
    }
  }

  private func launchPendingPiTask() {
    guard let id = store.taskLaunchRequested else { return }
    store.send(.taskLaunchConsumed)
    guard let task = store.tasks.first(where: { $0.id == id }),
      let owner = store.canvas.nodes[id: task.sessionTileID]
    else { return }
    do {
      if owner.agentTool == .codex {
        try codexTasks.start(task: task, owner: owner, recovering: false)
      } else if owner.agentTool == .grok {
        try grokTasks.start(task: task, owner: owner, recovering: false)
      } else if owner.agentTool == .claude {
        try claudeTasks.start(task: task, owner: owner, recovering: false)
      } else if owner.agentTool == .generic {
        try genericTasks.start(task: task, owner: owner, recovering: false)
      } else if owner.agentTool == .kiro {
        try kiroTasks.start(task: task, owner: owner, recovering: false)
      } else {
        try piTasks.start(task: task, owner: owner, recovering: false)
      }
      canvasController?.refreshTerminalSession(for: owner.id)
    } catch {
      terminalSessions.attention.report(.failed, for: owner.id, note: error.localizedDescription)
      showActionStatusToast(message: error.localizedDescription, actionTitle: "OK", theme: MosaicTheme(tint: store.tint)) {}
    }
  }

  private func presentWorkspaceEditorIfNeeded() {
    // Opening a sheet takes the "create controller" branch and never reads
    // the error field. Touch them every pass so Perception re-runs when git
    // fails — otherwise Create stays disabled and the form looks dead.
    _ = store.workspaceEditorError
    _ = store.worktreeSheetError
    _ = store.roomEditorError

    if let target = store.workspaceEditor, workspaceEditor == nil {
      let editor = WorkspaceEditorViewController(
        theme: MosaicTheme(tint: store.tint),
        defaultDirectory: target.defaultDirectory,
        allowsOpenAsNewRoom: target.allowsOpenAsNewRoom,
        transferSummary: target.transferSummary?.text,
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
            self.store.canvas.workspaces.contains(where: { $0.id == target.workspaceID })
          {
            // Shells and captures die with their tiles — done here because the
            // session stores live at this level, above the canvas.
            let doomed = Set(
              self.store.canvas.nodes
                .filter { $0.workspaceID == target.workspaceID }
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

    if let target = store.taskStart, taskStartSheet == nil, store.pendingTaskOwner == nil,
      continuingTaskOwner == nil {
      let availableOwners = TaskSessionBinding.availableOwners(
        in: Array(store.canvas.nodes), tasks: store.tasks
      )
      let sheet = TaskStartViewController(
        theme: MosaicTheme(tint: store.tint), owners: Array(availableOwners),
        sourceID: target.sourceTileID,
        workingDirectory: target.sourceTileID.flatMap { store.canvas.nodes[id: $0] }.flatMap {
          TileDirectory.resolvedLaunch(node: $0, workspaces: store.canvas.workspaceDomains, room: store.roomDirectory)
        } ?? TileDirectory.inherited(workspace: nil, room: store.roomDirectory)
          ?? FileManager.default.homeDirectoryForCurrentUser.path,
        onStartPi: { [weak self] title, goal, directory in
          guard let self else { return }
          do {
            try self.piTasks.checkDependencies(directory: directory)
            let resolved = try PiTaskRuntime.projectDirectory(directory)
            try self.piTasks.checkDependencies(directory: resolved)
            self.store.send(.taskPiSubmitted(title: title, goal: goal, workingDirectory: resolved))
          } catch { self.taskStartSheet?.showError(error.localizedDescription) }
        },
        onStartCodex: { [weak self] title, goal, directory in
          guard let self else { return }
          do {
            try self.codexTasks.checkDependencies(directory: directory)
            let resolved = try PiTaskRuntime.projectDirectory(directory)
            try self.codexTasks.checkDependencies(directory: resolved)
            self.store.send(.taskCodexSubmitted(title: title, goal: goal, workingDirectory: resolved))
          } catch { self.taskStartSheet?.showError(error.localizedDescription) }
        },
        onStartGrok: { [weak self] title, goal, directory in
          guard let self else { return }
          do {
            try self.grokTasks.checkDependencies(directory: directory)
            let resolved = try PiTaskRuntime.projectDirectory(directory)
            try self.grokTasks.checkDependencies(directory: resolved)
            self.store.send(.taskGrokSubmitted(title: title, goal: goal, workingDirectory: resolved))
          } catch { self.taskStartSheet?.showError(error.localizedDescription) }
        },
        onStartClaude: { [weak self] title, goal, directory in
          guard let self else { return }
          do {
            try self.claudeTasks.checkDependencies(directory: directory)
            let resolved = try PiTaskRuntime.projectDirectory(directory)
            try self.claudeTasks.checkDependencies(directory: resolved)
            self.store.send(.taskClaudeSubmitted(title: title, goal: goal, workingDirectory: resolved))
          } catch { self.taskStartSheet?.showError(error.localizedDescription) }
        },
        onStartKiro: { [weak self] title, goal, directory in
          guard let self else { return }
          do {
            try self.kiroTasks.checkDependencies(directory: directory)
            let resolved = try PiTaskRuntime.projectDirectory(directory)
            try self.kiroTasks.checkDependencies(directory: resolved)
            self.store.send(.taskKiroSubmitted(title: title, goal: goal, workingDirectory: resolved))
          } catch { self.taskStartSheet?.showError(error.localizedDescription) }
        },
        onStartGeneric: { [weak self] title, goal, directory, command in
          guard let self else { return }
          do {
            try self.genericTasks.checkDependencies(directory: directory, command: command)
            let resolved = try PiTaskRuntime.projectDirectory(directory)
            try self.genericTasks.checkDependencies(directory: resolved, command: command)
            self.store.send(.taskGenericSubmitted(
              title: title, goal: goal, workingDirectory: resolved, command: command))
          } catch { self.taskStartSheet?.showError(error.localizedDescription) }
        },
        onSubmit: { [weak self] title, goal, ownerID, configuration in
          self?.store.send(.taskSubmitted(
            title: title, goal: goal, sessionTileID: ownerID, displayedConfiguration: configuration
          ))
        },
        onCancel: { [weak self] in self?.store.send(.taskStartCancelled) }
      )
      install(sheet: sheet)
      taskStartSheet = sheet
    } else if store.taskStart == nil, let sheet = taskStartSheet {
      dismiss(sheet: sheet)
      taskStartSheet = nil
    }
    taskStartSheet?.showError(store.taskError)
    launchPendingPiTask()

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
        onUpNext: { [weak self] ids in
          self?.musicSession.setUpNext(ids)
        },
        onDismiss: { [weak self] in
          self?.store.send(.soundtrackPickerDismissed)
        }
      )
      install(sheet: picker)
      soundtrackPicker = picker
      picker.applyPlayback(progress: musicSession.progress, artwork: transportArtwork)
    } else if !store.isSoundtrackPickerPresented, let picker = soundtrackPicker {
      dismiss(sheet: picker)
      soundtrackPicker = nil
    }

    if let target = store.roomSettings, roomSettingsEditor == nil {
      let editor = RoomSettingsViewController(
        theme: MosaicTheme(tint: store.tint),
        name: target.name,
        directoryPath: target.directoryPath,
        isLobby: target.isLobby,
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
          Task { @MainActor in
            await self.closeSessions(forRoom: target.roomID)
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

    if let id = store.tileProfileTarget, agentIdentityPicker == nil {
      presentTileProfilePicker(for: id)
    } else if let point = store.agentIdentityPlacement, agentIdentityPicker == nil {
      presentAgentIdentityPicker(at: point)
    } else if store.agentIdentityPlacement == nil, store.tileProfileTarget == nil, let picker = agentIdentityPicker {
      dismiss(sheet: picker)
      agentIdentityPicker = nil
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

  /// Prominent arrival notice for a new explanation tile. Stays out of the
  /// keyboard focus path, and clicking View focuses (or switches rooms to) the tile.
  private func showExplanationToast(title: String, roomID: UUID, tileID: CanvasNodeID) {
    let theme = MosaicTheme(tint: store.tint)
    let host = hostViewForSheets()
    dismissExplanationToast()
    let card = MosaicToastView(
      message: title,
      systemImage: "arrow.triangle.branch",
      actionTitle: "View",
      actionStyle: .primary,
      dismissible: true
    )
    card.onAction = { [weak self] in
      guard let self else { return }
      self.dismissExplanationToast()
      self.store.send(.tileSelected(roomID: roomID, tileID: tileID))
    }
    card.onDismiss = { [weak self] in
      self?.dismissExplanationToast()
    }
    card.translatesAutoresizingMaskIntoConstraints = false
    host.addSubview(card)
    NSLayoutConstraint.activate([
      card.centerXAnchor.constraint(equalTo: host.centerXAnchor),
      card.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -20),
    ])
    card.apply(theme: theme)
    if let undo = undoToastView, undo.superview === host {
      host.addSubview(card, positioned: .above, relativeTo: undo)
    }
    explanationToastView = card
    let work = DispatchWorkItem { [weak self] in
      self?.dismissExplanationToast()
    }
    explanationToastDismissWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 12.0, execute: work)
  }

  private func dismissExplanationToast() {
    explanationToastDismissWork?.cancel()
    explanationToastDismissWork = nil
    explanationToastView?.removeFromSuperview()
    explanationToastView = nil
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
      taskStartSheet,
      worktreeSheet,
      soundtrackPicker,
      roomSettingsEditor,
      roomCloseConfirm,
      roomEditor,
      newItemSheet,
      agentIdentityPicker,
      tileDeleteSheet,
    ]
    for sheet in sheets.compactMap({ $0 }) where sheet.view.superview !== host {
      pin(sheet: sheet, to: host)
    }
    if let palette = jumpPalette, palette.view.superview !== host {
      pinPalette(palette, to: host)
    }
  }

  private func dismiss(sheet: MosaicSheetViewController) {
    sheet.view.removeFromSuperview()
    sheet.removeFromParent()
  }

  private func presentAgentIdentityPicker(at point: CanvasPoint) {
    guard agentIdentityPicker == nil, let roomID = store.roomID else { return }
    let theme = MosaicTheme(tint: store.tint)
    do {
      let profiles = try AppSettingsStore.loadAgentProfiles()
      let picker = AgentIdentityPickerViewController(
        theme: theme, profiles: profiles,
        onSubmit: { [weak self] profile in
          guard let self else { return }
          guard self.store.roomID == roomID else {
            throw NSError(domain: "Mosaic.AgentIdentity", code: 1,
              userInfo: [NSLocalizedDescriptionKey: "The room changed. Close this picker and try again."])
          }
          try AppSettingsStore.saveAgentProfile(profile)
          let configuration = AgentTileConfiguration(tool: .claude, profile: profile)
          self.dismissAgentIdentityPicker()
          self.store.send(.canvas(.createTile(kind: .agent, at: point,
            content: configuration.contentValue)))
        },
        onCancel: { [weak self] in self?.dismissAgentIdentityPicker() }
      )
      agentIdentityPicker = picker
      install(sheet: picker)
    } catch {
      store.send(.agentIdentityCancelled)
      showStatusToast("Could not load identities: \(error.localizedDescription)", theme: theme)
    }
  }

  private func presentTileProfilePicker(for id: CanvasNodeID) {
    guard let node = store.canvas.nodes[id: id], let roomID = store.roomID else {
      store.send(.agentIdentityCancelled)
      return
    }
    let theme = MosaicTheme(tint: store.tint)
    do {
      let picker = AgentIdentityPickerViewController(
        theme: theme, profiles: try AppSettingsStore.loadAgentProfiles(), tile: node,
        onSubmit: { [weak self] profile in
          guard let self else { return }
          guard self.store.roomID == roomID, self.store.canvas.nodes[id: id] != nil else {
            throw NSError(domain: "Mosaic.TileProfile", code: 1,
              userInfo: [NSLocalizedDescriptionKey: "This tile is no longer in the current room."])
          }
          try AppSettingsStore.saveAgentProfile(profile)
          self.store.send(.tileProfileSubmitted(profile))
        }, onCancel: { [weak self] in self?.dismissAgentIdentityPicker() },
        onRemove: { [weak self] in self?.store.send(.tileProfileSubmitted(nil)) }
      )
      agentIdentityPicker = picker
      install(sheet: picker)
    } catch {
      store.send(.agentIdentityCancelled)
      showStatusToast("Could not load profiles: \(error.localizedDescription)", theme: theme)
    }
  }

  private func dismissAgentIdentityPicker() {
    guard let picker = agentIdentityPicker else { return }
    dismiss(sheet: picker)
    agentIdentityPicker = nil
    store.send(.agentIdentityCancelled)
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
    let keep = Set(
      (store.undoStack.last?.split?.nodeIDs ?? [])
    )
    CanvasUndoSessionClose.closeRemoved(
      before: before,
      after: store.canvas.nodes,
      windowStreams: windowStreams,
      webSessions: webSessions,
      ignoring: keep
    )
  }

  /// Collapses or reveals the sidebar column. Not `toggleSidebar(_:)` — that
  /// only acts on an `NSSplitViewItem` with sidebar *behavior*, and ours is a
  /// plain item on purpose (the system sidebar material showed through as a
  /// grey frame around the floating panel). Reached from the View menu via
  /// the responder chain. No-ops while pinned.
  @objc public func toggleMosaicSidebar(_ sender: Any?) {
    guard !isSidebarPinned else { return }
    canvasControlsPopover.close()
    setSidebarOverlayExpanded(!isSidebarOverlayExpanded, animated: true)
  }

  public func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
    switch menuItem.action {
    case #selector(mosaicArrangeWorkspaceRadially(_:)):
      return canArrangeInspectedWorkspaceRadially
    case #selector(toggleMosaicInspector(_:)):
      menuItem.title = inspectorSplitController?.isInspectorPresented == true
        ? "Hide Inspector" : "Show Inspector"
      return canToggleInspector
    case #selector(toggleMosaicSidebar(_:)):
      // TODO: localize once a String Catalog is in place.
      menuItem.title = isSidebarPinned ? "Sidebar Pinned" : "Toggle Sidebar"
      return !isSidebarPinned && !store.canvas.isPresentingTask
    case #selector(mosaicZoomIn(_:)), #selector(mosaicZoomOut(_:)),
      #selector(mosaicMoveToOpenSpace(_:)), #selector(mosaicFit(_:)):
      return !store.canvas.isPresentingMaximize && !store.canvas.isPresentingTask
    case #selector(mosaicToggleMaximize(_:)):
      return true
    case #selector(mosaicTogglePopOut(_:)):
      guard let id = store.canvas.focusedNodeID ?? store.canvas.selection.first else {
        menuItem.title = "Open in New Window"
        return false
      }
      let isOut = store.poppedOutTiles[id] != nil
      menuItem.title = isOut ? "Return to Canvas" : "Open in New Window"
      return !store.isAppLocked && (isOut || canPopOut(id))
    case #selector(mosaicNew(_:)):
      return store.phase == .ready
        && store.roomID != nil
        && !store.isAppLocked
        && !store.isModalSheetPresented
       
    case #selector(mosaicConnectAsNewWorkspace(_:)):
      return store.phase == .ready
        && store.roomID != nil
        && !store.isAppLocked
        && !store.isModalSheetPresented
        && !store.canvas.selection.isEmpty
       
    case #selector(mosaicSwitchTile(_:)):
      return canSwitchFocus
    case #selector(mosaicToggleOverview(_:)):
      return canToggleOverview
    case #selector(mosaicJumpPalette(_:)):
      return canOpenJumpPalette
    case #selector(mosaicGoHome(_:)):
      return canGoHome
    case #selector(mosaicCloseTile(_:)):
      // A pop-out window renames it while it is key.
      menuItem.title = "Close Tile"
      return canCloseTile
    default:
      return true
    }
  }

  private var canToggleInspector: Bool {
    store.phase == .ready && !store.isAppLocked
      && !store.isModalSheetPresented && !store.canvas.isPresentingMaximize
      && !store.canvas.isPresentingTask && store.overview == nil
  }

  @objc public func toggleMosaicInspector(_ sender: Any?) {
    guard canToggleInspector, let inspectorSplitController else { return }
    refreshInspector()
    inspectorSplitController.setInspectorPresented(!inspectorSplitController.isInspectorPresented)
    view.window?.toolbar?.validateVisibleItems()
  }

  /// Window chrome is separate from canvas controls. Full-height Inspector
  /// material and the tracking separator are owned by AppKit, not a drawn panel.
  public func configureWindowChrome(_ window: NSWindow) {
    window.styleMask.insert(.fullSizeContentView)
    window.toolbarStyle = .unified
    let toolbar = NSToolbar(identifier: "Mosaic.MainWindow.Toolbar")
    toolbar.delegate = self
    toolbar.displayMode = .iconOnly
    toolbar.allowsUserCustomization = false
    window.toolbar = toolbar
    toolbarVisibilityObservation = toolbar.observe(\.isVisible, options: [.initial, .new]) { [weak self] toolbar, _ in
      // AppKit toolbar mutations are confined to the UI thread.
      MainActor.assumeIsolated {
        self?.canvasController?.navigationIsInWindowToolbar = toolbar.isVisible
        if !toolbar.isVisible {
          self?.canvasControlsPopover.close()
          self?.soundtrackPopover.close()
        }
      }
    }
    refreshToolbarContents()
  }

  private var canShowCanvasControls: Bool {
    store.phase == .ready && store.roomID != nil && !store.isAppLocked
      && !store.isModalSheetPresented
      && !store.canvas.isPresentingMaximize && !store.canvas.isPresentingTask && store.overview == nil
  }

  @objc public func mosaicRoomInfo(_ sender: Any?) {
    guard canShowCanvasControls, let roomID = store.roomID else { return }
    canvasControlsPopover.close()
    soundtrackPopover.close()
    setSidebarOverlayExpanded(false, animated: false)
    store.send(.roomSettingsTapped(roomID: roomID))
  }

  @objc public func mosaicCanvasSettings(_ sender: Any?) {
    guard canShowCanvasControls, let toolbar = view.window?.toolbar, toolbar.isVisible,
      let item = toolbar.items.first(where: { $0.itemIdentifier == .mosaicCanvas })
    else { return }
    soundtrackPopover.close()
    if canvasControlsPopover.isShown {
      canvasControlsPopover.close()
    } else {
      setSidebarOverlayExpanded(false, animated: false)
      refreshToolbarContents()
      canvasPopoverRoomID = store.roomID
      canvasControlsPopover.show(relativeTo: item)
    }
  }

  private func refreshToolbarContents() {
    if !canShowCanvasControls || store.soundtrack == nil { soundtrackPopover.close() }
    let toolbar = view.window?.toolbar
    if let roomButton = toolbar?.items.first(where: { $0.itemIdentifier == .mosaicRooms })?.view as? NSButton {
      let name = store.roomName.flatMap { $0.isEmpty ? nil : $0 } ?? "Rooms"
      if roomButton.title != name { roomButton.title = name }
      roomButton.setAccessibilityLabel("Rooms: \(name)")
      roomButton.toolTip = isSidebarPinned ? "\(name) — Rooms are pinned" : "\(name) — Show or Hide Rooms (⌘\\)"
      roomButton.state = isSidebarPinned || isSidebarOverlayExpanded ? .on : .off
    }
    let zoom = "\(Int((store.canvas.viewport.zoom * 100).rounded()))%"
    if let zoomButton = toolbar?.items.first(where: { $0.itemIdentifier == .mosaicCanvas })?.view as? NSButton,
      zoomButton.title != zoom {
      zoomButton.title = zoom
    }
    canvasControlsPopover.controls.apply(theme: MosaicTheme(tint: store.tint))
    canvasControlsPopover.controls.update(
      backgroundStyle: store.canvas.backgroundStyle, zoom: store.canvas.viewport.zoom,
      nodeCount: store.canvas.nodes.count, selectionCount: store.canvas.selection.count
    )
    if canvasControlsPopover.isShown,
      !canShowCanvasControls || canvasPopoverRoomID != store.roomID {
      canvasControlsPopover.close()
    }
    toolbar?.validateVisibleItems()
  }

  /// Pin / unpin the sidebar for this session. Pinned: column stays open and
  /// cannot collapse via button, gesture, or menu.
  @objc public func toggleSidebarPin(_ sender: Any? = nil) {
    if isSidebarPinned {
      isSidebarPinned = false
      settingsDependencies.yield { try? AppSettingsStore.setSidebarPinned(false) }
      detachSidebarFromColumn()
      applySidebarPinToSplit()
      setSidebarOverlayExpanded(true, animated: false)
    } else {
      setSidebarOverlayExpanded(false, animated: false)
      isSidebarPinned = true
      settingsDependencies.yield { try? AppSettingsStore.setSidebarPinned(true) }
      embedSidebarInColumn()
      applySidebarPinToSplit()
    }
    applySidebarPinToChrome()
  }

  @objc public func mosaicZoomIn(_ sender: Any?) {
    canvasController?.performSteppedZoom(direction: .inward)
  }

  @objc public func mosaicZoomOut(_ sender: Any?) {
    canvasController?.performSteppedZoom(direction: .outward)
  }

  @objc public func mosaicToggleMaximize(_ sender: Any?) {
    toggleMaximizeFromKeyboard()
  }

  @objc public func mosaicNew(_ sender: Any?) {
    guard canvasKeyboardShortcutsAreAvailable() else { return }
    openNewItemSheet()
  }

  @objc public func mosaicConnectAsNewWorkspace(_ sender: Any?) {
    guard canvasKeyboardShortcutsAreAvailable() else { return }
    connectSelectionAsNewWorkspace()
  }

  private func openNewItemSheet() {
    guard store.phase == .ready, store.roomID != nil, !store.isAppLocked else { return }
    let point = canvasController?.cameraViewport?.center ?? store.canvas.viewport.center
    store.send(.newItemTapped(at: point))
  }

  @objc public func mosaicMoveToOpenSpace(_ sender: Any?) {
    performMoveToOpenSpaceFromKeyboard()
  }

  @objc public func mosaicArrangeWorkspaceRadially(_ sender: Any?) {
    guard case let .workspace(subject) = store.inspectorSubject else { return }
    arrangeInspectedWorkspaceRadially(subject.value.id)
  }

  @objc public func mosaicFit(_ sender: Any?) {
    performFitFromKeyboard()
  }

  @objc public func mosaicSwitchTile(_ sender: Any?) {
    guard canSwitchFocus else { return }
    performFocusBounce()
  }

  @objc public func mosaicToggleOverview(_ sender: Any?) {
    overviewPeeking = false
    toggleOverviewFromKeyboard()
  }

  @objc public func mosaicJumpPalette(_ sender: Any?) {
    toggleJumpPaletteFromKeyboard()
  }

  @objc public func mosaicGoHome(_ sender: Any?) {
    goHomeFromChrome()
  }

  @objc public func mosaicCloseTile(_ sender: Any?) {
    guard canvasKeyboardShortcutsAreAvailable() else { return }
    closeTileFromKeyboard()
  }

  private var canGoHome: Bool {
    canvasKeyboardShortcutsAreAvailable() && store.outline.contains(where: \.isLobby)
  }

  private var canCloseTile: Bool {
    canvasKeyboardShortcutsAreAvailable()
      && !store.isAppLocked
      && (store.canvas.focusedNodeID ?? store.canvas.selection.first) != nil
  }

  private func goHomeFromChrome() {
    guard canGoHome else { return }
    store.send(.goHomeTapped)
  }

  @objc public func mosaicSoundtrack(_ sender: Any?) {
    openSoundtrackPickerFromKeyboard()
  }

  private func openSoundtrackPickerFromKeyboard() {
    guard !store.isSoundtrackPickerPresented else { return }
    soundtrackPopover.close()
    store.send(.soundtrackPickerTapped)
  }

  @objc public func mosaicNowPlaying(_ sender: Any?) {
    guard canShowCanvasControls else { return }
    canvasControlsPopover.close()
    setSidebarOverlayExpanded(false, animated: false)
    guard store.soundtrack != nil else {
      openSoundtrackPickerFromKeyboard()
      return
    }
    guard let toolbar = view.window?.toolbar, toolbar.isVisible,
      let item = toolbar.items.first(where: { $0.itemIdentifier == .mosaicSoundtrack })
    else { return }
    if soundtrackPopover.isShown { soundtrackPopover.close() }
    else {
      refreshSoundtrackPopover()
      soundtrackPopover.show(relativeTo: item)
    }
  }

  @objc public func mosaicLock(_ sender: Any?) {
    MosaicLockFlag.isLocked = true
    store.send(.lockMosaic())
  }

  public func pauseRoomMusic() {
    musicSession.pause()
  }

  public func liveSessionCensus() -> LiveSessionCensus {
    LiveSessionCensus.of(nodes: store.canvas.nodes, isRunning: terminalSessions.isRunning)
  }

  public func persistForTermination() async -> Bool {
    captureRunningAgentSessions()
    store.send(.prepareForTermination)
    guard let roomID = store.roomID else { return true }
    let viewport = store.overview?.originViewport ?? store.canvas.viewport
    do {
      try await RoomStore.persistCanvas(
        roomID: roomID,
        viewport: viewport,
        backgroundStyle: store.canvas.backgroundStyle,
        workspaces: store.canvas.workspaceDomains,
        workspacePresentations: store.canvas.workspacePresentations,
        nodes: Array(store.canvas.nodes),
        pruneMissingWorkspaces: true
      )
      return true
    } catch {
      return false
    }
  }

  public func tearDownSessions() {
    piTasks.removeLaunchFiles()
    codexTasks.removeLaunchFiles()
    grokTasks.removeLaunchFiles()
    claudeTasks.removeLaunchFiles()
    genericTasks.removeLaunchFiles()
    kiroTasks.removeLaunchFiles()
    primeReviews.cancelAll()
    taskReviewRouter.disable()
    explanationPages.stop()
    dismissExplanationToast()
    terminalSessions.closeAll()
    windowStreams.closeAll()
    webSessions.closeAll()
  }

  private func captureRunningAgentSessions() {
    let locator = AgentSessionLocator()
    var bound = Set(store.canvas.nodes.compactMap(\.agentConfiguration?.sessionID))
    for node in store.canvas.nodes {
      if node.kind != .terminal && node.kind != .agent { continue }
      if node.agentConfiguration?.requiresExplicitResume == true { continue }
      var excluding = bound
      if let owned = node.agentConfiguration?.sessionID {
        excluding.remove(owned)
      }

      if let hosted = terminalSessions.hostedAgent(
        for: node.id,
        excluding: excluding,
        locator: locator
      ) {
        store.send(.canvas(.bindHostedAgent(node.id, hosted)))
        if let sessionID = hosted.sessionID {
          bound.insert(sessionID)
        }
        continue
      }

      if node.agentConfiguration?.sessionID != nil { continue }
      guard node.kind == .agent, let tool = node.agentTool else { continue }
      let directory = TileDirectory.inherited(
        node: node,
        workspaces: store.canvas.workspaces.map(\.workspace),
        room: store.roomDirectory
      )
      let found: UUID?
      switch tool {
      case .grok:
        found =
          locator.runningGrokSessionID(workingDirectory: directory, excluding: bound)
          ?? locator.newestGrokSessionID(
            workingDirectory: directory,
            excluding: bound,
            createdAfter: Date().addingTimeInterval(-AgentSessionLocator.adoptionWindow)
          )
      case .codex:
        found = locator.latestAdoptableCodexSessionID(
          workingDirectory: directory,
          excluding: bound
        )
      case .claude, .pi, .prime, .kiro, .generic:
        found = nil
      }
      if let found {
        let cwd = tool == .grok ? locator.grokWorkingDirectory(containing: found) : directory
        let configuration = AgentTileConfiguration(
          tool: tool,
          sessionID: found,
          workingDirectory: cwd == directory ? nil : cwd
        )
        store.send(.canvas(.bindHostedAgent(node.id, configuration)))
        bound.insert(found)
      }
    }
  }

  private func applySoundtrackPoster(_ soundtrack: RoomSoundtrack?) {
    posterLoader.apply(soundtrack) { [weak self] image in
      self?.canvasController?.soundtrackPoster = image
    }
  }

  private func refreshAttentionPill() {
    let waiting = terminalSessions.attention.allWaitingIDs()
    applyAttentionPill(waiting: waiting)
    refreshWaitingElsewhere(from: waiting)
  }

  private func activatePathFocus() {
    guard let focus = store.pathFocus else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(focus.path, forType: .string)
    canvasController?.onStatusMessage?("Copied")
    if let id = store.canvas.focusedNodeID,
      let node = store.canvas.nodes[id: id],
      node.kind.carriesProcess
    {
      _ = try? terminalSessions.sendInput(for: id, text: focus.path, submit: false)
    }
  }

  private func applyAttentionPill(waiting: [CanvasNodeID]) {
    let titles = Self.waitingTitles(
      waiting: waiting,
      loaded: Array(store.canvas.nodes),
      elsewhere: waitingElsewhere
    )
    let next = terminalSessions.attention.nextWaitingID(in: waiting, after: store.canvas.focusedNodeID)
    let profile = next.flatMap { id in
      if let node = store.canvas.nodes[id: id] { return node.effectiveProfile }
      return waitingElsewhere.first(where: { $0.id == id.rawValue })?.profile
    }
    let nextTitle = next.flatMap { id in
      Self.waitingTitles(waiting: [id], loaded: Array(store.canvas.nodes), elsewhere: waitingElsewhere).first
    }
    canvasController?.applyAttention(count: waiting.count, titles: titles, nextProfile: profile, nextTitle: nextTitle)
  }

  private func refreshWaitingElsewhere(from waiting: [CanvasNodeID]) {
    let loaded = Set(store.canvas.nodes.map(\.id))
    waitingElsewhere.removeAll { loaded.contains(CanvasNodeID(rawValue: $0.id)) }
    let remoteIDs = waiting.filter { !loaded.contains($0) }.map(\.rawValue)
    let known = waitingElsewhere.map(\.id)
    guard remoteIDs != known else { return }
    guard !remoteIDs.isEmpty else {
      waitingElsewhere = []
      return
    }
    Task { @MainActor [weak self] in
      guard let self else { return }
      let records = (try? await RoomStore.tiles(ids: remoteIDs)) ?? []
      self.waitingElsewhere = records
      self.applyAttentionPill(waiting: self.terminalSessions.attention.allWaitingIDs())
    }
  }

  private func jumpNextWaiting() {
    let waiting = terminalSessions.attention.allWaitingIDs()
    let next = terminalSessions.attention.nextWaitingID(
      in: waiting,
      after: store.canvas.focusedNodeID
    )
    guard let next else { return }
    terminalSessions.attention.focus(for: next)
    // A tile in its own window is answered there, whichever room it is from.
    if popOutWindows.focus(next) { return }
    let loaded = Set(store.canvas.nodes.map(\.id))
    if let jump = Self.waitingJump(id: next, loaded: loaded, elsewhere: waitingElsewhere) {
      switch jump {
      case .local:
        store.send(.canvas(.focusTile(next, fit: true)))
      case let .elsewhere(roomID, tileID):
        store.send(.tileSelected(roomID: roomID, tileID: tileID))
      }
      return
    }
    Task { @MainActor [weak self] in
      guard let self else { return }
      let records = (try? await RoomStore.tiles(ids: [next.rawValue])) ?? []
      guard let record = records.first else { return }
      self.store.send(.tileSelected(roomID: record.roomID, tileID: next))
    }
  }

  enum WaitingJump: Equatable {
    case local(CanvasNodeID)
    case elsewhere(roomID: UUID, tileID: CanvasNodeID)
  }

  static func waitingJump(
    id: CanvasNodeID,
    loaded: Set<CanvasNodeID>,
    elsewhere: [RoomStore.TileJumpRecord]
  ) -> WaitingJump? {
    if loaded.contains(id) { return .local(id) }
    guard let record = elsewhere.first(where: { $0.id == id.rawValue }) else { return nil }
    return .elsewhere(roomID: record.roomID, tileID: id)
  }

  static func waitingTitles(
    waiting: [CanvasNodeID],
    loaded: [CanvasNode],
    elsewhere: [RoomStore.TileJumpRecord]
  ) -> [String] {
    waiting.compactMap { id in
      if let node = loaded.first(where: { $0.id == id }) {
        return node.profileTitle
      }
      guard let record = elsewhere.first(where: { $0.id == id.rawValue }) else { return nil }
      let original = record.title.isEmpty ? record.kind.rawValue.capitalized : record.title
      let title = record.profile?.title(for: original) ?? original
      return record.roomName.isEmpty ? title : "\(title) — \(record.roomName)"
    }
  }

  /// How long Option must stay down after the first Tab before the HUD
  /// opens. A quicker tap is a bounce.
  static let focusSwitchHoldDelay: TimeInterval = 0.22

  private var canSwitchFocus: Bool {
    guard canvasKeyboardShortcutsAreAvailable(), !store.isAppLocked else { return false }
    guard let roomID = store.roomID else { return false }
    var ids = store.focusMRU.ids(in: roomID).filter { store.canvas.nodes[id: $0] != nil }
    let hidden = WorkspaceHubProjection.hiddenMemberIDs(
      workspaces: store.canvas.workspaceDomains,
      nodes: Array(store.canvas.nodes),
      revealedIDs: store.revealedWorkspaceMemberIDs
    )
    ids.removeAll { hidden.contains($0) }
    return ids.count >= 2
  }

  /// keyDown / keyUp / flagsChanged for ⌥Tab. keyDown of the chord itself
  /// is parsed as `.switchFocus` and handled with the other chrome chords;
  /// this catches Tab-up (tap), Option-up (commit), and Esc (cancel).
  private func handleFocusSwitchEvent(_ event: NSEvent) -> Bool {
    if event.type == .keyDown, store.focusWalk != nil {
      let isEscape = event.keyCode == 53 || event.charactersIgnoringModifiers == "\u{1b}"
      if isEscape {
        dismissFocusSwitch(commit: false)
        return true
      }
    }
    if event.type == .keyUp {
      let isTab = event.keyCode == 48 || event.charactersIgnoringModifiers == "\t"
      guard isTab, focusSwitchPending, store.focusWalk == nil else { return false }
      finishPendingFocusSwitchTap()
      return true
    }
    if event.type == .flagsChanged {
      let optionDown = event.modifierFlags
        .intersection(.deviceIndependentFlagsMask)
        .contains(.option)
      if !optionDown {
        handleFocusSwitchOptionReleased()
      }
      return false
    }
    return false
  }

  private func handleFocusSwitchKeyDown() {
    guard canvasKeyboardShortcutsAreAvailable() else { return }
    if store.focusWalk != nil {
      store.send(.mru(.walkStep))
      glideToWalkHighlight()
      return
    }
    guard !focusSwitchPending else { return }
    focusSwitchPending = true
    let work = DispatchWorkItem { [weak self] in
      self?.beginFocusWalk()
    }
    focusSwitchHoldWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.focusSwitchHoldDelay, execute: work)
  }

  private func finishPendingFocusSwitchTap() {
    focusSwitchHoldWork?.cancel()
    focusSwitchHoldWork = nil
    focusSwitchPending = false
    performFocusBounce()
  }

  private func handleFocusSwitchOptionReleased() {
    if store.focusWalk != nil {
      dismissFocusSwitch(commit: true)
      return
    }
    if focusSwitchPending {
      finishPendingFocusSwitchTap()
    }
  }

  private func beginFocusWalk() {
    guard focusSwitchPending, store.focusWalk == nil else { return }
    focusSwitchPending = false
    focusSwitchHoldWork = nil
    let viewport = canvasController?.cameraViewport ?? store.canvas.viewport
    store.send(.mru(.walkStart(viewport: viewport)))
    guard store.focusWalk != nil else { return }
    glideToWalkHighlight()
    refreshFocusSwitchHUD()
  }

  private func performFocusBounce() {
    store.send(.mru(.bounce))
    glideToFocusedTile()
  }

  private func dismissFocusSwitch(commit: Bool) {
    focusSwitchHoldWork?.cancel()
    focusSwitchHoldWork = nil
    focusSwitchPending = false
    guard store.focusWalk != nil else {
      refreshFocusSwitchHUD()
      return
    }
    if commit {
      store.send(.mru(.walkCommit))
      glideToFocusedTile()
    } else if let origin = store.focusWalk?.originViewport {
      canvasController?.moveCamera(
        to: origin,
        duration: CanvasFeature.keyboardZoomDuration
      )
      store.send(.mru(.walkCancel))
    } else {
      store.send(.mru(.walkCancel))
    }
    refreshFocusSwitchHUD()
  }

  private func glideToWalkHighlight() {
    guard let id = store.focusWalk?.highlightedID else { return }
    glideToTile(id)
  }

  private func glideToFocusedTile() {
    guard let id = store.canvas.focusedNodeID else { return }
    glideToTile(id)
  }

  private func glideToTile(_ id: CanvasNodeID) {
    guard !store.canvas.isPresentingMaximize, !store.canvas.isPresentingTask else { return }
    guard let node = store.canvas.nodes[id: id] else { return }
    let start = canvasController?.cameraViewport ?? store.canvas.viewport
    let target = CanvasViewport(center: node.frame.center, zoom: start.zoom).clamped()
    guard target != start else { return }
    canvasController?.moveCamera(
      to: target,
      duration: CanvasFeature.keyboardZoomDuration
    )
  }

  private var canToggleOverview: Bool {
    guard canvasKeyboardShortcutsAreAvailable(), !store.isAppLocked else { return false }
    if store.overview != nil { return true }
    let scene = WorkspaceHarnessGeometry.resolve(
      workspaces: store.canvas.workspaceDomains,
      nodes: Array(store.canvas.nodes)
    )
    return !WorkspaceHubProjection.overviewLayout(
      workspaces: store.canvas.workspaceDomains,
      nodes: Array(store.canvas.nodes),
      expandedLayouts: scene.expandedLayouts
    ).bounds.isEmpty
  }

  private var canOpenJumpPalette: Bool {
    guard store.phase == .ready, store.roomID != nil, !store.isAppLocked else {
      return false
    }
    if store.isJumpPalettePresented { return true }
    return !store.isModalSheetPresented
  }

  enum JumpPaletteCommit: Equatable {
    case jump
    case maximize
  }

  /// Return flies in. ⌘↩ maximizes. The search field never sees ⌘↩ as
  /// `insertNewline`, so this has to be intercepted here.
  static func jumpPaletteCommit(from event: NSEvent) -> JumpPaletteCommit? {
    guard event.type == .keyDown else { return nil }
    let isReturn = event.keyCode == 36 || event.keyCode == 76
      || event.charactersIgnoringModifiers == "\r"
      || event.charactersIgnoringModifiers == "\n"
    guard isReturn else { return nil }
    let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
    if flags.contains(.option) || flags.contains(.control) { return nil }
    return flags.contains(.command) ? .maximize : .jump
  }

  private func handleJumpPaletteEvent(_ event: NSEvent) -> Bool {
    guard store.isJumpPalettePresented, event.type == .keyDown else { return false }
    let isEscape = event.keyCode == 53 || event.charactersIgnoringModifiers == "\u{1b}"
    if isEscape {
      store.send(.jumpPalette(.dismissed))
      return true
    }
    if Self.canvasChromeChord(from: event) == .jumpPalette {
      store.send(.jumpPalette(.dismissed))
      return true
    }
    if let commit = Self.jumpPaletteCommit(from: event) {
      jumpPalette?.confirmHighlighted(fullscreen: commit == .maximize)
      return true
    }
    return false
  }

  private func toggleJumpPaletteFromKeyboard() {
    if store.isJumpPalettePresented {
      store.send(.jumpPalette(.dismissed))
      return
    }
    guard canOpenJumpPalette else { return }
    if store.focusWalk != nil {
      dismissFocusSwitch(commit: false)
    }
    store.send(.jumpPalette(.opened))
  }

  private func presentJumpPaletteIfNeeded() {
    if store.isJumpPalettePresented, jumpPalette == nil {
      let palette = JumpPaletteViewController(
        theme: MosaicTheme(tint: store.tint),
        onPick: { [weak self] pick in
          self?.store.send(.jumpPalette(.pick(pick)))
        },
        onCancel: { [weak self] in
          self?.store.send(.jumpPalette(.dismissed))
        }
      )
      addChild(palette)
      pinPalette(palette, to: hostViewForSheets())
      jumpPalette = palette
      applyJumpPaletteCatalog(to: palette)
      loadJumpPaletteElsewhere(into: palette)
      palette.viewDidAppear()
    } else if store.isJumpPalettePresented, let palette = jumpPalette {
      palette.apply(theme: MosaicTheme(tint: store.tint))
      applyJumpPaletteCatalog(to: palette)
    } else if !store.isJumpPalettePresented, let palette = jumpPalette {
      palette.view.removeFromSuperview()
      palette.removeFromParent()
      jumpPalette = nil
      jumpPaletteElsewhere = []
    }
  }

  private func applyJumpPaletteCatalog(to palette: JumpPaletteViewController) {
    let items = JumpPaletteAssembly.items(
      nodes: store.canvas.nodes,
      workspaces: store.canvas.workspaceDomains,
      includeWorkspaceHubs: true,
      loadedRoomID: store.roomID,
      outline: store.outline,
      attention: terminalSessions.attention,
      elsewhere: jumpPaletteElsewhere
    )
    palette.apply(items: items)
  }

  private func loadJumpPaletteElsewhere(into palette: JumpPaletteViewController) {
    let waiting = terminalSessions.attention.allWaitingIDs()
    let loaded = Set(store.canvas.nodes.map(\.id))
    let remoteIDs = waiting.filter { !loaded.contains($0) }.map(\.rawValue)
    guard !remoteIDs.isEmpty else { return }
    Task { @MainActor [weak self, weak palette] in
      guard let self, let palette, self.jumpPalette === palette else { return }
      let elsewhere = (try? await RoomStore.tiles(ids: remoteIDs)) ?? []
      guard self.jumpPalette === palette else { return }
      self.jumpPaletteElsewhere = elsewhere
      self.applyJumpPaletteCatalog(to: palette)
    }
  }

  private func pinPalette(_ palette: JumpPaletteViewController, to host: NSView) {
    palette.view.translatesAutoresizingMaskIntoConstraints = false
    palette.view.removeFromSuperview()
    host.addSubview(palette.view)
    NSLayoutConstraint.activate([
      palette.view.leadingAnchor.constraint(equalTo: host.leadingAnchor),
      palette.view.trailingAnchor.constraint(equalTo: host.trailingAnchor),
      palette.view.topAnchor.constraint(equalTo: host.topAnchor),
      palette.view.bottomAnchor.constraint(equalTo: host.bottomAnchor),
    ])
    host.window?.makeFirstResponder(palette)
  }

  private func handleOverviewEvent(_ event: NSEvent) -> Bool {
    if overviewPeeking, event.type == .keyUp {
      let isO = event.charactersIgnoringModifiers?.lowercased() == "o"
      if isO {
        finishOverviewPeek()
        return true
      }
    }
    if overviewPeeking, event.type == .flagsChanged {
      let optionDown = event.modifierFlags
        .intersection(.deviceIndependentFlagsMask)
        .contains(.option)
      if !optionDown {
        finishOverviewPeek()
      }
      return false
    }
    guard store.overview != nil, !store.isJumpPalettePresented, event.type == .keyDown else {
      return false
    }
    let isEscape = event.keyCode == 53 || event.charactersIgnoringModifiers == "\u{1b}"
    guard isEscape else { return false }
    overviewPeeking = false
    exitOverviewRestoring()
    return true
  }

  private func beginOverviewFromKeyboard() {
    guard canToggleOverview else { return }
    if store.overview != nil {
      if overviewPeeking { return }
      overviewPeeking = false
      exitOverviewRestoring()
      return
    }
    toggleOverviewFromKeyboard()
    guard store.overview != nil else { return }
    overviewPeeking = true
    overviewPeekBegan = ProcessInfo.processInfo.systemUptime
  }

  private func finishOverviewPeek() {
    guard overviewPeeking else { return }
    let held = ProcessInfo.processInfo.systemUptime - overviewPeekBegan
    overviewPeeking = false
    if !Self.shouldLockOverview(held: held) {
      exitOverviewRestoring()
    }
  }

  static func shouldLockOverview(held: TimeInterval) -> Bool {
    held < focusSwitchHoldDelay
  }

  private func toggleOverviewFromKeyboard() {
    guard canToggleOverview else { return }
    if store.focusWalk != nil {
      dismissFocusSwitch(commit: false)
    }
    let viewport = canvasController?.cameraViewport ?? store.canvas.viewport
    if store.overview != nil {
      exitOverviewRestoring()
      return
    }
    store.send(.overview(.enter(viewport: viewport)))
    guard store.overview != nil else { return }
    canvasController?.moveCamera(
      to: store.canvas.viewport,
      duration: CanvasFeature.keyboardZoomDuration
    )
  }

  private func exitOverviewRestoring() {
    overviewPeeking = false
    guard let origin = store.overview?.originViewport else { return }
    canvasController?.moveCamera(
      to: origin,
      duration: CanvasFeature.keyboardZoomDuration
    )
    store.send(.overview(.exitRestore))
  }

  private func pickOverviewTile(_ id: CanvasNodeID) {
    overviewPeeking = false
    guard store.overview != nil else { return }
    if store.canvas.isPresentingMaximize {
      store.send(.overview(.pick(id)))
      canvasController?.moveCamera(to: store.canvas.viewport, duration: 0)
      return
    }
    guard let node = store.canvas.nodes[id: id] else { return }
    let start = canvasController?.cameraViewport ?? store.canvas.viewport
    let target = CanvasViewport(
      center: node.frame.center,
      zoom: CanvasFeature.fitZoom(
        for: node.frame,
        in: store.canvas.viewSize,
        fallback: start.zoom
      )
    ).clamped()
    canvasController?.moveCamera(
      to: target,
      duration: CanvasFeature.keyboardZoomDuration
    )
    store.send(.overview(.pick(id)))
  }

  #if DEBUG
    // MARK: - Control-socket chord drivers
    //
    // ⌥O and ⌥Tab live on the NSEvent local monitor, which `window.sendEvent`
    // never reaches — the tour cannot press them. These run the same handlers
    // the chords call, gates included, and block until the camera has landed
    // so the socket reply means the gesture is on screen.

    /// ⌥O hold-peek: enter the overview, hold, restore the origin viewport.
    /// False when the overview is unavailable or already open.
    public func driverOverviewPeek(seconds: Double) -> Bool {
      guard canToggleOverview, store.overview == nil else { return false }
      beginOverviewFromKeyboard()
      guard store.overview != nil else { return false }
      RunLoop.current.run(
        until: Date(timeIntervalSinceNow: CanvasFeature.keyboardZoomDuration + max(0, seconds))
      )
      // The release after a real hold — past the tap threshold, so restore.
      overviewPeeking = false
      exitOverviewRestoring()
      RunLoop.current.run(
        until: Date(timeIntervalSinceNow: CanvasFeature.keyboardZoomDuration + 0.05)
      )
      return true
    }

    /// ⌥O tap: lock the overview open, or restore out of it. Nil when the
    /// overview is unavailable; otherwise whether it is open afterwards.
    public func driverOverviewToggle() -> Bool? {
      guard canToggleOverview else { return nil }
      mosaicToggleOverview(nil)
      RunLoop.current.run(
        until: Date(timeIntervalSinceNow: CanvasFeature.keyboardZoomDuration + 0.05)
      )
      return store.overview != nil
    }

    /// ⌥Tab tap: swap the top two of the focus MRU and glide to the result.
    /// False when there are not two tiles to swap between.
    public func driverFocusBounce() -> Bool {
      guard canSwitchFocus else { return false }
      performFocusBounce()
      RunLoop.current.run(
        until: Date(timeIntervalSinceNow: CanvasFeature.keyboardZoomDuration + 0.05)
      )
      return true
    }

    /// Take the "Deleted …" card down now instead of six seconds from now.
    /// A tour strikes its own scenery on camera; the card outlives the beat
    /// it was struck for. False when there was no card to take down.
    public func driverDismissUndoToast() -> Bool {
      guard store.undoToast != nil else { return false }
      store.send(.undoToastDismissed)
      RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
      return true
    }

    public func driverSelectWorkspace(shortcutDigit digit: Int) -> Bool {
      guard selectWorkspace(shortcutDigit: digit) else { return false }
      RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
      return true
    }

    public func driverSetInspectorPresented(_ presented: Bool) -> Bool? {
      guard canToggleInspector, let inspectorSplitController else { return nil }
      if inspectorSplitController.isInspectorPresented != presented {
        toggleMosaicInspector(nil)
      }
      RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.05))
      return inspectorSplitController.isInspectorPresented
    }
  #endif

  private func installFocusSwitchHUD() {
    focusSwitchHUD.translatesAutoresizingMaskIntoConstraints = false
    if focusSwitchHUD.superview !== view {
      focusSwitchHUD.removeFromSuperview()
      view.addSubview(focusSwitchHUD)
      NSLayoutConstraint.activate([
        focusSwitchHUD.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        focusSwitchHUD.centerYAnchor.constraint(equalTo: view.centerYAnchor, constant: 72),
      ])
    } else {
      view.addSubview(focusSwitchHUD)
    }
  }

  private func refreshFocusSwitchHUD() {
    let theme = MosaicTheme(tint: store.tint)
    guard let walk = store.focusWalk else {
      focusSwitchHUD.apply(items: [], theme: theme)
      return
    }
    let items = walk.ids.compactMap { id -> FocusSwitchHUD.Item? in
      guard let node = store.canvas.nodes[id: id] else { return nil }
      let title = node.profileTitle
      return FocusSwitchHUD.Item(
        id: id,
        title: title,
        systemImage: node.kind.systemImage,
        status: terminalSessions.attention.status(for: id),
        isSelected: id == walk.highlightedID,
        profile: node.effectiveProfile
      )
    }
    focusSwitchHUD.apply(items: items, theme: theme)
  }

  private func syncAttentionFocus() {
    let focused = store.canvas.focusedNodeID
    guard focused != lastFocusedForAttention else { return }
    lastFocusedForAttention = focused
    if let focused {
      terminalSessions.attention.focus(for: focused)
    }
  }

  private func applySoundtrackTransport(_ soundtrack: RoomSoundtrack?) {
    let progress = musicSession.progress
    if soundtrack == nil {
      transportArtworkURL = nil
      transportArtwork = nil
      canvasController?.applySoundtrackTransport(
        soundtrack: nil,
        artwork: nil,
        phase: musicSession.phase,
        progress: progress
      )
      soundtrackPicker?.applyPlayback(progress: .empty, artwork: nil)
      return
    }
    // The container's own cover only stands in until the queue names a track.
    // During skip, currentEntry (and its artwork URL) is briefly nil; falling
    // back to the container URL or clearing the bitmap is what painted the
    // chrome card Apple Music red between songs. Keep the last cover until
    // the next track actually names a new one.
    let artworkURL: URL?
    if let trackURL = progress.trackArtworkURL {
      artworkURL = trackURL
    } else if transportArtwork != nil {
      artworkURL = transportArtworkURL
    } else {
      artworkURL = soundtrack?.artworkURL
    }
    let artworkChanged = artworkURL != transportArtworkURL
    if artworkChanged {
      transportArtworkURL = artworkURL
    }
    canvasController?.applySoundtrackTransport(
      soundtrack: soundtrack,
      artwork: transportArtwork,
      phase: musicSession.phase,
      progress: progress
    )
    refreshSoundtrackPopover()
    soundtrackPicker?.applyPlayback(progress: progress, artwork: transportArtwork)
    guard artworkChanged else { return }
    posterLoader.applyThumb(url: artworkURL) { [weak self] image in
      guard let self, self.transportArtworkURL == artworkURL else { return }
      guard let image else { return }
      self.transportArtwork = image
      self.refreshSoundtrackPopover()
      self.canvasController?.applySoundtrackTransport(
        soundtrack: soundtrack,
        artwork: image,
        phase: self.musicSession.phase,
        progress: self.musicSession.progress
      )
      self.soundtrackPicker?.applyPlayback(
        progress: self.musicSession.progress,
        artwork: image
      )
    }
  }

  private func refreshSoundtrackPopover() {
    let theme = MosaicTheme(tint: store.tint)
    let transport = soundtrackPopover.transport
    soundtrackPopover.apply(theme: theme)
    transport.apply(soundtrack: musicSession.soundtrack, artwork: transportArtwork,
      phase: musicSession.phase, theme: theme, progress: musicSession.progress)
    if let item = view.window?.toolbar?.items.first(where: { $0.itemIdentifier == .mosaicSoundtrack }) {
      let phase = musicSession.phase
      let hasSoundtrack = musicSession.soundtrack != nil
      let active = hasSoundtrack && (phase == .loading || phase == .playing || phase == .paused)
      let animating = phase == .playing
      let status: String
      switch phase {
      case .idle: status = "Stopped"
      case .loading: status = "Loading"
      case .playing: status = "Playing"
      case .paused: status = "Paused"
      case .ended: status = "Ended"
      case .failed: status = "Couldn't Play"
      }
      SoundtrackToolbarButton.updateAppearance(of: item, active: active)
      item.toolTip = musicSession.soundtrack == nil ? "Choose a Soundtrack (⌘U)"
        : "\(transport.songTitleText) — \(status)"
      if let button = item.view as? SoundtrackToolbarButton {
        button.update(
          isActive: active,
          isAnimating: animating,
          tint: MosaicTheme(tint: store.tint).colors.accent
        )
        button.toolTip = item.toolTip
        button.setAccessibilityLabel("Soundtrack — \(status)")
      }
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

  public override func viewDidAppear() {
    super.viewDidAppear()
    applySidebarPinToSplit()
  }

  private func refreshTaskChrome() {
    let presenting = store.canvas.taskImmersion != nil
    if presenting {
      setSidebarOverlayExpanded(false, animated: false)
      inspectorSplitController?.setInspectorPresented(false)
      canvasControlsPopover.close()
      soundtrackPopover.close()
    } else if !presenting, let origin = taskChromeOrigin {
      taskChromeOrigin = nil
      inspectorSplitController?.setInspectorPresented(origin.inspector)
      if origin.sidebarOverlay { setSidebarOverlayExpanded(true, animated: false) }
    }
    applySidebarPinToSplit()
  }

  private func applySidebarPinToSplit() {
    if store.canvas.taskImmersion != nil, let item = splitController?.splitViewItems.first {
      item.minimumThickness = 0
      item.canCollapse = true
      item.isCollapsed = true
      item.viewController.view.isHidden = true
      return
    }
    guard let item = splitController?.splitViewItems.first else { return }
    if isSidebarPinned {
      item.minimumThickness = 200
      item.canCollapse = false
      item.isCollapsed = false
    } else {
      item.minimumThickness = 0
      item.canCollapse = true
      item.isCollapsed = true
      item.viewController.view.isHidden = true
    }
    if isSidebarPinned {
      item.viewController.view.isHidden = false
    }
  }

  private func embedSidebarInColumn() {
    guard let column = splitController?.splitViewItems.first?.viewController,
      let sidebar = sidebarController
    else { return }
    sidebar.chromePresentation = .column
    sidebar.view.removeFromSuperview()
    sidebar.view.translatesAutoresizingMaskIntoConstraints = false
    column.view.addSubview(sidebar.view)
    NSLayoutConstraint.activate([
      sidebar.view.leadingAnchor.constraint(equalTo: column.view.leadingAnchor),
      sidebar.view.trailingAnchor.constraint(equalTo: column.view.trailingAnchor),
      sidebar.view.topAnchor.constraint(equalTo: column.view.topAnchor),
      sidebar.view.bottomAnchor.constraint(equalTo: column.view.bottomAnchor),
    ])
  }

  private func detachSidebarFromColumn() {
    sidebarController?.view.removeFromSuperview()
  }

  private func setSidebarOverlayExpanded(_ expanded: Bool, animated: Bool) {
    if expanded { soundtrackPopover.close() }
    guard !isSidebarPinned, let sidebar = sidebarController else { return }
    guard expanded != isSidebarOverlayExpanded else { return }
    isSidebarOverlayExpanded = expanded
    refreshToolbarContents()
    if expanded {
      sidebar.chromePresentation = .overlay
      canvasController?.attachSidebarOverlay(sidebar.view, animated: animated)
      installOverlayDismissMonitor()
    } else {
      removeOverlayDismissMonitor()
      canvasController?.detachSidebarOverlay(sidebar.view, animated: animated)
    }
  }

  private func installOverlayDismissMonitor() {
    removeOverlayDismissMonitor()
    overlayDismissMonitor = NSEvent.addLocalMonitorForEvents(
      matching: [.leftMouseDown, .rightMouseDown]
    ) { [weak self] event in
      if let self, self.shouldDismissSidebarOverlay(for: event) {
        self.setSidebarOverlayExpanded(false, animated: true)
      }
      return event
    }
  }

  func shouldDismissSidebarOverlay(for event: NSEvent) -> Bool {
    guard isSidebarOverlayExpanded, let sidebar = sidebarController,
      event.window === sidebar.view.window else { return false }
    // A second click on the opener must reach the toggle without the monitor
    // first closing the Sidebar (which would make the action reopen it).
    if let opener = view.window?.toolbar?.items.first(where: { $0.itemIdentifier == .mosaicRooms })?.view,
      event.window === opener.window,
      opener.bounds.contains(opener.convert(event.locationInWindow, from: nil)) {
      return false
    }
    return !sidebar.view.bounds.contains(sidebar.view.convert(event.locationInWindow, from: nil))
  }

  private func removeOverlayDismissMonitor() {
    if let overlayDismissMonitor {
      NSEvent.removeMonitor(overlayDismissMonitor)
      self.overlayDismissMonitor = nil
    }
  }

  private func presentTileDeleteSheet(id: CanvasNodeID, name: String, warning: String) {
    guard tileDeleteSheet == nil else { return }
    let sheet = TileDeleteViewController(
      theme: MosaicTheme(tint: store.tint),
      tileName: name,
      warning: warning,
      onConfirm: { [weak self] in
        guard let self else { return }
        self.sidebarController?.deleteTile(id)
        if let open = self.tileDeleteSheet {
          self.dismiss(sheet: open)
        }
        self.tileDeleteSheet = nil
      },
      onCancel: { [weak self] in
        guard let self, let open = self.tileDeleteSheet else { return }
        self.dismiss(sheet: open)
        self.tileDeleteSheet = nil
      }
    )
    tileDeleteSheet = sheet
    install(sheet: sheet)
  }

  private func applySidebarPinToChrome() {
    sidebarController?.isSidebarPinned = isSidebarPinned
    canvasController?.isSidebarPinned = isSidebarPinned
    refreshToolbarContents()
  }

  private func restoreNoiseSessions() {
    Task { @MainActor in
      let ids = (try? await RoomStore.tileIDs(kind: .noise)) ?? []
      noiseSessions.restore(ids)
    }
  }

  private func closeSessions(forRoom roomID: UUID) async {
    var ids = Set((try? await RoomStore.tileIDs(roomID: roomID)) ?? [])
    if store.roomID == roomID {
      ids.formUnion(store.canvas.nodes.map(\.id))
    }
    terminalSessions.closeSessions(for: ids)
    windowStreams.closeSessions(for: ids)
    webSessions.closeSessions(for: ids)
    filesSessions.closeSessions(for: ids)
    noiseSessions.closeSessions(for: ids)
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

extension MosaicRootViewController: NSToolbarDelegate, NSToolbarItemValidation {
  public func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    [.mosaicLobby, .mosaicRooms, .mosaicCanvas, .mosaicJump, .flexibleSpace, .mosaicSoundtrack, .space, .mosaicRoomInfo, .inspectorTrackingSeparator, .flexibleSpace, .mosaicInspector]
  }

  public func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    toolbarDefaultItemIdentifiers(toolbar)
  }

  public func toolbar(
    _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
    willBeInsertedIntoToolbar flag: Bool
  ) -> NSToolbarItem? {
    let symbol: String
    let label: String
    let action: Selector
    let help: String
    switch identifier {
    case .mosaicSoundtrack:
      (symbol, label, action, help) = ("music.note", "Soundtrack", #selector(mosaicNowPlaying(_:)), "Show Now Playing; Choose a Soundtrack with ⌘U")
    case .mosaicRoomInfo:
      (symbol, label, action, help) = ("info.circle", "Room Info", #selector(mosaicRoomInfo(_:)), "Room Info and Settings")
    case .mosaicRooms:
      (symbol, label, action, help) = ("sidebar.leading", "Rooms", #selector(toggleMosaicSidebar(_:)), "Show or Hide Rooms (⌘\\)")
    case .mosaicCanvas:
      (symbol, label, action, help) = ("slider.horizontal.3", "Canvas", #selector(mosaicCanvasSettings(_:)), "Zoom and Canvas Settings")
    case .mosaicLobby:
      (symbol, label, action, help) = ("house", "Go to Lobby", #selector(mosaicGoHome(_:)), "Go to Lobby (⌥H)")
    case .mosaicJump:
      (symbol, label, action, help) = ("magnifyingglass", "Jump to…", #selector(mosaicJumpPalette(_:)), "Jump to a tile, room, or action (⌘K)")
    case .mosaicInspector:
      (symbol, label, action, help) = ("sidebar.trailing", "Show Inspector", #selector(toggleMosaicInspector(_:)), "Show or Hide Inspector (⌥⌘I)")
    default:
      return nil
    }
    let item = NSToolbarItem(itemIdentifier: identifier)
    item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
    item.label = label
    item.isBordered = true
    item.isNavigational = identifier == .mosaicLobby
    // An explicit window-local target also works while a terminal or a field
    // editor owns first responder; all entry points use the same guards.
    item.target = self
    item.action = action
    item.toolTip = help
    if identifier == .mosaicSoundtrack {
      // AppKit owns the toolbar bezel; the custom view only supplies content.
      let button = SoundtrackToolbarButton(target: self, action: action)
      button.toolTip = help
      item.view = button
    }
    if identifier == .mosaicRooms || identifier == .mosaicCanvas {
      let button = NSButton(title: identifier == .mosaicRooms ? (store.roomName ?? "Rooms") : "100%", target: self, action: action)
      button.image = item.image
      button.bezelStyle = .automatic
      button.imagePosition = .imageLeading
      button.toolTip = help
      button.setAccessibilityLabel(label)
      if identifier == .mosaicRooms {
        button.setButtonType(.pushOnPushOff)
        button.cell?.lineBreakMode = .byTruncatingTail
        button.widthAnchor.constraint(lessThanOrEqualToConstant: 200).isActive = true
      }
      item.view = button
    }
    return item
  }

  public func validateToolbarItem(_ item: NSToolbarItem) -> Bool {
    if item.itemIdentifier == .mosaicSoundtrack {
      (item.view as? NSButton)?.isEnabled = canShowCanvasControls
      return canShowCanvasControls
    }
    if item.itemIdentifier == .mosaicRoomInfo { return canShowCanvasControls }
    if item.itemIdentifier == .mosaicRooms {
      let enabled = canShowCanvasControls && !isSidebarPinned
      (item.view as? NSButton)?.isEnabled = enabled
      return enabled
    }
    if item.itemIdentifier == .mosaicCanvas {
      (item.view as? NSButton)?.isEnabled = canShowCanvasControls
      return canShowCanvasControls
    }
    if item.itemIdentifier == .mosaicLobby {
      return store.phase == .ready && !store.isAppLocked && canGoHome
    }
    if item.itemIdentifier == .mosaicJump { return canOpenJumpPalette }
    guard item.itemIdentifier == .mosaicInspector else { return true }
    item.label = inspectorSplitController?.isInspectorPresented == true
      ? "Hide Inspector" : "Show Inspector"
    return canToggleInspector && inspectorSplitController != nil
  }
}

extension NSToolbarItem.Identifier {
  static let mosaicSoundtrack = Self("Mosaic.Soundtrack")
  static let mosaicRoomInfo = Self("Mosaic.RoomInfo")
  static let mosaicRooms = Self("Mosaic.Rooms")
  static let mosaicCanvas = Self("Mosaic.CanvasControls")
  static let mosaicLobby = Self("Mosaic.GoToLobby")
  static let mosaicJump = Self("Mosaic.Jump")
  static let mosaicInspector = Self("Mosaic.ToggleInspector")
}

@MainActor
private final class SidebarColumnController: NSViewController {
  override func loadView() {
    let root = NSView(frame: .zero)
    root.wantsLayer = true
    view = root
  }
}
