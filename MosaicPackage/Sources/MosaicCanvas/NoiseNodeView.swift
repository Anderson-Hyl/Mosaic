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
    hoverTint: NSColor.systemRed
  )

  private let padding: CGFloat = 12
  private let titleBarButtonSize: CGFloat = 18
  private let maximizedTitleBarButtonSize: CGFloat = 24
  private var titleBarButtonSizeConstraints: [NSLayoutConstraint] = []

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

    iconView.image = NSImage(
      systemSymbolName: "waveform",
      accessibilityDescription: "White noise"
    )
    iconView.symbolConfiguration = .init(pointSize: 28, weight: .medium)
    iconView.imageScaling = .scaleProportionallyUpOrDown
    iconView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(iconView)

    statusLabel.font = .systemFont(ofSize: 12, weight: .medium)
    statusLabel.alignment = .center
    statusLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(statusLabel)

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

      iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
      iconView.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 4),
      iconView.widthAnchor.constraint(equalToConstant: 36),
      iconView.heightAnchor.constraint(equalToConstant: 36),

      statusLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
      statusLabel.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: 8),
      statusLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 12),
      statusLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12),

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

    titleLabel.stringValue = node.title
    statusLabel.stringValue = isPaused ? "Paused" : "Playing"
    titleLabel.isHidden = tier == .thumbnail
    statusLabel.isHidden = tier == .thumbnail
    iconView.isHidden = tier == .thumbnail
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
    iconView.contentTintColor = theme.colors.accent
  }
}
