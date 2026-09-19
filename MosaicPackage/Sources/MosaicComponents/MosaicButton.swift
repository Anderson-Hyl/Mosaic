import AppKit

public enum MosaicButtonStyle: Equatable, Sendable, Hashable {
  /// Solid accent. One per surface at most — it is the surface's main action.
  case primary
  /// Raised plate on the panel. The workhorse.
  case secondary
  /// No fill until hovered; for tertiary actions that shouldn't add weight.
  case plain
  /// Destructive: danger-coloured content on a quiet fill until engaged.
  case destructive
}

/// Themed push button built on `MosaicColorTokens`, matching the context menu
/// and segmented control: flat fills, no strokes, interaction shown by stepping
/// the surface rather than by bezels.
@MainActor
public final class MosaicButton: NSControl {
  public var theme: MosaicTheme = .standard {
    didSet { applyTheme() }
  }

  public var style: MosaicButtonStyle {
    didSet {
      guard style != oldValue else { return }
      refreshAppearance()
    }
  }

  public var title: String {
    didSet {
      titleLabel.stringValue = title
      setAccessibilityLabel(title)
      applyContentLayout()
      invalidateIntrinsicContentSize()
    }
  }

  public var systemImage: String? {
    didSet {
      guard systemImage != oldValue else { return }
      applySymbol()
      applyContentLayout()
      invalidateIntrinsicContentSize()
    }
  }

  /// Artwork instead of a symbol, for a button that is *about* a thing with a
  /// face — a tile's profile. Wins over `systemImage`.
  public var image: NSImage? {
    didSet {
      guard image !== oldValue else { return }
      applySymbol()
      applyContentLayout()
      invalidateIntrinsicContentSize()
    }
  }

  public var onActivate: (() -> Void)?

  public override var isEnabled: Bool {
    didSet { refreshAppearance() }
  }

  private let titleLabel = NSTextField(labelWithString: "")
  private let iconView = NSImageView(frame: .zero)
  private let stack = NSStackView()
  private var isHovered = false
  private var isPressed = false
  private var heightConstraint: NSLayoutConstraint?
  private var leadingPaddingConstraint: NSLayoutConstraint?
  private var trailingPaddingConstraint: NSLayoutConstraint?

  /// An icon-only button is typically pinned to a compact square (the sidebar's
  /// 28pt `+`); demanding the full text padding there leaves the icon no room
  /// and AutoLayout crushes it invisible.
  private var horizontalPadding: CGFloat {
    title.isEmpty && (systemImage != nil || image != nil) ? 6 : 12
  }

  public init(
    title: String,
    systemImage: String? = nil,
    style: MosaicButtonStyle = .secondary
  ) {
    self.title = title
    self.systemImage = systemImage
    self.style = style
    super.init(frame: .zero)
    commonInit()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private func commonInit() {
    wantsLayer = true
    layer?.masksToBounds = true
    focusRingType = .exterior

    titleLabel.stringValue = title
    titleLabel.alignment = .center
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.isSelectable = false
    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    setAccessibilityLabel(title)

    iconView.imageScaling = .scaleProportionallyDown
    applySymbol()

    stack.orientation = .horizontal
    stack.alignment = .centerY
    stack.spacing = theme.spacingXS
    stack.translatesAutoresizingMaskIntoConstraints = false
    stack.addArrangedSubview(iconView)
    stack.addArrangedSubview(titleLabel)
    addSubview(stack)

    let height = heightAnchor.constraint(equalToConstant: theme.controlHeight)
    heightConstraint = height
    let leadingPadding = stack.leadingAnchor.constraint(
      greaterThanOrEqualTo: leadingAnchor,
      constant: horizontalPadding
    )
    let trailingPadding = stack.trailingAnchor.constraint(
      lessThanOrEqualTo: trailingAnchor,
      constant: -horizontalPadding
    )
    leadingPaddingConstraint = leadingPadding
    trailingPaddingConstraint = trailingPadding
    NSLayoutConstraint.activate([
      height,
      stack.centerXAnchor.constraint(equalTo: centerXAnchor),
      stack.centerYAnchor.constraint(equalTo: centerYAnchor),
      leadingPadding,
      trailingPadding,
    ])

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeInKeyWindow, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )

    setAccessibilityRole(.button)
    setAccessibilityLabel(title)
    applyContentLayout()
    applyTheme()
  }

  /// A hidden arranged view drops out of the stack, so an icon-only button
  /// centers its glyph rather than the glyph plus an empty label's spacing.
  private func applyContentLayout() {
    titleLabel.isHidden = title.isEmpty
    leadingPaddingConstraint?.constant = horizontalPadding
    trailingPaddingConstraint?.constant = -horizontalPadding
  }

  private func applySymbol() {
    if let image {
      iconView.image = image
      iconView.symbolConfiguration = nil
      iconView.isHidden = false
    } else if let systemImage {
      iconView.image = NSImage(systemSymbolName: systemImage, accessibilityDescription: title)
      iconView.symbolConfiguration = .init(pointSize: 11, weight: .semibold)
      iconView.isHidden = false
    } else {
      iconView.image = nil
      iconView.isHidden = true
    }
  }

  private func applyTheme() {
    heightConstraint?.constant = theme.controlHeight
    stack.spacing = theme.spacingXS
    refreshAppearance()
    invalidateIntrinsicContentSize()
  }

  public override var intrinsicContentSize: NSSize {
    let fitting = stack.fittingSize
    return NSSize(
      width: fitting.width + horizontalPadding * 2,
      height: theme.controlHeight
    )
  }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshAppearance()
  }

  private var state: MosaicControlState {
    if !isEnabled { return .disabled }
    if isPressed { return .pressed }
    if isHovered { return .hover }
    return .normal
  }

  private func refreshAppearance() {
    let colors = theme.colors
    let fill: NSColor
    let content: NSColor

    switch (style, state) {
    case (_, .disabled):
      fill = style == .primary ? colors.controlSurface : .clear
      content = colors.tertiaryText

    case (.primary, .pressed):
      fill = colors.accentPressed
      content = MosaicPalette.color(MosaicPalette.slate50)
    case (.primary, .hover):
      fill = colors.accentHover
      content = MosaicPalette.color(MosaicPalette.slate50)
    case (.primary, _):
      fill = colors.accent
      content = MosaicPalette.color(MosaicPalette.slate50)

    case (.secondary, .pressed):
      fill = colors.controlSurfacePressed
      content = colors.text
    case (.secondary, .hover):
      fill = colors.controlSurfaceHover
      content = colors.text
    case (.secondary, _):
      fill = colors.controlSurface
      content = colors.text

    case (.plain, .pressed):
      fill = colors.controlSurfaceHover
      content = colors.text
    case (.plain, .hover):
      fill = colors.controlSurface
      content = colors.text
    case (.plain, _):
      fill = .clear
      content = colors.grayText

    case (.destructive, .pressed):
      fill = colors.dangerPressed
      content = colors.danger
    case (.destructive, .hover):
      fill = colors.dangerMuted
      content = colors.danger
    case (.destructive, _):
      fill = colors.controlSurface
      content = colors.danger
    }

    withEffectiveAppearance {
      layer?.cornerRadius = theme.cornerRadiusSmall
      layer?.backgroundColor = fill.cgColor
    }
    titleLabel.font = style == .primary ? theme.fontMedium : theme.fontRegular
    titleLabel.textColor = content
    iconView.contentTintColor = content
  }

  // MARK: - Input

  public override func mouseEntered(with event: NSEvent) {
    guard isEnabled else { return }
    isHovered = true
    refreshAppearance()
  }

  public override func mouseExited(with event: NSEvent) {
    isHovered = false
    isPressed = false
    refreshAppearance()
  }

  public override func mouseDown(with event: NSEvent) {
    guard isEnabled else { return }
    isPressed = true
    refreshAppearance()
  }

  public override func mouseUp(with event: NSEvent) {
    guard isEnabled else { return }
    let wasPressed = isPressed
    isPressed = false
    refreshAppearance()
    let location = convert(event.locationInWindow, from: nil)
    if wasPressed, bounds.contains(location) {
      activate()
    }
  }

  private func activate() {
    onActivate?()
    sendAction(action, to: target)
  }

  // MARK: - Keyboard / focus

  public override var acceptsFirstResponder: Bool { isEnabled }
  public override var canBecomeKeyView: Bool { isEnabled }

  public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  public override func keyDown(with event: NSEvent) {
    // Space or Return activates, matching AppKit push buttons.
    if event.keyCode == 49 || event.keyCode == 36 || event.keyCode == 76 {
      guard isEnabled else { return }
      activate()
      return
    }
    super.keyDown(with: event)
  }

  public override func drawFocusRingMask() {
    NSBezierPath(
      roundedRect: bounds,
      xRadius: theme.cornerRadiusSmall,
      yRadius: theme.cornerRadiusSmall
    ).fill()
  }

  public override var focusRingMaskBounds: NSRect { bounds }
}
