import AppKit
import MosaicCore

/// Modal sheet: a centred panel over a dimmed backdrop.
///
/// Deliberately not `NSViewController.presentAsSheet` — that slides a sheet from
/// the title bar and takes its chrome from the system. This follows TGUIKit's
/// `Modal`: the app owns the plate, so it carries the palette.
///
/// Subclass and fill `contentView`; the header and footer are provided.
@MainActor
open class MosaicSheetViewController: NSViewController {
  public static let pickAccessibilityIdentifier = "mosaic.sheet.pick"

  public struct Action {
    public var title: String
    public var style: MosaicButtonStyle
    public var isEnabledInitially: Bool
    public var handler: () -> Void

    public init(
      title: String,
      style: MosaicButtonStyle = .secondary,
      isEnabledInitially: Bool = true,
      handler: @escaping () -> Void
    ) {
      self.title = title
      self.style = style
      self.isEnabledInitially = isEnabledInitially
      self.handler = handler
    }
  }

  public var theme: MosaicTheme {
    didSet { applyTheme() }
  }

  /// Fill this in `viewDidLoad`.
  public let contentView = NSView(frame: .zero)
  public private(set) var confirmButton: MosaicButton?
  public private(set) var cancelButton: MosaicButton?
  public private(set) var isMaximized = false
  public var headerUsesAccent = false {
    didSet {
      guard isViewLoaded else { return }
      applyTheme()
    }
  }

  public var headerAccent: MosaicRGBA? {
    didSet {
      guard isViewLoaded else { return }
      applyTheme()
    }
  }

  /// Soundtrack-style header: a 32pt rounded plate. Idle fills with the
  /// header accent and a note; artwork replaces the fill at the same size.
  public var usesMediaHeaderBadge = false {
    didSet {
      guard isViewLoaded else { return }
      applyHeaderBadgePresentation()
    }
  }

  public var showsCloseButton = true {
    didSet {
      guard isViewLoaded else { return }
      refreshHeaderControls()
    }
  }

  private let sheetTitle: String
  private let sheetSubtitle: String?
  private let sheetSymbol: String?
  /// Non-media header symbols default to 15 pt; a sheet whose glyph carries
  /// more meaning than usual can ask for a larger one.
  private let sheetSymbolPointSize: CGFloat
  /// Artwork badge size for `setHeaderArtwork`. nil keeps the default: 32 for a
  /// media badge (album art), otherwise the symbol box. Album art fills its
  /// square; a smaller mark in a plate wants the larger badge.
  private let sheetArtworkSize: CGFloat?
  private let panelWidth: CGFloat
  private let allowsMaximize: Bool

  private let backdrop = NSView(frame: .zero)
  private let panel = NSView(frame: .zero)
  private let titleLabel = NSTextField(labelWithString: "")
  private let subtitleLabel = NSTextField(wrappingLabelWithString: "")
  private let headerBadge = NSView(frame: .zero)
  private let headerTextStack = NSStackView()
  private let iconView = NSImageView(frame: .zero)
  private let maximizeButton = MosaicButton(
    title: "",
    systemImage: "arrow.up.left.and.arrow.down.right",
    style: .plain
  )
  private let closeButton = MosaicButton(title: "", systemImage: "xmark", style: .plain)
  private let headerTrailingStack = NSStackView()
  private var headerAccessory: NSView?
  private var footerAccessory: NSView?
  private let footerBar = NSView(frame: .zero)
  private let footerNoteLabel = NSTextField(labelWithString: "")
  private let footerStack = NSStackView()
  private var footerLeadingEqual: NSLayoutConstraint?
  private var titleLeadingToIcon: NSLayoutConstraint?
  private var titleLeadingToPanel: NSLayoutConstraint?
  private var titleTrailingToControls: NSLayoutConstraint?
  private var titleTrailingToPanel: NSLayoutConstraint?
  private var contentTopToHeader: NSLayoutConstraint?
  private var contentLeadingConstraint: NSLayoutConstraint?
  private var contentTrailingConstraint: NSLayoutConstraint?
  private var headerTrailingConstraint: NSLayoutConstraint?
  private var headerLeadingConstraint: NSLayoutConstraint?
  private var headerControlsToTitle: NSLayoutConstraint?
  private var headerControlsToText: NSLayoutConstraint?
  private var iconWidthConstraint: NSLayoutConstraint?
  private var iconHeightConstraint: NSLayoutConstraint?
  private var headerShowsArtwork = false
  private var footerNoteLeadingConstraint: NSLayoutConstraint?
  private var footerAccessoryLeadingConstraint: NSLayoutConstraint?
  private var footerStackTrailingConstraint: NSLayoutConstraint?
  private var footerStackLeadingMinConstraint: NSLayoutConstraint?
  private var footerTopConstraint: NSLayoutConstraint?

  public var contentInset: CGFloat = 20 {
    didSet {
      guard contentInset != oldValue else { return }
      applyEdgeInsets()
    }
  }

  public var footerInset: CGFloat = 20 {
    didSet {
      guard footerInset != oldValue else { return }
      applyEdgeInsets()
    }
  }

  public var contentBottomInset: CGFloat = 16 {
    didSet {
      guard contentBottomInset != oldValue else { return }
      applyEdgeInsets()
    }
  }

  private var onCancel: (() -> Void)?
  private var compactPanelConstraints: [NSLayoutConstraint] = []
  private var maximizedPanelConstraints: [NSLayoutConstraint] = []

  public init(
    title: String,
    subtitle: String? = nil,
    systemImage: String? = nil,
    symbolPointSize: CGFloat = 15,
    artworkSize: CGFloat? = nil,
    width: CGFloat = 480,
    allowsMaximize: Bool = false,
    theme: MosaicTheme = .standard
  ) {
    self.sheetTitle = title
    self.sheetSubtitle = subtitle
    self.sheetSymbol = systemImage
    self.sheetSymbolPointSize = symbolPointSize
    self.sheetArtworkSize = artworkSize
    self.panelWidth = width
    self.allowsMaximize = allowsMaximize
    self.theme = theme
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required public init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  open override func loadView() {
    let root = MosaicSheetHostView(frame: NSRect(x: 0, y: 0, width: 900, height: 620))
    root.wantsLayer = true
    // NSViewController has no appearance hook of its own, so the root view
    // forwards it.
    root.onAppearanceChange = { [weak self] in self?.applyTheme() }
    root.onBackdropClick = { [weak self] in self?.cancel() }
    root.panel = panel

    backdrop.wantsLayer = true
    backdrop.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(backdrop)

    panel.wantsLayer = true
    panel.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(panel)

    titleLabel.stringValue = sheetTitle
    titleLabel.font = theme.fontTitle
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.maximumNumberOfLines = 1
    titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    titleLabel.translatesAutoresizingMaskIntoConstraints = false

    subtitleLabel.stringValue = sheetSubtitle ?? ""
    subtitleLabel.font = theme.fontRegular
    subtitleLabel.isHidden = sheetSubtitle == nil
    subtitleLabel.translatesAutoresizingMaskIntoConstraints = false

    headerBadge.wantsLayer = true
    headerBadge.translatesAutoresizingMaskIntoConstraints = false
    iconView.translatesAutoresizingMaskIntoConstraints = false
    iconView.imageScaling = .scaleProportionallyDown
    if sheetSymbol == nil {
      headerBadge.isHidden = true
      iconView.isHidden = true
    }

    headerTextStack.orientation = .vertical
    headerTextStack.alignment = .leading
    headerTextStack.spacing = 6
    headerTextStack.translatesAutoresizingMaskIntoConstraints = false
    headerTextStack.addArrangedSubview(titleLabel)
    headerTextStack.addArrangedSubview(subtitleLabel)
    headerTextStack.setVisibilityPriority(
      sheetSubtitle == nil ? .notVisible : .mustHold,
      for: subtitleLabel
    )

    closeButton.translatesAutoresizingMaskIntoConstraints = false
    closeButton.onActivate = { [weak self] in self?.cancel() }
    closeButton.setAccessibilityLabel("Close")

    maximizeButton.translatesAutoresizingMaskIntoConstraints = false
    maximizeButton.onActivate = { [weak self] in self?.toggleMaximize() }
    maximizeButton.setAccessibilityLabel("Maximize")
    maximizeButton.isHidden = !allowsMaximize

    contentView.translatesAutoresizingMaskIntoConstraints = false

    footerBar.wantsLayer = true
    footerBar.translatesAutoresizingMaskIntoConstraints = false

    footerNoteLabel.font = .systemFont(ofSize: 12, weight: .regular)
    footerNoteLabel.lineBreakMode = .byTruncatingTail
    footerNoteLabel.isHidden = true
    footerNoteLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    footerNoteLabel.translatesAutoresizingMaskIntoConstraints = false

    footerStack.orientation = .horizontal
    footerStack.alignment = .centerY
    footerStack.spacing = 9
    footerStack.translatesAutoresizingMaskIntoConstraints = false

    headerTrailingStack.orientation = .horizontal
    headerTrailingStack.alignment = .centerY
    headerTrailingStack.spacing = 2
    headerTrailingStack.translatesAutoresizingMaskIntoConstraints = false
    headerTrailingStack.setContentHuggingPriority(.required, for: .horizontal)
    headerTrailingStack.setContentCompressionResistancePriority(.required, for: .horizontal)
    if allowsMaximize {
      maximizeButton.widthAnchor.constraint(equalToConstant: 28).isActive = true
      headerTrailingStack.addArrangedSubview(maximizeButton)
    }
    closeButton.widthAnchor.constraint(equalToConstant: 28).isActive = true
    headerTrailingStack.addArrangedSubview(closeButton)

    panel.addSubview(headerBadge)
    headerBadge.addSubview(iconView)
    panel.addSubview(headerTextStack)
    panel.addSubview(headerTrailingStack)
    panel.addSubview(contentView)
    panel.addSubview(footerBar)
    footerBar.addSubview(footerNoteLabel)
    footerBar.addSubview(footerStack)

    compactPanelConstraints = [
      panel.centerXAnchor.constraint(equalTo: root.centerXAnchor),
      panel.centerYAnchor.constraint(equalTo: root.centerYAnchor),
      panel.widthAnchor.constraint(equalToConstant: panelWidth),
      panel.topAnchor.constraint(greaterThanOrEqualTo: root.topAnchor, constant: 24),
      panel.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -24),
    ]
    maximizedPanelConstraints = [
      panel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
      panel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
      panel.topAnchor.constraint(equalTo: root.topAnchor, constant: 24),
      panel.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -24),
    ]

    let titleToIcon = headerTextStack.leadingAnchor.constraint(
      equalTo: headerBadge.trailingAnchor,
      constant: 8
    )
    let titleToPanel = headerTextStack.leadingAnchor.constraint(
      equalTo: panel.leadingAnchor,
      constant: 20
    )
    titleLeadingToIcon = titleToIcon
    titleLeadingToPanel = titleToPanel
    titleToIcon.isActive = sheetSymbol != nil
    titleToPanel.isActive = sheetSymbol == nil

    let footerLeading = footerStack.leadingAnchor.constraint(
      equalTo: footerBar.leadingAnchor,
      constant: 20
    )
    footerLeadingEqual = footerLeading
    footerLeading.isActive = false

    let contentBelowHeader = contentView.topAnchor.constraint(
      equalTo: headerTextStack.bottomAnchor,
      constant: 16
    )
    contentTopToHeader = contentBelowHeader

    let trailingToControls = headerTextStack.trailingAnchor.constraint(
      lessThanOrEqualTo: headerTrailingStack.leadingAnchor,
      constant: -8
    )
    let trailingToPanel = headerTextStack.trailingAnchor.constraint(
      lessThanOrEqualTo: panel.trailingAnchor,
      constant: -20
    )
    titleTrailingToControls = trailingToControls
    titleTrailingToPanel = trailingToPanel
    trailingToControls.isActive = showsCloseButton || allowsMaximize
    trailingToPanel.isActive = !(showsCloseButton || allowsMaximize)

    let headerTrailing = headerTrailingStack.trailingAnchor.constraint(
      equalTo: panel.trailingAnchor,
      constant: -contentInset
    )
    headerTrailingConstraint = headerTrailing

    let iconWidth = headerBadge.widthAnchor.constraint(equalToConstant: 20)
    let iconHeight = headerBadge.heightAnchor.constraint(equalToConstant: 20)
    iconWidthConstraint = iconWidth
    iconHeightConstraint = iconHeight
    let headerLeading = headerBadge.leadingAnchor.constraint(
      equalTo: panel.leadingAnchor, constant: contentInset
    )
    headerLeadingConstraint = headerLeading
    headerControlsToTitle = headerTrailingStack.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor)
    headerControlsToText = headerTrailingStack.centerYAnchor.constraint(equalTo: headerTextStack.centerYAnchor)
    headerControlsToTitle?.isActive = !usesMediaHeaderBadge
    headerControlsToText?.isActive = usesMediaHeaderBadge

    NSLayoutConstraint.activate([
      backdrop.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      backdrop.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      backdrop.topAnchor.constraint(equalTo: root.topAnchor),
      backdrop.bottomAnchor.constraint(equalTo: root.bottomAnchor),

      headerLeading,
      headerBadge.centerYAnchor.constraint(equalTo: headerTextStack.centerYAnchor),
      iconWidth,
      iconHeight,
      iconView.leadingAnchor.constraint(equalTo: headerBadge.leadingAnchor),
      iconView.trailingAnchor.constraint(equalTo: headerBadge.trailingAnchor),
      iconView.topAnchor.constraint(equalTo: headerBadge.topAnchor),
      iconView.bottomAnchor.constraint(equalTo: headerBadge.bottomAnchor),

      headerTextStack.topAnchor.constraint(equalTo: panel.topAnchor, constant: 18),
      contentBelowHeader,

      headerTrailing,
      headerTrailingStack.leadingAnchor.constraint(
        greaterThanOrEqualTo: headerTextStack.trailingAnchor,
        constant: 8
      ),
    ])
    NSLayoutConstraint.activate(isMaximized ? maximizedPanelConstraints : compactPanelConstraints)
    NSLayoutConstraint.activate([

      footerBar.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
      footerBar.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
      footerBar.bottomAnchor.constraint(equalTo: panel.bottomAnchor),

      footerNoteLabel.centerYAnchor.constraint(equalTo: footerBar.centerYAnchor),
      footerNoteLabel.trailingAnchor.constraint(
        lessThanOrEqualTo: footerStack.leadingAnchor,
        constant: -12
      ),

      footerStack.topAnchor.constraint(equalTo: footerBar.topAnchor, constant: 13),
      footerStack.bottomAnchor.constraint(equalTo: footerBar.bottomAnchor, constant: -13),
    ])

    let contentLeading = contentView.leadingAnchor.constraint(
      equalTo: panel.leadingAnchor,
      constant: contentInset
    )
    let contentTrailing = contentView.trailingAnchor.constraint(
      equalTo: panel.trailingAnchor,
      constant: -contentInset
    )
    let footerNoteLeading = footerNoteLabel.leadingAnchor.constraint(
      equalTo: footerBar.leadingAnchor,
      constant: footerInset
    )
    let footerStackTrailing = footerStack.trailingAnchor.constraint(
      equalTo: footerBar.trailingAnchor,
      constant: -footerInset
    )
    let footerStackLeadingMin = footerStack.leadingAnchor.constraint(
      greaterThanOrEqualTo: footerBar.leadingAnchor,
      constant: footerInset
    )
    let footerTop = footerBar.topAnchor.constraint(
      equalTo: contentView.bottomAnchor,
      constant: contentBottomInset
    )
    contentLeadingConstraint = contentLeading
    contentTrailingConstraint = contentTrailing
    footerNoteLeadingConstraint = footerNoteLeading
    footerStackTrailingConstraint = footerStackTrailing
    footerStackLeadingMinConstraint = footerStackLeadingMin
    footerTopConstraint = footerTop
    NSLayoutConstraint.activate([
      contentLeading,
      contentTrailing,
      footerNoteLeading,
      footerStackTrailing,
      footerStackLeadingMin,
      footerTop,
    ])

    refreshHeaderControls()
    applyHeaderBadgePresentation()
    view = root
  }

  open override func viewDidLoad() {
    super.viewDidLoad()
    applyTheme()
  }

  /// A single trailing dismiss button. Esc and the close control use the same handler.
  public func setDismissAction(_ action: Action) {
    onCancel = action.handler

    let dismissButton = MosaicButton(title: action.title, style: action.style)
    dismissButton.theme = theme
    dismissButton.onActivate = action.handler
    dismissButton.isEnabled = action.isEnabledInitially

    footerStack.arrangedSubviews.forEach {
      footerStack.removeArrangedSubview($0)
      $0.removeFromSuperview()
    }
    footerStack.addArrangedSubview(dismissButton)
    cancelButton = nil
    confirmButton = dismissButton
    footerLeadingEqual?.isActive = false
  }

  /// Cancel on the left, confirm on the right. Omit confirm for pickers
  /// that fire as soon as a row is chosen. `leadingCancel` pins Cancel to
  /// the plate's leading edge, matching a standard Mac template sheet.
  public func setActions(cancel: Action, confirm: Action? = nil, leadingCancel: Bool = false) {
    onCancel = cancel.handler

    let cancelButton = MosaicButton(title: cancel.title, style: cancel.style)
    cancelButton.theme = theme
    cancelButton.onActivate = cancel.handler

    footerStack.arrangedSubviews.forEach {
      footerStack.removeArrangedSubview($0)
      $0.removeFromSuperview()
    }
    footerStack.addArrangedSubview(cancelButton)
    self.cancelButton = cancelButton

    if leadingCancel {
      let spacer = NSView(frame: .zero)
      spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
      spacer.setContentCompressionResistancePriority(.fittingSizeCompression, for: .horizontal)
      footerStack.addArrangedSubview(spacer)
    }

    if let confirm {
      let confirmButton = MosaicButton(title: confirm.title, style: confirm.style)
      confirmButton.theme = theme
      confirmButton.onActivate = confirm.handler
      confirmButton.isEnabled = confirm.isEnabledInitially
      footerStack.addArrangedSubview(confirmButton)
      self.confirmButton = confirmButton
    } else {
      self.confirmButton = nil
    }

    footerLeadingEqual?.isActive = leadingCancel
  }

  public var headerTitle: String { titleLabel.stringValue }
  public var headerSubtitle: String { subtitleLabel.isHidden ? "" : subtitleLabel.stringValue }

  public func setFooterNote(_ text: String?) {
    footerNoteLabel.stringValue = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    applyFooterNoteVisibility()
  }

  /// A control row that shares the commit bar with the footer's buttons: a
  /// sheet's name and color fields belong on the same plate as Cancel and the
  /// primary action rather than floating in the content. It takes the leading
  /// edge the footer note uses, so the two are mutually exclusive.
  public func setFooterAccessory(_ view: NSView?) {
    footerAccessory?.removeFromSuperview()
    footerAccessory = view
    footerAccessoryLeadingConstraint = nil
    guard isViewLoaded, let view else { return }
    view.translatesAutoresizingMaskIntoConstraints = false
    footerBar.addSubview(view)
    let leading = view.leadingAnchor.constraint(
      equalTo: footerBar.leadingAnchor,
      constant: footerInset
    )
    footerAccessoryLeadingConstraint = leading
    // A commit row is a control tall; a taller one may overhang its bar rather
    // than break the sheet's layout.
    let top = view.topAnchor.constraint(
      greaterThanOrEqualTo: footerBar.topAnchor,
      constant: 8
    )
    top.priority = .defaultHigh
    NSLayoutConstraint.activate([
      leading,
      view.centerYAnchor.constraint(equalTo: footerBar.centerYAnchor),
      view.trailingAnchor.constraint(lessThanOrEqualTo: footerStack.leadingAnchor, constant: -12),
      top,
    ])
    applyFooterNoteVisibility()
  }

  private func applyFooterNoteVisibility() {
    let note = footerNoteLabel.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    footerNoteLabel.isHidden = note.isEmpty || footerAccessory != nil
  }

  /// Sits in the title row, trailing, hugging its content. Use it for a compact
  /// status chip that should share the header's trailing edge with Close.
  public func setHeaderAccessory(_ view: NSView?) {
    if let headerAccessory {
      headerTrailingStack.removeArrangedSubview(headerAccessory)
      headerAccessory.removeFromSuperview()
    }
    headerAccessory = view
    guard isViewLoaded, let view else { return }
    view.translatesAutoresizingMaskIntoConstraints = false
    headerTrailingStack.insertArrangedSubview(view, at: 0)
    headerTrailingStack.setCustomSpacing(8, after: view)
    applyHeaderAccessoryVisibility()
  }

  public func setHeaderAccessoryHidden(_ hidden: Bool) {
    headerAccessory?.isHidden = hidden
    applyHeaderAccessoryVisibility()
  }

  /// Replaces the idle title / subtitle. Pass a nil or empty subtitle to drop
  /// the second line and close the gap above the content.
  public func setHeaderCopy(title: String, subtitle: String?) {
    titleLabel.stringValue = title
    let note = subtitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    subtitleLabel.stringValue = note
    let showsSubtitle = !note.isEmpty
    subtitleLabel.isHidden = !showsSubtitle
    headerTextStack.setVisibilityPriority(
      showsSubtitle ? .mustHold : .notVisible,
      for: subtitleLabel
    )
  }

  /// Fills the header badge with artwork. Pass nil to restore the idle symbol
  /// (or the media plate if `usesMediaHeaderBadge` is on).
  public func setHeaderArtwork(_ image: NSImage?) {
    guard isViewLoaded else { return }
    headerShowsArtwork = image != nil
    if let image {
      iconView.image = image
    }
    applyHeaderBadgePresentation()
  }

  open func applyTheme() {
    guard isViewLoaded else { return }
    view.withEffectiveAppearance {
      backdrop.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.42).cgColor
      theme.paintFloatingChrome(
        on: panel.layer,
        plate: theme.colors.sheetBackground,
        cornerRadius: theme.cornerRadiusLarge,
        shadow: theme.shadowLarge
      )
      footerBar.layer?.backgroundColor = theme.colors.sheetFooterFill.cgColor
      footerBar.layer?.cornerRadius = theme.cornerRadiusLarge
      footerBar.layer?.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
    }
    titleLabel.textColor = theme.colors.text
    subtitleLabel.textColor = theme.colors.grayText
    footerNoteLabel.textColor = theme.colors.grayText
    applyHeaderBadgePresentation()
    maximizeButton.theme = theme
    closeButton.theme = theme
    cancelButton?.theme = theme
    confirmButton?.theme = theme
  }

  public func toggleMaximize() {
    setMaximized(!isMaximized)
  }

  public func setMaximized(_ maximized: Bool) {
    guard allowsMaximize, isMaximized != maximized else { return }
    isMaximized = maximized
    guard isViewLoaded else { return }
    applyMaximizeState(animated: view.window != nil)
  }

  open func sheetDidChangeMaximized(_ isMaximized: Bool) {}

  public func cancel() {
    onCancel?()
  }

  /// Esc dismisses, matching every other modal on the platform.
  open override func cancelOperation(_ sender: Any?) {
    cancel()
  }

  open override func viewDidAppear() {
    super.viewDidAppear()
    view.window?.makeFirstResponder(view)
  }

  private func applyMaximizeState(animated: Bool) {
    refreshMaximizeButton()
    if isMaximized {
      NSLayoutConstraint.deactivate(compactPanelConstraints)
      NSLayoutConstraint.activate(maximizedPanelConstraints)
    } else {
      NSLayoutConstraint.deactivate(maximizedPanelConstraints)
      NSLayoutConstraint.activate(compactPanelConstraints)
    }
    sheetDidChangeMaximized(isMaximized)
    let layout = { self.view.layoutSubtreeIfNeeded() }
    if animated {
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.2
        context.allowsImplicitAnimation = true
        layout()
      }
    } else {
      layout()
    }
  }

  private func refreshMaximizeButton() {
    maximizeButton.systemImage =
      isMaximized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
    maximizeButton.setAccessibilityLabel(isMaximized ? "Restore" : "Maximize")
  }

  private func applyEdgeInsets() {
    contentLeadingConstraint?.constant = contentInset
    contentTrailingConstraint?.constant = -contentInset
    headerTrailingConstraint?.constant = -contentInset
    headerLeadingConstraint?.constant = contentInset
    titleLeadingToPanel?.constant = contentInset
    titleTrailingToPanel?.constant = -contentInset
    footerNoteLeadingConstraint?.constant = footerInset
    footerAccessoryLeadingConstraint?.constant = footerInset
    footerStackTrailingConstraint?.constant = -footerInset
    footerStackLeadingMinConstraint?.constant = footerInset
    footerLeadingEqual?.constant = footerInset
    footerTopConstraint?.constant = contentBottomInset
  }

  private func refreshHeaderControls() {
    closeButton.isHidden = !showsCloseButton
    headerTrailingStack.setVisibilityPriority(
      showsCloseButton ? .mustHold : .notVisible,
      for: closeButton
    )
    if allowsMaximize {
      headerTrailingStack.setVisibilityPriority(
        maximizeButton.isHidden ? .notVisible : .mustHold,
        for: maximizeButton
      )
    }
    applyHeaderAccessoryVisibility()
    let showsTrailing = showsCloseButton || allowsMaximize || headerAccessory != nil
    titleTrailingToControls?.isActive = showsTrailing
    titleTrailingToPanel?.isActive = !showsTrailing
  }

  private func applyHeaderAccessoryVisibility() {
    guard let headerAccessory else { return }
    headerTrailingStack.setVisibilityPriority(
      headerAccessory.isHidden ? .notVisible : .mustHold,
      for: headerAccessory
    )
  }

  private func applyHeaderBadgePresentation() {
    let media = usesMediaHeaderBadge
    headerControlsToTitle?.isActive = false
    headerControlsToText?.isActive = false
    headerControlsToTitle?.isActive = !media
    headerControlsToText?.isActive = media
    let badge = headerShowsArtwork
      ? (sheetArtworkSize ?? (media ? 32 : 20))
      : (media ? 32 : max(20, sheetSymbolPointSize + 4))
    let size: CGFloat = badge
    iconWidthConstraint?.constant = size
    iconHeightConstraint?.constant = size
    headerBadge.wantsLayer = true
    headerBadge.layer?.masksToBounds = true
    iconView.wantsLayer = true
    iconView.layer?.masksToBounds = true
    if headerShowsArtwork {
      headerBadge.isHidden = false
      iconView.isHidden = false
      headerBadge.layer?.cornerRadius = theme.cornerRadiusSmall
      headerBadge.layer?.backgroundColor = nil
      iconView.imageScaling = .scaleProportionallyUpOrDown
      iconView.symbolConfiguration = nil
      iconView.contentTintColor = nil
      return
    }
    if media {
      headerBadge.isHidden = sheetSymbol == nil
      iconView.isHidden = headerBadge.isHidden
      headerBadge.layer?.cornerRadius = theme.cornerRadiusSmall
      let fill = headerAccent.map(MosaicPalette.color) ?? MosaicPalette.color(MosaicBrand.appleMusicTint)
      headerBadge.layer?.backgroundColor = fill.cgColor
      iconView.imageScaling = .scaleProportionallyDown
      if let sheetSymbol {
        iconView.image = NSImage(systemSymbolName: sheetSymbol, accessibilityDescription: nil)
        iconView.symbolConfiguration = .init(pointSize: 15, weight: .semibold)
      }
      iconView.contentTintColor = .white
      return
    }
    headerBadge.layer?.cornerRadius = 0
    headerBadge.layer?.backgroundColor = nil
    iconView.imageScaling = .scaleProportionallyDown
    if let sheetSymbol {
      headerBadge.isHidden = false
      iconView.isHidden = false
      iconView.image = NSImage(systemSymbolName: sheetSymbol, accessibilityDescription: nil)
      iconView.symbolConfiguration = .init(pointSize: sheetSymbolPointSize, weight: .regular)
    } else {
      iconView.image = nil
      headerBadge.isHidden = true
      iconView.isHidden = true
    }
    applyHeaderSymbolTint()
  }

  private func applyHeaderSymbolTint() {
    guard !headerShowsArtwork, !usesMediaHeaderBadge else {
      if headerShowsArtwork { iconView.contentTintColor = nil }
      return
    }
    if headerUsesAccent {
      iconView.contentTintColor =
        headerAccent.map(MosaicPalette.color) ?? theme.colors.accent
    } else {
      iconView.contentTintColor = theme.colors.grayText
    }
  }
}

extension MosaicSheetViewController {
  var panelFrameForTesting: NSRect { panel.frame }
  var panelLayerForTesting: CALayer? { panel.layer }
  var isMaximizeControlVisibleForTesting: Bool { allowsMaximize && !maximizeButton.isHidden }
  var isCloseControlVisibleForTesting: Bool { showsCloseButton && !closeButton.isHidden }
  var closeButtonFrameForTesting: NSRect { closeButton.convert(closeButton.bounds, to: panel) }
  var maximizeButtonFrameForTesting: NSRect {
    maximizeButton.convert(maximizeButton.bounds, to: panel)
  }
  var contentViewFrameForTesting: NSRect { contentView.frame }
  var headerAccessoryForTesting: NSView? { headerAccessory }
  var headerTitleForTesting: String { titleLabel.stringValue }
  var headerSubtitleForTesting: String {
    subtitleLabel.isHidden ? "" : subtitleLabel.stringValue
  }
  var headerShowsArtworkForTesting: Bool { headerShowsArtwork }
  var headerBadgeFrameForTesting: NSRect { headerBadge.convert(headerBadge.bounds, to: panel) }
  var headerControlsFrameForTesting: NSRect {
    headerTrailingStack.convert(headerTrailingStack.bounds, to: panel)
  }
  var headerTextFrameForTesting: NSRect {
    headerTextStack.convert(headerTextStack.bounds, to: panel)
  }
  var headerBadgeShowsBrandFillForTesting: Bool {
    headerBadge.layer?.backgroundColor != nil && !headerShowsArtwork
  }
  var footerNoteForTesting: String { footerNoteLabel.stringValue }
  var footerNoteIsHiddenForTesting: Bool { footerNoteLabel.isHidden }
  var footerAccessoryForTesting: NSView? { footerAccessory }
  var footerFrameForTesting: NSRect { footerBar.frame }
  public var headerIconTintForTesting: NSColor? { iconView.contentTintColor }
}

/// Swallows everything behind the sheet: clicks must not reach the canvas, and
/// it forwards appearance changes since `NSViewController` has no hook for them.
/// A click on the dimmed area outside the panel dismisses.
@MainActor
public final class MosaicSheetHostView: NSView {
  public var onAppearanceChange: (() -> Void)?
  public var onBackdropClick: (() -> Void)?
  public weak var panel: NSView?

  public override var acceptsFirstResponder: Bool { true }

  public override func hitTest(_ point: NSPoint) -> NSView? {
    guard let hit = super.hitTest(point) else { return self }
    if let panel, hit === panel || hit.isDescendant(of: panel) {
      return hit
    }
    return self
  }

  public override func mouseDown(with event: NSEvent) {
    // Passive views (labels, portraits and empty space) can forward an unhandled
    // mouseDown here through the responder chain. Only the backdrop dismisses.
    let point = convert(event.locationInWindow, from: nil)
    guard bounds.contains(point) else { return }
    if let panel, panel.bounds.contains(panel.convert(point, from: self)) { return }
    onBackdropClick?()
  }

  public override func rightMouseDown(with event: NSEvent) {}

  public override func scrollWheel(with event: NSEvent) {}

  public override func magnify(with event: NSEvent) {}

  public override func smartMagnify(with event: NSEvent) {}

  public override func swipe(with event: NSEvent) {}

  public override func rotate(with event: NSEvent) {}

  public override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    onAppearanceChange?()
  }
}
