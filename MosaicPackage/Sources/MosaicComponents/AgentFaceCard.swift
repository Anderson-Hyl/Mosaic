import AppKit
import MosaicCore

/// One family offered as a choice: the face in its own well, the family's name
/// and the silhouette in one line. In the picker's lineup the **well is the
/// control** rather than a card around it, so six families can stand in one row
/// at one seed and be read side by side — choosing an outline is recognizing a
/// character, not comparing small cards.
@MainActor
public final class AgentFaceCard: NSButton {
  /// The gap between the well and the name, and between the name and the
  /// silhouette note: the reference set's rhythm inside a family column.
  private static let captionGap: CGFloat = 11
  private static let detailGap: CGFloat = 3
  /// Share of the well the face fills, matching `AgentAvatarView.wellPadding`.
  private static let faceFraction: CGFloat = 0.8
  /// The silhouette note reserves two lines, so one long blurb cannot make its
  /// column taller than its neighbours.
  private static let detailLines: CGFloat = 2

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

  /// The family name, under the well.
  public var caption: String = "" {
    didSet { captionLabel.stringValue = caption }
  }

  /// What the family's silhouette is, in one line.
  public var detail: String? {
    didSet {
      detailLabel.stringValue = detail ?? ""
      refreshLayout()
    }
  }

  public override var state: NSControl.StateValue {
    didSet { refreshAppearance() }
  }

  /// The face this card draws, for a host that wants to preview its own draft
  /// through the card the draft is chosen on.
  public var avatarView: AgentAvatarView { avatar }

  private let well = AgentFaceWell(frame: .zero)
  private let avatar = AgentAvatarView(frame: .zero)
  private let captionLabel = NSTextField(labelWithString: "")
  private let detailLabel = NSTextField(wrappingLabelWithString: "")
  private var detailHeight: NSLayoutConstraint?
  private var isHovered = false
  private var isPressed = false

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    isBordered = false
    title = ""
    setButtonType(.momentaryPushIn)
    wantsLayer = true
    // The card is the target, not the plate: the well draws the border and the
    // wash so it can be the picture a family is judged by.
    layer?.backgroundColor = NSColor.clear.cgColor

    well.translatesAutoresizingMaskIntoConstraints = false
    avatar.showsWell = false
    avatar.translatesAutoresizingMaskIntoConstraints = false
    well.addSubview(avatar)

    captionLabel.alignment = .center
    captionLabel.lineBreakMode = .byTruncatingTail
    captionLabel.maximumNumberOfLines = 1
    captionLabel.translatesAutoresizingMaskIntoConstraints = false
    detailLabel.alignment = .center
    detailLabel.lineBreakMode = .byWordWrapping
    detailLabel.maximumNumberOfLines = Int(Self.detailLines)
    detailLabel.translatesAutoresizingMaskIntoConstraints = false

    addSubview(well)
    addSubview(captionLabel)
    addSubview(detailLabel)

    let detailHeight = detailLabel.heightAnchor.constraint(equalToConstant: 0)
    self.detailHeight = detailHeight
    NSLayoutConstraint.activate([
      well.leadingAnchor.constraint(equalTo: leadingAnchor),
      well.trailingAnchor.constraint(equalTo: trailingAnchor),
      well.topAnchor.constraint(equalTo: topAnchor),
      well.heightAnchor.constraint(equalTo: well.widthAnchor),

      avatar.centerXAnchor.constraint(equalTo: well.centerXAnchor),
      avatar.centerYAnchor.constraint(equalTo: well.centerYAnchor),
      avatar.widthAnchor.constraint(equalTo: well.widthAnchor, multiplier: Self.faceFraction),
      avatar.heightAnchor.constraint(equalTo: avatar.widthAnchor),

      captionLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
      captionLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
      captionLabel.topAnchor.constraint(equalTo: well.bottomAnchor, constant: Self.captionGap),

      detailLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
      detailLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
      detailLabel.topAnchor.constraint(equalTo: captionLabel.bottomAnchor, constant: Self.detailGap),
      detailHeight,
      detailLabel.bottomAnchor.constraint(equalTo: bottomAnchor),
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
    refreshLayout()
    refreshAppearance()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  private func refreshLayout() {
    detailLabel.isHidden = (detail ?? "").isEmpty
  }

  private func refreshAppearance() {
    let chosen = state == .on
    captionLabel.font = theme.fontSemibold
    captionLabel.textColor = chosen || isHovered ? theme.colors.text : theme.colors.grayText
    detailLabel.font = theme.fontCaption
    detailLabel.textColor = theme.colors.grayText
    detailHeight?.constant = detailLabel.isHidden
      ? 0
      : (theme.fontCaption.boundingRectForFont.height * Self.detailLines).rounded(.up)

    well.theme = theme
    well.isChosen = chosen
    well.isHovered = isHovered
    well.isPressed = isPressed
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

/// The recessed plate a family's face is judged in. The well owns the border,
/// the hover step and the app's selection wash, because in the lineup the well
/// is the control rather than a card around it.
@MainActor
private final class AgentFaceWell: NSView {
  var theme: MosaicTheme = .standard { didSet { refresh() } }
  var isChosen = false { didSet { refresh() } }
  var isHovered = false { didSet { refresh() } }
  var isPressed = false { didSet { refresh() } }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.masksToBounds = true
    refresh()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  /// The plate is an `NSColor` snapshotted into a `CGColor`, so it has to be
  /// resolved again when the view moves into a window with another appearance.
  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refresh()
  }

  private func refresh() {
    guard let layer else { return }
    withEffectiveAppearance {
      layer.cornerRadius = theme.cornerRadiusMedium
      theme.paintSelection(
        on: layer,
        isSelected: isChosen,
        isHovered: isHovered,
        isPressed: isPressed,
        plate: theme.colors.controlTrack,
        idleBorder: theme.colors.subtleBorder
      )
    }
  }
}
