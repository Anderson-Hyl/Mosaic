import AppKit
import MosaicComponents

/// Small icon-only control for a tile's title bar — close, maximize/restore.
///
/// Not `MosaicButton`: that one is sized and laid out for a labelled push
/// button. This is an 18pt square glyph that has to fit inside a 26pt title
/// strip alongside a title label, so it is its own minimal control.
@MainActor
final class TileTitleBarButton: NSView {
  var onActivate: (() -> Void)?
  /// Same activation, carrying the mouse-up event — for actions that present
  /// a menu and want to anchor it at the click.
  var onActivateEvent: ((NSEvent) -> Void)?

  private let imageView = NSImageView(frame: .zero)
  private var isHovered = false
  private var isPressed = false
  private var pressWindowLocation: NSPoint?
  private var tint: NSColor = .labelColor
  /// The close button's hover reads as danger, quiet until engaged — matching
  /// `MosaicButton.destructive`, not a filled red square.
  private var hoverTint: NSColor?
  /// A prominent button draws its glyph a step larger — for title bars shown
  /// at window scale (a maximized tile, the fullscreen header) rather than on
  /// a small canvas tile.
  private var isProminent = false
  private var glyphSizeConstraints: [NSLayoutConstraint] = []
  private var currentSymbolName: String
  private var currentAccessibilityLabel: String

  init(systemImage: String, accessibilityLabel: String, hoverTint: NSColor? = nil) {
    self.hoverTint = hoverTint
    self.currentSymbolName = systemImage
    self.currentAccessibilityLabel = accessibilityLabel
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = 4

    imageView.imageScaling = .scaleProportionallyDown
    imageView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(imageView)
    glyphSizeConstraints = [
      imageView.widthAnchor.constraint(equalToConstant: 11),
      imageView.heightAnchor.constraint(equalToConstant: 11),
    ]
    NSLayoutConstraint.activate(
      [
        imageView.centerXAnchor.constraint(equalTo: centerXAnchor),
        imageView.centerYAnchor.constraint(equalTo: centerYAnchor),
      ] + glyphSizeConstraints
    )

    // `.activeAlways`: tiles are small and dense enough on the canvas that
    // requiring key-window status first would make hover feel unreliable.
    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )

    setAccessibilityRole(.button)
    setSystemImage(systemImage, accessibilityLabel: accessibilityLabel)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func setSystemImage(_ name: String, accessibilityLabel: String) {
    currentSymbolName = name
    currentAccessibilityLabel = accessibilityLabel
    imageView.image = NSImage(systemSymbolName: name, accessibilityDescription: accessibilityLabel)
    imageView.symbolConfiguration = .init(pointSize: isProminent ? 13 : 10, weight: .semibold)
    setAccessibilityLabel(accessibilityLabel)
  }

  func setProminent(_ prominent: Bool) {
    guard prominent != isProminent else { return }
    isProminent = prominent
    for constraint in glyphSizeConstraints {
      constraint.constant = prominent ? 14 : 11
    }
    // Re-render the glyph at the new point size.
    setSystemImage(currentSymbolName, accessibilityLabel: currentAccessibilityLabel)
  }

  func apply(tint: NSColor) {
    self.tint = tint
    refresh()
  }

  private func refresh() {
    let hovered = isHovered || isPressed
    imageView.contentTintColor = hovered ? (hoverTint ?? tint) : tint
    let backgroundTint = hoverTint ?? tint
    layer?.backgroundColor =
      hovered ? backgroundTint.withAlphaComponent(isPressed ? 0.22 : 0.14).cgColor : NSColor.clear.cgColor
  }

  override func mouseEntered(with event: NSEvent) {
    isHovered = true
    refresh()
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    refresh()
  }

  override func mouseDown(with event: NSEvent) {
    // Absorbed here, not left to fall through to the canvas underneath.
    isPressed = true
    pressWindowLocation = event.locationInWindow
    refresh()
  }

  override func mouseUp(with event: NSEvent) {
    let wasPressed = isPressed
    isPressed = false
    refresh()
    guard wasPressed else { return }
    // Not a containment re-check: on the canvas the tile is scaled by a layer
    // transform that frame-based conversion knows nothing about, so `bounds`
    // would be the wrong yardstick at any zoom but 1. Travel distance is
    // scale-independent — a press that stayed put activates, a drag away
    // cancels.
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

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
