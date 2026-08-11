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

  private(set) var nodeID: CanvasNodeID
  private var tier: NodeRenderTier
  private var theme: MosaicTheme
  private var isSelected = false
  private var isMaximized = false
  private let sessions: TerminalSessionStore

  private let titleLabel = NSTextField(labelWithString: "")
  private let statusLabel = NSTextField(labelWithString: "")
  private let settingsButton = TileTitleBarButton(
    systemImage: "gearshape",
    accessibilityLabel: "Tile Settings"
  )
  private let maximizeButton = TileTitleBarButton(
    systemImage: "arrow.up.left.and.arrow.down.right",
    accessibilityLabel: "Maximize"
  )
  private let closeButton = TileTitleBarButton(
    systemImage: "xmark",
    accessibilityLabel: "Close",
    hoverTint: NSColor.systemRed
  )
  /// The tile's ⌘-digit camera shortcut, shown so the chord is discoverable.
  private let shortcutBadge = NSTextField(labelWithString: "")
  /// Borrowed, never owned — the store keeps it alive across rebuilds.
  private weak var attachedTerminal: LocalProcessTerminalView?
  /// Folder this tile's shell should open in, resolved from the workspace
  /// region containing it. Nil means free, so the store's default is used.
  var workingDirectory: ((CanvasNodeID) -> String?)?
  /// Command a fresh shell is entered into — the agent an agent tile runs.
  private var startupCommand: String?
  /// Deferred-attach intent, resolved in `layout()` once the tile has a size.
  private var wantsTerminal = false
  /// Only the focused tile may launch a shell; merely showing one must not.
  private var mayStartSession = false
  /// The shell ended. Set so an ordinary re-render — a pan, a selection change —
  /// does not silently respawn a shell the user deliberately exited.
  private var shellDidExit = false
  private var lastExitCode: Int32?

  private let padding: CGFloat = 12
  private let titleToBody: CGFloat = 6
  private let titleBarButtonSize: CGFloat = 18
  /// At window scale the 18pt buttons read too small; a maximized tile steps
  /// them up.
  private let maximizedTitleBarButtonSize: CGFloat = 24
  private var titleBarButtonSizeConstraints: [NSLayoutConstraint] = []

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
    layer?.cornerRadius = 10
    layer?.masksToBounds = true

    titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.maximumNumberOfLines = 1
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)

    statusLabel.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
    statusLabel.lineBreakMode = .byTruncatingTail
    statusLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(statusLabel)

    settingsButton.translatesAutoresizingMaskIntoConstraints = false
    maximizeButton.translatesAutoresizingMaskIntoConstraints = false
    closeButton.translatesAutoresizingMaskIntoConstraints = false
    shortcutBadge.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
    shortcutBadge.translatesAutoresizingMaskIntoConstraints = false
    addSubview(settingsButton)
    addSubview(maximizeButton)
    addSubview(closeButton)
    addSubview(shortcutBadge)
    settingsButton.onActivate = { [weak self] in self?.onRequestSettings?() }
    maximizeButton.onActivate = { [weak self] in self?.onRequestToggleMaximize?() }
    closeButton.onActivate = { [weak self] in self?.onRequestClose?() }

    // The chord reads as part of the title — "Repo shell ⌘3" — not as another
    // control in the button cluster. The badge never truncates; a long title
    // does.
    shortcutBadge.setContentCompressionResistancePriority(.required, for: .horizontal)
    NSLayoutConstraint.activate([
      titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: padding),

      shortcutBadge.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
      shortcutBadge.firstBaselineAnchor.constraint(equalTo: titleLabel.firstBaselineAnchor),
      shortcutBadge.trailingAnchor.constraint(
        lessThanOrEqualTo: settingsButton.leadingAnchor,
        constant: -8
      ),

      statusLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      statusLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      statusLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: titleToBody),

      closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
      closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

      maximizeButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -2),
      maximizeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

      settingsButton.trailingAnchor.constraint(equalTo: maximizeButton.leadingAnchor, constant: -2),
      settingsButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
    ])
    titleBarButtonSizeConstraints = [settingsButton, maximizeButton, closeButton].flatMap { button in
      [
        button.widthAnchor.constraint(equalToConstant: titleBarButtonSize),
        button.heightAnchor.constraint(equalToConstant: titleBarButtonSize),
      ]
    }
    NSLayoutConstraint.activate(titleBarButtonSizeConstraints)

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
      shellDidExit = false
      lastExitCode = nil
      attachedTerminal = nil
    }
    self.nodeID = node.id
    self.tier = tier
    self.theme = theme
    self.isSelected = isSelected
    self.isMaximized = isMaximized
    self.startupCommand = node.agentTool?.command

    titleLabel.stringValue = node.title
    settingsButton.isHidden = tier == .thumbnail
    maximizeButton.isHidden = tier == .thumbnail
    closeButton.isHidden = tier == .thumbnail
    shortcutBadge.stringValue = node.shortcutDigit.map { "⌘\($0)" } ?? ""
    shortcutBadge.isHidden = tier == .thumbnail
    // A maximized tile is laid out at window size, where the small canvas
    // buttons read undersized.
    let buttonSize = isMaximized ? maximizedTitleBarButtonSize : titleBarButtonSize
    for constraint in titleBarButtonSizeConstraints {
      constraint.constant = buttonSize
    }
    settingsButton.setProminent(isMaximized)
    maximizeButton.setProminent(isMaximized)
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
      attachedTerminal = nil
    }
    updateStatusText()

    switch tier {
    case .thumbnail:
      // Too small to read anything, so stop paying to draw it.
      wantsTerminal = false
      detachTerminal()
      statusLabel.isHidden = true

    case .preview:
      // A running session stays on screen after the tile loses focus: a build
      // or a long task has to remain watchable. Only the keyboard goes away.
      // A tile that never started stays a placeholder — showing it must not be
      // what spawns a shell.
      if sessions.hasSession(for: node.id) {
        wantsTerminal = true
        mayStartSession = false
        attachTerminalIfSized()
        statusLabel.isHidden = true
      } else {
        wantsTerminal = false
        detachTerminal()
        statusLabel.isHidden = false
      }

    case .live:
      if shellDidExit {
        // Focused, but the user ended this shell. Wait to be asked for another.
        wantsTerminal = false
        mayStartSession = false
        detachTerminal()
        statusLabel.isHidden = false
      } else {
        statusLabel.isHidden = true
        wantsTerminal = true
        mayStartSession = true
        attachTerminalIfSized()
      }
    }

    applyColors()
    restoreFirstResponderIfNeeded()
  }

  /// Placeholder copy, which doubles as the affordance for starting a shell.
  private func updateStatusText() {
    // TODO: localize once a String Catalog is in place.
    let subject = startupCommand ?? "shell"
    if let lastExitCode {
      statusLabel.stringValue = "\(subject) exited (\(lastExitCode)) · click to restart"
    } else if shellDidExit {
      statusLabel.stringValue = "\(subject) exited · click to restart"
    } else {
      statusLabel.stringValue = "\(subject) · click to start"
    }
  }

  /// Starts a shell on a tile that has none — after `exit`, or on a tile that
  /// was never opened.
  func startFreshSession() {
    shellDidExit = false
    lastExitCode = nil
    wantsTerminal = true
    mayStartSession = true
    attachTerminalIfSized()
    statusLabel.isHidden = attachedTerminal != nil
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
    if settingsButton.frame.contains(local) || maximizeButton.frame.contains(local)
      || closeButton.frame.contains(local)
    {
      return super.hitTest(point)
    }
    if titleBarRect.contains(local) { return nil }
    // A maximized tile's own frame is a rendering fiction — the canvas's resize
    // handle would be grabbing geometry the tile is not actually laid out at, so
    // the corner belongs to the content instead while maximized.
    if !isMaximized, resizeHandleRect.contains(local) { return nil }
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
      guard attachedTerminal.window === window,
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
      // Start at the size it will be shown at, so the emulator picks its rows
      // and columns once instead of reflowing right after launch.
      terminal = sessions.session(
        for: nodeID,
        initialSize: target.size,
        workingDirectory: workingDirectory?(nodeID),
        startupCommand: startupCommand,
        startingIfNeeded: self
      )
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
    // The tile only gets its real bounds here, so this is where a deferred
    // attach finally happens.
    attachTerminalIfSized()
    guard let attachedTerminal, attachedTerminal.superview === self else { return }
    // Laid out by frame rather than constraints: the terminal is repeatedly
    // reparented between shells, and stale cross-view constraints would pile up.
    attachedTerminal.frame = terminalFrame
  }

  // MARK: - Appearance

  private func applyColors() {
    withEffectiveAppearance {
      layer?.backgroundColor = theme.colors.background.cgColor
      // Selection is the accent, full strength, at every tier — a selected
      // tile must read as selected even zoomed out to a thumbnail.
      switch tier {
      case .thumbnail:
        layer?.borderWidth = isSelected ? 2 : 1
        layer?.borderColor =
          (isSelected ? theme.colors.accent : theme.colors.subtleBorder).cgColor
      case .preview:
        layer?.borderWidth = isSelected ? 2 : 1
        layer?.borderColor = (isSelected ? theme.colors.accent : theme.colors.border).cgColor
      case .live:
        layer?.borderWidth = 2
        layer?.borderColor = theme.colors.accent.cgColor
      }
    }
    titleLabel.textColor = theme.colors.text
    statusLabel.textColor = theme.colors.grayText
    shortcutBadge.textColor = theme.colors.tertiaryText
    settingsButton.apply(tint: theme.colors.grayText)
    maximizeButton.apply(tint: theme.colors.grayText)
    closeButton.apply(tint: theme.colors.grayText)

    guard let attachedTerminal else { return }
    withEffectiveAppearance {
      // Resolve inside the appearance block: SwiftTerm converts straight to
      // sRGB, so a dynamic colour has to be resolved against this view first.
      let background = theme.colors.background
      attachedTerminal.nativeBackgroundColor = background
      attachedTerminal.nativeForegroundColor = theme.colors.text
      attachedTerminal.caretColor = theme.colors.accent

      // `nativeBackgroundColor`'s setter only repaints the emulator palette —
      // the view's own layer keeps the colour it was built with (black), and
      // that shows through anywhere the character grid doesn't reach: the
      // remainder past a whole number of rows/columns reads as a black border.
      attachedTerminal.layer?.backgroundColor = background.cgColor
    }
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
    lastExitCode = exitCode
    // Forget the finished session. Left in the store, `hasSession` stays true
    // for good: the tile would keep re-attaching a dead terminal and could
    // never start another shell.
    sessions.reapFinishedSession(for: nodeID)
    detachTerminal()
    wantsTerminal = false
    mayStartSession = false
    statusLabel.isHidden = false
    updateStatusText()
    applyColors()
  }
}
