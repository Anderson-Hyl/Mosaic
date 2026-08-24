import AppKit
import MosaicComponents
import MosaicCore

@MainActor
public final class PathFocusPillView: NSView {
  public var onActivate: (() -> Void)?

  private let icon = NSImageView(frame: .zero)
  private let label = NSTextField(labelWithString: "")
  private var theme = MosaicTheme.standard
  private var isHovered = false
  private var isPressed = false
  private var collapsedWidth: NSLayoutConstraint?

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.masksToBounds = false

    icon.image = NSImage(systemSymbolName: "doc", accessibilityDescription: nil)
    icon.symbolConfiguration = .init(pointSize: 11, weight: .semibold)
    icon.translatesAutoresizingMaskIntoConstraints = false

    label.font = .systemFont(ofSize: MosaicTheme.standard.fontSizeCaption, weight: .medium)
    label.lineBreakMode = .byTruncatingMiddle
    label.maximumNumberOfLines = 1
    label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    label.translatesAutoresizingMaskIntoConstraints = false

    addSubview(icon)
    addSubview(label)

    collapsedWidth = widthAnchor.constraint(equalToConstant: 0)
    collapsedWidth?.priority = .required

    NSLayoutConstraint.activate([
      heightAnchor.constraint(equalToConstant: MosaicTheme.standard.controlHeight),
      icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
      icon.centerYAnchor.constraint(equalTo: centerYAnchor),
      icon.widthAnchor.constraint(equalToConstant: 14),
      icon.heightAnchor.constraint(equalToConstant: 14),
      label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
      label.centerYAnchor.constraint(equalTo: centerYAnchor),
      label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
      label.widthAnchor.constraint(lessThanOrEqualToConstant: 168),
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
    isHidden = true
    collapsedWidth?.isActive = true
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public func apply(focus: RoomPathFocus?, theme: MosaicTheme) {
    self.theme = theme
    if let focus {
      label.stringValue = focus.displayName
      setAccessibilityLabel(focus.displayName)
      toolTip = "\(focus.path)\nClick to copy. If a terminal or agent is focused, the path is typed there."
      setVisible(true)
    } else {
      label.stringValue = ""
      setAccessibilityLabel("Path focus")
      toolTip = nil
      setVisible(false)
    }
    refresh()
  }

  public func apply(theme: MosaicTheme) {
    self.theme = theme
    refresh()
  }

  private func setVisible(_ visible: Bool) {
    isHidden = !visible
    collapsedWidth?.isActive = !visible
    alphaValue = visible ? 1 : 0
  }

  private func refresh() {
    withEffectiveAppearance {
      let plate: NSColor
      if isPressed {
        plate = MosaicPalette.dynamic(
          dark: MosaicPalette.slate600,
          light: MosaicPalette.slate200
        )
      } else if isHovered {
        plate = MosaicPalette.dynamic(
          dark: MosaicPalette.slate700,
          light: MosaicPalette.slate100
        )
      } else {
        plate = theme.colors.panelBackground
      }
      theme.paintFloatingChrome(
        on: layer,
        plate: plate,
        cornerRadius: theme.cornerRadiusLarge,
        shadow: theme.shadowSmall
      )
    }
    label.textColor = theme.colors.text
    icon.contentTintColor = theme.colors.grayText
  }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refresh()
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
    isPressed = true
    refresh()
  }

  public override func mouseUp(with event: NSEvent) {
    let wasPressed = isPressed
    isPressed = false
    refresh()
    guard wasPressed, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
    onActivate?()
  }

  public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
