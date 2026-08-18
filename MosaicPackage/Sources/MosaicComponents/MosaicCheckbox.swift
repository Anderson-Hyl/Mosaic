import AppKit

/// Themed checkbox.
///
/// A real control rather than a styled view: it takes keyboard focus, toggles on
/// space and return, and reports its state to accessibility.
@MainActor
public final class MosaicCheckbox: NSControl {
  public var theme: MosaicTheme = .standard {
    didSet { refreshAppearance() }
  }

  public var isOn: Bool = false {
    didSet {
      guard isOn != oldValue else { return }
      refreshAppearance()
      setAccessibilityValue(isOn)
    }
  }

  public var onToggle: ((Bool) -> Void)?

  public override var isEnabled: Bool {
    didSet { refreshAppearance() }
  }

  private let checkView = NSImageView(frame: .zero)
  private var isHovered = false
  private let boxSize: CGFloat = 18

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    commonInit()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private func commonInit() {
    wantsLayer = true
    focusRingType = .exterior

    checkView.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)
    checkView.symbolConfiguration = .init(pointSize: 11, weight: .bold)
    checkView.imageScaling = .scaleProportionallyDown
    checkView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(checkView)

    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: boxSize),
      heightAnchor.constraint(equalToConstant: boxSize),
      checkView.centerXAnchor.constraint(equalTo: centerXAnchor),
      checkView.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeInKeyWindow, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )

    setAccessibilityRole(.checkBox)
    setAccessibilityValue(isOn)
    refreshAppearance()
  }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshAppearance()
  }

  private func refreshAppearance() {
    let fill = isOn ? theme.colors.accent : theme.colors.controlTrack
    let border: NSColor =
      if !isEnabled {
        theme.colors.subtleBorder
      } else if isOn {
        theme.colors.accent
      } else if isHovered {
        theme.colors.border
      } else {
        theme.colors.subtleBorder
      }

    withEffectiveAppearance {
      layer?.cornerRadius = theme.cornerRadiusNested
      layer?.backgroundColor = fill.cgColor
      layer?.borderWidth = isOn ? 0 : 1
      layer?.borderColor = border.cgColor
    }
    checkView.isHidden = !isOn
    checkView.contentTintColor = MosaicPalette.color(MosaicPalette.slate50)
    alphaValue = isEnabled ? 1 : 0.5
  }

  private func toggle() {
    guard isEnabled else { return }
    isOn.toggle()
    onToggle?(isOn)
    sendAction(action, to: target)
  }

  public override func mouseEntered(with event: NSEvent) {
    isHovered = true
    refreshAppearance()
  }

  public override func mouseExited(with event: NSEvent) {
    isHovered = false
    refreshAppearance()
  }

  public override func mouseUp(with event: NSEvent) {
    let location = convert(event.locationInWindow, from: nil)
    guard bounds.contains(location) else { return }
    toggle()
  }

  public override func mouseDown(with event: NSEvent) {}

  public override var acceptsFirstResponder: Bool { isEnabled }
  public override var canBecomeKeyView: Bool { isEnabled }

  public override func keyDown(with event: NSEvent) {
    if event.keyCode == 49 || event.keyCode == 36 || event.keyCode == 76 {
      toggle()
      return
    }
    super.keyDown(with: event)
  }

  public override func drawFocusRingMask() {
    NSBezierPath(
      roundedRect: bounds,
      xRadius: theme.cornerRadiusNested,
      yRadius: theme.cornerRadiusNested
    ).fill()
  }

  public override var focusRingMaskBounds: NSRect { bounds }
}
