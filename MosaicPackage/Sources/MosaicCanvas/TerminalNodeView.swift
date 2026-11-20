import AppKit
import MosaicComponents
import MosaicCore
import SwiftTerm

/// Terminal tile.
///
/// Deliberately thin: everything with state lives in `TerminalSessionStore`, and
/// this view only borrows the session's terminal view while it is on screen.
/// The canvas is free to destroy and rebuild this shell — that is what culling
/// and tier changes do — without the shell ever noticing.
@MainActor
final class TerminalNodeView: NSView {
  var onRequestToggleMaximize: (() -> Void)?
  var onRequestClose: (() -> Void)?
  var onRequestSettings: (() -> Void)?
  var onRequestEnterTask: (() -> Void)?
  /// The title-bar button: into its own window, or back onto the canvas.
  var onRequestTogglePopOut: (() -> Void)?
  /// The placeholder of a popped-out tile: raise its window.
  var onRequestShowPopOut: (() -> Void)?
  /// An agent tile remembered a session id Mosaic did not choose (Codex).
  var onSessionBound: ((String) -> Void)?
  /// Session ids already stored on other agent tiles, so Codex adoption
  /// does not steal one.
  var boundSessionIDs: (() -> Set<UUID>)?

  private(set) var nodeID: CanvasNodeID
  private var tier: NodeRenderTier
  private var theme: MosaicTheme
  private var isSelected = false
  private var isMaximized = false
  private var isTaskSession = false
  private var isTaskImmersed = false
  /// The terminal lives in its own window. The tile keeps its place, links
  /// and size and shows a placeholder; it must not take the terminal back.
  private(set) var isPoppedOut = false
  private var paintedTheme: MosaicTheme?
  private var paintedTier: NodeRenderTier?
  private var paintedSelected: Bool?
  private var paintedTerminal: ObjectIdentifier?
  private let sessions: TerminalSessionStore

  private let titleLabel = NSTextField(labelWithString: "")
  private let avatarView = AgentAvatarView(frame: .zero)
  private var titleLeadingConstraint: NSLayoutConstraint?
  private let emptyState = TileEmptyState()
  private let enterTaskButton = TileTitleBarButton(
    systemImage: "rectangle.inset.filled",
    accessibilityLabel: "Enter Task"
  )
  private var badgeToSettingsConstraint: NSLayoutConstraint?
  private var badgeToTaskConstraint: NSLayoutConstraint?
  private let settingsButton = TileTitleBarButton(
    systemImage: "gearshape",
    accessibilityLabel: "Tile Settings"
  )
  private let maximizeButton = TileTitleBarButton(
    systemImage: "arrow.up.left.and.arrow.down.right",
    accessibilityLabel: "Maximize"
  )
  let popOutButton = TileTitleBarButton(
    systemImage: TerminalNodeView.popOutSymbol,
    accessibilityLabel: "Open in New Window"
  )
  static let popOutSymbol = "macwindow.badge.plus"
  static let popInSymbol = "arrow.uturn.backward"
  private let closeButton = TileTitleBarButton(
    systemImage: "xmark",
    accessibilityLabel: "Close",
    hoverTint: MosaicTheme.standard.colors.danger
  )
  /// The tile's ⌘-digit camera shortcut, shown so the chord is discoverable.
  private let shortcutBadge = NSTextField(labelWithString: "")
  /// Process attention. Stays visible at thumbnail — the selected stroke
  /// precedent: a status mark has to survive zoom.
  private let attentionDot = TileAttentionDot()
  private let attentionTag = TileAttentionTag()
  /// Borrowed, never owned — the store keeps it alive across rebuilds.
  private weak var attachedTerminal: LocalProcessTerminalView?
  /// Folder this tile's shell should open in, resolved from the workspace
  /// region containing it. Nil means free, so the store's default is used.
  var workingDirectory: ((CanvasNodeID) -> String?)?
  /// Command a fresh shell is entered into — the agent an agent tile runs.
  private var startupCommand: String?
  /// CLI name shown on the empty state, never the resume flags.
  private var launchSubject: String?
  private var isResumingSession = false
  /// Deferred-attach intent, resolved in `layout()` once the tile has a size.
  private var wantsTerminal = false
  /// Only the focused tile may launch a shell; merely showing one must not.
  private var mayStartSession = false
  /// The shell ended. Set so an ordinary re-render — a pan, a selection change —
  /// does not silently respawn a shell the user deliberately exited.
  private var shellDidExit = false
  private var lastExitCode: Int32?
  private var appliedNode: CanvasNode?
  private var sessionBindTask: Task<Void, Never>?
  private var isObservingAttention = false

  private let padding: CGFloat = 12
  private let titleToBody: CGFloat = 6
  private var titleToBadgeConstraint: NSLayoutConstraint?
  private var titleToTagConstraint: NSLayoutConstraint?
  private var tagToBadgeConstraint: NSLayoutConstraint?

  init(
    node: CanvasNode,
    tier: NodeRenderTier,
    theme: MosaicTheme,
    sessions: TerminalSessionStore
  ) {
    self.nodeID = node.id
    self.tier = tier
    self.theme = theme
    self.sessions = sessions
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = theme.cornerRadiusMedium
    layer?.masksToBounds = true

    titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.maximumNumberOfLines = 1
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)
    avatarView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(avatarView)

    emptyState.translatesAutoresizingMaskIntoConstraints = false
    emptyState.onAction = { [weak self] in
      guard let self else { return }
      if self.isPoppedOut {
        self.onRequestShowPopOut?()
      } else {
        self.startFreshSession()
      }
    }
    addSubview(emptyState)

    enterTaskButton.translatesAutoresizingMaskIntoConstraints = false
    enterTaskButton.isHidden = true
    settingsButton.translatesAutoresizingMaskIntoConstraints = false
    maximizeButton.translatesAutoresizingMaskIntoConstraints = false
    popOutButton.translatesAutoresizingMaskIntoConstraints = false
    closeButton.translatesAutoresizingMaskIntoConstraints = false
    shortcutBadge.font = theme.fontMonoCaptionMedium
    shortcutBadge.translatesAutoresizingMaskIntoConstraints = false
    attentionDot.translatesAutoresizingMaskIntoConstraints = false
    attentionTag.translatesAutoresizingMaskIntoConstraints = false
    addSubview(enterTaskButton)
    addSubview(settingsButton)
    addSubview(maximizeButton)
    addSubview(popOutButton)
    addSubview(closeButton)
    addSubview(shortcutBadge)
    addSubview(attentionDot)
    addSubview(attentionTag)
    enterTaskButton.onActivate = { [weak self] in self?.onRequestEnterTask?() }
    settingsButton.onActivate = { [weak self] in self?.onRequestSettings?() }
    maximizeButton.onActivate = { [weak self] in self?.onRequestToggleMaximize?() }
    popOutButton.onActivate = { [weak self] in self?.onRequestTogglePopOut?() }
    closeButton.onActivate = { [weak self] in self?.onRequestClose?() }

    // The chord reads as part of the title — "Repo shell ⌘3" — not as another
    // control in the button cluster. Truncation order: title, then tag, never
    // the badge or the buttons.
    titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    shortcutBadge.setContentCompressionResistancePriority(.required, for: .horizontal)
    titleToBadgeConstraint = shortcutBadge.leadingAnchor.constraint(
      equalTo: titleLabel.trailingAnchor,
      constant: 6
    )
    titleToTagConstraint = attentionTag.leadingAnchor.constraint(
      equalTo: titleLabel.trailingAnchor,
      constant: 6
    )
    tagToBadgeConstraint = shortcutBadge.leadingAnchor.constraint(
      equalTo: attentionTag.trailingAnchor,
      constant: 6
    )
    titleLeadingConstraint = titleLabel.leadingAnchor.constraint(
      equalTo: attentionDot.trailingAnchor, constant: 7)
    badgeToSettingsConstraint = shortcutBadge.trailingAnchor.constraint(
      lessThanOrEqualTo: settingsButton.leadingAnchor, constant: -8
    )
    badgeToTaskConstraint = shortcutBadge.trailingAnchor.constraint(
      lessThanOrEqualTo: enterTaskButton.leadingAnchor, constant: -8
    )
    NSLayoutConstraint.activate([
      attentionDot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      attentionDot.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      attentionDot.widthAnchor.constraint(equalToConstant: TileAttentionDot.side),
      attentionDot.heightAnchor.constraint(equalToConstant: TileAttentionDot.side),

      titleLeadingConstraint!,
      avatarView.leadingAnchor.constraint(equalTo: attentionDot.trailingAnchor, constant: 7),
      avatarView.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      avatarView.widthAnchor.constraint(equalToConstant: 22),
      avatarView.heightAnchor.constraint(equalToConstant: 22),
      titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: padding),

      titleToBadgeConstraint!,
      attentionTag.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

      shortcutBadge.firstBaselineAnchor.constraint(equalTo: titleLabel.firstBaselineAnchor),
      badgeToSettingsConstraint!,

      emptyState.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      emptyState.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      emptyState.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: titleToBody),
      emptyState.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding),

      closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
      closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

      maximizeButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -2),
      maximizeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

      popOutButton.trailingAnchor.constraint(equalTo: maximizeButton.leadingAnchor, constant: -2),
      popOutButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

      settingsButton.trailingAnchor.constraint(equalTo: popOutButton.leadingAnchor, constant: -2),
      settingsButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      enterTaskButton.trailingAnchor.constraint(equalTo: settingsButton.leadingAnchor, constant: -2),
      enterTaskButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
    ])

    observeAttention(for: node.id)
    apply(node: node, tier: tier, theme: theme, isSelected: false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool { true }

  /// Detach on the way out so the borrowed terminal is never left parented to a
  /// view that is about to be released.
  deinit {
    MainActor.assumeIsolated {
      sessionBindTask?.cancel()
      if isObservingAttention { sessions.attention.unobserve(nodeID) }
      detachTerminal()
    }
  }

  func apply(
    node: CanvasNode,
    tier: NodeRenderTier,
    theme: MosaicTheme,
    isSelected: Bool,
    isMaximized: Bool = false
  ) {
    if nodeID != node.id {
      // Recycled onto a different tile: the previous tile's exit state is not
      // this one's.
      sessions.attention.unobserve(nodeID)
      shellDidExit = false
      lastExitCode = nil
      attachedTerminal = nil
      startupCommand = nil
      isResumingSession = false
      sessionBindTask?.cancel()
      sessionBindTask = nil
    }
    self.nodeID = node.id
    observeAttention(for: node.id)
    self.tier = tier
    self.theme = theme
    self.isSelected = isSelected
    self.isMaximized = isMaximized
    appliedNode = node
    launchSubject = node.agentTool?.command

    let profile = node.effectiveProfile
    avatarView.profile = profile
    avatarView.theme = theme
    avatarView.isHidden = profile == nil
    titleLeadingConstraint?.constant = profile == nil ? 7 : 35
    titleLabel.stringValue = profile.map { "\($0.name) · \(node.agentTool?.title ?? node.title)" } ?? node.title
    titleLabel.toolTip = profile.map { "\($0.name)\n\($0.instructions)" }
    settingsButton.isHidden = tier == .thumbnail
    // Nothing of a popped-out tile is on the canvas to fill the viewport with.
    maximizeButton.isHidden = tier == .thumbnail || isPoppedOut
    updatePopOutButton()
    closeButton.isHidden = tier == .thumbnail
    updateTaskChrome()
    shortcutBadge.stringValue = node.shortcutDigit.map { "⌘\($0)" } ?? ""
    shortcutBadge.isHidden = tier == .thumbnail
    // The attention mark is the selected-stroke exception: thumbnail hides
    // buttons and the ⌘ badge, never the status.
    // A maximized tile is laid out at window size, where the small canvas
    // buttons read undersized.
    settingsButton.setProminent(isMaximized)
    maximizeButton.setProminent(isMaximized)
    popOutButton.setProminent(isMaximized)
    closeButton.setProminent(isMaximized)
    maximizeButton.setSystemImage(
      isMaximized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
      accessibilityLabel: isMaximized ? "Restore" : "Maximize"
    )

    // A shell that ended while this tile was off screen left a finished session
    // behind — the delegate is weak, so there was nobody to notice. Reap it here
    // before the tier below asks whether a session exists, otherwise the tile
    // attaches a dead terminal and can never start another shell.
    if sessions.reapFinishedSession(for: node.id) {
      shellDidExit = true
      lastExitCode = sessions.attention.record(for: node.id)?.exitCode
      attachedTerminal = nil
    }
    if shellDidExit, sessions.isRunning(node.id) {
      shellDidExit = false
      lastExitCode = nil
    }
    updateStatusText()

    if isPoppedOut {
      // The window owns the terminal. `detachTerminal` only lets go of a
      // terminal parented here, so it never pulls it out of the window.
      wantsTerminal = false
      mayStartSession = false
      detachTerminal()
      emptyState.isHidden = tier == .thumbnail
      applyColorsIfNeeded()
      return
    }

    switch tier {
    case .thumbnail:
      wantsTerminal = false
      detachTerminal()
      emptyState.isHidden = true

    case .preview:
      if sessions.hasSession(for: node.id) {
        wantsTerminal = true
        mayStartSession = false
        attachTerminalIfSized()
        emptyState.isHidden = true
      } else {
        wantsTerminal = false
        detachTerminal()
        emptyState.isHidden = false
      }

    case .live:
      if node.agentConfiguration?.requiresExplicitResume == true, !sessions.hasSession(for: node.id) {
        wantsTerminal = false
        mayStartSession = false
        detachTerminal()
        emptyState.isHidden = false
      } else if shellDidExit {
        wantsTerminal = false
        mayStartSession = false
        detachTerminal()
        emptyState.isHidden = false
      } else {
        emptyState.isHidden = true
        wantsTerminal = true
        mayStartSession = true
        attachTerminalIfSized()
      }
    }

    applyColorsIfNeeded()
    restoreFirstResponderIfNeeded()
  }

  func setTaskPresentation(isTaskSession: Bool, isImmersed: Bool) {
    self.isTaskSession = isTaskSession
    self.isTaskImmersed = isImmersed
    updateTaskChrome()
    updatePopOutButton()
  }

  /// Task owners show their terminal inside the Task view; a second window
  /// would take it away. Recomputed when Task ownership changes as well as on
  /// apply, since the Task list can arrive after the tile was built.
  private func updatePopOutButton() {
    popOutButton.isHidden = tier == .thumbnail || isTaskSession
    let title = isPoppedOut ? "Return to Canvas" : "Open in New Window"
    popOutButton.setSystemImage(
      isPoppedOut ? Self.popInSymbol : Self.popOutSymbol,
      accessibilityLabel: title
    )
    popOutButton.toolTip = title
  }

  private func updateTaskChrome() {
    let showsEntry = isTaskSession && !isTaskImmersed && tier != .thumbnail
    enterTaskButton.isHidden = !showsEntry
    badgeToSettingsConstraint?.isActive = !showsEntry
    badgeToTaskConstraint?.isActive = showsEntry
    enterTaskButton.setProminent(isMaximized)
    enterTaskButton.apply(tint: theme.colors.grayText)
  }

  /// Moves the tile between its canvas body and a placeholder for the window
  /// that now shows its terminal.
  func setPoppedOut(_ poppedOut: Bool) {
    guard poppedOut != isPoppedOut else { return }
    isPoppedOut = poppedOut
    if poppedOut {
      wantsTerminal = false
      mayStartSession = false
      detachTerminal()
    }
    refreshSession()
  }

  func refreshSession() {
    guard let node = appliedNode else { return }
    apply(node: node, tier: tier, theme: theme, isSelected: isSelected, isMaximized: isMaximized)
  }

  private func observeAttention(for id: CanvasNodeID) {
    isObservingAttention = true
    sessions.attention.observe(id) { [weak self] in
      self?.applyAttention()
    }
  }

  private func applyAttention() {
    let record = sessions.attention.record(for: nodeID)
    attentionDot.apply(status: record?.status ?? .quiet, theme: theme)
    let showTag = tier != .thumbnail
    if showTag {
      attentionTag.apply(record: record, now: sessions.attention.now(), theme: theme)
    } else {
      attentionTag.isHidden = true
    }
    relayoutTitleChrome(tagVisible: showTag && !attentionTag.isHidden)
  }

  private func relayoutTitleChrome(tagVisible: Bool) {
    if tagVisible {
      titleToBadgeConstraint?.isActive = false
      titleToTagConstraint?.isActive = true
      tagToBadgeConstraint?.isActive = true
    } else {
      titleToTagConstraint?.isActive = false
      tagToBadgeConstraint?.isActive = false
      titleToBadgeConstraint?.isActive = true
    }
  }

  private func bindDiscoveredAgentSession() {
    sessionBindTask?.cancel()
    guard let node = appliedNode, node.agentTool != nil else { return }
    let bound = boundSessionIDs?() ?? []
    sessionBindTask = Task { @MainActor [weak self] in
      for _ in 0..<24 {
        if Task.isCancelled { return }
        guard let self else { return }
        if let hosted = self.sessions.hostedAgent(for: node.id, excluding: bound) {
          self.onSessionBound?(hosted.preservingProfile(from: node.agentConfiguration).contentValue)
          return
        }
        try? await Task.sleep(for: .milliseconds(250))
      }
    }
  }

  private func refreshLaunchPlan() {
    guard let node = appliedNode else { return }
    let plan = AgentLaunch.plan(
      node: node,
      workingDirectory: workingDirectory?(node.id),
      boundSessionIDs: boundSessionIDs?() ?? []
    )
    startupCommand = plan?.command
    launchSubject = plan?.tool.command ?? node.agentTool?.command
    isResumingSession = plan?.isResuming ?? false
    if let plan, plan.content != node.content {
      onSessionBound?(plan.content)
    }
  }

  private func updateStatusText() {
    let subject = launchSubject ?? "shell"
    let message: String
    let action: String?
    if isPoppedOut {
      emptyState.apply(
        symbol: "macwindow",
        message: "\(appliedNode?.profileTitle ?? subject) is in its own window.",
        actionTitle: "Show Window",
        theme: theme,
        compact: TileChrome.isEmptyStateCompact(in: bounds)
      )
      return
    }
    if sessions.restartingIntoTask.contains(nodeID), !sessions.isRunning(nodeID) {
      message = "Restarting \(subject) in Task on the same conversation…"
      action = nil
    } else if appliedNode?.agentConfiguration?.requiresExplicitResume == true, !sessions.isRunning(nodeID) {
      message = "Task session is disconnected. Reconnect its exact conversation before continuing."
      action = nil
    } else if let lastExitCode {
      message = "\(subject) exited (\(lastExitCode))"
      action = "Restart"
    } else if shellDidExit {
      message = "\(subject) exited"
      action = "Restart"
    } else if startupCommand == nil {
      message = "Start a shell."
      action = "Start shell"
    } else if isResumingSession {
      message = "Resume \(subject)."
      action = "Resume"
    } else {
      message = "Start \(subject)."
      action = "Start"
    }
    emptyState.apply(
      symbol: "apple.terminal",
      message: message,
      actionTitle: action,
      theme: theme,
      compact: TileChrome.isEmptyStateCompact(in: bounds)
    )
  }

  /// Starts a shell on a tile that has none — after `exit`, or on a tile that
  /// was never opened.
  func startFreshSession() {
    guard !isPoppedOut, appliedNode?.agentConfiguration?.requiresExplicitResume != true else { return }
    refreshLaunchPlan()
    shellDidExit = false
    lastExitCode = nil
    wantsTerminal = true
    mayStartSession = true
    attachTerminalIfSized()
    emptyState.isHidden = attachedTerminal != nil
    updateStatusText()
    applyColors()
    beginEditing()
  }

  /// What the shell is showing right now. A scripted tour has to wait for a
  /// prompt rather than guess at a sleep, and this is the only thing on screen
  /// that says whether the agent is ready or still starting up.
  var terminalText: String? {
    guard let terminal = attachedTerminal?.getTerminal() else { return nil }
    return String(decoding: terminal.getBufferAsData(), as: UTF8.self)
  }

  /// Splits the tile between the shell and the canvas.
  ///
  /// The title bar always belongs to the canvas, so an active tile can still be
  /// selected and dragged. Below it, an unfocused tile also defers to the canvas
  /// — that is what lets a single click activate it — while a focused one hands
  /// everything to the shell, including scroll wheel and the scroller.
  override func hitTest(_ point: NSPoint) -> NSView? {
    let local = convert(point, from: superview)
    if (!enterTaskButton.isHidden && enterTaskButton.frame.contains(local))
      || settingsButton.frame.contains(local) || maximizeButton.frame.contains(local)
      || (!popOutButton.isHidden && popOutButton.frame.contains(local))
      || closeButton.frame.contains(local)
    {
      return super.hitTest(point)
    }
    if !emptyState.isHidden, emptyState.frame.contains(local) {
      return super.hitTest(point)
    }
    if titleBarRect.contains(local) { return nil }
    // A maximized tile's own frame is a rendering fiction — the canvas's resize
    // handle would be grabbing geometry the tile is not actually laid out at, so
    // the corner belongs to the content instead while maximized.
    if !isMaximized, !isTaskImmersed, resizeHandleRect.contains(local) { return nil }
    guard tier == .live else { return nil }
    // No shell to hand the click to. Take it here rather than letting the
    // status label swallow it, so a click can start one.
    if attachedTerminal == nil {
      return bounds.contains(local) ? self : nil
    }
    return super.hitTest(point)
  }

  /// A click on a focused tile with no running shell starts one. This is the
  /// way back after `exit`, and it is what the placeholder copy promises.
  override func mouseDown(with event: NSEvent) {
    if isPoppedOut, tier == .live {
      onRequestShowPopOut?()
      return
    }
    guard tier == .live, attachedTerminal == nil else {
      super.mouseDown(with: event)
      return
    }
    startFreshSession()
  }

  /// Grab area reserved for the canvas: everything above the content.
  private var titleBarRect: NSRect {
    NSRect(x: 0, y: 0, width: bounds.width, height: titleLabel.frame.maxY + titleToBody)
  }

  /// Bottom-right corner, reserved for the canvas's resize handle. Matches
  /// `InfiniteCanvasNSView.resizeHandleSize`, in the same world units this view
  /// is laid out in.
  private var resizeHandleRect: NSRect {
    NSRect(x: bounds.maxX - 16, y: bounds.maxY - 16, width: 16, height: 16)
  }

  /// Hands the keyboard to the shell when the tile takes focus.
  func beginEditing() {
    guard let attachedTerminal else { return }
    window?.makeFirstResponder(attachedTerminal)
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    applyColors()
    restoreFirstResponderIfNeeded()
  }

  /// Keeps keyboard ownership in step with the render tier.
  ///
  /// `.live` *means* this node is the focused one, so the shell takes the
  /// keyboard back after a cull-and-rebuild left it detached. Below `.live` the
  /// tile stays visible but must hand the keyboard back — the view is no longer
  /// torn down on a tier change, so nothing else would release it.
  private func restoreFirstResponderIfNeeded() {
    guard let window, let attachedTerminal else { return }
    if tier == .live {
      guard !isTaskImmersed, attachedTerminal.window === window,
        window.firstResponder !== attachedTerminal
      else { return }
      window.makeFirstResponder(attachedTerminal)
    } else if window.firstResponder === attachedTerminal {
      window.makeFirstResponder(enclosingCanvas ?? window.contentView)
    }
  }

  private var enclosingCanvas: NSView? {
    var view: NSView? = superview
    while let current = view {
      if current is InfiniteCanvasNSView { return current }
      view = current.superview
    }
    return nil
  }

  // MARK: - Borrowing the session

  /// Attaches the session only once the tile has a real size.
  ///
  /// Attaching earlier makes the terminal appear at a placeholder size for one
  /// frame and then visibly snap — the tile's bounds are only set after the
  /// content view has been built. `layout()` calls this again once sized.
  private func attachTerminalIfSized() {
    guard wantsTerminal else { return }
    let target = terminalFrame
    guard target.width > 0, target.height > 0 else { return }

    let terminal: LocalProcessTerminalView
    if mayStartSession {
      refreshLaunchPlan()
      let needsBinding =
        appliedNode?.agentConfiguration?.sessionID == nil
        && (appliedNode?.agentTool == .grok || appliedNode?.agentTool == .codex)
        && !sessions.isRunning(nodeID)
      // Start at the size it will be shown at, so the emulator picks its rows
      // and columns once instead of reflowing right after launch.
      terminal = sessions.session(
        for: nodeID,
        initialSize: target.size,
        workingDirectory: workingDirectory?(nodeID),
        startupCommand: startupCommand,
        startingIfNeeded: self
      )
      if needsBinding {
        bindDiscoveredAgentSession()
      }
    } else {
      guard let existing = sessions.session(for: nodeID) else { return }
      existing.processDelegate = self
      terminal = existing
    }

    terminal.frame = target
    if terminal.superview !== self {
      // It may still be parented to a previous shell for this same tile.
      terminal.removeFromSuperview()
      terminal.translatesAutoresizingMaskIntoConstraints = true
      terminal.autoresizingMask = []
      addSubview(terminal)
    }
    attachedTerminal = terminal
    applyColorsIfNeeded()
  }

  /// Where the terminal sits inside the tile: below the title, inset by padding.
  private var terminalFrame: NSRect {
    let top = titleLabel.frame.maxY + titleToBody
    return NSRect(
      x: padding,
      y: top,
      width: max(0, bounds.width - padding * 2),
      height: max(0, bounds.height - top - padding)
    )
  }

  func detachBorrowedSession() {
    wantsTerminal = false
    mayStartSession = false
    sessionBindTask?.cancel()
    sessionBindTask = nil
    if isObservingAttention {
      sessions.attention.unobserve(nodeID)
      isObservingAttention = false
    }
    detachTerminal()
  }

  private func detachTerminal() {
    guard let attachedTerminal, attachedTerminal.superview === self else {
      self.attachedTerminal = nil
      return
    }
    // Only unparent it. The store keeps the process and scrollback alive.
    attachedTerminal.removeFromSuperview()
    self.attachedTerminal = nil
  }

  // MARK: - Layout

  override func layout() {
    super.layout()
    if !emptyState.isHidden {
      updateStatusText()
    }
    attachTerminalIfSized()
    guard let attachedTerminal, attachedTerminal.superview === self else { return }
    // Laid out by frame rather than constraints: the terminal is repeatedly
    // reparented between shells, and stale cross-view constraints would pile up.
    attachedTerminal.frame = terminalFrame
  }

  // MARK: - Appearance

  private func applyColorsIfNeeded() {
    let terminalID = attachedTerminal.map { ObjectIdentifier($0) }
    guard paintedTheme != theme || paintedTier != tier || paintedSelected != isSelected
      || paintedTerminal != terminalID
    else { return }
    paintedTheme = theme
    paintedTier = tier
    paintedSelected = isSelected
    paintedTerminal = terminalID
    applyColors()
  }

  private func applyColors() {
    withEffectiveAppearance {
      TileSelectionChrome.apply(
        to: layer,
        theme: theme,
        tier: tier,
        isSelected: isSelected
      )
    }
    applyAttention()
    titleLabel.textColor = theme.colors.text
    emptyState.applyColors()
    shortcutBadge.textColor = theme.colors.tertiaryText
    enterTaskButton.apply(tint: theme.colors.grayText)
    settingsButton.apply(tint: theme.colors.grayText)
    maximizeButton.apply(tint: theme.colors.grayText)
    popOutButton.apply(tint: theme.colors.grayText)
    closeButton.apply(tint: theme.colors.grayText)

    guard let attachedTerminal else { return }
    TerminalPalette.apply(theme, to: attachedTerminal, resolvedIn: self)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyColors()
  }
}

/// SwiftTerm's delegate protocol carries no `@MainActor` annotation, but these
/// callbacks are all emitted on the main thread (it is an AppKit view delegate).
/// `@preconcurrency` accepts that rather than forcing the whole class nonisolated.
extension TerminalNodeView: @preconcurrency LocalProcessTerminalViewDelegate {
  func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

  func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}

  func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

  func processTerminated(source: TerminalView, exitCode: Int32?) {
    shellDidExit = true
    // forkpty hands back the raw waitpid status, so `exit 1` arrives as 256.
    // Normalize the way the attention store does, or the tile reads
    // "exited (256)" while its own glance card reads "exit 1".
    lastExitCode = TileAttentionStore.normalizedExitCode(exitCode)
    // Forget the finished session. Left in the store, `hasSession` stays true
    // for good: the tile would keep re-attaching a dead terminal and could
    // never start another shell.
    sessions.reapFinishedSession(for: nodeID)
    detachTerminal()
    wantsTerminal = false
    mayStartSession = false
    emptyState.isHidden = tier == .thumbnail
    updateStatusText()
    applyColors()
  }
}
