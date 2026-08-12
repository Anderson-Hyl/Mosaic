import AppKit
import MosaicComponents
import MosaicCore

/// Sticky tile: a note body on a fixed pastel fill.
///
/// Same three tiers as a note. The fill and ink are absolute — a sticky's
/// color is a label the user picked, the same in either appearance, like a
/// workspace accent — so only the selection border follows the theme.
@MainActor
final class StickyNodeView: NSView {
  var onContentChange: ((CanvasNodeID, String) -> Void)?
  var onEndEditing: ((CanvasNodeID) -> Void)?
  var onColorChange: ((CanvasNodeID, StickyColor) -> Void)?
  var onCopied: (() -> Void)?
  var onRequestToggleMaximize: (() -> Void)?
  var onRequestClose: (() -> Void)?
  var onRequestSettings: (() -> Void)?

  private(set) var nodeID: CanvasNodeID
  private var tier: NodeRenderTier
  private var theme: MosaicTheme
  private var isSelected = false
  private var isMaximized = false
  private var isHovered = false
  private var color: StickyColor = .standard
  private var storedBody = ""

  private let titleLabel = NSTextField(labelWithString: "")
  private let bodyLabel = NSTextField(wrappingLabelWithString: "")
  private var scrollView: NSScrollView?
  private var textView: NoteTextView?
  private let swatchRow = StickySwatchRow()
  private let copyButton = TileTitleBarButton(
    systemImage: "doc.on.doc",
    accessibilityLabel: "Copy Note"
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
  private let shortcutBadge = NSTextField(labelWithString: "")

  private let padding: CGFloat = 12
  private let titleToBody: CGFloat = 6
  private let titleBarButtonSize: CGFloat = 18
  private let maximizedTitleBarButtonSize: CGFloat = 24
  private var titleBarButtonSizeConstraints: [NSLayoutConstraint] = []

  init(node: CanvasNode, tier: NodeRenderTier, theme: MosaicTheme) {
    self.nodeID = node.id
    self.tier = tier
    self.theme = theme
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = 10
    layer?.masksToBounds = true

    titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.maximumNumberOfLines = 1
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)

    bodyLabel.font = .systemFont(ofSize: 12, weight: .regular)
    bodyLabel.lineBreakMode = .byWordWrapping
    bodyLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(bodyLabel)

    copyButton.translatesAutoresizingMaskIntoConstraints = false
    settingsButton.translatesAutoresizingMaskIntoConstraints = false
    maximizeButton.translatesAutoresizingMaskIntoConstraints = false
    closeButton.translatesAutoresizingMaskIntoConstraints = false
    shortcutBadge.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
    shortcutBadge.translatesAutoresizingMaskIntoConstraints = false
    swatchRow.translatesAutoresizingMaskIntoConstraints = false
    addSubview(copyButton)
    addSubview(settingsButton)
    addSubview(maximizeButton)
    addSubview(closeButton)
    addSubview(shortcutBadge)
    copyButton.onActivate = { [weak self] in self?.copyBody() }
    settingsButton.onActivate = { [weak self] in self?.onRequestSettings?() }
    maximizeButton.onActivate = { [weak self] in self?.onRequestToggleMaximize?() }
    closeButton.onActivate = { [weak self] in self?.onRequestClose?() }
    swatchRow.onPick = { [weak self] picked in
      guard let self, picked != self.color else { return }
      // Paint immediately; the store round-trip must not flash the old fill.
      self.color = picked
      self.swatchRow.current = picked
      self.applyColors()
      self.onColorChange?(self.nodeID, picked)
    }

    shortcutBadge.setContentCompressionResistancePriority(.required, for: .horizontal)
    NSLayoutConstraint.activate([
      titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: padding),

      shortcutBadge.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
      shortcutBadge.firstBaselineAnchor.constraint(equalTo: titleLabel.firstBaselineAnchor),
      shortcutBadge.trailingAnchor.constraint(
        lessThanOrEqualTo: copyButton.leadingAnchor,
        constant: -8
      ),

      bodyLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      bodyLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      bodyLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: titleToBody),
      bodyLabel.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -padding),

      closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
      closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

      maximizeButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -2),
      maximizeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

      settingsButton.trailingAnchor.constraint(equalTo: maximizeButton.leadingAnchor, constant: -2),
      settingsButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

      copyButton.trailingAnchor.constraint(equalTo: settingsButton.leadingAnchor, constant: -2),
      copyButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
    ])
    titleBarButtonSizeConstraints = [copyButton, settingsButton, maximizeButton, closeButton]
      .flatMap { button in
        [
          button.widthAnchor.constraint(equalToConstant: titleBarButtonSize),
          button.heightAnchor.constraint(equalToConstant: titleBarButtonSize),
        ]
      }
    NSLayoutConstraint.activate(titleBarButtonSizeConstraints)

    // The swatch pill floats over the body's top-right corner, Campus-style.
    addSubview(swatchRow)
    NSLayoutConstraint.activate([
      swatchRow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
      swatchRow.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
    ])

    apply(node: node, tier: tier, theme: theme, isSelected: false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool { true }

  /// Driven by the host's tracking area — content hit-tests often return nil
  /// so the sticky itself never sees mouseEntered.
  func setHovered(_ hovered: Bool) {
    guard isHovered != hovered else { return }
    isHovered = hovered
    refreshSwatchVisibility()
  }

  override func hitTest(_ point: NSPoint) -> NSView? {
    let local = convert(point, from: superview)
    if copyButton.frame.contains(local) || settingsButton.frame.contains(local)
      || maximizeButton.frame.contains(local)
      || closeButton.frame.contains(local)
    {
      return super.hitTest(point)
    }
    // Swatches are pickable whenever visible — hover or live — so recoloring
    // does not require activating the sticky for text editing first.
    if !swatchRow.isHidden, swatchRow.frame.contains(local) {
      return super.hitTest(point)
    }
    if titleBarRect.contains(local) { return nil }
    if !isMaximized, resizeHandleRect.contains(local) { return nil }
    guard tier == .live else { return nil }
    return super.hitTest(point)
  }

  private var titleBarRect: NSRect {
    NSRect(x: 0, y: 0, width: bounds.width, height: titleLabel.frame.maxY + titleToBody)
  }

  private var resizeHandleRect: NSRect {
    NSRect(x: bounds.maxX - 16, y: bounds.maxY - 16, width: 16, height: 16)
  }

  func apply(
    node: CanvasNode,
    tier: NodeRenderTier,
    theme: MosaicTheme,
    isSelected: Bool,
    isMaximized: Bool = false
  ) {
    self.nodeID = node.id
    self.tier = tier
    self.theme = theme
    self.isSelected = isSelected
    self.isMaximized = isMaximized
    self.color = node.stickyColor ?? .standard
    storedBody = node.content

    titleLabel.stringValue = node.title
    copyButton.isHidden = tier == .thumbnail
    settingsButton.isHidden = tier == .thumbnail
    maximizeButton.isHidden = tier == .thumbnail
    closeButton.isHidden = tier == .thumbnail
    shortcutBadge.stringValue = node.shortcutDigit.map { "⌘\($0)" } ?? ""
    shortcutBadge.isHidden = tier == .thumbnail
    swatchRow.current = color
    refreshSwatchVisibility()
    let buttonSize = isMaximized ? maximizedTitleBarButtonSize : titleBarButtonSize
    for constraint in titleBarButtonSizeConstraints {
      constraint.constant = buttonSize
    }
    copyButton.setProminent(isMaximized)
    settingsButton.setProminent(isMaximized)
    maximizeButton.setProminent(isMaximized)
    closeButton.setProminent(isMaximized)
    maximizeButton.setSystemImage(
      isMaximized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
      accessibilityLabel: isMaximized ? "Restore" : "Maximize"
    )

    switch tier {
    case .thumbnail:
      teardownTextView()
      bodyLabel.isHidden = true

    case .preview:
      teardownTextView()
      bodyLabel.isHidden = false
      bodyLabel.stringValue = node.content

    case .live:
      bodyLabel.isHidden = true
      makeTextViewIfNeeded()
      if let textView, textView.string != node.content, !textView.isUserEditing {
        textView.string = node.content
      }
    }

    applyColors()
    restoreFirstResponderIfNeeded()
  }

  func beginEditing() {
    guard let textView else { return }
    window?.makeFirstResponder(textView)
    textView.setSelectedRange(NSRange(location: textView.string.count, length: 0))
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    applyColors()
    restoreFirstResponderIfNeeded()
  }

  private func restoreFirstResponderIfNeeded() {
    guard tier == .live,
      let textView,
      let window,
      textView.window === window,
      window.firstResponder !== textView
    else { return }
    window.makeFirstResponder(textView)
  }

  private func makeTextViewIfNeeded() {
    guard textView == nil else { return }

    let scroll = NSScrollView(frame: .zero)
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.hasHorizontalScroller = false
    scroll.autohidesScrollers = true
    scroll.scrollerStyle = .overlay
    scroll.borderType = .noBorder
    scroll.translatesAutoresizingMaskIntoConstraints = false

    let text = NoteTextView(frame: .zero)
    text.isEditable = true
    text.isSelectable = true
    text.isRichText = false
    text.usesFontPanel = true
    text.allowsUndo = true
    text.drawsBackground = false
    text.isVerticallyResizable = true
    text.isHorizontallyResizable = false
    text.isContinuousSpellCheckingEnabled = true
    text.isGrammarCheckingEnabled = false
    text.isAutomaticSpellingCorrectionEnabled = false
    text.isAutomaticQuoteSubstitutionEnabled = false
    text.isAutomaticDashSubstitutionEnabled = false
    text.isAutomaticTextReplacementEnabled = false
    text.usesFindBar = true
    text.isIncrementalSearchingEnabled = true
    text.textContainerInset = NSSize(width: 0, height: 0)
    text.textContainer?.widthTracksTextView = true
    text.font = .systemFont(ofSize: 12, weight: .regular)
    text.onTextChange = { [weak self] string in
      guard let self else { return }
      self.onContentChange?(self.nodeID, string)
    }
    text.onEndEditing = { [weak self] in
      guard let self else { return }
      self.onEndEditing?(self.nodeID)
    }

    scroll.documentView = text
    addSubview(scroll, positioned: .below, relativeTo: swatchRow)
    NSLayoutConstraint.activate([
      scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      scroll.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: titleToBody),
      scroll.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding),
    ])

    scrollView = scroll
    textView = text
  }

  private func teardownTextView() {
    guard let scrollView else { return }
    scrollView.removeFromSuperview()
    self.scrollView = nil
    textView = nil
  }

  private func copyBody() {
    let text = textView?.string ?? storedBody
    guard !text.isEmpty else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    onCopied?()
  }

  /// Campus: the color pill appears on hover (or while selected / live for
  /// typing). Thumbnails stay chrome-free.
  private func refreshSwatchVisibility() {
    let show = tier != .thumbnail && (isHovered || isSelected || tier == .live)
    swatchRow.isHidden = !show
  }

  private func applyColors() {
    let ink = Self.nsColor(StickyColor.ink)
    let fadedInk = Self.nsColor(StickyColor.ink, alpha: 0.65)
    layer?.backgroundColor = Self.nsColor(color.fill).cgColor
    withEffectiveAppearance {
      // Selection stays on the theme accent so a selected sticky reads like
      // every other selected tile; at rest the border is the color's own edge.
      switch tier {
      case .thumbnail, .preview:
        layer?.borderWidth = isSelected ? 2 : 1
        layer?.borderColor =
          isSelected ? theme.colors.accent.cgColor : Self.nsColor(color.edge).cgColor
      case .live:
        layer?.borderWidth = 2
        layer?.borderColor = theme.colors.accent.cgColor
      }
    }
    titleLabel.textColor = ink
    bodyLabel.textColor = ink
    textView?.textColor = ink
    textView?.insertionPointColor = ink
    shortcutBadge.textColor = fadedInk
    copyButton.apply(tint: fadedInk)
    settingsButton.apply(tint: fadedInk)
    maximizeButton.apply(tint: fadedInk)
    closeButton.apply(tint: fadedInk)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyColors()
  }

  static func nsColor(_ rgba: MosaicRGBA, alpha: Double? = nil) -> NSColor {
    NSColor(
      srgbRed: rgba.red,
      green: rgba.green,
      blue: rgba.blue,
      alpha: alpha ?? rgba.alpha
    )
  }
}

/// The five color dots, in a small capsule that floats on the sticky.
@MainActor
final class StickySwatchRow: NSView {
  var onPick: ((StickyColor) -> Void)?
  var current: StickyColor = .standard {
    didSet {
      guard current != oldValue else { return }
      refresh()
    }
  }

  private var buttons: [StickySwatchButton] = []

  init() {
    super.init(frame: .zero)
    wantsLayer = true
    layer?.backgroundColor = NSColor.white.withAlphaComponent(0.55).cgColor

    let stack = NSStackView()
    stack.orientation = .horizontal
    stack.spacing = 6
    stack.translatesAutoresizingMaskIntoConstraints = false
    for color in StickyColor.allCases {
      let button = StickySwatchButton(color: color)
      button.onActivate = { [weak self] in self?.onPick?(color) }
      buttons.append(button)
      stack.addArrangedSubview(button)
    }
    addSubview(stack)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
      stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
      stack.topAnchor.constraint(equalTo: topAnchor, constant: 5),
      stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
    ])
    refresh()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func layout() {
    super.layout()
    layer?.cornerRadius = bounds.height / 2
  }

  private func refresh() {
    for button in buttons {
      button.isCurrent = button.color == current
    }
  }
}

@MainActor
final class StickySwatchButton: NSView {
  let color: StickyColor
  var onActivate: (() -> Void)?
  var isCurrent = false {
    didSet {
      guard isCurrent != oldValue else { return }
      paint()
    }
  }

  private let diameter: CGFloat = 14
  private var isPressed = false
  private var pressWindowLocation: NSPoint?

  init(color: StickyColor) {
    self.color = color
    super.init(frame: .zero)
    wantsLayer = true
    translatesAutoresizingMaskIntoConstraints = false
    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: diameter),
      heightAnchor.constraint(equalToConstant: diameter),
    ])
    layer?.cornerRadius = diameter / 2
    setAccessibilityRole(.button)
    setAccessibilityLabel("\(color.title) sticky")
    toolTip = color.title
    paint()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func mouseDown(with event: NSEvent) {
    // Absorb the press so the canvas does not treat it as a drag/activation.
    isPressed = true
    pressWindowLocation = event.locationInWindow
  }

  override func mouseUp(with event: NSEvent) {
    let wasPressed = isPressed
    isPressed = false
    guard wasPressed else { return }
    let travel =
      pressWindowLocation.map {
        hypot(event.locationInWindow.x - $0.x, event.locationInWindow.y - $0.y)
      } ?? 0
    pressWindowLocation = nil
    guard travel <= 8 else { return }
    let local = convert(event.locationInWindow, from: nil)
    guard bounds.insetBy(dx: -4, dy: -4).contains(local) else { return }
    onActivate?()
  }

  private func paint() {
    layer?.backgroundColor = StickyNodeView.nsColor(color.fill).cgColor
    layer?.borderWidth = isCurrent ? 2 : 1
    layer?.borderColor =
      isCurrent
      ? StickyNodeView.nsColor(StickyColor.ink).cgColor
      : StickyNodeView.nsColor(color.edge).cgColor
  }
}
