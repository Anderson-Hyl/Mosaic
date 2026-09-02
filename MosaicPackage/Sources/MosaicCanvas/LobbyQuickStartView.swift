import AppKit
import MosaicComponents
import MosaicCore

@MainActor
public final class LobbyQuickStartView: NSView {
  static let accessibilityIdentifier = "mosaic.lobby-quick-start"

  var onAction: ((String) -> Void)?
  var onOpenRoom: ((UUID) -> Void)?

  private let stack = NSStackView()
  private let mark = LobbyBrandMarkView(frame: .zero)
  private let headline = NSTextField(labelWithString: LobbyQuickStart.headline)
  private let hintRow = NSStackView()
  private let actionRow = NSStackView()
  private let shortcutRow = NSStackView()
  private let recentHeading = NSTextField(labelWithString: LobbyQuickStart.recentHeading)
  private let recentRow = NSStackView()
  private var actionButtons: [String: MosaicButton] = [:]
  private var hintViews: [LobbyHintView] = []
  private var hintSeparators: [NSTextField] = []
  private var shortcutKeycaps: [LobbyKeycapView] = []
  private var shortcutMeanings: [NSTextField] = []
  private var shortcutSeparators: [NSTextField] = []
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
    mark.apply(theme: theme)
    headline.font = theme.fontLock
    headline.textColor = theme.colors.text
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    headline.attributedStringValue = NSAttributedString(
      string: LobbyQuickStart.headline,
      attributes: [
        .font: theme.fontLock,
        .foregroundColor: theme.colors.text,
        .kern: Metrics.headlineKern,
        .paragraphStyle: paragraph,
      ]
    )
    for view in hintViews {
      view.apply(theme: theme)
    }
    for separator in hintSeparators {
      separator.font = theme.fontRegular
      separator.textColor = theme.colors.controlSurface
    }
    recentHeading.attributedStringValue = NSAttributedString(
      string: LobbyQuickStart.recentHeading.uppercased(),
      attributes: [
        .font: NSFont.systemFont(ofSize: theme.fontSizeCaption, weight: .semibold),
        .foregroundColor: theme.colors.tertiaryText,
        .kern: Metrics.recentHeadingKern,
      ]
    )
    for button in actionButtons.values {
      button.theme = theme
    }
    withEffectiveAppearance {
      for button in actionButtons.values {
        button.layer?.borderWidth = 1
        button.layer?.borderColor = theme.colors.sheetHairline.cgColor
      }
    }
    for keycap in shortcutKeycaps {
      keycap.apply(theme: theme)
    }
    for meaning in shortcutMeanings {
      meaning.font = theme.fontCaption
      meaning.textColor = theme.colors.tertiaryText
    }
    for separator in shortcutSeparators {
      separator.font = theme.fontCaption
      separator.textColor = theme.colors.controlSurface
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

  var showsShortcutsForTesting: Bool { !shortcutRow.isHidden }

  var headlinePointSizeForTesting: CGFloat { headline.font?.pointSize ?? 0 }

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

    mark.setContentHuggingPriority(.required, for: .vertical)
    mark.setContentHuggingPriority(.required, for: .horizontal)

    headline.alignment = .center
    headline.setContentHuggingPriority(.required, for: .vertical)

    hintRow.orientation = .horizontal
    hintRow.alignment = .centerY
    hintRow.spacing = Metrics.hintSpacing
    hintRow.setContentHuggingPriority(.required, for: .vertical)
    hintRow.setAccessibilityElement(true)
    hintRow.setAccessibilityRole(.staticText)
    hintRow.setAccessibilityLabel(LobbyQuickStart.subtitle)
    for (index, hint) in LobbyQuickStart.hints.enumerated() {
      if index > 0 {
        let separator = NSTextField(labelWithString: "·")
        separator.setContentHuggingPriority(.required, for: .horizontal)
        hintSeparators.append(separator)
        hintRow.addArrangedSubview(separator)
      }
      let view = LobbyHintView(hint: hint)
      hintViews.append(view)
      hintRow.addArrangedSubview(view)
    }

    actionRow.orientation = .horizontal
    actionRow.alignment = .centerY
    actionRow.spacing = theme.spacingS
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

    shortcutRow.orientation = .horizontal
    shortcutRow.alignment = .centerY
    shortcutRow.spacing = theme.spacingS
    shortcutRow.setContentHuggingPriority(.required, for: .vertical)
    shortcutRow.setAccessibilityElement(true)
    shortcutRow.setAccessibilityRole(.staticText)
    shortcutRow.setAccessibilityLabel(
      LobbyQuickStart.shortcuts.map { "\($0.keys) \($0.meaning)" }.joined(separator: " · ")
    )
    for (index, shortcut) in LobbyQuickStart.shortcuts.enumerated() {
      if index > 0 {
        let separator = NSTextField(labelWithString: "·")
        separator.setContentHuggingPriority(.required, for: .horizontal)
        shortcutSeparators.append(separator)
        shortcutRow.addArrangedSubview(separator)
      }
      let pair = NSStackView()
      pair.orientation = .horizontal
      pair.alignment = .centerY
      pair.spacing = theme.spacingS
      let keycap = LobbyKeycapView(keys: shortcut.keys)
      shortcutKeycaps.append(keycap)
      let meaning = NSTextField(labelWithString: shortcut.meaning)
      meaning.setContentHuggingPriority(.required, for: .horizontal)
      shortcutMeanings.append(meaning)
      pair.addArrangedSubview(keycap)
      pair.addArrangedSubview(meaning)
      shortcutRow.addArrangedSubview(pair)
    }

    recentHeading.setContentHuggingPriority(.required, for: .vertical)

    recentRow.orientation = .horizontal
    recentRow.alignment = .top
    recentRow.spacing = Metrics.recentSpacing
    recentRow.setContentHuggingPriority(.required, for: .vertical)

    stack.orientation = .vertical
    stack.alignment = .centerX
    stack.spacing = 0
    stack.translatesAutoresizingMaskIntoConstraints = false
    stack.addArrangedSubview(mark)
    stack.setCustomSpacing(Metrics.afterMark, after: mark)
    stack.addArrangedSubview(headline)
    stack.setCustomSpacing(Metrics.afterHeadline, after: headline)
    stack.addArrangedSubview(hintRow)
    stack.setCustomSpacing(Metrics.afterHints, after: hintRow)
    stack.addArrangedSubview(actionRow)
    stack.setCustomSpacing(Metrics.afterActions, after: actionRow)
    stack.addArrangedSubview(shortcutRow)
    stack.addArrangedSubview(recentHeading)
    stack.setCustomSpacing(Metrics.afterRecentHeading, after: recentHeading)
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
    stack.setCustomSpacing(empty ? 0 : Metrics.afterShortcuts, after: shortcutRow)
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

  private enum Metrics {
    static let afterMark: CGFloat = 22
    static let afterHeadline: CGFloat = 14
    static let afterHints: CGFloat = 26
    static let afterActions: CGFloat = 16
    static let afterShortcuts: CGFloat = 56
    static let afterRecentHeading: CGFloat = 10
    static let hintSpacing: CGFloat = 14
    static let recentSpacing: CGFloat = 10
    static let headlineKern: CGFloat = -0.4
    static let recentHeadingKern: CGFloat = 0.8
  }
}

@MainActor
final class LobbyAtmosphereView: NSView {
  private let glow = CAGradientLayer()
  private let vignette = CAGradientLayer()
  private var theme = MosaicTheme.standard

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.masksToBounds = true
    glow.type = .radial
    vignette.type = .radial
    layer?.addSublayer(glow)
    layer?.addSublayer(vignette)
    setAccessibilityElement(false)
    setAccessibilityHidden(true)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override func layout() {
    super.layout()
    let glowSize = CGSize(
      width: min(720, bounds.width),
      height: min(420, bounds.height)
    )
    let center = CGPoint(x: bounds.midX, y: bounds.height * 0.56)
    glow.frame = CGRect(
      x: center.x - glowSize.width / 2,
      y: center.y - glowSize.height / 2,
      width: glowSize.width,
      height: glowSize.height
    )
    glow.startPoint = CGPoint(x: 0.5, y: 0.5)
    glow.endPoint = CGPoint(x: 1, y: 1)
    vignette.frame = bounds
    vignette.startPoint = CGPoint(x: 0.5, y: 0.5)
    vignette.endPoint = CGPoint(x: 1, y: 1)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    paint()
  }

  func apply(theme: MosaicTheme) {
    self.theme = theme
    paint()
  }

  private func paint() {
    withEffectiveAppearance {
      let wash = theme.colors.accent.withAlphaComponent(theme.alphaHover)
      glow.colors = [wash.cgColor, NSColor.clear.cgColor]
      glow.locations = [0, 1]
      let edge = theme.colors.canvasBackground.withAlphaComponent(
        MosaicPalette.isDark() ? 0.55 : 0.12
      )
      vignette.colors = [NSColor.clear.cgColor, edge.cgColor]
      vignette.locations = [0.4, 1]
    }
  }
}

@MainActor
private final class LobbyBrandMarkView: NSImageView {
  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    imageScaling = .scaleProportionallyUpOrDown
    imageAlignment = .alignCenter
    translatesAutoresizingMaskIntoConstraints = false
    setAccessibilityElement(false)
    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: Metrics.side),
      heightAnchor.constraint(equalToConstant: Metrics.side),
    ])
    refresh()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var intrinsicContentSize: NSSize {
    NSSize(width: Metrics.side, height: Metrics.side)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refresh()
  }

  func apply(theme _: MosaicTheme) {
    refresh()
  }

  private func refresh() {
    image = Self.appIcon
  }

  private static var appIcon: NSImage? {
    NSImage(named: "AppIconPreview")
      ?? NSImage(named: NSImage.applicationIconName)
      ?? NSApp.applicationIconImage
  }

  private enum Metrics {
    static let side: CGFloat = 64
  }
}

@MainActor
private final class LobbyHintView: NSView {
  private let iconView = NSImageView(frame: .zero)
  private let label = NSTextField(labelWithString: "")
  private let hint: LobbyQuickStartHint
  private var theme = MosaicTheme.standard

  init(hint: LobbyQuickStartHint) {
    self.hint = hint
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false
    setAccessibilityElement(false)

    iconView.imageScaling = .scaleProportionallyDown
    iconView.image = NSImage(systemSymbolName: hint.systemImage, accessibilityDescription: nil)
    iconView.translatesAutoresizingMaskIntoConstraints = false

    label.translatesAutoresizingMaskIntoConstraints = false
    addSubview(iconView)
    addSubview(label)

    NSLayoutConstraint.activate([
      iconView.leadingAnchor.constraint(equalTo: leadingAnchor),
      iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
      iconView.widthAnchor.constraint(equalToConstant: 12),
      iconView.heightAnchor.constraint(equalToConstant: 12),
      label.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
      label.trailingAnchor.constraint(equalTo: trailingAnchor),
      label.topAnchor.constraint(equalTo: topAnchor),
      label.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool { true }

  func apply(theme: MosaicTheme) {
    self.theme = theme
    iconView.symbolConfiguration = .init(pointSize: theme.fontSizeBody, weight: .regular)
    iconView.contentTintColor = theme.colors.tertiaryText
    let text = NSMutableAttributedString()
    text.append(
      NSAttributedString(
        string: hint.label,
        attributes: [
          .font: theme.fontRegular,
          .foregroundColor: theme.colors.grayText,
        ]
      )
    )
    text.append(
      NSAttributedString(
        string: " → ",
        attributes: [
          .font: theme.fontRegular,
          .foregroundColor: theme.colors.tertiaryText,
        ]
      )
    )
    text.append(
      NSAttributedString(
        string: hint.result,
        attributes: [
          .font: theme.fontRegular,
          .foregroundColor: theme.colors.grayText,
        ]
      )
    )
    label.attributedStringValue = text
  }
}

@MainActor
private final class LobbyKeycapView: NSView {
  private let label = NSTextField(labelWithString: "")
  private var theme = MosaicTheme.standard

  init(keys: String) {
    super.init(frame: .zero)
    wantsLayer = true
    translatesAutoresizingMaskIntoConstraints = false
    label.stringValue = keys
    label.translatesAutoresizingMaskIntoConstraints = false
    addSubview(label)
    NSLayoutConstraint.activate([
      label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5),
      label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -5),
      label.topAnchor.constraint(equalTo: topAnchor, constant: 1),
      label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1),
    ])
    setAccessibilityElement(false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool { true }

  func apply(theme: MosaicTheme) {
    self.theme = theme
    label.font = theme.fontMono
    label.textColor = theme.colors.grayText
    withEffectiveAppearance {
      layer?.cornerRadius = theme.cornerRadiusNested
      layer?.backgroundColor = theme.colors.background.cgColor
      layer?.borderWidth = 1
      layer?.borderColor = theme.colors.sheetHairline.cgColor
    }
  }
}

@MainActor
private final class LobbyRecentRoomCard: NSView {
  var onActivate: (() -> Void)?

  private let tintDot = NSView(frame: .zero)
  private let nameLabel = NSTextField(labelWithString: "")
  private let metaLabel = NSTextField(labelWithString: "")
  private var theme = MosaicTheme.standard
  private var isHovered = false
  private var isPressed = false

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    translatesAutoresizingMaskIntoConstraints = false

    tintDot.wantsLayer = true
    tintDot.translatesAutoresizingMaskIntoConstraints = false
    addSubview(tintDot)

    nameLabel.lineBreakMode = .byTruncatingTail
    nameLabel.maximumNumberOfLines = 1
    nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    nameLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(nameLabel)

    metaLabel.lineBreakMode = .byTruncatingTail
    metaLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(metaLabel)

    NSLayoutConstraint.activate([
      widthAnchor.constraint(equalToConstant: Metrics.width),

      tintDot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Metrics.horizontalPadding),
      tintDot.topAnchor.constraint(equalTo: topAnchor, constant: Metrics.verticalPadding + 2),
      tintDot.widthAnchor.constraint(equalToConstant: Metrics.dot),
      tintDot.heightAnchor.constraint(equalToConstant: Metrics.dot),

      nameLabel.leadingAnchor.constraint(equalTo: tintDot.trailingAnchor, constant: 8),
      nameLabel.trailingAnchor.constraint(
        equalTo: trailingAnchor,
        constant: -Metrics.horizontalPadding
      ),
      nameLabel.centerYAnchor.constraint(equalTo: tintDot.centerYAnchor),

      metaLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor),
      metaLabel.trailingAnchor.constraint(equalTo: nameLabel.trailingAnchor),
      metaLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 5),
      metaLabel.bottomAnchor.constraint(
        equalTo: bottomAnchor,
        constant: -Metrics.verticalPadding
      ),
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
      let tint: NSColor
      if let rgba = room.tint?.rgba {
        tint = NSColor(
          srgbRed: CGFloat(rgba.red),
          green: CGFloat(rgba.green),
          blue: CGFloat(rgba.blue),
          alpha: 1
        )
      } else {
        tint = theme.colors.accent
      }
      tintDot.layer?.backgroundColor = tint.cgColor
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
      layer.cornerRadius = theme.cornerRadiusMedium
      layer.borderWidth = 1
      layer.shadowOpacity = 0
      tintDot.layer?.cornerRadius = Metrics.dotRadius
      if isPressed {
        layer.backgroundColor = theme.colors.controlSurface.cgColor
        layer.borderColor = theme.colors.accent.withAlphaComponent(theme.alphaStroke).cgColor
      } else if isHovered {
        layer.backgroundColor = theme.colors.panelBackground.cgColor
        layer.borderColor = theme.colors.accent.withAlphaComponent(theme.alphaStroke).cgColor
      } else {
        layer.backgroundColor = theme.colors.background.cgColor
        layer.borderColor = theme.colors.sheetHairline.cgColor
      }
    }
  }

  private enum Metrics {
    static let width: CGFloat = 186
    static let horizontalPadding: CGFloat = 14
    static let verticalPadding: CGFloat = 12
    static let dot: CGFloat = 8
    static let dotRadius: CGFloat = 3
  }
}
