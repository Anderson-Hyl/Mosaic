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
    hoverTint: NSColor.systemRed
  )

  private let padding: CGFloat = 12
  private let titleBarButtonSize: CGFloat = 18
  private let maximizedTitleBarButtonSize: CGFloat = 24
  private var titleBarButtonSizeConstraints: [NSLayoutConstraint] = []

  var isAnimating: Bool { particleView.isAnimating }

  init(node: CanvasNode, tier: NodeRenderTier, theme: MosaicTheme) {
    self.nodeID = node.id
    self.tier = tier
    self.theme = theme
    self.particleView = ParticleHostView(seed: WeatherSeed.stable(for: node.id))
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = 10
    layer?.masksToBounds = true

    titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.maximumNumberOfLines = 1
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)

    particleView.translatesAutoresizingMaskIntoConstraints = false
    particleView.wantsLayer = true
    particleView.layer?.cornerRadius = 6
    particleView.layer?.masksToBounds = true
    addSubview(particleView)

    intensityPlate.wantsLayer = true
    intensityPlate.layer?.cornerRadius = 8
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
      titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: padding),
      titleLabel.trailingAnchor.constraint(
        lessThanOrEqualTo: settingsButton.leadingAnchor,
        constant: -4
      ),

      particleView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
      particleView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
      particleView.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 8),
      particleView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),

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

      closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
      closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      maximizeButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -2),
      maximizeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      settingsButton.trailingAnchor.constraint(equalTo: maximizeButton.leadingAnchor, constant: -2),
      settingsButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
    ])
    titleBarButtonSizeConstraints = [settingsButton, maximizeButton, closeButton].flatMap {
      button in
      [
        button.widthAnchor.constraint(equalToConstant: titleBarButtonSize),
        button.heightAnchor.constraint(equalToConstant: titleBarButtonSize),
      ]
    }
    NSLayoutConstraint.activate(titleBarButtonSizeConstraints)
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
    titleLabel.isHidden = tier == .thumbnail
    settingsButton.isHidden = tier == .thumbnail
    maximizeButton.isHidden = tier == .thumbnail
    closeButton.isHidden = tier == .thumbnail
    weather = RainTileConfiguration.parse(content: node.content)
    applyWeather(weather, animated: false)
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
      intensityPlate.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.28).cgColor
    }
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
    var pickerTheme = theme
    pickerTheme.controlHeight = 24
    intensityControl.theme = pickerTheme
    applyIntensityPlateFill()
  }
}

@MainActor
final class RainStormToggle: NSView {
  var onActivate: (() -> Void)?
  private(set) var isOn = false
  private var isHovered = false
  private var isPressed = false
  private let iconView = NSImageView(frame: .zero)

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.cornerRadius = 6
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
        layer?.backgroundColor = NSColor(srgbRed: 0.93, green: 0.82, blue: 0.28, alpha: 0.92)
          .cgColor
        iconView.contentTintColor = NSColor(srgbRed: 0.16, green: 0.13, blue: 0.05, alpha: 1)
      } else {
        let wash = isPressed ? 0.28 : (isHovered ? 0.20 : 0.12)
        layer?.backgroundColor = NSColor.white.withAlphaComponent(wash).cgColor
        iconView.contentTintColor = NSColor.white.withAlphaComponent(0.82)
      }
    }
  }
}
