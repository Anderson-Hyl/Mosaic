import AppKit

/// Fixed square icon control for dense chrome (sidebar headers, floating
/// canvas tools). Not `MosaicButton`: that one's height and padding follow
/// labelled push buttons, and pinning it to 28×28 has been seen to crush the
/// glyph into a flat bar.
@MainActor
public final class MosaicIconButton: NSView {
  public var onActivate: (() -> Void)?

  public var theme: MosaicTheme = .standard {
    didSet { refresh() }
  }

  public var systemImage: String {
    didSet { applySymbol() }
  }

  public var isEnabled: Bool = true {
    didSet {
      guard isEnabled != oldValue else { return }
      refresh()
    }
  }

  private let iconView = NSImageView(frame: .zero)
  private let side: CGFloat
  private var isHovered = false
  private var isPressed = false
  private var accessibilityName: String

  public init(
    systemImage: String,
    accessibilityLabel: String,
    side: CGFloat = 28,
    toolTip: String? = nil
  ) {
    self.systemImage = systemImage
    self.accessibilityName = accessibilityLabel
    self.side = side
    super.init(frame: .zero)
    wantsLayer = true

    iconView.imageScaling = .scaleProportionallyUpOrDown
    iconView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(iconView)
    applySymbol()

    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: side),
      heightAnchor.constraint(equalToConstant: side),
      iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
      iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
      iconView.widthAnchor.constraint(equalToConstant: 12),
      iconView.heightAnchor.constraint(equalToConstant: 12),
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
    setAccessibilityLabel(accessibilityLabel)
    self.toolTip = toolTip ?? accessibilityLabel
    refresh()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private func applySymbol() {
    iconView.image = NSImage(
      systemSymbolName: systemImage,
      accessibilityDescription: accessibilityName
    )
    iconView.symbolConfiguration = .init(pointSize: 12, weight: .semibold)
  }

  private func refresh() {
    withEffectiveAppearance {
      layer?.cornerRadius = side / 2
      let engaged = isEnabled && (isHovered || isPressed)
      layer?.backgroundColor =
        (engaged ? theme.colors.controlSurface : NSColor.clear).cgColor
    }
    let engaged = isEnabled && (isHovered || isPressed)
    let tint = engaged ? theme.colors.text : theme.colors.grayText
    iconView.contentTintColor = isEnabled ? tint : tint.withAlphaComponent(0.4)
    alphaValue = isEnabled ? 1 : 0.55
    setAccessibilityEnabled(isEnabled)
  }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refresh()
  }

  /// `point` is in the superview. Claim the whole plate so the 12pt glyph
  /// cannot steal the click UIDriver (and a hand) aims at the centre.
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
    refresh()
  }

  public override func mouseUp(with event: NSEvent) {
    let wasPressed = isPressed
    isPressed = false
    refresh()
    guard isEnabled, wasPressed else { return }
    let local = convert(event.locationInWindow, from: nil)
    if bounds.contains(local) {
      onActivate?()
    }
  }

  public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
