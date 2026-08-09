import AppKit
import MosaicComponents

/// Full-width bar across the top of a fullscreen workspace: its name, its
/// folder, and the way back out. It stands in for the title strip the region
/// has on the canvas, at window scale — same content, same trailing controls.
@MainActor
final class MaximizeHeaderView: NSView {
  var onExit: (() -> Void)?
  /// The quick layout picker, anchored at the click.
  var onLayoutMenu: ((NSEvent) -> Void)?
  /// The gear: the workspace's right-click menu, anchored at the click.
  var onSettingsMenu: ((NSEvent) -> Void)?

  private let nameLabel = NSTextField(labelWithString: "")
  private let summaryLabel = NSTextField(labelWithString: "")
  private let pathLabel = NSTextField(labelWithString: "")
  private let layoutButton = TileTitleBarButton(
    systemImage: "square.grid.2x2",
    accessibilityLabel: "Workspace Layout"
  )
  private let settingsButton = TileTitleBarButton(
    systemImage: "gearshape",
    accessibilityLabel: "Workspace Settings"
  )
  private let exitButton = TileTitleBarButton(
    systemImage: "arrow.down.right.and.arrow.up.left",
    accessibilityLabel: "Exit Full Screen"
  )
  private let separator = NSView()
  /// The header lives at window scale, never at canvas zoom, so its controls
  /// run a step larger than the 18pt they get on a tile strip.
  private let buttonSize: CGFloat = 24

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true

    nameLabel.font = .systemFont(ofSize: 13, weight: .semibold)
    nameLabel.lineBreakMode = .byTruncatingTail
    nameLabel.maximumNumberOfLines = 1

    summaryLabel.font = .systemFont(ofSize: 12, weight: .regular)
    summaryLabel.lineBreakMode = .byTruncatingTail
    summaryLabel.maximumNumberOfLines = 1

    pathLabel.font = .systemFont(ofSize: 11, weight: .regular)
    pathLabel.lineBreakMode = .byTruncatingMiddle
    pathLabel.maximumNumberOfLines = 1
    // The name and description matter more than the folder: the path is the
    // first to give way when the header runs out of room.
    summaryLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
    pathLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    separator.wantsLayer = true

    for view in [nameLabel, summaryLabel, pathLabel, separator, layoutButton, settingsButton, exitButton] {
      view.translatesAutoresizingMaskIntoConstraints = false
      addSubview(view)
    }
    layoutButton.onActivateEvent = { [weak self] event in self?.onLayoutMenu?(event) }
    settingsButton.onActivateEvent = { [weak self] event in self?.onSettingsMenu?(event) }
    exitButton.onActivate = { [weak self] in self?.onExit?() }
    for button in [layoutButton, settingsButton, exitButton] {
      button.setProminent(true)
    }

    var constraints: [NSLayoutConstraint] = [
      nameLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
      nameLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

      summaryLabel.leadingAnchor.constraint(equalTo: nameLabel.trailingAnchor, constant: 10),
      summaryLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

      pathLabel.leadingAnchor.constraint(equalTo: summaryLabel.trailingAnchor, constant: 10),
      pathLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
      pathLabel.trailingAnchor.constraint(
        lessThanOrEqualTo: layoutButton.leadingAnchor,
        constant: -10
      ),

      // Same right-to-left order the region strip uses on the canvas:
      // exit (where close would be), then settings, then layout.
      exitButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
      settingsButton.trailingAnchor.constraint(equalTo: exitButton.leadingAnchor, constant: -4),
      layoutButton.trailingAnchor.constraint(equalTo: settingsButton.leadingAnchor, constant: -4),

      separator.leadingAnchor.constraint(equalTo: leadingAnchor),
      separator.trailingAnchor.constraint(equalTo: trailingAnchor),
      separator.bottomAnchor.constraint(equalTo: bottomAnchor),
      separator.heightAnchor.constraint(equalToConstant: 1),
    ]
    for button in [layoutButton, settingsButton, exitButton] {
      constraints.append(button.centerYAnchor.constraint(equalTo: centerYAnchor))
      constraints.append(button.widthAnchor.constraint(equalToConstant: buttonSize))
      constraints.append(button.heightAnchor.constraint(equalToConstant: buttonSize))
    }
    NSLayoutConstraint.activate(constraints)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool { true }

  /// - Parameter showsRegionControls: the layout picker and settings gear act
  ///   on a *workspace*; a fullscreen tile shows only its own chrome.
  /// - Parameter showsExit: a fullscreen *tile* already carries a Restore
  ///   button on its own title bar, directly under where the header's exit
  ///   would sit — two identical buttons a few points apart read as a bug.
  func apply(
    name: String,
    summary: String? = nil,
    directoryPath: String?,
    showsRegionControls: Bool = true,
    showsExit: Bool = true,
    theme: MosaicTheme
  ) {
    // TODO: localize once a String Catalog is in place.
    nameLabel.stringValue = name.isEmpty ? "Untitled Workspace" : name
    summaryLabel.stringValue = summary ?? ""
    pathLabel.stringValue = directoryPath ?? ""
    layoutButton.isHidden = !showsRegionControls
    settingsButton.isHidden = !showsRegionControls
    exitButton.isHidden = !showsExit
    withEffectiveAppearance {
      layer?.backgroundColor = theme.colors.elevatedBackground.cgColor
      separator.layer?.backgroundColor = theme.colors.subtleBorder.cgColor
    }
    nameLabel.textColor = theme.colors.text
    summaryLabel.textColor = theme.colors.grayText
    pathLabel.textColor = theme.colors.tertiaryText
    layoutButton.apply(tint: theme.colors.grayText)
    settingsButton.apply(tint: theme.colors.grayText)
    exitButton.apply(tint: theme.colors.grayText)
  }

  /// The header is chrome over the canvas: its clicks must not fall through
  /// and read as canvas gestures, and a right-click on it is not a spot to
  /// create tiles at.
  override func mouseDown(with event: NSEvent) {}

  override func rightMouseDown(with event: NSEvent) {}

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Floating thumbnail of the canvas you left, bottom-right of a fullscreen
/// workspace or tile. One click goes back — it is a picture of the destination.
@MainActor
final class CanvasPreviewView: NSView {
  var onActivate: (() -> Void)?

  /// The canvas as it looked at the moment fullscreen was entered.
  var image: NSImage? {
    didSet { imageView.image = image }
  }

  private let imageView = NSImageView(frame: .zero)
  private var isHovered = false
  private var isPressed = false
  private var theme = MosaicTheme.standard

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    // Shadow lives on this layer, so the clipping happens on the image inside.
    layer?.masksToBounds = false
    layer?.shadowOpacity = 0.3
    layer?.shadowRadius = 12
    layer?.shadowOffset = CGSize(width: 0, height: -2)
    layer?.shadowColor = NSColor.black.cgColor

    imageView.wantsLayer = true
    imageView.layer?.cornerRadius = 10
    imageView.layer?.masksToBounds = true
    imageView.layer?.borderWidth = 1
    // The capture is taken while the canvas still sits in its split pane, so
    // its aspect differs from the screen's — letterbox rather than stretch.
    imageView.imageScaling = .scaleProportionallyUpOrDown
    imageView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(imageView)
    NSLayoutConstraint.activate([
      imageView.leadingAnchor.constraint(equalTo: leadingAnchor),
      imageView.trailingAnchor.constraint(equalTo: trailingAnchor),
      imageView.topAnchor.constraint(equalTo: topAnchor),
      imageView.bottomAnchor.constraint(equalTo: bottomAnchor),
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
    setAccessibilityLabel("Back to Canvas")
    toolTip = "Back to Canvas"
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool { true }

  func apply(theme: MosaicTheme) {
    self.theme = theme
    refresh()
  }

  private func refresh() {
    withEffectiveAppearance {
      imageView.layer?.backgroundColor = theme.colors.elevatedBackground.cgColor
      imageView.layer?.borderColor =
        (isHovered || isPressed ? theme.colors.accent : theme.colors.border).cgColor
    }
    imageView.layer?.borderWidth = isHovered || isPressed ? 2 : 1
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
    // Absorbed here, never passed down to the canvas underneath.
    isPressed = true
    refresh()
  }

  override func mouseUp(with event: NSEvent) {
    let wasPressed = isPressed
    isPressed = false
    refresh()
    guard wasPressed else { return }
    let local = convert(event.locationInWindow, from: nil)
    if bounds.contains(local) {
      onActivate?()
    }
  }

  override func rightMouseDown(with event: NSEvent) {}

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
