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
  private var glyphSize: CGFloat { isProminent ? 14 : 11 }
  private var currentSymbolName: String
  private var currentAccessibilityLabel: String

  init(systemImage: String, accessibilityLabel: String, hoverTint: NSColor? = nil) {
    self.hoverTint = hoverTint
    self.currentSymbolName = systemImage
    self.currentAccessibilityLabel = accessibilityLabel
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = MosaicTheme.standard.cornerRadiusNested

    // Every glyph fills the same square, so a row of these reads as one set:
    // `xmark` is 14×13 at the same point size the gear is 16×16, and letting
    // each keep its natural size makes the cluster look ragged.
    imageView.imageScaling = .scaleProportionallyUpOrDown
    // Framed by hand rather than by constraints: Auto Layout centres a view by
    // its *alignment rect*, and `xmark` is the one symbol whose insets are
    // vertically asymmetric — centred that way it draws half a point below its
    // neighbours.
    imageView.translatesAutoresizingMaskIntoConstraints = true
    imageView.autoresizingMask = []
    addSubview(imageView)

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
    // Re-render the glyph at the new point size.
    setSystemImage(currentSymbolName, accessibilityLabel: currentAccessibilityLabel)
    needsLayout = true
  }

  override func layout() {
    super.layout()
    let side = min(glyphSize, min(bounds.width, bounds.height))
    imageView.frame = NSRect(
      x: ((bounds.width - side) / 2).rounded(),
      y: ((bounds.height - side) / 2).rounded(),
      width: side,
      height: side
    )
  }

  func apply(tint: NSColor) {
    self.tint = tint
    refresh()
  }

  private func refresh() {
    let hovered = isHovered || isPressed
    imageView.contentTintColor = hovered ? (hoverTint ?? tint) : tint
    let backgroundTint = hoverTint ?? tint
    let wash = MosaicTheme.standard
    layer?.backgroundColor =
      hovered
      ? backgroundTint.withAlphaComponent(isPressed ? wash.alphaPressed : wash.alphaHover).cgColor
      : NSColor.clear.cgColor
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
    // A press that stayed put activates; a drag away cancels.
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
