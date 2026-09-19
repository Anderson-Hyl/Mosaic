import AppKit
import MosaicCore

/// A saved identity offered at the top of the picker: its own face in a small
/// well, then its name, inside one capsule. The capsule is the control, so the
/// face and the name choose the same identity, and the current one is *raised*
/// rather than labelled.
///
/// `systemImage` stands in for the face on a pill that is an action — "New" —
/// never for a profile, which always shows its own robot.
@MainActor
public final class AgentIdentityPill: NSButton {
  /// The capsule's height, a step shorter than a text control so a row of
  /// identities cannot compete with the primary action.
  public static let height: CGFloat = 30
  /// The face's well, matching the identity marks the tile chrome draws.
  public static let faceSide: CGFloat = 22

  public var profile: AgentProfile? {
    didSet {
      avatar.profile = profile
      avatar.isHidden = profile == nil
      applyContentLayout()
      refreshAppearance()
    }
  }

  public var systemImage: String? {
    didSet {
      iconView.image = systemImage.flatMap {
        NSImage(systemSymbolName: $0, accessibilityDescription: name)
      }
      iconView.symbolConfiguration = .init(pointSize: 12, weight: .medium)
      iconView.isHidden = systemImage == nil
      applyContentLayout()
      refreshAppearance()
    }
  }

  /// The identity's name, or the action's label on a pill with no face.
  public var name: String = "" {
    didSet {
      label.stringValue = name
      setAccessibilityLabel(name)
      invalidateIntrinsicContentSize()
    }
  }

  public var theme: MosaicTheme = .standard {
    didSet {
      guard theme != oldValue else { return }
      avatar.theme = theme
      refreshAppearance()
    }
  }

  /// The accent color used when this pill is active.
  public var accentColor: NSColor? {
    didSet { refreshAppearance() }
  }

  public override var state: NSControl.StateValue {
    didSet {
      setAccessibilityValue(state == .on ? "Current" : "")
      refreshAppearance()
    }
  }

  /// The handler a sheet usually wants; the target/action pair keeps working for
  /// hosts that track identities by index.
  public var onActivate: (() -> Void)?

  private let avatar = AgentAvatarView(frame: .zero)
  private let iconView = NSImageView(frame: .zero)
  private let label = NSTextField(labelWithString: "")
  private let stack = NSStackView()
  private var leadingPadding: NSLayoutConstraint?
  private var trailingPadding: NSLayoutConstraint?
  private var heightConstraint: NSLayoutConstraint?
  private var isHovered = false
  private var isPressed = false

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    isBordered = false
    title = ""
    setButtonType(.momentaryPushIn)
    wantsLayer = true
    layer?.masksToBounds = true

    avatar.showsWell = true
    avatar.isHidden = true
    avatar.translatesAutoresizingMaskIntoConstraints = false
    iconView.imageScaling = .scaleProportionallyDown
    iconView.isHidden = true
    iconView.translatesAutoresizingMaskIntoConstraints = false
    label.lineBreakMode = .byTruncatingTail
    label.maximumNumberOfLines = 1

    stack.orientation = .horizontal
    stack.alignment = .centerY
    stack.spacing = 7
    stack.translatesAutoresizingMaskIntoConstraints = false
    stack.addArrangedSubview(avatar)
    stack.addArrangedSubview(iconView)
    stack.addArrangedSubview(label)
    addSubview(stack)

    let height = heightAnchor.constraint(equalToConstant: Self.height)
    heightConstraint = height
    let leading = stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 5)
    let trailing = stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -11)
    leadingPadding = leading
    trailingPadding = trailing
    NSLayoutConstraint.activate([
      height,
      avatar.widthAnchor.constraint(equalToConstant: Self.faceSide),
      avatar.heightAnchor.constraint(equalToConstant: Self.faceSide),
      iconView.widthAnchor.constraint(equalToConstant: 12),
      iconView.heightAnchor.constraint(equalToConstant: 12),
      stack.centerYAnchor.constraint(equalTo: centerYAnchor),
      leading,
      trailing,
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
    applyContentLayout()
    refreshAppearance()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  /// The capsule's fill and border are `CGColor`s, so they are resolved again
  /// when the pill moves into a window with another appearance.
  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshAppearance()
  }

  public override var intrinsicContentSize: NSSize {
    NSSize(width: stack.fittingSize.width + horizontalPadding * 2, height: Self.height)
  }

  /// A face fills the capsule's leading edge on its own 5 pt inset; a lone glyph
  /// stands in for the face, so it takes the padding the face's well would.
  private var horizontalPadding: CGFloat { profile == nil ? 12 : 5 }

  private func applyContentLayout() {
    leadingPadding?.constant = horizontalPadding
    trailingPadding?.constant = -11
    invalidateIntrinsicContentSize()
  }

  private func refreshAppearance() {
    heightConstraint?.constant = Self.height
    let current = state == .on
    let accent = accentColor ?? theme.colors.accent
    let fill: NSColor =
      if current {
        theme.colors.controlSurface
      } else if isPressed {
        theme.colors.controlSurfacePressed
      } else if isHovered {
        theme.colors.controlSurfaceHover
      } else {
        .clear
      }
    withEffectiveAppearance {
      layer?.cornerRadius = Self.height / 2
      layer?.backgroundColor = fill.cgColor
      layer?.borderWidth = current ? 1.5 : 1
      layer?.borderColor = current
        ? accent.cgColor
        : (isHovered ? theme.colors.border : theme.colors.subtleBorder).cgColor
    }
    label.font = current ? theme.fontSemibold : theme.fontRegular
    label.textColor = current || isHovered ? theme.colors.text : theme.colors.grayText
    iconView.contentTintColor = current ? accent : label.textColor
  }

  /// Like every other control here, the pill tracks the mouse itself: a sheet
  /// must never block in `NSButtonCell`'s tracking loop waiting for a mouse up.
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
      activate()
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

  /// Mirrors `MosaicButton`: the pill sends its action once, on release inside
  /// its own bounds.
  private func activate() {
    onActivate?()
    sendAction(action, to: target)
  }
}
