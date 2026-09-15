import AppKit
import MosaicCore

/// One face offered as a choice: the face in its own well with a caption, as a
/// single control, so choosing happens on the picture instead of on a label
/// beside it. Two scales share the anatomy — a gallery specimen and a compact
/// chip — so the picker speaks one language for faces and for saved identities.
@MainActor
public final class AgentFaceCard: NSButton {
  public enum Scale {
    /// A gallery specimen: eyebrow, large well, name and a detail line.
    case specimen
    /// A compact chip: small well and a one-line name.
    case chip

    var well: CGFloat {
      switch self {
      // 75 pt leaves a 60 pt face once the well's padding is taken out, which
      // is five whole device pixels per unit on a 2x display.
      case .specimen: 75
      case .chip: 34
      }
    }

    var padding: CGFloat {
      switch self {
      case .specimen: 10
      case .chip: 8
      }
    }

    var verticalPadding: CGFloat {
      switch self {
      case .specimen: 8
      case .chip: 6
      }
    }

    var showsEyebrow: Bool { self == .specimen }
    var showsDetail: Bool { self == .specimen }
  }

  public var scale: Scale = .specimen {
    didSet {
      applyScale()
      refreshAppearance()
      invalidateIntrinsicContentSize()
    }
  }

  public var profile: AgentProfile? {
    didSet {
      avatar.profile = profile
      setAccessibilityLabel(profile.map { "\($0.faceStyle.title) face" })
    }
  }

  /// A glyph in the well instead of a face — for a card that is an *action*
  /// rather than a profile, like "New identity". Never used to stand in for a
  /// profile, which always shows its own robot.
  public var symbol: String? {
    didSet {
      symbolView.image = symbol.flatMap {
        NSImage(systemSymbolName: $0, accessibilityDescription: caption)
      }
      symbolView.symbolConfiguration = .init(
        pointSize: scale == .specimen ? 20 : 13, weight: .medium)
      symbolView.isHidden = symbol == nil
      refreshAppearance()
    }
  }

  public var theme: MosaicTheme = .standard {
    didSet {
      avatar.theme = theme
      refreshAppearance()
    }
  }

  /// A small label above the well — the family's place in the set ("01").
  public var eyebrow: String? {
    didSet { eyebrowLabel.stringValue = eyebrow ?? ""; refreshLayout() }
  }

  /// The family name, or the identity name, under the well.
  public var caption: String = "" {
    didSet { captionLabel.stringValue = caption }
  }

  /// What the seed varies in this family, in one line.
  public var detail: String? {
    didSet { detailLabel.stringValue = detail ?? ""; refreshLayout() }
  }

  public override var state: NSControl.StateValue {
    didSet { refreshAppearance() }
  }

  private let eyebrowLabel = NSTextField(labelWithString: "")
  private let captionLabel = NSTextField(labelWithString: "")
  private let detailLabel = NSTextField(labelWithString: "")
  private let avatar = AgentAvatarView(frame: .zero)
  private let symbolView = NSImageView(frame: .zero)
  private let column = NSStackView()
  private var wellConstraints: [NSLayoutConstraint] = []
  private var isPressed = false
  private var leadingPadding: NSLayoutConstraint?
  private var trailingPadding: NSLayoutConstraint?
  private var topPadding: NSLayoutConstraint?
  private var bottomPadding: NSLayoutConstraint?

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    isBordered = false
    title = ""
    setButtonType(.momentaryPushIn)
    wantsLayer = true

    avatar.showsWell = true
    avatar.translatesAutoresizingMaskIntoConstraints = false
    symbolView.imageScaling = .scaleProportionallyDown
    symbolView.isHidden = true
    symbolView.translatesAutoresizingMaskIntoConstraints = false

    eyebrowLabel.alignment = .center
    captionLabel.alignment = .center
    detailLabel.alignment = .center
    detailLabel.lineBreakMode = .byTruncatingTail
    captionLabel.lineBreakMode = .byTruncatingTail

    column.orientation = .vertical
    column.alignment = .centerX
    column.spacing = 4
    column.translatesAutoresizingMaskIntoConstraints = false
    for view in [eyebrowLabel, avatar, captionLabel, detailLabel] {
      column.addArrangedSubview(view)
    }
    column.addSubview(symbolView)
    NSLayoutConstraint.activate([
      symbolView.centerXAnchor.constraint(equalTo: avatar.centerXAnchor),
      symbolView.centerYAnchor.constraint(equalTo: avatar.centerYAnchor),
      symbolView.widthAnchor.constraint(equalTo: avatar.widthAnchor),
      symbolView.heightAnchor.constraint(equalTo: avatar.heightAnchor),
    ])
    addSubview(column)
    let leading = column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Scale.specimen.padding)
    let trailing = column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Scale.specimen.padding)
    let top = column.topAnchor.constraint(equalTo: topAnchor, constant: Scale.specimen.verticalPadding)
    let bottom = column.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Scale.specimen.verticalPadding)
    leadingPadding = leading
    trailingPadding = trailing
    topPadding = top
    bottomPadding = bottom
    NSLayoutConstraint.activate([leading, trailing, top, bottom])
    setAccessibilityRole(.button)
    applyScale()
    refreshAppearance()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  public override var isFlipped: Bool { true }

  private func applyScale() {
    NSLayoutConstraint.deactivate(wellConstraints)
    wellConstraints = [
      avatar.widthAnchor.constraint(equalToConstant: scale.well),
      avatar.heightAnchor.constraint(equalToConstant: scale.well),
    ]
    NSLayoutConstraint.activate(wellConstraints)
    symbolView.symbolConfiguration = .init(
      pointSize: scale == .specimen ? 20 : 13, weight: .medium)
    column.spacing = scale == .specimen ? 4 : 5
    leadingPadding?.constant = scale.padding
    trailingPadding?.constant = -scale.padding
    topPadding?.constant = scale.verticalPadding
    bottomPadding?.constant = -scale.verticalPadding
    refreshLayout()
  }

  private func refreshLayout() {
    eyebrowLabel.isHidden = !scale.showsEyebrow || (eyebrow ?? "").isEmpty
    detailLabel.isHidden = !scale.showsDetail || (detail ?? "").isEmpty
  }

  private func refreshAppearance() {
    let chosen = state == .on
    eyebrowLabel.font = theme.fontMonoCaptionMedium
    eyebrowLabel.textColor = chosen ? theme.colors.accent : theme.colors.grayText
    captionLabel.font = scale == .specimen ? theme.fontMedium : theme.fontCaption
    captionLabel.textColor = theme.colors.text
    detailLabel.font = theme.fontCaption
    detailLabel.textColor = theme.colors.grayText
    symbolView.contentTintColor = chosen ? theme.colors.accent : theme.colors.grayText
    symbolView.wantsLayer = true
    symbolView.layer?.cornerRadius = scale == .specimen ? theme.cornerRadiusSmall : theme.cornerRadiusNested
    symbolView.layer?.backgroundColor = symbol == nil ? nil : theme.colors.canvasBackground.cgColor
    layer?.cornerRadius = scale == .specimen ? theme.cornerRadiusMedium : theme.cornerRadiusSmall
    layer?.borderWidth = chosen ? MosaicSelectionChrome.selectedBorderWidth : 1
    layer?.borderColor = (chosen || isPressed ? theme.colors.accent : theme.colors.subtleBorder).cgColor
    layer?.backgroundColor = (chosen || isPressed)
      ? theme.colors.accent.withAlphaComponent(theme.alphaSelected).cgColor
      : theme.colors.controlTrack.cgColor
  }

  /// The card is the target: one click chooses it, on release inside its
  /// bounds. Deliberately not routed through `NSButtonCell`'s tracking loop,
  /// which blocks in `nextEventMatchingMask` until a mouse up arrives — a sheet
  /// must never wait on that, and neither may a test.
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

  public override func mouseExited(with event: NSEvent) {
    isPressed = false
    refreshAppearance()
  }
}
