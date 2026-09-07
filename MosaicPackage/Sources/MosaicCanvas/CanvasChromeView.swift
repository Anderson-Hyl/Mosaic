import AppKit
import MosaicComponents
import MosaicCore

/// The canvas control card, collapsed by default into a small pill.
///
/// The plate itself grows from the pill: zoom is the glanceable reading while
/// collapsed, and the expanded card is the same commands in visible form
/// (− / % / + / Fit, background style, a quiet meta row). Tile creation and
/// deletion stay on the canvas.
@MainActor
public final class CanvasChromeView: NSView {
  public var onBackgroundStyleChange: ((CanvasBackgroundStyle) -> Void)?
  public var onZoomIn: (() -> Void)?
  public var onZoomOut: (() -> Void)?
  public var onResetZoom: (() -> Void)?
  public var onFitAll: (() -> Void)?
  public var onPreferredSizeChange: (() -> Void)?
  private var isPopoverContent = false

  private let collapsedIcon = NSImageView(frame: .zero)
  private let collapsedZoom = NSTextField(labelWithString: "100%")
  private let titleLabel = NSTextField(labelWithString: "Canvas")
  private let tileCountLabel = NSTextField(labelWithString: "")
  private let collapseButton = MosaicGlyphButton(
    systemImage: "chevron.up",
    accessibilityLabel: "Collapse Canvas Controls"
  )
  private let zoomControl = CanvasZoomControl(frame: .zero)
  private let segmentedControl = MosaicSegmentedControl(frame: .zero)
  private let metaLabel = NSTextField(labelWithString: "")
  private let shortcutsButton = ChromeDisclosureButton(title: "Shortcuts")
  private let shortcutsGrid = NSGridView(views: [])
  private let titleRow = NSStackView()
  private let metaRow = NSStackView()
  private let expandedStack = NSStackView()

  private var theme: MosaicTheme = .standard
  private var isHovered = false
  private var isPressed = false
  private var nodeCount = 0
  private var selectionCount = 0
  private var zoomPercent = 100
  private var isShortcutsOpen = false
  private var expansionWork: DispatchWorkItem?
  private var expandedConstraints: [NSLayoutConstraint] = []
  private var collapsedConstraints: [NSLayoutConstraint] = []

  private let contentWidth: CGFloat = 248
  private let collapsedHeight: CGFloat = MosaicTheme.standard.controlHeight
  private let expansionDuration: TimeInterval = 0.12

  public private(set) var isExpanded = false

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
    setAccessibilityElement(true)

    collapsedIcon.image = NSImage(
      systemSymbolName: "slider.horizontal.3",
      accessibilityDescription: "Canvas Controls"
    )
    collapsedIcon.symbolConfiguration = .init(pointSize: 11, weight: .semibold)
    collapsedIcon.setAccessibilityElement(false)
    collapsedIcon.translatesAutoresizingMaskIntoConstraints = false
    addSubview(collapsedIcon)

    collapsedZoom.isEditable = false
    collapsedZoom.isBordered = false
    collapsedZoom.backgroundColor = .clear
    collapsedZoom.setAccessibilityElement(false)
    collapsedZoom.translatesAutoresizingMaskIntoConstraints = false
    addSubview(collapsedZoom)

    titleLabel.isEditable = false
    titleLabel.isBordered = false
    titleLabel.backgroundColor = .clear

    tileCountLabel.isEditable = false
    tileCountLabel.isBordered = false
    tileCountLabel.backgroundColor = .clear

    collapseButton.onActivate = { [weak self] in self?.setExpanded(false) }

    titleRow.orientation = .horizontal
    titleRow.alignment = .centerY
    titleRow.translatesAutoresizingMaskIntoConstraints = false
    titleRow.addArrangedSubview(titleLabel)
    titleRow.addArrangedSubview(tileCountLabel)
    titleRow.addArrangedSubview(NSView())
    titleRow.addArrangedSubview(collapseButton)
    titleLabel.setContentHuggingPriority(.required, for: .horizontal)
    tileCountLabel.setContentHuggingPriority(.required, for: .horizontal)
    collapseButton.setContentHuggingPriority(.required, for: .horizontal)

    zoomControl.onZoomOut = { [weak self] in self?.onZoomOut?() }
    zoomControl.onReset = { [weak self] in self?.onResetZoom?() }
    zoomControl.onZoomIn = { [weak self] in self?.onZoomIn?() }
    zoomControl.onFit = { [weak self] in self?.onFitAll?() }
    zoomControl.translatesAutoresizingMaskIntoConstraints = false
    zoomControl.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true

    segmentedControl.items = CanvasBackgroundStyle.allCases.enumerated().map { index, style in
      MosaicSegmentItem(title: style.title, systemImage: style.systemImage, tag: index)
    }
    segmentedControl.onSelectionChange = { [weak self] tag in
      guard let style = CanvasBackgroundStyle.allCases[safe: tag] else { return }
      self?.onBackgroundStyleChange?(style)
    }
    segmentedControl.translatesAutoresizingMaskIntoConstraints = false
    segmentedControl.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true

    metaLabel.isEditable = false
    metaLabel.isBordered = false
    metaLabel.backgroundColor = .clear

    shortcutsButton.onToggle = { [weak self] in
      guard let self else { return }
      self.isShortcutsOpen.toggle()
      self.applyShortcutsVisibility()
    }

    metaRow.orientation = .horizontal
    metaRow.alignment = .centerY
    metaRow.translatesAutoresizingMaskIntoConstraints = false
    metaRow.addArrangedSubview(metaLabel)
    metaRow.addArrangedSubview(NSView())
    metaRow.addArrangedSubview(shortcutsButton)
    metaLabel.setContentHuggingPriority(.required, for: .horizontal)
    shortcutsButton.setContentHuggingPriority(.required, for: .horizontal)

    buildShortcutsGrid()

    expandedStack.orientation = .vertical
    expandedStack.alignment = .leading
    expandedStack.translatesAutoresizingMaskIntoConstraints = false
    expandedStack.addArrangedSubview(titleRow)
    expandedStack.addArrangedSubview(zoomControl)
    expandedStack.addArrangedSubview(segmentedControl)
    expandedStack.addArrangedSubview(metaRow)
    expandedStack.addArrangedSubview(shortcutsGrid)
    addSubview(expandedStack)

    titleRow.widthAnchor.constraint(equalTo: expandedStack.widthAnchor).isActive = true
    metaRow.widthAnchor.constraint(equalTo: expandedStack.widthAnchor).isActive = true
    shortcutsGrid.widthAnchor.constraint(equalTo: expandedStack.widthAnchor).isActive = true

    NSLayoutConstraint.activate([
      collapsedIcon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
      collapsedIcon.centerYAnchor.constraint(equalTo: topAnchor, constant: collapsedHeight / 2),
      collapsedZoom.leadingAnchor.constraint(equalTo: collapsedIcon.trailingAnchor, constant: 6),
      collapsedZoom.centerYAnchor.constraint(equalTo: collapsedIcon.centerYAnchor),
    ])
    collapsedConstraints = [
      collapsedZoom.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
      heightAnchor.constraint(equalToConstant: collapsedHeight),
    ]
    expandedConstraints = [
      expandedStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
      expandedStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
      expandedStack.topAnchor.constraint(equalTo: topAnchor, constant: 12),
      expandedStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
      expandedStack.widthAnchor.constraint(equalToConstant: contentWidth),
    ]

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )

    applyExpansion(animated: false)
    apply(theme: theme)
    refreshMeta()
  }

  public func setExpanded(_ expanded: Bool, animated: Bool = true) {
    guard !isPopoverContent || expanded else { return }
    guard expanded != isExpanded else { return }
    isExpanded = expanded
    applyExpansion(animated: animated)
  }

  /// Reuse the controls, but let NSPopover own the surface and dismissal.
  public func usePopoverPresentation() {
    isPopoverContent = true
    collapseButton.isHidden = true
    setExpanded(true, animated: false)
    refreshPlate()
  }

  public func apply(theme: MosaicTheme) {
    self.theme = theme
    titleLabel.font = theme.fontHeadline
    titleLabel.textColor = theme.colors.text
    tileCountLabel.font = theme.fontMonoCaption
    collapseButton.apply(theme: theme)
    collapseButton.apply(tint: theme.colors.grayText)
    zoomControl.apply(theme: theme)
    segmentedControl.theme = theme
    metaLabel.font = theme.fontMonoCaption
    shortcutsButton.apply(theme: theme)
    expandedStack.spacing = theme.spacingS
    titleRow.spacing = theme.spacingS
    metaRow.spacing = theme.spacingS
    applyShortcutRowTheme()
    refreshPlate()
    refreshCollapsedInk()
    refreshMeta()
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
    self.nodeCount = nodeCount
    self.selectionCount = selectionCount
    zoomPercent = Int((zoom * 100).rounded())
    collapsedZoom.stringValue = "\(zoomPercent)%"
    zoomControl.zoomPercent = zoomPercent
    zoomControl.isFitEnabled = nodeCount > 0
    refreshMeta()
  }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshPlate()
    refreshCollapsedInk()
  }

  public override var intrinsicContentSize: NSSize {
    if isExpanded {
      return NSSize(
        width: contentWidth + 24,
        height: expandedStack.fittingSize.height + 24
      )
    }
    let zoomWidth = collapsedZoom.intrinsicContentSize.width
    return NSSize(width: 10 + 11 + 6 + zoomWidth + 10, height: collapsedHeight)
  }

  public override func mouseEntered(with event: NSEvent) {
    isHovered = true
    refreshCollapsedInk()
  }

  public override func mouseExited(with event: NSEvent) {
    isHovered = false
    isPressed = false
    refreshCollapsedInk()
  }

  public override func mouseDown(with event: NSEvent) {
    guard !isExpanded else { return }
    isPressed = true
    refreshCollapsedInk()
  }

  public override func mouseUp(with event: NSEvent) {
    let wasPressed = isPressed
    isPressed = false
    refreshCollapsedInk()
    guard !isExpanded, wasPressed else { return }
    let local = convert(event.locationInWindow, from: nil)
    if bounds.contains(local) {
      setExpanded(true)
    }
  }

  public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  public override func hitTest(_ point: NSPoint) -> NSView? {
    guard !isHidden, frame.contains(point) else { return nil }
    if isExpanded {
      return super.hitTest(point) ?? self
    }
    return self
  }

  private func applyExpansion(animated: Bool) {
    expansionWork?.cancel()
    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    let shouldAnimate = animated && !reduceMotion && window != nil
    collapsedIcon.isHidden = false
    collapsedZoom.isHidden = false
    expandedStack.isHidden = false
    NSLayoutConstraint.deactivate(isExpanded ? collapsedConstraints : expandedConstraints)
    NSLayoutConstraint.activate(isExpanded ? expandedConstraints : collapsedConstraints)
    invalidateIntrinsicContentSize()

    let applyAlphas = {
      self.collapsedIcon.alphaValue = self.isExpanded ? 0 : 1
      self.collapsedZoom.alphaValue = self.isExpanded ? 0 : 1
      self.expandedStack.alphaValue = self.isExpanded ? 1 : 0
      self.layoutSubtreeIfNeeded()
      self.superview?.layoutSubtreeIfNeeded()
    }

    if shouldAnimate {
      NSAnimationContext.runAnimationGroup { context in
        context.duration = expansionDuration
        context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        context.allowsImplicitAnimation = true
        applyAlphas()
      }
      let work = DispatchWorkItem { [weak self] in
        self?.finishExpansion()
      }
      expansionWork = work
      DispatchQueue.main.asyncAfter(deadline: .now() + expansionDuration, execute: work)
    } else {
      applyAlphas()
      finishExpansion()
    }

    if isExpanded {
      setAccessibilityRole(.group)
      setAccessibilityLabel("Canvas")
      toolTip = nil
    } else {
      setAccessibilityRole(.button)
      setAccessibilityLabel("Canvas Controls")
      toolTip = "Canvas controls"
    }
    refreshCollapsedInk()
  }

  private func finishExpansion() {
    collapsedIcon.isHidden = isExpanded
    collapsedZoom.isHidden = isExpanded
    expandedStack.isHidden = !isExpanded
    collapsedIcon.alphaValue = 1
    collapsedZoom.alphaValue = 1
    expandedStack.alphaValue = 1
    invalidateIntrinsicContentSize()
  }

  private func refreshPlate() {
    if isPopoverContent {
      layer?.backgroundColor = nil
      layer?.borderWidth = 0
      layer?.cornerRadius = 0
      layer?.shadowOpacity = 0
      return
    }
    withEffectiveAppearance {
      theme.paintFloatingChrome(
        on: layer,
        plate: theme.colors.panelBackground,
        cornerRadius: theme.cornerRadiusLarge,
        shadow: theme.shadowSmall
      )
    }
  }

  private func refreshCollapsedInk() {
    let engaged = !isExpanded && (isHovered || isPressed)
    collapsedIcon.contentTintColor = engaged ? theme.colors.text : theme.colors.grayText
    collapsedZoom.font = theme.fontMonoCaptionMedium
    collapsedZoom.textColor = engaged ? theme.colors.text : theme.colors.grayText
  }

  private func refreshMeta() {
    if nodeCount == 0 {
      tileCountLabel.isHidden = true
      tileCountLabel.stringValue = ""
      metaLabel.stringValue = "0 tiles"
      metaLabel.textColor = theme.colors.tertiaryText
    } else {
      tileCountLabel.isHidden = false
      tileCountLabel.stringValue = nodeCount == 1 ? "1 tile" : "\(nodeCount) tiles"
      tileCountLabel.textColor = theme.colors.grayText
      metaLabel.stringValue =
        selectionCount == 1 ? "1 selected" : "\(selectionCount) selected"
      metaLabel.textColor =
        selectionCount == 0 ? theme.colors.tertiaryText : theme.colors.grayText
    }
  }

  private func buildShortcutsGrid() {
    shortcutsGrid.xPlacement = .leading
    shortcutsGrid.yPlacement = .center
    shortcutsGrid.rowSpacing = 3
    shortcutsGrid.columnSpacing = 10
    shortcutsGrid.translatesAutoresizingMaskIntoConstraints = false
    for hint in Self.shortcutHints {
      let keys = NSTextField(labelWithString: hint.keys)
      keys.isEditable = false
      keys.isBordered = false
      keys.backgroundColor = .clear
      let meaning = NSTextField(labelWithString: hint.meaning)
      meaning.isEditable = false
      meaning.isBordered = false
      meaning.backgroundColor = .clear
      shortcutsGrid.addRow(with: [keys, meaning])
    }
    applyShortcutsVisibility()
  }

  private func applyShortcutsVisibility() {
    shortcutsButton.isOpen = isShortcutsOpen
    shortcutsGrid.isHidden = !isShortcutsOpen
    invalidateIntrinsicContentSize()
    onPreferredSizeChange?()
  }

  private func applyShortcutRowTheme() {
    for row in 0..<shortcutsGrid.numberOfRows {
      (shortcutsGrid.cell(atColumnIndex: 0, rowIndex: row).contentView as? NSTextField).map {
        $0.font = theme.fontMono
        $0.textColor = theme.colors.grayText
      }
      (shortcutsGrid.cell(atColumnIndex: 1, rowIndex: row).contentView as? NSTextField).map {
        $0.font = theme.fontCaption
        $0.textColor = theme.colors.grayText
      }
    }
  }

  static let shortcutHints: [(keys: String, meaning: String)] = [
    ("scroll", "pan"),
    ("⌥/⌘ scroll", "zoom"),
    ("space-drag", "pan"),
    ("⌘-drag", "new workspace"),
    ("⌘W", "close tile"),
  ]
}

extension CanvasChromeView {
  var tileCountTextForTesting: String { tileCountLabel.stringValue }
  var metaTextForTesting: String { metaLabel.stringValue }
  var zoomPercentTextForTesting: String { zoomControl.zoomPercentText }
  var isFitEnabledForTesting: Bool { zoomControl.isFitEnabled }
  var isShortcutsOpenForTesting: Bool { isShortcutsOpen }
  var shortcutHintsForTesting: [(String, String)] { Self.shortcutHints }
  var plateLayerForTesting: CALayer? { layer }

  func clickZoomOutForTesting() { zoomControl.onZoomOut?() }
  func clickZoomResetForTesting() { zoomControl.onReset?() }
  func clickZoomInForTesting() { zoomControl.onZoomIn?() }
  func clickFitForTesting() { zoomControl.activateFitForTesting() }
  func toggleShortcutsForTesting() { shortcutsButton.onToggle?() }
}

@MainActor
private final class CanvasZoomControl: NSView {
  var onZoomOut: (() -> Void)?
  var onReset: (() -> Void)?
  var onZoomIn: (() -> Void)?
  var onFit: (() -> Void)?

  var zoomPercent: Int = 100 {
    didSet { percentButton.title = "\(zoomPercent)%" }
  }

  var isFitEnabled: Bool = true {
    didSet { fitButton.isEnabled = isFitEnabled }
  }

  var zoomPercentText: String { percentButton.title }

  private let track = NSView(frame: .zero)
  private let minusButton = ZoomTrackButton(title: "−", accessibilityLabel: "Zoom Out")
  private let percentButton = ZoomTrackButton(title: "100%", accessibilityLabel: "Reset Zoom to 100%")
  private let plusButton = ZoomTrackButton(title: "+", accessibilityLabel: "Zoom In")
  private let divider = NSView(frame: .zero)
  private let fitButton = ZoomTrackButton(title: "Fit", accessibilityLabel: "Fit All Tiles")
  private var theme = MosaicTheme.standard

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    track.wantsLayer = true
    track.translatesAutoresizingMaskIntoConstraints = false
    addSubview(track)

    divider.wantsLayer = true
    divider.translatesAutoresizingMaskIntoConstraints = false

    minusButton.onActivate = { [weak self] in self?.onZoomOut?() }
    percentButton.onActivate = { [weak self] in self?.onReset?() }
    plusButton.onActivate = { [weak self] in self?.onZoomIn?() }
    fitButton.onActivate = { [weak self] in
      guard let self, self.isFitEnabled else { return }
      self.onFit?()
    }

    for button in [minusButton, percentButton, plusButton, fitButton] {
      button.translatesAutoresizingMaskIntoConstraints = false
      track.addSubview(button)
    }
    track.addSubview(divider)

    NSLayoutConstraint.activate([
      track.leadingAnchor.constraint(equalTo: leadingAnchor),
      track.trailingAnchor.constraint(equalTo: trailingAnchor),
      track.topAnchor.constraint(equalTo: topAnchor),
      track.bottomAnchor.constraint(equalTo: bottomAnchor),
      heightAnchor.constraint(equalToConstant: theme.controlHeight),

      minusButton.leadingAnchor.constraint(equalTo: track.leadingAnchor, constant: 3),
      minusButton.centerYAnchor.constraint(equalTo: track.centerYAnchor),
      minusButton.widthAnchor.constraint(equalToConstant: 30),
      minusButton.topAnchor.constraint(equalTo: track.topAnchor, constant: 3),
      minusButton.bottomAnchor.constraint(equalTo: track.bottomAnchor, constant: -3),

      percentButton.leadingAnchor.constraint(equalTo: minusButton.trailingAnchor),
      percentButton.trailingAnchor.constraint(equalTo: plusButton.leadingAnchor),
      percentButton.topAnchor.constraint(equalTo: minusButton.topAnchor),
      percentButton.bottomAnchor.constraint(equalTo: minusButton.bottomAnchor),

      plusButton.trailingAnchor.constraint(equalTo: divider.leadingAnchor, constant: -3),
      plusButton.centerYAnchor.constraint(equalTo: track.centerYAnchor),
      plusButton.widthAnchor.constraint(equalToConstant: 30),
      plusButton.topAnchor.constraint(equalTo: minusButton.topAnchor),
      plusButton.bottomAnchor.constraint(equalTo: minusButton.bottomAnchor),

      divider.trailingAnchor.constraint(equalTo: fitButton.leadingAnchor, constant: -3),
      divider.centerYAnchor.constraint(equalTo: track.centerYAnchor),
      divider.widthAnchor.constraint(equalToConstant: 1),
      divider.heightAnchor.constraint(equalToConstant: 16),

      fitButton.trailingAnchor.constraint(equalTo: track.trailingAnchor, constant: -3),
      fitButton.topAnchor.constraint(equalTo: minusButton.topAnchor),
      fitButton.bottomAnchor.constraint(equalTo: minusButton.bottomAnchor),
      fitButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 40),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(theme: MosaicTheme) {
    self.theme = theme
    withEffectiveAppearance {
      track.layer?.backgroundColor = theme.colors.controlTrack.cgColor
      track.layer?.cornerRadius = theme.cornerRadiusSmall
      divider.layer?.backgroundColor = theme.colors.border.cgColor
    }
    minusButton.apply(theme: theme, emphasis: .symbol)
    percentButton.apply(theme: theme, emphasis: .percent)
    plusButton.apply(theme: theme, emphasis: .symbol)
    fitButton.apply(theme: theme, emphasis: .fit)
  }

  func activateFitForTesting() {
    guard isFitEnabled else { return }
    onFit?()
  }

  override var intrinsicContentSize: NSSize {
    NSSize(width: NSView.noIntrinsicMetric, height: theme.controlHeight)
  }
}

@MainActor
private final class ZoomTrackButton: NSView {
  enum Emphasis {
    case symbol
    case percent
    case fit
  }

  var onActivate: (() -> Void)?
  var title: String {
    didSet { titleLabel.stringValue = title }
  }

  var isEnabled: Bool = true {
    didSet { refresh() }
  }

  private let titleLabel = NSTextField(labelWithString: "")
  private var theme = MosaicTheme.standard
  private var emphasis: Emphasis = .symbol
  private var isHovered = false
  private var isPressed = false

  init(title: String, accessibilityLabel: String) {
    self.title = title
    super.init(frame: .zero)
    wantsLayer = true
    titleLabel.stringValue = title
    titleLabel.alignment = .center
    titleLabel.isSelectable = false
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)
    NSLayoutConstraint.activate([
      titleLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
      titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
      titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 8),
      titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8),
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
    setAccessibilityLabel(accessibilityLabel)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(theme: MosaicTheme, emphasis: Emphasis) {
    self.theme = theme
    self.emphasis = emphasis
    refresh()
  }

  private func refresh() {
    let font: NSFont
    switch emphasis {
    case .symbol:
      font = theme.fontHeadline
    case .percent:
      font = .monospacedDigitSystemFont(ofSize: theme.fontSizeBody, weight: .semibold)
    case .fit:
      font = theme.fontMedium
    }
    titleLabel.font = font

    let fill: NSColor
    let ink: NSColor
    if !isEnabled {
      fill = .clear
      ink = theme.colors.text.withAlphaComponent(theme.alphaStroke)
    } else if isPressed {
      fill = theme.colors.pressedFill
      ink = theme.colors.text
    } else if isHovered {
      fill = theme.colors.hoverFill
      ink = theme.colors.text
    } else if emphasis == .percent {
      fill = .clear
      ink = theme.colors.text
    } else {
      fill = .clear
      ink = theme.colors.grayText
    }

    withEffectiveAppearance {
      layer?.cornerRadius = theme.cornerRadiusNested
      layer?.backgroundColor = fill.cgColor
    }
    titleLabel.textColor = ink
  }

  override func mouseEntered(with event: NSEvent) {
    isHovered = true
    refresh()
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    isPressed = false
    refresh()
  }

  override func mouseDown(with event: NSEvent) {
    guard isEnabled else { return }
    isPressed = true
    refresh()
  }

  override func mouseUp(with event: NSEvent) {
    let wasPressed = isPressed
    isPressed = false
    refresh()
    guard isEnabled, wasPressed else { return }
    let local = convert(event.locationInWindow, from: nil)
    if bounds.contains(local) {
      onActivate?()
    }
  }
}

@MainActor
private final class ChromeDisclosureButton: NSView {
  var onToggle: (() -> Void)?
  var isOpen = false {
    didSet { refresh() }
  }

  private let titleLabel = NSTextField(labelWithString: "")
  private let title: String
  private var theme = MosaicTheme.standard
  private var isHovered = false

  init(title: String) {
    self.title = title
    super.init(frame: .zero)
    titleLabel.isEditable = false
    titleLabel.isBordered = false
    titleLabel.backgroundColor = .clear
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)
    NSLayoutConstraint.activate([
      titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
      titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
      titleLabel.topAnchor.constraint(equalTo: topAnchor),
      titleLabel.bottomAnchor.constraint(equalTo: bottomAnchor),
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
    setAccessibilityLabel(title)
    refresh()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(theme: MosaicTheme) {
    self.theme = theme
    titleLabel.font = theme.fontCaption
    refresh()
  }

  private func refresh() {
    titleLabel.stringValue = isOpen ? "\(title) ⌄" : "\(title) ›"
    titleLabel.textColor = isHovered ? theme.colors.text : theme.colors.grayText
  }

  override var intrinsicContentSize: NSSize { titleLabel.intrinsicContentSize }

  override func mouseEntered(with event: NSEvent) {
    isHovered = true
    refresh()
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    refresh()
  }

  override func mouseDown(with event: NSEvent) {}

  override func mouseUp(with event: NSEvent) {
    let local = convert(event.locationInWindow, from: nil)
    if bounds.contains(local) {
      onToggle?()
    }
  }
}

private extension Array {
  subscript(safe index: Int) -> Element? {
    indices.contains(index) ? self[index] : nil
  }
}
