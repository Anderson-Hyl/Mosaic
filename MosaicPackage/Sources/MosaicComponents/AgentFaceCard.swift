import AppKit
import MosaicCore

/// One family offered as a choice: a compact horizontal card featuring a
/// 44x44 thumbnail well on the left, and title, subtitle and archetype tag on
/// the right. In the 3x2 chassis grid, selection highlights the card with the
/// current profile's radiance accent.
@MainActor
public final class AgentFaceCard: NSButton {
  public static let thumbnailSize: CGFloat = 44
  private static let faceFraction: CGFloat = 0.85

  public var profile: AgentProfile? {
    didSet {
      avatar.profile = profile
      setAccessibilityLabel(profile.map { "\($0.faceStyle.title) face" })
    }
  }

  public var theme: MosaicTheme = .standard {
    didSet {
      avatar.theme = theme
      refreshAppearance()
    }
  }

  /// The family name (e.g., "Classic").
  public var caption: String = "" {
    didSet { updateTitleText() }
  }

  /// Secondary label or subtitle (e.g., "Classic Biped").
  public var subtitle: String? {
    didSet { updateTitleText() }
  }

  /// What the family's silhouette is, in one line.
  public var detail: String? {
    didSet {
      detailLabel.stringValue = detail ?? ""
      detailLabel.isHidden = (detail ?? "").isEmpty
    }
  }

  /// The identity accent color when selected.
  public var accentColor: NSColor? {
    didSet { refreshAppearance() }
  }

  public override var state: NSControl.StateValue {
    didSet { refreshAppearance() }
  }

  /// The face this card draws, for previewing or testing.
  public var avatarView: AgentAvatarView { avatar }

  private let thumbnailWell = NSView(frame: .zero)
  private let avatar = AgentAvatarView(frame: .zero)
  private let titleLabel = NSTextField(labelWithString: "")
  private let detailLabel = NSTextField(labelWithString: "")
  private let textStack = NSStackView()
  private var isHovered = false
  private var isPressed = false

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    isBordered = false
    title = ""
    setButtonType(.momentaryPushIn)
    wantsLayer = true
    layer?.masksToBounds = false

    thumbnailWell.wantsLayer = true
    thumbnailWell.layer?.masksToBounds = true
    thumbnailWell.translatesAutoresizingMaskIntoConstraints = false

    avatar.showsWell = false
    avatar.translatesAutoresizingMaskIntoConstraints = false
    thumbnailWell.addSubview(avatar)

    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.maximumNumberOfLines = 1
    titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    titleLabel.translatesAutoresizingMaskIntoConstraints = false

    detailLabel.lineBreakMode = .byTruncatingTail
    detailLabel.maximumNumberOfLines = 1
    detailLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    detailLabel.translatesAutoresizingMaskIntoConstraints = false

    textStack.orientation = .vertical
    textStack.alignment = .leading
    textStack.spacing = 2
    textStack.translatesAutoresizingMaskIntoConstraints = false
    textStack.addArrangedSubview(titleLabel)
    textStack.addArrangedSubview(detailLabel)

    addSubview(thumbnailWell)
    addSubview(textStack)

    NSLayoutConstraint.activate([
      thumbnailWell.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 9),
      thumbnailWell.centerYAnchor.constraint(equalTo: centerYAnchor),
      thumbnailWell.widthAnchor.constraint(equalToConstant: Self.thumbnailSize),
      thumbnailWell.heightAnchor.constraint(equalToConstant: Self.thumbnailSize),

      avatar.centerXAnchor.constraint(equalTo: thumbnailWell.centerXAnchor),
      avatar.centerYAnchor.constraint(equalTo: thumbnailWell.centerYAnchor),
      avatar.widthAnchor.constraint(equalTo: thumbnailWell.widthAnchor, multiplier: Self.faceFraction),
      avatar.heightAnchor.constraint(equalTo: avatar.widthAnchor),

      textStack.leadingAnchor.constraint(equalTo: thumbnailWell.trailingAnchor, constant: 10),
      textStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
      textStack.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeInKeyWindow, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )

    setAccessibilityRole(.button)
    refreshAppearance()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  private func updateTitleText() {
    titleLabel.font = theme.fontSemibold
    titleLabel.textColor = state == .on || isHovered ? theme.colors.text : theme.colors.text.withAlphaComponent(0.9)
    if let sub = subtitle, !sub.isEmpty {
      titleLabel.stringValue = "\(caption) · \(sub)"
    } else {
      titleLabel.stringValue = caption
    }
  }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshAppearance()
  }

  private func refreshAppearance() {
    guard let layer else { return }
    let chosen = state == .on
    updateTitleText()
    detailLabel.font = theme.fontCaption
    detailLabel.textColor = theme.colors.grayText

    withEffectiveAppearance {
      let corner = theme.cornerRadiusMedium
      layer.cornerRadius = corner
      thumbnailWell.layer?.cornerRadius = theme.cornerRadiusSmall
      thumbnailWell.layer?.backgroundColor = theme.colors.controlTrack.cgColor
      thumbnailWell.layer?.borderWidth = 1
      thumbnailWell.layer?.borderColor = theme.colors.subtleBorder.cgColor

      let accent = accentColor ?? theme.colors.accent
      theme.paintSelection(
        on: layer,
        isSelected: chosen,
        isHovered: isHovered,
        isPressed: isPressed,
        plate: theme.colors.sheetBackground,
        idleBorder: theme.colors.subtleBorder,
        accent: accent
      )

      if chosen {
        layer.shadowColor = accent.cgColor
        layer.shadowOpacity = 0.22
        layer.shadowOffset = CGSize(width: 0, height: -2)
        layer.shadowRadius = 6
      } else {
        layer.shadowOpacity = 0
      }
    }
  }

  public override func mouseDown(with event: NSEvent) {
    guard isEnabled else { return }
    isPressed = true
    refreshAppearance()
  }

  public override func mouseUp(with event: NSEvent) {
    guard isEnabled else { return }
    let wasPressed = isPressed
    isPressed = false
    refreshAppearance()
    if wasPressed, bounds.contains(convert(event.locationInWindow, from: nil)) {
      sendAction(action, to: target)
    }
  }

  public override func mouseEntered(with event: NSEvent) {
    guard isEnabled else { return }
    isHovered = true
    refreshAppearance()
  }

  public override func mouseExited(with event: NSEvent) {
    isHovered = false
    isPressed = false
    refreshAppearance()
  }
}

