import AppKit
import MosaicComponents
import MosaicCore

/// Image tile.
///
/// The image is the tile: it fills everything below the title bar and keeps its
/// proportions, so a tile resized by the canvas letterboxes rather than
/// distorts. Loading is cached across the rebuilds culling causes.
@MainActor
final class ImageNodeView: NSView {
  var onRequestToggleMaximize: (() -> Void)?
  var onRequestClose: (() -> Void)?
  var onRequestSettings: (() -> Void)?

  private(set) var nodeID: CanvasNodeID
  private var tier: NodeRenderTier
  private var theme: MosaicTheme
  private var isSelected = false
  private var isMaximized = false
  private var imagePath = ""

  private let titleLabel = NSTextField(labelWithString: "")
  private let statusLabel = NSTextField(labelWithString: "")
  private let imageView = NSImageView()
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

  private let padding: CGFloat = 12
  private let titleToBody: CGFloat = 6
  private let titleBarButtonSize: CGFloat = 18
  private let maximizedTitleBarButtonSize: CGFloat = 24
  private var titleBarButtonSizeConstraints: [NSLayoutConstraint] = []

  private static var cache: [String: NSImage] = [:]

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

    statusLabel.font = .systemFont(ofSize: 11, weight: .regular)
    statusLabel.lineBreakMode = .byTruncatingMiddle
    statusLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(statusLabel)

    imageView.imageScaling = .scaleProportionallyUpOrDown
    imageView.imageAlignment = .alignCenter
    imageView.animates = true
    // A picture's intrinsic size is its pixel size, which outweighs everything
    // else in the tile unless it is told to yield: at equal priorities the
    // engine is free to collapse the title to zero height to make room for it.
    for axis in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
      imageView.setContentCompressionResistancePriority(.defaultLow, for: axis)
      imageView.setContentHuggingPriority(.defaultLow, for: axis)
      titleLabel.setContentCompressionResistancePriority(.required, for: axis)
    }
    imageView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(imageView)

    settingsButton.translatesAutoresizingMaskIntoConstraints = false
    maximizeButton.translatesAutoresizingMaskIntoConstraints = false
    closeButton.translatesAutoresizingMaskIntoConstraints = false
    addSubview(settingsButton)
    addSubview(maximizeButton)
    addSubview(closeButton)
    settingsButton.onActivate = { [weak self] in self?.onRequestSettings?() }
    maximizeButton.onActivate = { [weak self] in self?.onRequestToggleMaximize?() }
    closeButton.onActivate = { [weak self] in self?.onRequestClose?() }

    NSLayoutConstraint.activate([
      titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: padding),
      titleLabel.trailingAnchor.constraint(
        lessThanOrEqualTo: settingsButton.leadingAnchor,
        constant: -4
      ),

      statusLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      statusLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      statusLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: titleToBody),

      imageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      imageView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      imageView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: titleToBody),
      imageView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding),

      closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
      closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

      maximizeButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -2),
      maximizeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

      settingsButton.trailingAnchor.constraint(equalTo: maximizeButton.leadingAnchor, constant: -2),
      settingsButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
    ])
    titleBarButtonSizeConstraints = [settingsButton, maximizeButton, closeButton].flatMap { button in
      [
        button.widthAnchor.constraint(equalToConstant: titleBarButtonSize),
        button.heightAnchor.constraint(equalToConstant: titleBarButtonSize),
      ]
    }
    NSLayoutConstraint.activate(titleBarButtonSizeConstraints)

    apply(node: node, tier: tier, theme: theme, isSelected: false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool { true }

  var image: NSImage? { imageView.image }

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

    titleLabel.stringValue = node.title
    titleLabel.isHidden = tier == .thumbnail
    settingsButton.isHidden = tier == .thumbnail
    maximizeButton.isHidden = tier == .thumbnail
    closeButton.isHidden = tier == .thumbnail
    let buttonSize = isMaximized ? maximizedTitleBarButtonSize : titleBarButtonSize
    for constraint in titleBarButtonSizeConstraints {
      constraint.constant = buttonSize
    }
    settingsButton.setProminent(isMaximized)
    maximizeButton.setProminent(isMaximized)
    closeButton.setProminent(isMaximized)
    maximizeButton.setSystemImage(
      isMaximized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
      accessibilityLabel: isMaximized ? "Restore" : "Maximize"
    )

    if imagePath != node.content || imageView.image == nil {
      imagePath = node.content
      imageView.image = Self.image(atPath: node.content)
    }
    // An animated tile too small to read is pure cost, so the tiers apply here
    // as they do everywhere else.
    imageView.animates = tier != .thumbnail
    let isMissing = imageView.image == nil
    statusLabel.isHidden = !isMissing
    imageView.isHidden = isMissing
    // TODO: localize once a String Catalog is in place.
    statusLabel.stringValue = node.content.isEmpty ? "no image" : "image not found · \(node.content)"

    applyColors()
  }

  private static func image(atPath path: String) -> NSImage? {
    guard !path.isEmpty else { return nil }
    if let cached = cache[path] { return cached }
    guard let image = NSImage(contentsOfFile: path) else { return nil }
    cache[path] = image
    return image
  }

  /// The title bar belongs to the canvas so the tile stays draggable, and so
  /// does the image: there is nothing inside to interact with.
  override func hitTest(_ point: NSPoint) -> NSView? {
    let local = convert(point, from: superview)
    if settingsButton.frame.contains(local) || maximizeButton.frame.contains(local)
      || closeButton.frame.contains(local)
    {
      return super.hitTest(point)
    }
    return nil
  }

  private func applyColors() {
    withEffectiveAppearance {
      layer?.backgroundColor = theme.colors.background.cgColor
      switch tier {
      case .thumbnail:
        layer?.borderWidth = 1
        layer?.borderColor = theme.colors.subtleBorder.cgColor
      case .preview:
        layer?.borderWidth = 1
        layer?.borderColor = (isSelected ? theme.colors.accent : theme.colors.border).cgColor
      case .live:
        layer?.borderWidth = 2
        layer?.borderColor = theme.colors.accent.cgColor
      }
    }
    titleLabel.textColor = theme.colors.text
    statusLabel.textColor = theme.colors.grayText
    settingsButton.apply(tint: theme.colors.grayText)
    maximizeButton.apply(tint: theme.colors.grayText)
    closeButton.apply(tint: theme.colors.grayText)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyColors()
  }
}
