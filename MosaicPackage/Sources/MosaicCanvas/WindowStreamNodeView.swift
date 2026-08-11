import AppKit
import IOSurface
import MosaicComponents
import MosaicCore

/// Window-stream tile: another app's window, live, as pixels.
///
/// Thin like `TerminalNodeView` — everything expensive lives in
/// `WindowStreamSessionStore`, and this view only draws whatever frame the
/// store hands it. The canvas is free to destroy and rebuild this shell; the
/// binding is on the node, so a rebuilt tile reconnects on its own.
///
/// Not an embed. Mosaic never owns the source window, so the only interaction
/// offered is bringing the real app forward.
@MainActor
final class WindowStreamNodeView: NSView {
  var onRequestToggleMaximize: (() -> Void)?
  var onRequestClose: (() -> Void)?
  var onRequestSettings: (() -> Void)?
  /// Opens the window picker for this tile. Presented above the canvas.
  var onRequestChooseWindow: (() -> Void)?

  private(set) var nodeID: CanvasNodeID
  private var tier: NodeRenderTier
  private var theme: MosaicTheme
  private var isSelected = false
  private var isMaximized = false
  private let sessions: WindowStreamSessionStore

  private let titleLabel = NSTextField(labelWithString: "")
  private let shortcutBadge = NSTextField(labelWithString: "")
  /// Leftmost of the cluster: go to the real window. The tile only has pixels,
  /// so "work on this" always means leaving for the app itself — worth a button
  /// of its own rather than only living in the gear menu.
  private let focusSourceButton = TileTitleBarButton(
    systemImage: "arrow.up.forward.app",
    accessibilityLabel: "Bring App To Front"
  )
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

  /// The captured window.
  private let previewHost = WindowStreamPreviewView(frame: .zero)

  /// Shown whenever there is no picture: unpicked, disconnected, or refused.
  private let placeholderStack = NSStackView()
  private let placeholderIcon = NSImageView(frame: .zero)
  private let placeholderLabel = NSTextField(labelWithString: "")
  private let placeholderButton = TileActionButton(frame: .zero)
  /// Source, rate and size — the line that says whether the stream is healthy.
  private let statusLabel = NSTextField(labelWithString: "")

  private var status: WindowStreamSessionStore.Status = .unbound
  private var stats = WindowStreamSessionStore.Stats()
  private var binding: WindowStreamBinding?
  private var hasFrame = false

  private let padding: CGFloat = 12
  private let titleToBody: CGFloat = 6
  private let titleBarButtonSize: CGFloat = 18
  /// At window scale the 18pt buttons read too small; a maximized tile steps
  /// them up. Same rule as the terminal tile.
  private let maximizedTitleBarButtonSize: CGFloat = 24
  private var titleBarButtonSizeConstraints: [NSLayoutConstraint] = []
  private let statusLineHeight: CGFloat = 13
  private var statusLineHeightConstraint: NSLayoutConstraint?
  private var focusSourceWidthConstraint: NSLayoutConstraint?

  init(
    node: CanvasNode,
    tier: NodeRenderTier,
    theme: MosaicTheme,
    sessions: WindowStreamSessionStore
  ) {
    self.nodeID = node.id
    self.tier = tier
    self.theme = theme
    self.sessions = sessions
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = 10
    layer?.masksToBounds = true

    buildChrome()
    apply(node: node, tier: tier, theme: theme, isSelected: false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool { true }

  deinit {
    MainActor.assumeIsolated {
      // `self` is passed so the store can tell whether this view is still the
      // one drawing the session — a replacement may already have taken over.
      sessions.deactivate(nodeID, from: self)
      sessions.observe(nodeID, from: self, with: nil)
    }
  }

  private func buildChrome() {
    titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.maximumNumberOfLines = 1
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)

    shortcutBadge.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
    shortcutBadge.setContentCompressionResistancePriority(.required, for: .horizontal)
    shortcutBadge.translatesAutoresizingMaskIntoConstraints = false
    addSubview(shortcutBadge)

    for button in [focusSourceButton, settingsButton, maximizeButton, closeButton] {
      button.translatesAutoresizingMaskIntoConstraints = false
      addSubview(button)
    }
    focusSourceButton.onActivate = { [weak self] in
      guard let self else { return }
      self.sessions.focusSource(for: self.nodeID)
    }
    settingsButton.onActivate = { [weak self] in self?.onRequestSettings?() }
    maximizeButton.onActivate = { [weak self] in self?.onRequestToggleMaximize?() }
    closeButton.onActivate = { [weak self] in self?.onRequestClose?() }

    previewHost.translatesAutoresizingMaskIntoConstraints = false
    addSubview(previewHost)

    placeholderIcon.imageScaling = .scaleProportionallyUpOrDown
    placeholderIcon.symbolConfiguration = .init(pointSize: 22, weight: .regular)
    placeholderLabel.font = .systemFont(ofSize: 11, weight: .medium)
    placeholderLabel.alignment = .center
    placeholderLabel.lineBreakMode = .byTruncatingTail
    placeholderLabel.maximumNumberOfLines = 2
    placeholderButton.onActivate = { [weak self] in self?.activatePlaceholderAction() }

    placeholderStack.orientation = .vertical
    placeholderStack.alignment = .centerX
    placeholderStack.spacing = 8
    placeholderStack.translatesAutoresizingMaskIntoConstraints = false
    placeholderStack.addArrangedSubview(placeholderIcon)
    placeholderStack.addArrangedSubview(placeholderLabel)
    placeholderStack.addArrangedSubview(placeholderButton)
    addSubview(placeholderStack)

    statusLabel.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
    statusLabel.lineBreakMode = .byTruncatingTail
    statusLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(statusLabel)
    // A hidden label keeps its frame under AutoLayout, and on a thumbnail the
    // strip it would occupy is a real fraction of the tile. Collapse it.
    let statusHeight = statusLabel.heightAnchor.constraint(equalToConstant: statusLineHeight)
    statusLineHeightConstraint = statusHeight
    // Collapsed rather than merely hidden: an unbound tile has no app to raise,
    // and a hidden button would still hold its width open in the cluster.
    let focusSourceWidth = focusSourceButton.widthAnchor.constraint(
      equalToConstant: titleBarButtonSize
    )
    focusSourceWidthConstraint = focusSourceWidth

    NSLayoutConstraint.activate([
      titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: padding),

      shortcutBadge.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
      shortcutBadge.firstBaselineAnchor.constraint(equalTo: titleLabel.firstBaselineAnchor),
      shortcutBadge.trailingAnchor.constraint(
        lessThanOrEqualTo: focusSourceButton.leadingAnchor,
        constant: -8
      ),

      closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
      closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      maximizeButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -2),
      maximizeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      settingsButton.trailingAnchor.constraint(equalTo: maximizeButton.leadingAnchor, constant: -2),
      settingsButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      focusSourceButton.trailingAnchor.constraint(
        equalTo: settingsButton.leadingAnchor,
        constant: -2
      ),
      focusSourceButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      focusSourceWidth,
      focusSourceButton.heightAnchor.constraint(equalTo: focusSourceButton.widthAnchor),

      previewHost.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      previewHost.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      previewHost.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: titleToBody),
      previewHost.bottomAnchor.constraint(equalTo: statusLabel.topAnchor, constant: -4),

      statusLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      statusLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      statusLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
      statusHeight,

      placeholderStack.centerXAnchor.constraint(equalTo: previewHost.centerXAnchor),
      placeholderStack.centerYAnchor.constraint(equalTo: previewHost.centerYAnchor),
      placeholderStack.leadingAnchor.constraint(
        greaterThanOrEqualTo: previewHost.leadingAnchor,
        constant: 8
      ),
      placeholderStack.trailingAnchor.constraint(
        lessThanOrEqualTo: previewHost.trailingAnchor,
        constant: -8
      ),
    ])
    titleBarButtonSizeConstraints = [settingsButton, maximizeButton, closeButton].flatMap { button in
      [
        button.widthAnchor.constraint(equalToConstant: titleBarButtonSize),
        button.heightAnchor.constraint(equalToConstant: titleBarButtonSize),
      ]
    }
    NSLayoutConstraint.activate(titleBarButtonSizeConstraints)
  }

  // MARK: - Model

  func apply(
    node: CanvasNode,
    tier: NodeRenderTier,
    theme: MosaicTheme,
    isSelected: Bool,
    isMaximized: Bool = false
  ) {
    if nodeID != node.id {
      // Recycled onto another tile: let go of the one we were showing before
      // anything here starts describing the new node.
      sessions.deactivate(nodeID, from: self)
      sessions.observe(nodeID, from: self, with: nil)
      hasFrame = false
      previewHost.contents = nil
      isObserving = false
    }
    let isNewNode = nodeID != node.id
    nodeID = node.id
    self.tier = tier
    self.theme = theme
    self.isSelected = isSelected
    self.isMaximized = isMaximized
    binding = WindowStreamBinding(content: node.content)

    titleLabel.stringValue = node.title
    shortcutBadge.stringValue = node.shortcutDigit.map { "⌘\($0)" } ?? ""

    let isThumbnail = tier == .thumbnail
    settingsButton.isHidden = isThumbnail
    maximizeButton.isHidden = isThumbnail
    closeButton.isHidden = isThumbnail
    shortcutBadge.isHidden = isThumbnail
    statusLabel.isHidden = isThumbnail

    let buttonSize = isMaximized ? maximizedTitleBarButtonSize : titleBarButtonSize
    for constraint in titleBarButtonSizeConstraints {
      constraint.constant = buttonSize
    }
    // Only a bound tile has an app to raise.
    let canFocusSource = binding != nil && !isThumbnail
    focusSourceButton.isHidden = !canFocusSource
    focusSourceWidthConstraint?.constant = canFocusSource ? buttonSize : 0
    focusSourceButton.setProminent(isMaximized)
    settingsButton.setProminent(isMaximized)
    maximizeButton.setProminent(isMaximized)
    closeButton.setProminent(isMaximized)
    maximizeButton.setSystemImage(
      isMaximized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
      accessibilityLabel: isMaximized ? "Restore" : "Maximize"
    )

    if isNewNode || !isObserving {
      startObserving()
    }
    sessions.activate(
      node.id,
      binding: binding,
      tier: tier,
      isFocused: tier == .live
    )
    status = sessions.status(for: node.id)
    stats = sessions.stats(for: node.id)
    applyColors()
    refreshPlaceholder()
  }

  private var isObserving = false

  private func startObserving() {
    isObserving = true
    sessions.observe(
      nodeID,
      from: self,
      with: WindowStreamSessionStore.Observer(
        frameChanged: { [weak self] frame in
          self?.render(frame)
        },
        stateChanged: { [weak self] status, stats in
          guard let self else { return }
          self.status = status
          self.stats = stats
          if status == .unbound {
            self.hasFrame = false
            self.previewHost.contents = nil
          }
          self.refreshPlaceholder()
        }
      )
    )
  }

  private func render(_ frame: WindowStreamSessionStore.Frame) {
    switch frame {
    case let .live(surface):
      previewHost.contents = surface
    case let .still(image):
      previewHost.contents = image
    }
    hasFrame = true
    refreshPlaceholder()
  }

  // MARK: - Placeholder

  /// What the middle of the tile offers: the picker, a permission fix, a
  /// retry — or nothing at all, once there is a picture.
  struct Placeholder: Equatable {
    enum Action: Equatable {
      case pickWindow
      case allowScreenRecording
      case retry
    }

    var symbol: String
    var message: String
    var actionTitle: String?
    var actionSymbol: String?
    var action: Action?
  }

  private var placeholderAction: Placeholder.Action?

  static func placeholder(
    status: WindowStreamSessionStore.Status,
    binding: WindowStreamBinding?,
    hasFrame: Bool
  ) -> Placeholder? {
    // TODO: localize once a String Catalog is in place.
    switch status {
    case .unbound:
      return Placeholder(
        symbol: "macwindow.on.rectangle",
        message: "Stream a macOS window onto the canvas.",
        actionTitle: "Pick a window",
        actionSymbol: "list.bullet",
        action: .pickWindow
      )
    case .denied:
      return Placeholder(
        symbol: "lock.display",
        message: "Mosaic needs Screen Recording to show another app's window.",
        actionTitle: "Allow Screen Recording…",
        actionSymbol: "lock.open",
        action: .allowScreenRecording
      )
    case .sourceMissing:
      let app = binding?.applicationName ?? "The source app"
      return Placeholder(
        symbol: "questionmark.app.dashed",
        message: "\(app) has no matching window open.",
        actionTitle: "Retry",
        actionSymbol: "arrow.clockwise",
        action: .retry
      )
    case let .failed(message):
      return Placeholder(
        symbol: "exclamationmark.triangle",
        message: message,
        actionTitle: "Retry",
        actionSymbol: "arrow.clockwise",
        action: .retry
      )
    case .connecting:
      return hasFrame
        ? nil
        : Placeholder(symbol: "macwindow.on.rectangle", message: "Connecting…")
    case .noFrames:
      let app = binding?.applicationName ?? "The source app"
      return hasFrame
        ? nil
        : Placeholder(
          symbol: "rectangle.on.rectangle.slash",
          message:
            "macOS is not drawing this window. A fullscreen app sits on its own "
            + "Space, and only the Space you are looking at gets composited — "
            + "take \(app) out of fullscreen, then retry.",
          actionTitle: "Retry",
          actionSymbol: "arrow.clockwise",
          action: .retry
        )
    case .streaming, .frozen, .paused:
      // A slot lost to another tile keeps the last frame; only a tile that
      // never got one needs to explain itself.
      return hasFrame
        ? nil
        : Placeholder(
          symbol: "macwindow.on.rectangle",
          message: "Waiting for the first frame…"
        )
    }
  }

  private func refreshPlaceholder() {
    guard
      let placeholder = Self.placeholder(status: status, binding: binding, hasFrame: hasFrame)
    else {
      placeholderStack.isHidden = true
      placeholderAction = nil
      refreshStatusLine()
      return
    }

    placeholderStack.isHidden = false
    placeholderIcon.image = NSImage(
      systemSymbolName: placeholder.symbol,
      accessibilityDescription: nil
    )
    placeholderLabel.stringValue = placeholder.message
    placeholderButton.title = placeholder.actionTitle ?? ""
    placeholderButton.systemImage = placeholder.actionSymbol
    placeholderAction = placeholder.action
    // Below a certain size the stack is bigger than the tile it sits in; the
    // icon alone still says what kind of tile this is.
    let compact = previewHost.bounds.height < 92 || previewHost.bounds.width < 160
    placeholderLabel.isHidden = compact
    placeholderButton.isHidden = compact || placeholder.actionTitle == nil
    refreshStatusLine()
  }

  /// One line: what it is bound to, and how the stream is doing.
  static func statusLine(
    status: WindowStreamSessionStore.Status,
    stats: WindowStreamSessionStore.Stats,
    binding: WindowStreamBinding?
  ) -> String {
    // TODO: localize once a String Catalog is in place.
    guard let binding else { return "" }
    switch status {
    case .streaming:
      let rate = String(format: "%.0f fps", stats.framesPerSecond)
      let size = stats.width > 0 ? " · \(stats.width)×\(stats.height)" : ""
      return "\(binding.displayName) · \(rate)\(size)"
    case .frozen:
      return "\(binding.displayName) · paused while small"
    case .paused:
      return "\(binding.displayName) · paused, too many live windows"
    case .connecting:
      return "\(binding.displayName) · connecting…"
    case .noFrames:
      return "\(binding.displayName) · not being drawn (fullscreen?)"
    case .sourceMissing:
      return "\(binding.displayName) · not open"
    case .denied:
      return "Screen Recording is off"
    case .failed(let message):
      return message
    case .unbound:
      return ""
    }
  }

  private func refreshStatusLine() {
    statusLabel.stringValue = Self.statusLine(status: status, stats: stats, binding: binding)
    let hidden = tier == .thumbnail || statusLabel.stringValue.isEmpty
    statusLabel.isHidden = hidden
    statusLineHeightConstraint?.constant = hidden ? 0 : statusLineHeight
  }

  private func activatePlaceholderAction() {
    switch placeholderAction {
    case .pickWindow:
      onRequestChooseWindow?()
    case .allowScreenRecording:
      // Granted here and now is rare — the usual outcome is the system prompt
      // or Settings opening — but when it happens the tile should connect
      // rather than sit on an out-of-date refusal.
      if sessions.requestScreenRecordingAccess() {
        sessions.retry(nodeID)
      }
    case .retry:
      sessions.retry(nodeID)
    case nil:
      break
    }
  }

  // MARK: - Input

  /// Splits the tile between the canvas and the stream, exactly as the terminal
  /// tile does: the title bar and the resize corner always belong to the
  /// canvas, and the body only takes clicks once the tile is the focused one.
  override func hitTest(_ point: NSPoint) -> NSView? {
    let local = convert(point, from: superview)
    if settingsButton.frame.contains(local) || maximizeButton.frame.contains(local)
      || closeButton.frame.contains(local)
      || (!focusSourceButton.isHidden && focusSourceButton.frame.contains(local))
    {
      return super.hitTest(point)
    }
    if titleBarRect.contains(local) { return nil }
    if !isMaximized, resizeHandleRect.contains(local) { return nil }
    guard tier == .live else { return nil }
    return super.hitTest(point) ?? (bounds.contains(local) ? self : nil)
  }

  /// Clicking the picture brings the real app forward. Mosaic only has pixels,
  /// so "go work on it" means going to the app itself.
  override func mouseDown(with event: NSEvent) {
    guard tier == .live, hasFrame else {
      super.mouseDown(with: event)
      return
    }
    sessions.focusSource(for: nodeID)
  }

  /// Grab area reserved for the canvas: everything above the content.
  private var titleBarRect: NSRect {
    NSRect(x: 0, y: 0, width: bounds.width, height: titleLabel.frame.maxY + titleToBody)
  }

  /// Bottom-right corner, matching `InfiniteCanvasNSView.resizeHandleSize` in
  /// the same world units this view is laid out in.
  private var resizeHandleRect: NSRect {
    NSRect(x: bounds.maxX - 16, y: bounds.maxY - 16, width: 16, height: 16)
  }

  // MARK: - Layout

  override func layout() {
    super.layout()
    refreshPlaceholder()
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    applyColors()
  }

  // MARK: - Appearance

  private func applyColors() {
    withEffectiveAppearance {
      layer?.backgroundColor = theme.colors.background.cgColor
      // Selection is the accent at full strength on every tier — the same rule
      // the other tile kinds follow.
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
      // A dark plate behind the picture, so a letterboxed window does not sit
      // on the tile's own surface with two different greys meeting mid-frame.
      previewHost.layer?.backgroundColor = theme.colors.controlTrack.cgColor
    }
    titleLabel.textColor = theme.colors.text
    shortcutBadge.textColor = theme.colors.tertiaryText
    statusLabel.textColor = theme.colors.grayText
    placeholderLabel.textColor = theme.colors.grayText
    placeholderIcon.contentTintColor = theme.colors.tertiaryText
    placeholderButton.apply(theme: theme)
    focusSourceButton.apply(tint: theme.colors.grayText)
    settingsButton.apply(tint: theme.colors.grayText)
    maximizeButton.apply(tint: theme.colors.grayText)
    closeButton.apply(tint: theme.colors.grayText)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyColors()
  }
}

/// The rectangle the captured window is drawn in.
///
/// Its own view rather than a bare layer inside the tile: the layer has to be
/// resized whenever this rectangle is, and a view is the thing AppKit tells
/// about that. Doing it from the tile's `layout()` depends on the constraint
/// engine having already sized this subview, which is not a guarantee worth
/// resting a black rectangle on.
@MainActor
private final class WindowStreamPreviewView: NSView {
  /// An `IOSurface` while streaming (handed straight from the capture pipeline,
  /// never copied) or a `CGImage` still once it stops.
  var contents: Any? {
    didSet { imageLayer.contents = contents }
  }

  private let imageLayer = CALayer()

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.masksToBounds = true
    layer?.cornerRadius = 6
    // Letterbox rather than crop or stretch: a window's shape is not the
    // tile's, and showing part of it or a distorted one would both be worse
    // than bars.
    imageLayer.contentsGravity = .resizeAspect
    imageLayer.magnificationFilter = .trilinear
    imageLayer.minificationFilter = .trilinear
    layer?.addSublayer(imageLayer)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func layout() {
    super.layout()
    imageLayer.frame = bounds
    imageLayer.contentsScale = window?.backingScaleFactor ?? 2
  }
}
