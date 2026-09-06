import AppKit

public struct MosaicSegmentItem: Equatable, Sendable {
  public var title: String
  public var systemImage: String?
  public var tag: Int

  public init(title: String, systemImage: String? = nil, tag: Int) {
    self.title = title
    self.systemImage = systemImage
    self.tag = tag
  }
}

@MainActor
public final class MosaicSegmentedControl: NSControl {
  public var theme: MosaicTheme = .standard {
    didSet { applyTheme() }
  }

  public var items: [MosaicSegmentItem] = [] {
    didSet { rebuildSegments() }
  }

  public var selectedTag: Int = 0 {
    didSet {
      guard selectedTag != oldValue else { return }
      refreshSegmentAppearance()
    }
  }

  public var onSelectionChange: ((Int) -> Void)?

  public var maxSegmentWidth: CGFloat = 160 {
    didSet {
      guard maxSegmentWidth != oldValue else { return }
      rebuildSegments()
    }
  }

  /// When the control is given a width (leading and trailing pinned), fill that
  /// width with equal segments instead of hugging `maxSegmentWidth`.
  public var fillsAvailableWidth = false {
    didSet {
      guard fillsAvailableWidth != oldValue else { return }
      applyTrackFillConstraints()
      rebuildSegments()
    }
  }

  private var segmentButtons: [SegmentButton] = []
  private let trackView = NSView(frame: .zero)
  private var heightConstraint: NSLayoutConstraint?
  private var trackWidthConstraint: NSLayoutConstraint?
  private var trackTrailingEqual: NSLayoutConstraint?
  private var trackTrailingLessThan: NSLayoutConstraint?

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    commonInit()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private func commonInit() {
    wantsLayer = true
    focusRingType = .exterior
    trackView.wantsLayer = true
    trackView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(trackView)

    let height = heightAnchor.constraint(equalToConstant: theme.controlHeight)
    heightConstraint = height
    let trackWidth = trackView.widthAnchor.constraint(equalToConstant: preferredTrackWidth)
    trackWidth.priority = .defaultLow
    trackWidthConstraint = trackWidth
    setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    let trailingEqual = trackView.trailingAnchor.constraint(equalTo: trailingAnchor)
    let trailingLessThan = trackView.trailingAnchor.constraint(
      lessThanOrEqualTo: trailingAnchor
    )
    trackTrailingEqual = trailingEqual
    trackTrailingLessThan = trailingLessThan
    NSLayoutConstraint.activate([
      trackView.leadingAnchor.constraint(equalTo: leadingAnchor),
      trackView.topAnchor.constraint(equalTo: topAnchor),
      trackView.bottomAnchor.constraint(equalTo: bottomAnchor),
      height,
      trackWidth,
    ])
    applyTrackFillConstraints()
    applyTheme()
  }

  private func applyTrackFillConstraints() {
    trackTrailingEqual?.isActive = fillsAvailableWidth
    trackTrailingLessThan?.isActive = !fillsAvailableWidth
    trackWidthConstraint?.isActive = !fillsAvailableWidth
  }

  public override var intrinsicContentSize: NSSize {
    NSSize(width: preferredTrackWidth, height: theme.controlHeight)
  }

  private var preferredTrackWidth: CGFloat {
    theme.spacingXS + CGFloat(max(items.count, 1)) * maxSegmentWidth
  }

  public override var isEnabled: Bool {
    didSet { refreshSegmentAppearance() }
  }

  fileprivate func noteSegmentInteractionChanged() {
    refreshSegmentAppearance()
  }

  private func rebuildSegments() {
    segmentButtons.forEach { $0.removeFromSuperview() }
    segmentButtons = items.map { item in
      let button = SegmentButton(item: item, theme: theme)
      button.onActivate = { [weak self] tag in
        self?.select(tag: tag)
      }
      button.onInteractionChange = { [weak self] in
        self?.noteSegmentInteractionChanged()
      }
      button.translatesAutoresizingMaskIntoConstraints = false
      trackView.addSubview(button)
      return button
    }

    refreshTrackWidth()
    guard let first = segmentButtons.first else { return }

    for (index, button) in segmentButtons.enumerated() {
      var constraints = [
        button.topAnchor.constraint(equalTo: trackView.topAnchor, constant: theme.spacingXS / 2),
        button.bottomAnchor.constraint(
          equalTo: trackView.bottomAnchor,
          constant: -theme.spacingXS / 2
        ),
      ]
      if !fillsAvailableWidth {
        constraints.append(
          button.widthAnchor.constraint(lessThanOrEqualToConstant: maxSegmentWidth)
        )
      }
      if index == 0 {
        constraints.append(
          button.leadingAnchor.constraint(
            equalTo: trackView.leadingAnchor,
            constant: theme.spacingXS / 2
          )
        )
      } else {
        constraints.append(
          button.leadingAnchor.constraint(equalTo: segmentButtons[index - 1].trailingAnchor)
        )
        constraints.append(button.widthAnchor.constraint(equalTo: first.widthAnchor))
      }
      if index == segmentButtons.count - 1 {
        constraints.append(
          button.trailingAnchor.constraint(
            equalTo: trackView.trailingAnchor,
            constant: -theme.spacingXS / 2
          )
        )
      }
      NSLayoutConstraint.activate(constraints)
    }

    refreshTrackWidth()
    refreshSegmentAppearance()
  }

  private func select(tag: Int) {
    guard isEnabled else { return }
    selectedTag = tag
    onSelectionChange?(tag)
    sendAction(action, to: target)
  }

  /// The clickable view of one segment, for drivers that deliver real mouse
  /// events to a named control.
  public func segmentView(withTag tag: Int) -> NSView? {
    segmentButtons.first { $0.item.tag == tag }
  }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyTheme()
  }

  private func applyTheme() {
    heightConstraint?.constant = theme.controlHeight
    withEffectiveAppearance {
      // Recessed well on the chrome plate — no border, the fill does the work.
      trackView.layer?.backgroundColor = theme.colors.controlTrack.cgColor
      trackView.layer?.cornerRadius = theme.cornerRadiusSmall
      trackView.layer?.borderWidth = 0
    }
    segmentButtons.forEach { $0.theme = theme }
    refreshTrackWidth()
    refreshSegmentAppearance()
  }

  private func refreshTrackWidth() {
    trackWidthConstraint?.constant = preferredTrackWidth
    invalidateIntrinsicContentSize()
  }

  private func refreshSegmentAppearance() {
    for button in segmentButtons {
      let selected = button.item.tag == selectedTag
      let state: MosaicControlState
      if !isEnabled {
        state = .disabled
      } else if selected {
        state = .selected
      } else if button.isPressed {
        state = .pressed
      } else if button.isHovered {
        state = .hover
      } else {
        state = .normal
      }
      button.apply(state: state)
    }
  }
}

@MainActor
private final class SegmentButton: NSView {
  let item: MosaicSegmentItem
  var theme: MosaicTheme {
    didSet { needsDisplay = true }
  }

  var onActivate: ((Int) -> Void)?
  var onInteractionChange: (() -> Void)?

  private(set) var isHovered = false
  private(set) var isPressed = false

  private let titleLabel = NSTextField(labelWithString: "")
  private let iconView = NSImageView(frame: .zero)
  private let stack: NSStackView

  init(item: MosaicSegmentItem, theme: MosaicTheme) {
    self.item = item
    self.theme = theme
    self.stack = NSStackView()
    super.init(frame: .zero)
    wantsLayer = true
    layer?.masksToBounds = true

    titleLabel.stringValue = item.title
    titleLabel.alignment = .center
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.isSelectable = false

    iconView.imageScaling = .scaleProportionallyDown
    if let systemImage = item.systemImage {
      iconView.image = NSImage(
        systemSymbolName: systemImage,
        accessibilityDescription: item.title
      )
      iconView.symbolConfiguration = .init(pointSize: 11, weight: .semibold)
    } else {
      iconView.isHidden = true
    }

    stack.orientation = .horizontal
    stack.alignment = .centerY
    stack.spacing = theme.spacingXS
    stack.translatesAutoresizingMaskIntoConstraints = false
    if !iconView.isHidden {
      stack.addArrangedSubview(iconView)
    }
    stack.addArrangedSubview(titleLabel)
    addSubview(stack)

    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    setAccessibilityLabel(item.title)

    NSLayoutConstraint.activate([
      stack.centerXAnchor.constraint(equalTo: centerXAnchor),
      stack.centerYAnchor.constraint(equalTo: centerYAnchor),
      stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: theme.spacingS),
      stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -theme.spacingS),
    ])

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeInKeyWindow, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(state: MosaicControlState) {
    // Rounded pill sits inside the track; selected is a solid accent, hover and
    // pressed are washes of the same accent so the three read as one gesture.
    let fill: NSColor
    let content: NSColor
    let font: NSFont

    switch state {
    case .selected:
      fill = theme.colors.selectedFill
      content = MosaicPalette.color(MosaicPalette.slate50)
      font = theme.fontMedium
    case .hover:
      fill = theme.colors.hoverFill
      content = theme.colors.text
      font = theme.fontRegular
    case .pressed:
      fill = theme.colors.pressedFill
      content = theme.colors.text
      font = theme.fontRegular
    case .disabled:
      fill = .clear
      content = theme.colors.tertiaryText
      font = theme.fontRegular
    case .normal, .loading, .error:
      fill = .clear
      content = theme.colors.grayText
      font = theme.fontRegular
    }

    withEffectiveAppearance {
      layer?.cornerRadius = max(0, theme.cornerRadiusSmall - 1)
      layer?.borderWidth = 0
      layer?.backgroundColor = fill.cgColor
    }
    titleLabel.font = font
    titleLabel.textColor = content
    iconView.contentTintColor = content
  }

  override func mouseEntered(with event: NSEvent) {
    isHovered = true
    onInteractionChange?()
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    isPressed = false
    onInteractionChange?()
  }

  override func mouseDown(with event: NSEvent) {
    isPressed = true
    onInteractionChange?()
  }

  override func mouseUp(with event: NSEvent) {
    let wasPressed = isPressed
    isPressed = false
    onInteractionChange?()
    let location = convert(event.locationInWindow, from: nil)
    if wasPressed, bounds.contains(location) {
      onActivate?(item.tag)
    }
  }
}

extension MosaicSegmentedControl {
  public var trackWidthForTesting: CGFloat { trackView.bounds.width }
  public var segmentWidthsForTesting: [CGFloat] { segmentButtons.map(\.bounds.width) }
}
