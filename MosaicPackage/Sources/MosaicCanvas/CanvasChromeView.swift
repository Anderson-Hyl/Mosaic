import AppKit
import MosaicComponents
import MosaicCore

/// The canvas control card, collapsed by default into a small pill.
///
/// The full card earns its screen space only while the user is actually
/// changing something; the rest of the time the canvas belongs to the tiles.
/// The pill still shows the zoom, which is the one reading worth a glance.
@MainActor
public final class CanvasChromeView: NSView {
  public var onBackgroundStyleChange: ((CanvasBackgroundStyle) -> Void)?
  public var onCreateNote: (() -> Void)?
  public var onDeleteSelection: (() -> Void)?

  private let pill = ChromePillView(frame: .zero)
  private let panel = MosaicPanel(frame: .zero)
  private let titleLabel = NSTextField(labelWithString: "Canvas")
  private let collapseButton = TileTitleBarButton(
    systemImage: "chevron.up",
    accessibilityLabel: "Collapse Canvas Controls"
  )
  private let statusLabel = NSTextField(labelWithString: "")
  private let hintLabel = NSTextField(wrappingLabelWithString: "")
  private let segmentedControl = MosaicSegmentedControl(frame: .zero)
  private let actionsStack = NSStackView()
  private let newNoteButton = MosaicButton(
    title: "New note",
    systemImage: "plus",
    style: .secondary
  )
  private let deleteButton = MosaicButton(
    title: "Delete",
    systemImage: "trash",
    style: .destructive
  )
  private let stack = NSStackView()
  private var theme: MosaicTheme = .standard

  public private(set) var isExpanded = false
  private var expandedConstraints: [NSLayoutConstraint] = []
  private var collapsedConstraints: [NSLayoutConstraint] = []

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    commonInit()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private func commonInit() {
    pill.translatesAutoresizingMaskIntoConstraints = false
    pill.onActivate = { [weak self] in self?.setExpanded(true) }
    addSubview(pill)

    panel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(panel)

    titleLabel.isEditable = false
    titleLabel.isBordered = false
    titleLabel.backgroundColor = .clear

    collapseButton.translatesAutoresizingMaskIntoConstraints = false
    collapseButton.onActivate = { [weak self] in self?.setExpanded(false) }

    statusLabel.isEditable = false
    statusLabel.isBordered = false
    statusLabel.backgroundColor = .clear

    hintLabel.maximumNumberOfLines = 3
    hintLabel.stringValue =
      "Scroll pan · ⌥/⌘ scroll zoom · pinch zoom · drag nodes · space-drag pan · ⌘-drag new workspace"

    segmentedControl.items = CanvasBackgroundStyle.allCases.enumerated().map { index, style in
      MosaicSegmentItem(title: style.title, systemImage: style.systemImage, tag: index)
    }
    segmentedControl.onSelectionChange = { [weak self] tag in
      guard let style = CanvasBackgroundStyle.allCases[safe: tag] else { return }
      self?.onBackgroundStyleChange?(style)
    }
    segmentedControl.translatesAutoresizingMaskIntoConstraints = false
    segmentedControl.widthAnchor.constraint(equalToConstant: 248).isActive = true

    newNoteButton.onActivate = { [weak self] in
      self?.onCreateNote?()
    }

    deleteButton.onActivate = { [weak self] in
      self?.onDeleteSelection?()
    }
    deleteButton.isEnabled = false

    actionsStack.orientation = .horizontal
    actionsStack.alignment = .centerY
    actionsStack.spacing = 8
    actionsStack.distribution = .fillEqually
    actionsStack.addArrangedSubview(newNoteButton)
    actionsStack.addArrangedSubview(deleteButton)
    actionsStack.translatesAutoresizingMaskIntoConstraints = false
    actionsStack.widthAnchor.constraint(equalToConstant: 248).isActive = true

    stack.orientation = .vertical
    stack.alignment = .leading
    stack.translatesAutoresizingMaskIntoConstraints = false
    stack.addArrangedSubview(titleLabel)
    stack.addArrangedSubview(segmentedControl)
    stack.addArrangedSubview(actionsStack)
    stack.addArrangedSubview(statusLabel)
    stack.addArrangedSubview(hintLabel)

    panel.contentView.addSubview(stack)
    panel.contentView.addSubview(collapseButton)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: panel.contentView.leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: panel.contentView.trailingAnchor),
      stack.topAnchor.constraint(equalTo: panel.contentView.topAnchor),
      stack.bottomAnchor.constraint(equalTo: panel.contentView.bottomAnchor),

      collapseButton.trailingAnchor.constraint(equalTo: panel.contentView.trailingAnchor),
      collapseButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      collapseButton.widthAnchor.constraint(equalToConstant: 18),
      collapseButton.heightAnchor.constraint(equalToConstant: 18),
    ])

    // Both children hang off the top-left; whichever is visible defines this
    // view's own size, so the invisible one never blocks canvas clicks.
    expandedConstraints = [
      panel.leadingAnchor.constraint(equalTo: leadingAnchor),
      panel.topAnchor.constraint(equalTo: topAnchor),
      panel.trailingAnchor.constraint(equalTo: trailingAnchor),
      panel.bottomAnchor.constraint(equalTo: bottomAnchor),
    ]
    collapsedConstraints = [
      pill.leadingAnchor.constraint(equalTo: leadingAnchor),
      pill.topAnchor.constraint(equalTo: topAnchor),
      pill.trailingAnchor.constraint(equalTo: trailingAnchor),
      pill.bottomAnchor.constraint(equalTo: bottomAnchor),
    ]

    applyExpansion()
    apply(theme: theme)
  }

  public func setExpanded(_ expanded: Bool) {
    guard expanded != isExpanded else { return }
    isExpanded = expanded
    applyExpansion()
  }

  private func applyExpansion() {
    panel.isHidden = !isExpanded
    pill.isHidden = isExpanded
    NSLayoutConstraint.deactivate(isExpanded ? collapsedConstraints : expandedConstraints)
    NSLayoutConstraint.activate(isExpanded ? expandedConstraints : collapsedConstraints)
  }

  public func apply(theme: MosaicTheme) {
    self.theme = theme
    pill.apply(theme: theme)
    panel.theme = theme
    titleLabel.font = theme.fontHeadline
    titleLabel.textColor = theme.colors.text
    collapseButton.apply(tint: theme.colors.grayText)
    statusLabel.font = theme.fontMonoCaption
    statusLabel.textColor = theme.colors.grayText
    hintLabel.font = theme.fontCaption
    hintLabel.textColor = theme.colors.tertiaryText
    segmentedControl.theme = theme
    newNoteButton.theme = theme
    deleteButton.theme = theme
    actionsStack.spacing = theme.spacingS
    stack.spacing = theme.spacingS
  }

  public func update(
    backgroundStyle: CanvasBackgroundStyle,
    zoom: Double,
    nodeCount: Int,
    selectionCount: Int
  ) {
    if let index = CanvasBackgroundStyle.allCases.firstIndex(of: backgroundStyle) {
      segmentedControl.selectedTag = index
    }
    deleteButton.isEnabled = selectionCount > 0
    let zoomPercent = Int((zoom * 100).rounded())
    statusLabel.stringValue =
      "zoom \(zoomPercent)% · \(nodeCount) tiles · \(selectionCount) selected · \(backgroundStyle.title.lowercased())"
    pill.zoomText = "\(zoomPercent)%"
  }

}

/// The collapsed chrome: a small plate with the controls glyph and the zoom.
/// One click opens the full card.
@MainActor
private final class ChromePillView: NSView {
  var onActivate: (() -> Void)?
  var zoomText: String = "100%" {
    didSet { zoomLabel.stringValue = zoomText }
  }

  private let iconView = NSImageView(frame: .zero)
  private let zoomLabel = NSTextField(labelWithString: "100%")
  private var theme = MosaicTheme.standard
  private var isHovered = false
  private var isPressed = false

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true

    iconView.image = NSImage(
      systemSymbolName: "slider.horizontal.3",
      accessibilityDescription: "Canvas Controls"
    )
    iconView.symbolConfiguration = .init(pointSize: 11, weight: .semibold)
    iconView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(iconView)

    zoomLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    zoomLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(zoomLabel)

    NSLayoutConstraint.activate([
      iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
      iconView.centerYAnchor.constraint(equalTo: centerYAnchor),

      zoomLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
      zoomLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
      zoomLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

      heightAnchor.constraint(equalToConstant: 26),
    ])

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )

    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    setAccessibilityLabel("Canvas Controls")
    toolTip = "Canvas controls"
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(theme: MosaicTheme) {
    self.theme = theme
    refresh()
  }

  private func refresh() {
    withEffectiveAppearance {
      layer?.backgroundColor = theme.colors.panelBackground.cgColor
      layer?.cornerRadius = 13
      layer?.shadowColor = NSColor.black.cgColor
      layer?.shadowOpacity = 0.22
      layer?.shadowRadius = 10
      layer?.shadowOffset = CGSize(width: 0, height: -2)
    }
    iconView.contentTintColor = isHovered || isPressed ? theme.colors.text : theme.colors.grayText
    zoomLabel.textColor = isHovered || isPressed ? theme.colors.text : theme.colors.grayText
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refresh()
  }

  override func mouseEntered(with event: NSEvent) {
    isHovered = true
    refresh()
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    refresh()
  }

  override func mouseDown(with event: NSEvent) {
    // Absorbed: a press on the pill must not fall through to the canvas.
    isPressed = true
    refresh()
  }

  override func mouseUp(with event: NSEvent) {
    let wasPressed = isPressed
    isPressed = false
    refresh()
    guard wasPressed else { return }
    let local = convert(event.locationInWindow, from: nil)
    if bounds.contains(local) {
      onActivate?()
    }
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private extension Array {
  subscript(safe index: Int) -> Element? {
    indices.contains(index) ? self[index] : nil
  }
}
