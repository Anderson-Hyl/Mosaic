import AppKit
import MosaicComponents

/// Labelled button for the inside of a tile — "Choose window…", "Retry".
///
/// Not `MosaicButton`, for the same reason `TileTitleBarButton` is not: a tile
/// on the canvas is drawn through a scaling layer transform, and `MosaicButton`
/// decides whether a click counts by testing the point against its `bounds`.
/// Frame-based conversion knows nothing about that transform, so at any zoom
/// but 1 the test is against the wrong rectangle and the button goes dead.
/// Travel distance is scale-independent: a press that stayed put activates, a
/// drag away cancels.
@MainActor
final class TileActionButton: NSView {
  var onActivate: (() -> Void)?

  var title: String = "" {
    didSet {
      titleLabel.stringValue = title
      setAccessibilityLabel(title)
      invalidateIntrinsicContentSize()
    }
  }

  /// Leading glyph, or nil for a label-only button.
  var systemImage: String? {
    didSet {
      guard systemImage != oldValue else { return }
      applySymbol()
    }
  }

  private let titleLabel = NSTextField(labelWithString: "")
  private let iconView = NSImageView(frame: .zero)
  private let stack = NSStackView()
  private var theme: MosaicTheme = .standard
  private var isHovered = false
  private var isPressed = false
  private var pressWindowLocation: NSPoint?

  private let horizontalPadding: CGFloat = 14
  private let height: CGFloat = 28

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    // A capsule, not a rounded rect: this button sits alone in the middle of an
    // empty tile, where it reads as the one thing to press.
    layer?.cornerRadius = height / 2
    layer?.masksToBounds = true

    titleLabel.font = .systemFont(ofSize: 12, weight: .medium)
    titleLabel.alignment = .center
    titleLabel.lineBreakMode = .byTruncatingTail

    iconView.imageScaling = .scaleProportionallyDown
    iconView.isHidden = true

    stack.orientation = .horizontal
    stack.alignment = .centerY
    stack.spacing = 6
    stack.translatesAutoresizingMaskIntoConstraints = false
    stack.addArrangedSubview(iconView)
    stack.addArrangedSubview(titleLabel)
    addSubview(stack)

    NSLayoutConstraint.activate([
      heightAnchor.constraint(equalToConstant: height),
      stack.centerXAnchor.constraint(equalTo: centerXAnchor),
      stack.centerYAnchor.constraint(equalTo: centerYAnchor),
      stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: horizontalPadding),
      stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -horizontalPadding),
    ])

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )

    setAccessibilityRole(.button)
    apply(theme: theme)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(theme: MosaicTheme) {
    self.theme = theme
    refresh()
  }

  private func applySymbol() {
    guard let systemImage else {
      iconView.image = nil
      iconView.isHidden = true
      return
    }
    iconView.image = NSImage(systemSymbolName: systemImage, accessibilityDescription: nil)
    iconView.symbolConfiguration = .init(pointSize: 11, weight: .medium)
    iconView.isHidden = false
    refresh()
  }

  private func refresh() {
    let fill: NSColor
    if isPressed {
      fill = theme.colors.controlSurfacePressed
    } else if isHovered {
      fill = theme.colors.controlSurfaceHover
    } else {
      fill = theme.colors.controlSurface
    }
    withEffectiveAppearance {
      layer?.backgroundColor = fill.cgColor
    }
    titleLabel.textColor = theme.colors.text
    iconView.contentTintColor = theme.colors.text
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refresh()
  }

  override func mouseEntered(with event: NSEvent) {
    isHovered = true
    refresh()
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    isPressed = false
    refresh()
  }

  override func mouseDown(with event: NSEvent) {
    // Absorbed: a press on the button must not reach the tile behind it, which
    // would take it as "bring the source app forward".
    isPressed = true
    pressWindowLocation = event.locationInWindow
    refresh()
  }

  override func mouseUp(with event: NSEvent) {
    let wasPressed = isPressed
    isPressed = false
    refresh()
    guard wasPressed else { return }
    let travel =
      pressWindowLocation.map {
        hypot(event.locationInWindow.x - $0.x, event.locationInWindow.y - $0.y)
      } ?? 0
    pressWindowLocation = nil
    if travel <= 8 {
      onActivate?()
    }
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
