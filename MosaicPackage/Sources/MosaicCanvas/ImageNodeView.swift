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
  private let profileChrome = TileProfileChrome()
  private let shortcutBadge = TileChrome.makeShortcutBadge(theme: .standard)
  private let emptyState = TileEmptyState()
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
    hoverTint: MosaicTheme.standard.colors.danger
  )

  private let padding = TileChrome.padding
  private let titleToBody = TileChrome.titleToBody

  private static var cache: [String: NSImage] = [:]

  init(node: CanvasNode, tier: NodeRenderTier, theme: MosaicTheme) {
    self.nodeID = node.id
    self.tier = tier
    self.theme = theme
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = theme.cornerRadiusMedium
    layer?.masksToBounds = true

    titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.maximumNumberOfLines = 1
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)

    emptyState.translatesAutoresizingMaskIntoConstraints = false
    addSubview(emptyState)
    addSubview(shortcutBadge)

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
      profileChrome.titleLeadingConstraint(title: titleLabel, in: self, padding: padding),
      titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: padding),
      titleLabel.trailingAnchor.constraint(
        lessThanOrEqualTo: settingsButton.leadingAnchor,
        constant: -TileChrome.titleToButtons
      ),

      shortcutBadge.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
      shortcutBadge.firstBaselineAnchor.constraint(equalTo: titleLabel.firstBaselineAnchor),
      shortcutBadge.trailingAnchor.constraint(
        lessThanOrEqualTo: settingsButton.leadingAnchor,
        constant: -TileChrome.titleToButtons
      ),

      emptyState.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      emptyState.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      emptyState.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: titleToBody),
      emptyState.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding),

      imageView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      imageView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      imageView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: titleToBody),
      imageView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding),

      closeButton.trailingAnchor.constraint(
        equalTo: trailingAnchor,
        constant: -TileChrome.buttonTrailing
      ),
      closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

      maximizeButton.trailingAnchor.constraint(
        equalTo: closeButton.leadingAnchor,
        constant: -TileChrome.buttonSpacing
      ),
      maximizeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

      settingsButton.trailingAnchor.constraint(
        equalTo: maximizeButton.leadingAnchor,
        constant: -TileChrome.buttonSpacing
      ),
      settingsButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
    ])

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
    profileChrome.apply(node: node, title: titleLabel, theme: theme, hidden: tier == .thumbnail)
    let chromeHidden = tier == .thumbnail
    titleLabel.isHidden = chromeHidden
    TileChrome.applyShortcut(
      shortcutBadge,
      digit: node.shortcutDigit,
      hidden: chromeHidden,
      theme: theme
    )
    settingsButton.isHidden = chromeHidden
    maximizeButton.isHidden = chromeHidden
    closeButton.isHidden = chromeHidden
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
    imageView.isHidden = isMissing
    emptyState.isHidden = !isMissing
    if isMissing {
      let message = node.content.isEmpty ? "No image" : "image not found · \(node.content)"
      emptyState.apply(
        symbol: "photo",
        message: message,
        theme: theme,
        compact: chromeHidden || TileChrome.isEmptyStateCompact(in: bounds)
      )
    }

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
      TileSelectionChrome.apply(
        to: layer,
        theme: theme,
        tier: tier,
        isSelected: isSelected
      )
    }
    titleLabel.textColor = theme.colors.text
    shortcutBadge.textColor = theme.colors.tertiaryText
    emptyState.applyColors()
    settingsButton.apply(tint: theme.colors.grayText)
    maximizeButton.apply(tint: theme.colors.grayText)
    closeButton.apply(tint: theme.colors.grayText)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyColors()
  }
}
