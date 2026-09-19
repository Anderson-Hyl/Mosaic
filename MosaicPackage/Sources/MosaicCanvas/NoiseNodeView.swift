import AppKit
import MosaicComponents
import MosaicCore

@MainActor
final class NoiseNodeView: NSView {
  var onRequestToggleMaximize: (() -> Void)?
  var onRequestClose: (() -> Void)?
  var onRequestSettings: (() -> Void)?

  private(set) var nodeID: CanvasNodeID
  private var tier: NodeRenderTier
  private var theme: MosaicTheme
  private var isSelected = false
  private var isMaximized = false

  private let titleLabel = NSTextField(labelWithString: "")
  private let profileChrome = TileProfileChrome()
  private let shortcutBadge = TileChrome.makeShortcutBadge(theme: .standard)
  private let iconView = NSImageView(frame: .zero)
  private let statusLabel = NSTextField(labelWithString: "Playing")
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
  private var isPaused = false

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

    iconView.image = NSImage(
      systemSymbolName: "waveform",
      accessibilityDescription: "White noise"
    )
    iconView.symbolConfiguration = .init(pointSize: 28, weight: .medium)
    iconView.imageScaling = .scaleProportionallyUpOrDown
    iconView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(iconView)

    statusLabel.font = .systemFont(ofSize: theme.fontSizeBody, weight: .medium)
    statusLabel.alignment = .center
    statusLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(statusLabel)
    addSubview(shortcutBadge)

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

      iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
      iconView.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 4),
      iconView.widthAnchor.constraint(equalToConstant: 36),
      iconView.heightAnchor.constraint(equalToConstant: 36),

      statusLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
      statusLabel.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 8),
      statusLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 12),
      statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12),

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

  func apply(
    node: CanvasNode,
    tier: NodeRenderTier,
    theme: MosaicTheme,
    isSelected: Bool,
    isMaximized: Bool = false,
    isPaused: Bool = false
  ) {
    self.nodeID = node.id
    self.tier = tier
    self.theme = theme
    self.isSelected = isSelected
    self.isMaximized = isMaximized

    self.isPaused = isPaused
    titleLabel.stringValue = node.title
    profileChrome.apply(node: node, title: titleLabel, theme: theme, hidden: tier == .thumbnail)
    statusLabel.stringValue = isPaused ? "Paused" : "Playing"
    let chromeHidden = tier == .thumbnail
    titleLabel.isHidden = chromeHidden
    statusLabel.isHidden = chromeHidden
    iconView.isHidden = false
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
    applyColors()
  }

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
    statusLabel.textColor = theme.colors.grayText
    iconView.contentTintColor = isPaused ? theme.colors.tertiaryText : theme.colors.accent
    settingsButton.apply(tint: theme.colors.grayText)
    maximizeButton.apply(tint: theme.colors.grayText)
    closeButton.apply(tint: theme.colors.grayText)
  }
}
