import AppKit
import MosaicComponents
import MosaicCore

@MainActor
public final class LobbyQuickStartView: NSView {
  static let accessibilityIdentifier = "mosaic.lobby-quick-start"

  var onAction: ((String) -> Void)?
  var onOpenRoom: ((UUID) -> Void)?

  private let stack = NSStackView()
  private let headline = NSTextField(labelWithString: LobbyQuickStart.headline)
  private let subtitle = NSTextField(labelWithString: LobbyQuickStart.subtitle)
  private let actionRow = NSStackView()
  private let recentHeading = NSTextField(labelWithString: LobbyQuickStart.recentHeading)
  private let recentRow = NSStackView()
  private var actionButtons: [String: MosaicButton] = [:]
  private var roomCards: [UUID: LobbyRecentRoomCard] = [:]
  private var theme = MosaicTheme.standard
  private var rooms: [LobbyQuickStartRoom] = []
  private var now: () -> Date = Date.init

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    commonInit()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override var isFlipped: Bool { true }

  public override func hitTest(_ point: NSPoint) -> NSView? {
    let hit = super.hitTest(point)
    if hit === self { return nil }
    return hit
  }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    apply(theme: theme)
  }

  func apply(
    rooms: [LobbyQuickStartRoom],
    theme: MosaicTheme,
    now: @escaping () -> Date = Date.init
  ) {
    self.rooms = rooms
    self.theme = theme
    self.now = now
    rebuildRooms()
    apply(theme: theme)
  }

  func apply(theme: MosaicTheme) {
    self.theme = theme
    headline.font = theme.fontDisplay
    headline.textColor = theme.colors.text
    subtitle.font = theme.fontRegular
    subtitle.textColor = theme.colors.grayText
    recentHeading.font = theme.fontCaption
    recentHeading.textColor = theme.colors.tertiaryText
    recentHeading.attributedStringValue = NSAttributedString(
      string: LobbyQuickStart.recentHeading.uppercased(),
      attributes: [
        .font: NSFont.systemFont(ofSize: theme.fontSizeCaption, weight: .semibold),
        .foregroundColor: theme.colors.tertiaryText,
        .kern: 0.6,
      ]
    )
    for button in actionButtons.values {
      button.theme = theme
    }
    let stamp = now()
    for (id, card) in roomCards {
      guard let room = rooms.first(where: { $0.id == id }) else { continue }
      card.apply(room: room, theme: theme, now: stamp)
    }
  }

  func actionIDsForTesting() -> [String] {
    LobbyQuickStart.actions.map(\.id)
  }

  func roomIDsForTesting() -> [UUID] {
    rooms.map(\.id)
  }

  var showsRecentForTesting: Bool { !recentHeading.isHidden }

  func activateActionForTesting(_ id: String) {
    onAction?(id)
  }

  func activateRoomForTesting(_ id: UUID) {
    onOpenRoom?(id)
  }

  private func commonInit() {
    translatesAutoresizingMaskIntoConstraints = false
    setAccessibilityElement(true)
    setAccessibilityRole(.group)
    setAccessibilityIdentifier(Self.accessibilityIdentifier)
    setAccessibilityLabel("Lobby quick start")

    headline.font = theme.fontDisplay
    headline.alignment = .center
    headline.setContentHuggingPriority(.required, for: .vertical)

    subtitle.font = theme.fontRegular
    subtitle.alignment = .center
    subtitle.setContentHuggingPriority(.required, for: .vertical)

    actionRow.orientation = .horizontal
    actionRow.alignment = .centerY
    actionRow.spacing = 8
    actionRow.setContentHuggingPriority(.required, for: .vertical)
    for action in LobbyQuickStart.actions {
      let button = MosaicButton(
        title: action.title,
        systemImage: action.systemImage,
        style: .secondary
      )
      button.setAccessibilityIdentifier("mosaic.lobby-quick-start.action.\(action.id)")
      button.onActivate = { [weak self] in
        self?.onAction?(action.id)
      }
      actionButtons[action.id] = button
      actionRow.addArrangedSubview(button)
    }

    recentHeading.setContentHuggingPriority(.required, for: .vertical)

    recentRow.orientation = .horizontal
    recentRow.alignment = .top
    recentRow.spacing = 10
    recentRow.setContentHuggingPriority(.required, for: .vertical)

    stack.orientation = .vertical
    stack.alignment = .centerX
    stack.spacing = 10
    stack.translatesAutoresizingMaskIntoConstraints = false
    stack.addArrangedSubview(headline)
    stack.addArrangedSubview(subtitle)
    stack.setCustomSpacing(18, after: subtitle)
    stack.addArrangedSubview(actionRow)
    stack.setCustomSpacing(28, after: actionRow)
    stack.addArrangedSubview(recentHeading)
    stack.setCustomSpacing(8, after: recentHeading)
    stack.addArrangedSubview(recentRow)
    addSubview(stack)

    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: trailingAnchor),
      stack.topAnchor.constraint(equalTo: topAnchor),
      stack.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])

    apply(theme: theme)
    rebuildRooms()
  }

  private func rebuildRooms() {
    recentRow.arrangedSubviews.forEach {
      recentRow.removeArrangedSubview($0)
      $0.removeFromSuperview()
    }
    roomCards.removeAll()

    let empty = rooms.isEmpty
    recentHeading.isHidden = empty
    recentRow.isHidden = empty
    guard !empty else { return }

    let stamp = now()
    for room in rooms {
      let card = LobbyRecentRoomCard(frame: .zero)
      card.onActivate = { [weak self] in
        self?.onOpenRoom?(room.id)
      }
      card.apply(room: room, theme: theme, now: stamp)
      roomCards[room.id] = card
      recentRow.addArrangedSubview(card)
    }
  }
}

@MainActor
private final class LobbyRecentRoomCard: NSView {
  var onActivate: (() -> Void)?

  private let band = NSView(frame: .zero)
  private let nameLabel = NSTextField(labelWithString: "")
  private let metaLabel = NSTextField(labelWithString: "")
  private var theme = MosaicTheme.standard
  private var isHovered = false
  private var isPressed = false

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    translatesAutoresizingMaskIntoConstraints = false

    band.wantsLayer = true
    band.translatesAutoresizingMaskIntoConstraints = false
    addSubview(band)

    nameLabel.lineBreakMode = .byTruncatingTail
    nameLabel.maximumNumberOfLines = 2
    nameLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(nameLabel)

    metaLabel.lineBreakMode = .byTruncatingTail
    metaLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(metaLabel)

    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: 168),
      heightAnchor.constraint(equalToConstant: 88),

      band.leadingAnchor.constraint(equalTo: leadingAnchor),
      band.trailingAnchor.constraint(equalTo: trailingAnchor),
      band.topAnchor.constraint(equalTo: topAnchor),
      band.heightAnchor.constraint(equalToConstant: 6),

      nameLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
      nameLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
      nameLabel.topAnchor.constraint(equalTo: band.bottomAnchor, constant: 10),

      metaLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
      metaLabel.trailingAnchor.constraint(equalTo: nameLabel.trailingAnchor),
      metaLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 4),
    ])

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeInKeyWindow, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )

    setAccessibilityElement(true)
    setAccessibilityRole(.button)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool { true }

  override func mouseEntered(with event: NSEvent) {
    isHovered = true
    paint()
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    isPressed = false
    paint()
  }

  override func mouseDown(with event: NSEvent) {
    isPressed = true
    paint()
  }

  override func mouseUp(with event: NSEvent) {
    let inside = bounds.contains(convert(event.locationInWindow, from: nil))
    isPressed = false
    paint()
    if inside { onActivate?() }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    paint()
  }

  func apply(room: LobbyQuickStartRoom, theme: MosaicTheme, now: Date) {
    self.theme = theme
    let title = room.name.isEmpty ? "Room" : room.name
    nameLabel.stringValue = title
    metaLabel.stringValue = LobbyQuickStart.roomMeta(
      tileCount: room.tileCount,
      hasFolder: room.hasFolder,
      lastOpenedAt: room.lastOpenedAt,
      now: now
    )
    setAccessibilityLabel(title)
    setAccessibilityIdentifier("mosaic.lobby-quick-start.room.\(room.id.uuidString)")
    let meta = metaLabel.stringValue
    setAccessibilityValue(meta.isEmpty ? nil : meta)
    withEffectiveAppearance {
      let bandColor: NSColor
      if let tint = room.tint?.rgba {
        bandColor = NSColor(
          srgbRed: CGFloat(tint.red),
          green: CGFloat(tint.green),
          blue: CGFloat(tint.blue),
          alpha: 1
        )
      } else {
        bandColor = theme.colors.accent
      }
      band.layer?.backgroundColor = bandColor.cgColor
    }
    paint()
  }

  private func paint() {
    nameLabel.font = theme.fontHeadline
    metaLabel.font = theme.fontCaption
    nameLabel.textColor = theme.colors.text
    metaLabel.textColor = theme.colors.tertiaryText
    withEffectiveAppearance {
      guard let layer else { return }
      theme.paintFloatingChrome(
        on: layer,
        plate: theme.colors.controlSurface,
        cornerRadius: theme.cornerRadiusMedium,
        shadow: theme.shadowSmall
      )
      if isPressed {
        layer.backgroundColor = theme.colors.pressedFill.cgColor
      } else if isHovered {
        layer.backgroundColor = theme.colors.hoverFill.cgColor
      }
      band.layer?.cornerRadius = 0
      layer.masksToBounds = true
    }
  }
}
