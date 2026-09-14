import AppKit
import MosaicComponents
import MosaicCore

/// ⌘Tab-style strip of glance cards for an in-progress MRU walk.
///
/// Identity only: kind icon, title, attention dot. Live tile content stays
/// on the canvas. Hidden until `apply` is given at least two items.
@MainActor
public final class FocusSwitchHUD: NSView {
  public struct Item: Equatable, Sendable {
    public var id: CanvasNodeID
    public var title: String
    public var systemImage: String
    public var status: TileAttentionStatus
    public var isSelected: Bool
    public var profile: AgentProfile?

    public init(
      id: CanvasNodeID,
      title: String,
      systemImage: String,
      status: TileAttentionStatus = .quiet,
      isSelected: Bool,
      profile: AgentProfile? = nil
    ) {
      self.id = id
      self.title = title
      self.systemImage = systemImage
      self.status = status
      self.isSelected = isSelected
      self.profile = profile
    }
  }

  public private(set) var items: [Item] = []

  private let plate = NSView(frame: .zero)
  private let cardsStack = NSStackView()
  private let keyCap = NSTextField(labelWithString: "⌥Tab")
  private var theme = MosaicTheme.standard
  private var cards: [FocusSwitchCard] = []

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.masksToBounds = false

    plate.wantsLayer = true
    plate.translatesAutoresizingMaskIntoConstraints = false
    addSubview(plate)

    cardsStack.orientation = .horizontal
    cardsStack.alignment = .centerY
    cardsStack.spacing = MosaicTheme.standard.spacingS
    cardsStack.translatesAutoresizingMaskIntoConstraints = false
    plate.addSubview(cardsStack)

    keyCap.font = MosaicTheme.standard.fontMonoCaption
    keyCap.alignment = .center
    keyCap.translatesAutoresizingMaskIntoConstraints = false
    plate.addSubview(keyCap)

    NSLayoutConstraint.activate([
      plate.leadingAnchor.constraint(equalTo: leadingAnchor),
      plate.trailingAnchor.constraint(equalTo: trailingAnchor),
      plate.topAnchor.constraint(equalTo: topAnchor),
      plate.bottomAnchor.constraint(equalTo: bottomAnchor),

      cardsStack.leadingAnchor.constraint(equalTo: plate.leadingAnchor, constant: 12),
      cardsStack.trailingAnchor.constraint(equalTo: plate.trailingAnchor, constant: -12),
      cardsStack.topAnchor.constraint(equalTo: plate.topAnchor, constant: 12),

      keyCap.topAnchor.constraint(equalTo: cardsStack.bottomAnchor, constant: 8),
      keyCap.centerXAnchor.constraint(equalTo: plate.centerXAnchor),
      keyCap.bottomAnchor.constraint(equalTo: plate.bottomAnchor, constant: -10),
    ])

    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    setAccessibilityLabel("Switch tile")
    isHidden = true
    alphaValue = 0
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public func apply(items: [Item], theme: MosaicTheme) {
    self.theme = theme
    self.items = items
    rebuildCards()
    refresh()
    setVisible(items.count >= 2)
  }

  public func apply(theme: MosaicTheme) {
    self.theme = theme
    for card in cards {
      card.apply(theme: theme)
    }
    refresh()
  }

  private func rebuildCards() {
    cardsStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
    cards = items.map { item in
      let card = FocusSwitchCard(item: item, theme: theme)
      cardsStack.addArrangedSubview(card)
      return card
    }
    let selected = items.first(where: \.isSelected)?.title
    setAccessibilityValue(selected)
  }

  private func setVisible(_ visible: Bool) {
    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    let changes = {
      self.isHidden = !visible
      self.alphaValue = visible ? 1 : 0
    }
    if visible == !isHidden, (visible && alphaValue == 1) || (!visible && alphaValue == 0) {
      return
    }
    if window != nil, !reduceMotion {
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.15
        context.timingFunction = CAMediaTimingFunction(name: .easeOut)
        context.allowsImplicitAnimation = true
        changes()
      }
    } else {
      changes()
    }
  }

  private func refresh() {
    withEffectiveAppearance {
      theme.paintFloatingChrome(
        on: plate.layer,
        plate: theme.colors.panelBackground,
        cornerRadius: theme.cornerRadiusLarge,
        shadow: theme.shadowMedium
      )
    }
    keyCap.font = theme.fontMonoCaption
    keyCap.textColor = theme.colors.tertiaryText
  }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refresh()
    cards.forEach { $0.apply(theme: theme) }
  }
}

@MainActor
private final class FocusSwitchCard: NSView {
  private let icon = NSImageView()
  private let avatar = AgentAvatarView(frame: .zero)
  private let title = NSTextField(labelWithString: "")
  private let dot = TileAttentionDot()
  private var theme = MosaicTheme.standard
  private var item: FocusSwitchHUD.Item

  init(item: FocusSwitchHUD.Item, theme: MosaicTheme) {
    self.item = item
    self.theme = theme
    super.init(frame: .zero)
    wantsLayer = true
    translatesAutoresizingMaskIntoConstraints = false

    icon.imageScaling = .scaleProportionallyUpOrDown
    icon.translatesAutoresizingMaskIntoConstraints = false
    addSubview(icon)
    avatar.translatesAutoresizingMaskIntoConstraints = false
    addSubview(avatar)

    title.font = theme.fontCaption
    title.alignment = .center
    title.lineBreakMode = .byTruncatingTail
    title.maximumNumberOfLines = 1
    title.translatesAutoresizingMaskIntoConstraints = false
    addSubview(title)

    dot.translatesAutoresizingMaskIntoConstraints = false
    addSubview(dot)

    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: 120),
      heightAnchor.constraint(equalToConstant: 88),

      icon.topAnchor.constraint(equalTo: topAnchor, constant: 16),
      icon.centerXAnchor.constraint(equalTo: centerXAnchor),
      icon.widthAnchor.constraint(equalToConstant: 22),
      icon.heightAnchor.constraint(equalToConstant: 22),
      avatar.centerXAnchor.constraint(equalTo: icon.centerXAnchor),
      avatar.centerYAnchor.constraint(equalTo: icon.centerYAnchor),
      avatar.widthAnchor.constraint(equalToConstant: 28),
      avatar.heightAnchor.constraint(equalToConstant: 28),

      title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
      title.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
      title.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 8),

      dot.topAnchor.constraint(equalTo: topAnchor, constant: 8),
      dot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
      dot.widthAnchor.constraint(equalToConstant: TileAttentionDot.side),
      dot.heightAnchor.constraint(equalToConstant: TileAttentionDot.side),
    ])

    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    apply(item: item, theme: theme)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(item: FocusSwitchHUD.Item, theme: MosaicTheme) {
    self.item = item
    apply(theme: theme)
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    paint()
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    paint()
  }

  func apply(theme: MosaicTheme) {
    self.theme = theme
    title.stringValue = item.title
    avatar.profile = item.profile
    avatar.theme = theme
    avatar.isHidden = item.profile == nil
    icon.isHidden = item.profile != nil
    title.font = theme.fontCaption
    title.textColor = theme.colors.text
    icon.image = NSImage(systemSymbolName: item.systemImage, accessibilityDescription: item.title)
    icon.contentTintColor = theme.colors.grayText
    icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 16, weight: .medium)
    dot.apply(status: item.status, theme: theme)
    setAccessibilityLabel(item.title)
    setAccessibilityValue(item.isSelected ? "selected" : nil)
    paint()
  }

  private func paint() {
    withEffectiveAppearance {
      layer?.cornerRadius = theme.cornerRadiusMedium
      layer?.backgroundColor = item.isSelected
        ? theme.colors.controlSurfaceHover.cgColor
        : theme.colors.controlSurface.cgColor
      let ring: NSColor
      if item.isSelected {
        ring = item.status == .waiting ? theme.colors.waiting : theme.colors.accent
      } else if item.status == .waiting {
        ring = theme.colors.waiting.withAlphaComponent(0.45)
      } else {
        ring = theme.colors.subtleBorder
      }
      layer?.borderWidth = item.isSelected ? 2 : 1
      layer?.borderColor = ring.cgColor
    }
  }
}
