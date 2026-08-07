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

  private var segmentButtons: [SegmentButton] = []
  private let trackView = NSView(frame: .zero)
  private var heightConstraint: NSLayoutConstraint?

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

    NSLayoutConstraint.activate([
      trackView.leadingAnchor.constraint(equalTo: leadingAnchor),
      trackView.trailingAnchor.constraint(equalTo: trailingAnchor),
      trackView.topAnchor.constraint(equalTo: topAnchor),
      trackView.bottomAnchor.constraint(equalTo: bottomAnchor),
      height,
    ])
    applyTheme()
  }

  public override var intrinsicContentSize: NSSize {
    NSSize(width: NSView.noIntrinsicMetric, height: theme.controlHeight)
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

    guard let first = segmentButtons.first else { return }

    for (index, button) in segmentButtons.enumerated() {
      var constraints = [
        button.topAnchor.constraint(equalTo: trackView.topAnchor, constant: theme.spacingXS / 2),
        button.bottomAnchor.constraint(
          equalTo: trackView.bottomAnchor,
          constant: -theme.spacingXS / 2
        ),
      ]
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

    refreshSegmentAppearance()
  }

  private func select(tag: Int) {
    guard isEnabled else { return }
    selectedTag = tag
    onSelectionChange?(tag)
    sendAction(action, to: target)
  }

  private func applyTheme() {
    heightConstraint?.constant = theme.controlHeight
    trackView.layer?.backgroundColor = theme.colors.background.withAlphaComponent(0.92).cgColor
    trackView.layer?.cornerRadius = theme.cornerRadiusSmall
    trackView.layer?.borderWidth = 1
    trackView.layer?.borderColor = theme.colors.subtleBorder.cgColor
    segmentButtons.forEach { $0.theme = theme }
    refreshSegmentAppearance()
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
    layer?.cornerRadius = max(0, theme.cornerRadiusSmall - 1)

    switch state {
    case .selected:
      layer?.backgroundColor = theme.colors.selectedFill.cgColor
      layer?.borderWidth = 1
      layer?.borderColor = theme.colors.accentMuted.cgColor
      titleLabel.font = theme.fontMedium
      titleLabel.textColor = theme.colors.text
      iconView.contentTintColor = theme.colors.accent
    case .hover:
      layer?.backgroundColor = theme.colors.hoverFill.cgColor
      layer?.borderWidth = 0
      layer?.borderColor = nil
      titleLabel.font = theme.fontRegular
      titleLabel.textColor = theme.colors.text
      iconView.contentTintColor = theme.colors.text
    case .pressed:
      layer?.backgroundColor = theme.colors.hoverFill.withAlphaComponent(0.85).cgColor
      layer?.borderWidth = 0
      layer?.borderColor = nil
      titleLabel.font = theme.fontRegular
      titleLabel.textColor = theme.colors.text
      iconView.contentTintColor = theme.colors.text
    case .disabled:
      layer?.backgroundColor = NSColor.clear.cgColor
      layer?.borderWidth = 0
      layer?.borderColor = nil
      titleLabel.font = theme.fontRegular
      titleLabel.textColor = theme.colors.grayText.withAlphaComponent(0.7)
      iconView.contentTintColor = theme.colors.grayText.withAlphaComponent(0.7)
    case .normal, .loading, .error:
      layer?.backgroundColor = NSColor.clear.cgColor
      layer?.borderWidth = 0
      layer?.borderColor = nil
      titleLabel.font = theme.fontRegular
      titleLabel.textColor = theme.colors.grayText
      iconView.contentTintColor = theme.colors.grayText
    }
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
