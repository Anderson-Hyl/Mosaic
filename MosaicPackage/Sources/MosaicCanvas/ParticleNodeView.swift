import AppKit
import MosaicComponents
import MosaicCore

@MainActor
final class ParticleNodeView: NSView {
  var onRequestToggleMaximize: (() -> Void)?
  var onRequestClose: (() -> Void)?
  var onRequestSettings: (() -> Void)?
  var onWeatherChange: ((CanvasNodeID, RainTileConfiguration) -> Void)?

  private(set) var nodeID: CanvasNodeID
  private var tier: NodeRenderTier
  private var theme: MosaicTheme
  private var isSelected = false
  private var isMaximized = false

  private let titleLabel = NSTextField(labelWithString: "")
  private let profileChrome = TileProfileChrome()
  private let shortcutBadge = TileChrome.makeShortcutBadge(theme: .standard)
  let particleView: ParticleHostView
  private let intensityPlate = NSView(frame: .zero)
  let intensityControl = MosaicSegmentedControl(frame: .zero)
  let stormToggle = RainStormToggle()
  private var weather = RainTileConfiguration.standard
  private var controlToPlateTrailing: NSLayoutConstraint?
  private var controlToToggleTrailing: NSLayoutConstraint?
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

  var isAnimating: Bool { particleView.isAnimating }

  init(node: CanvasNode, tier: NodeRenderTier, theme: MosaicTheme) {
    self.nodeID = node.id
    self.tier = tier
    self.theme = theme
    self.particleView = ParticleHostView(seed: WeatherSeed.stable(for: node.id))
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = theme.cornerRadiusMedium
    layer?.masksToBounds = true

    titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.maximumNumberOfLines = 1
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)

    addSubview(shortcutBadge)

    particleView.translatesAutoresizingMaskIntoConstraints = false
    particleView.wantsLayer = true
    particleView.layer?.cornerRadius = theme.cornerRadiusSmall
    particleView.layer?.masksToBounds = true
    addSubview(particleView)

    intensityPlate.wantsLayer = true
    intensityPlate.layer?.cornerRadius = theme.cornerRadiusSmall
    intensityPlate.appearance = NSAppearance(named: .darkAqua)
    intensityPlate.translatesAutoresizingMaskIntoConstraints = false
    addSubview(intensityPlate)

    var pickerTheme = theme
    pickerTheme.controlHeight = 24
    intensityControl.theme = pickerTheme
    intensityControl.appearance = NSAppearance(named: .darkAqua)
    intensityControl.refusesFirstResponder = true
    intensityControl.items = RainIntensity.allCases.map { intensity in
      MosaicSegmentItem(title: intensity.title, tag: intensity.segmentTag)
    }
    intensityControl.selectedTag = RainIntensity.standard.segmentTag
    intensityControl.onSelectionChange = { [weak self] tag in
      guard let self, let intensity = RainIntensity(tag: tag) else { return }
      self.weather.intensity = intensity
      self.onWeatherChange?(self.nodeID, self.weather)
    }
    intensityControl.setAccessibilityLabel("Rain intensity")
    intensityControl.translatesAutoresizingMaskIntoConstraints = false
    intensityPlate.addSubview(intensityControl)

    stormToggle.translatesAutoresizingMaskIntoConstraints = false
    stormToggle.onActivate = { [weak self] in
      guard let self else { return }
      self.weather.thunderstorm.toggle()
      self.onWeatherChange?(self.nodeID, self.weather)
    }
    intensityPlate.addSubview(stormToggle)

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

      particleView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: TileChrome.mediaInset),
      particleView.trailingAnchor.constraint(
        equalTo: trailingAnchor,
        constant: -TileChrome.mediaInset
      ),
      particleView.topAnchor.constraint(
        equalTo: titleLabel.bottomAnchor,
        constant: TileChrome.mediaInset
      ),
      particleView.bottomAnchor.constraint(
        equalTo: bottomAnchor,
        constant: -TileChrome.mediaInset
      ),

      intensityPlate.centerXAnchor.constraint(equalTo: particleView.centerXAnchor),
      intensityPlate.bottomAnchor.constraint(equalTo: particleView.bottomAnchor, constant: -10),
      intensityPlate.leadingAnchor.constraint(
        greaterThanOrEqualTo: particleView.leadingAnchor,
        constant: 10
      ),
      intensityPlate.trailingAnchor.constraint(
        lessThanOrEqualTo: particleView.trailingAnchor,
        constant: -10
      ),

      intensityControl.leadingAnchor.constraint(
        equalTo: intensityPlate.leadingAnchor,
        constant: 4
      ),
      intensityControl.topAnchor.constraint(equalTo: intensityPlate.topAnchor, constant: 4),
      intensityControl.bottomAnchor.constraint(equalTo: intensityPlate.bottomAnchor, constant: -4),

      stormToggle.centerYAnchor.constraint(equalTo: intensityControl.centerYAnchor),
      stormToggle.trailingAnchor.constraint(equalTo: intensityPlate.trailingAnchor, constant: -4),
      stormToggle.widthAnchor.constraint(equalToConstant: 24),
      stormToggle.heightAnchor.constraint(equalToConstant: 24),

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
    let preferredPickerWidth = intensityControl.widthAnchor.constraint(equalToConstant: 208)
    preferredPickerWidth.priority = .defaultHigh
    preferredPickerWidth.isActive = true
    let toPlate = intensityControl.trailingAnchor.constraint(
      equalTo: intensityPlate.trailingAnchor,
      constant: -4
    )
    let toToggle = intensityControl.trailingAnchor.constraint(
      equalTo: stormToggle.leadingAnchor,
      constant: -4
    )
    controlToPlateTrailing = toPlate
    controlToToggleTrailing = toToggle
    toPlate.isActive = true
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
    weather = RainTileConfiguration.parse(content: node.content)
    applyWeather(weather, animated: false)
    settingsButton.setProminent(isMaximized)
    maximizeButton.setProminent(isMaximized)
    closeButton.setProminent(isMaximized)
    maximizeButton.setSystemImage(
      isMaximized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
      accessibilityLabel: isMaximized ? "Restore" : "Maximize"
    )
    particleView.setSeed(WeatherSeed.stable(for: node.id))
    particleView.setRenderTier(tier)
    particleView.setWeather(weather)
    particleView.setAnimating(tier != .thumbnail)
    applyColors()
  }

  var isIntensityPickerVisible: Bool { !intensityPlate.isHidden }
  var isStormToggleVisible: Bool { !stormToggle.isHidden }
  var displayedIntensity: RainIntensity {
    RainIntensity(tag: intensityControl.selectedTag) ?? .standard
  }
  var displayedThunderstorm: Bool { stormToggle.isOn }

  override func hitTest(_ point: NSPoint) -> NSView? {
    let local = convert(point, from: superview)
    if settingsButton.frame.contains(local) || maximizeButton.frame.contains(local)
      || closeButton.frame.contains(local)
    {
      return super.hitTest(point)
    }
    if !intensityPlate.isHidden, intensityPlate.frame.contains(local) {
      return super.hitTest(point)
    }
    return nil
  }

  private func applyWeather(_ weather: RainTileConfiguration, animated: Bool) {
    let showPicker = tier != .thumbnail
    let showStorm = showPicker && weather.intensity == .heavy
    intensityPlate.isHidden = !showPicker
    intensityControl.isHidden = !showPicker
    intensityControl.selectedTag = weather.intensity.segmentTag
    intensityControl.setAccessibilityHidden(!showPicker)
    stormToggle.isHidden = !showStorm
    stormToggle.setOn(weather.thunderstorm)
    stormToggle.setAccessibilityHidden(!showStorm)
    controlToPlateTrailing?.isActive = !showStorm
    controlToToggleTrailing?.isActive = showStorm
    if !animated {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
    }
    applyIntensityPlateFill()
    if !animated {
      CATransaction.commit()
    }
  }

  private func applyIntensityPlateFill() {
    withEffectiveAppearance {
      intensityPlate.layer?.backgroundColor = NSColor.black
        .withAlphaComponent(theme.alphaSelected)
        .cgColor
    }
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
    var pickerTheme = theme
    pickerTheme.controlHeight = 24
    intensityControl.theme = pickerTheme
    stormToggle.apply(theme: theme)
    settingsButton.apply(tint: theme.colors.grayText)
    maximizeButton.apply(tint: theme.colors.grayText)
    closeButton.apply(tint: theme.colors.grayText)
    applyIntensityPlateFill()
  }
}

@MainActor
final class RainStormToggle: NSView {
  var onActivate: (() -> Void)?
  private(set) var isOn = false
  private var isHovered = false
  private var isPressed = false
  private var theme = MosaicTheme.standard
  private let iconView = NSImageView(frame: .zero)

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.cornerRadius = MosaicTheme.standard.cornerRadiusSmall
    appearance = NSAppearance(named: .darkAqua)

    iconView.image = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: "Thunderstorm")
    iconView.symbolConfiguration = .init(pointSize: 11, weight: .semibold)
    iconView.imageScaling = .scaleProportionallyUpOrDown
    iconView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(iconView)
    NSLayoutConstraint.activate([
      iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
      iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
      iconView.widthAnchor.constraint(equalToConstant: 12),
      iconView.heightAnchor.constraint(equalToConstant: 12),
    ])

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )
    setAccessibilityRole(.checkBox)
    setAccessibilityLabel("Thunderstorm")
    toolTip = "Thunderstorm"
    refresh()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(theme: MosaicTheme) {
    self.theme = theme
    refresh()
  }

  func setOn(_ on: Bool) {
    isOn = on
    setAccessibilityValue(on ? "on" : "off")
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
    isPressed = true
    refresh()
  }

  override func mouseUp(with event: NSEvent) {
    let wasPressed = isPressed
    isPressed = false
    refresh()
    let local = convert(event.locationInWindow, from: nil)
    if wasPressed, bounds.contains(local) {
      onActivate?()
    }
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  private func refresh() {
    withEffectiveAppearance {
      if isOn {
        layer?.backgroundColor = theme.colors.warning.cgColor
        iconView.contentTintColor = MosaicPalette.color(MosaicPalette.slate950)
      } else {
        let wash =
          isPressed
          ? theme.alphaSelected
          : (isHovered ? theme.alphaPressed : theme.alphaHover)
        layer?.backgroundColor = NSColor.white.withAlphaComponent(wash).cgColor
        iconView.contentTintColor = NSColor.white.withAlphaComponent(0.82)
      }
    }
  }
}
