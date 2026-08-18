import AppKit

public enum MosaicGlyphButtonSize: Equatable, Sendable {
  case small
  case medium
  case large

  public var side: CGFloat {
    switch self {
    case .small: 18
    case .medium: 22
    case .large: 28
    }
  }

  var glyphSide: CGFloat {
    switch self {
    case .small: 11
    case .medium: 13
    case .large: 14
    }
  }

  var symbolPointSize: CGFloat {
    switch self {
    case .small: 11
    case .medium: 13
    case .large: 13
    }
  }

  func cornerRadius(theme: MosaicTheme, chrome: MosaicGlyphChrome) -> CGFloat {
    switch chrome {
    case .floating:
      return theme.cornerRadiusLarge
    case .ghost:
      switch self {
      case .small: return theme.cornerRadiusNested
      case .medium: return theme.cornerRadiusSmall
      case .large: return theme.cornerRadiusMedium
      }
    }
  }
}

public enum MosaicGlyphChrome: Equatable, Sendable {
  case ghost
  case floating
}

@MainActor
public final class MosaicGlyphButton: NSView {
  public var onActivate: (() -> Void)?
  public var onActivateEvent: ((NSEvent) -> Void)?

  public var theme: MosaicTheme = .standard {
    didSet { refresh() }
  }

  public var size: MosaicGlyphButtonSize {
    didSet {
      guard size != oldValue else { return }
      applySize()
    }
  }

  public var chrome: MosaicGlyphChrome {
    didSet {
      guard chrome != oldValue else { return }
      refresh()
    }
  }

  public var systemImage: String {
    didSet { applySymbol() }
  }

  public var hoverTint: NSColor? {
    didSet { refresh() }
  }

  public var isEnabled: Bool = true {
    didSet {
      guard isEnabled != oldValue else { return }
      refresh()
    }
  }

  private let imageView = NSImageView(frame: .zero)
  private var isHovered = false
  private var isPressed = false
  private var pressWindowLocation: NSPoint?
  private var tint: NSColor?
  private var accessibilityName: String
  private var widthConstraint: NSLayoutConstraint?
  private var heightConstraint: NSLayoutConstraint?

  public init(
    systemImage: String,
    accessibilityLabel: String,
    size: MosaicGlyphButtonSize = .small,
    chrome: MosaicGlyphChrome = .ghost,
    hoverTint: NSColor? = nil,
    toolTip: String? = nil
  ) {
    self.systemImage = systemImage
    self.accessibilityName = accessibilityLabel
    self.size = size
    self.chrome = chrome
    self.hoverTint = hoverTint
    super.init(frame: .zero)
    wantsLayer = true

    imageView.imageScaling = .scaleProportionallyUpOrDown
    imageView.translatesAutoresizingMaskIntoConstraints = true
    imageView.autoresizingMask = []
    addSubview(imageView)

    let width = widthAnchor.constraint(equalToConstant: size.side)
    let height = heightAnchor.constraint(equalToConstant: size.side)
    width.priority = .defaultHigh
    height.priority = .defaultHigh
    widthConstraint = width
    heightConstraint = height
    NSLayoutConstraint.activate([width, height])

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
    self.toolTip = toolTip ?? accessibilityLabel
    setSystemImage(systemImage, accessibilityLabel: accessibilityLabel, toolTip: toolTip)
    refresh()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override var intrinsicContentSize: NSSize {
    NSSize(width: size.side, height: size.side)
  }

  public func setSystemImage(
    _ name: String,
    accessibilityLabel: String,
    toolTip: String? = nil
  ) {
    systemImage = name
    accessibilityName = accessibilityLabel
    setAccessibilityLabel(accessibilityLabel)
    if let toolTip {
      self.toolTip = toolTip
    }
    applySymbol()
  }

  public func setProminent(_ prominent: Bool) {
    size = prominent ? .medium : .small
  }

  public func apply(tint: NSColor) {
    self.tint = tint
    refresh()
  }

  public func apply(theme: MosaicTheme) {
    self.theme = theme
  }

  public override func layout() {
    super.layout()
    let side = min(size.glyphSide, min(bounds.width, bounds.height))
    imageView.frame = NSRect(
      x: ((bounds.width - side) / 2).rounded(),
      y: ((bounds.height - side) / 2).rounded(),
      width: side,
      height: side
    )
  }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refresh()
  }

  public override func hitTest(_ point: NSPoint) -> NSView? {
    guard !isHidden, frame.contains(point) else { return nil }
    return self
  }

  public override func mouseEntered(with event: NSEvent) {
    isHovered = true
    refresh()
  }

  public override func mouseExited(with event: NSEvent) {
    isHovered = false
    isPressed = false
    refresh()
  }

  public override func mouseDown(with event: NSEvent) {
    guard isEnabled else { return }
    isPressed = true
    pressWindowLocation = event.locationInWindow
    refresh()
  }

  public override func mouseUp(with event: NSEvent) {
    let wasPressed = isPressed
    isPressed = false
    refresh()
    guard isEnabled, wasPressed else { return }
    let travel =
      pressWindowLocation.map {
        hypot(event.locationInWindow.x - $0.x, event.locationInWindow.y - $0.y)
      } ?? 0
    pressWindowLocation = nil
    if travel <= 8 {
      onActivate?()
      onActivateEvent?(event)
    }
  }

  public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  private func applySize() {
    widthConstraint?.constant = size.side
    heightConstraint?.constant = size.side
    invalidateIntrinsicContentSize()
    applySymbol()
    needsLayout = true
    refresh()
  }

  private func applySymbol() {
    imageView.image = NSImage(
      systemSymbolName: systemImage,
      accessibilityDescription: accessibilityName
    )
    imageView.symbolConfiguration = .init(pointSize: size.symbolPointSize, weight: .semibold)
  }

  private func refresh() {
    let idleTint = tint ?? theme.colors.grayText
    let engaged = isEnabled && (isHovered || isPressed)
    let glyph = engaged ? (hoverTint ?? idleTint) : idleTint
    imageView.contentTintColor = isEnabled ? glyph : glyph.withAlphaComponent(0.45)
    alphaValue = isEnabled ? 1 : (chrome == .floating ? 0.7 : 0.55)
    setAccessibilityEnabled(isEnabled)

    withEffectiveAppearance {
      layer?.cornerRadius = size.cornerRadius(theme: theme, chrome: chrome)
      switch chrome {
      case .floating:
        theme.paintFloatingChrome(
          on: layer,
          plate: theme.colors.panelBackground,
          cornerRadius: size.cornerRadius(theme: theme, chrome: chrome),
          shadow: isEnabled ? theme.shadowSmall : theme.shadowSmall.withOpacity(0.1)
        )
      case .ghost:
        let wash = hoverTint ?? idleTint
        layer?.borderWidth = 0
        layer?.shadowOpacity = 0
        layer?.backgroundColor =
          engaged
          ? wash.withAlphaComponent(isPressed ? theme.alphaPressed : theme.alphaHover).cgColor
          : NSColor.clear.cgColor
      }
    }
  }
}