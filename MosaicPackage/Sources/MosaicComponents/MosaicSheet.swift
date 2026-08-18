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

  public var showsCloseButton = true {
    didSet {
      guard isViewLoaded else { return }
      refreshHeaderControls()
    }
  }

  private let sheetTitle: String
  private let sheetSubtitle: String?
  private let sheetSymbol: String?
  private let panelWidth: CGFloat
  private let allowsMaximize: Bool

  private let backdrop = NSView(frame: .zero)
  private let panel = NSView(frame: .zero)
  private let titleLabel = NSTextField(labelWithString: "")
  private let subtitleLabel = NSTextField(wrappingLabelWithString: "")
  private let iconView = NSImageView(frame: .zero)
  private let maximizeButton = MosaicButton(
    title: "",
    systemImage: "arrow.up.left.and.arrow.down.right",
    style: .plain
  )
  private let closeButton = MosaicButton(title: "", systemImage: "xmark", style: .plain)
  private let footerBar = NSView(frame: .zero)
  private let footerNoteLabel = NSTextField(labelWithString: "")
  private let footerStack = NSStackView()
  private var footerLeadingEqual: NSLayoutConstraint?
  private var titleLeadingToIcon: NSLayoutConstraint?
  private var titleLeadingToPanel: NSLayoutConstraint?
  private var titleTrailingToControls: NSLayoutConstraint?
  private var titleTrailingToPanel: NSLayoutConstraint?
  private var contentTopToSubtitle: NSLayoutConstraint?
  private var contentTopToTitle: NSLayoutConstraint?
  private var contentLeadingConstraint: NSLayoutConstraint?
  private var contentTrailingConstraint: NSLayoutConstraint?
  private var footerNoteLeadingConstraint: NSLayoutConstraint?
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
    width: CGFloat = 480,
    allowsMaximize: Bool = false,
    theme: MosaicTheme = .standard
  ) {
    self.sheetTitle = title
    self.sheetSubtitle = subtitle
    self.sheetSymbol = systemImage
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
    titleLabel.translatesAutoresizingMaskIntoConstraints = false

    subtitleLabel.stringValue = sheetSubtitle ?? ""
    subtitleLabel.font = theme.fontRegular
    subtitleLabel.isHidden = sheetSubtitle == nil
    subtitleLabel.translatesAutoresizingMaskIntoConstraints = false

    if let sheetSymbol {
      iconView.image = NSImage(systemSymbolName: sheetSymbol, accessibilityDescription: nil)
      iconView.symbolConfiguration = .init(pointSize: 15, weight: .regular)
    } else {
      iconView.isHidden = true
    }
    iconView.translatesAutoresizingMaskIntoConstraints = false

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

    panel.addSubview(iconView)
    panel.addSubview(titleLabel)
    panel.addSubview(subtitleLabel)
    if allowsMaximize {
      panel.addSubview(maximizeButton)
    }
    panel.addSubview(closeButton)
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

    let titleToIcon = titleLabel.leadingAnchor.constraint(
      equalTo: iconView.trailingAnchor,
      constant: 8
    )
    let titleToPanel = titleLabel.leadingAnchor.constraint(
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

    let contentBelowSubtitle = contentView.topAnchor.constraint(
      equalTo: subtitleLabel.bottomAnchor,
      constant: 16
    )
    let contentBelowTitle = contentView.topAnchor.constraint(
      equalTo: titleLabel.bottomAnchor,
      constant: 16
    )
    contentTopToSubtitle = contentBelowSubtitle
    contentTopToTitle = contentBelowTitle
    contentBelowSubtitle.isActive = sheetSubtitle != nil
    contentBelowTitle.isActive = sheetSubtitle == nil

    let titleTrailingAnchor = allowsMaximize ? maximizeButton.leadingAnchor : closeButton.leadingAnchor
    let trailingToControls = titleLabel.trailingAnchor.constraint(
      lessThanOrEqualTo: titleTrailingAnchor,
      constant: -8
    )
    let trailingToPanel = titleLabel.trailingAnchor.constraint(
      lessThanOrEqualTo: panel.trailingAnchor,
      constant: -20
    )
    titleTrailingToControls = trailingToControls
    titleTrailingToPanel = trailingToPanel
    trailingToControls.isActive = showsCloseButton || allowsMaximize
    trailingToPanel.isActive = !(showsCloseButton || allowsMaximize)

    var headerConstraints: [NSLayoutConstraint] = [
      backdrop.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      backdrop.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      backdrop.topAnchor.constraint(equalTo: root.topAnchor),
      backdrop.bottomAnchor.constraint(equalTo: root.bottomAnchor),

      iconView.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 20),
      iconView.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      iconView.widthAnchor.constraint(equalToConstant: 20),
      iconView.heightAnchor.constraint(equalToConstant: 20),

      titleLabel.topAnchor.constraint(equalTo: panel.topAnchor, constant: 18),

      closeButton.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -14),
      closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      closeButton.widthAnchor.constraint(equalToConstant: 28),
    ]
    if allowsMaximize {
      headerConstraints.append(contentsOf: [
        maximizeButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -2),
        maximizeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
        maximizeButton.widthAnchor.constraint(equalToConstant: 28),
      ])
    }
    NSLayoutConstraint.activate(headerConstraints)
    NSLayoutConstraint.activate(isMaximized ? maximizedPanelConstraints : compactPanelConstraints)
    NSLayoutConstraint.activate([
      subtitleLabel.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 20),
      subtitleLabel.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -20),
      subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 6),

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

    closeButton.isHidden = !showsCloseButton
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

  public func setFooterNote(_ text: String?) {
    let note = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    footerNoteLabel.stringValue = note
    footerNoteLabel.isHidden = note.isEmpty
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
    if headerUsesAccent {
      iconView.contentTintColor =
        headerAccent.map(MosaicPalette.color) ?? theme.colors.accent
    } else {
      iconView.contentTintColor = theme.colors.grayText
    }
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
    footerNoteLeadingConstraint?.constant = footerInset
    footerStackTrailingConstraint?.constant = -footerInset
    footerStackLeadingMinConstraint?.constant = footerInset
    footerLeadingEqual?.constant = footerInset
    footerTopConstraint?.constant = contentBottomInset
  }

  private func refreshHeaderControls() {
    closeButton.isHidden = !showsCloseButton
    let showsTrailing = showsCloseButton || allowsMaximize
    titleTrailingToControls?.isActive = showsTrailing
    titleTrailingToPanel?.isActive = !showsTrailing
  }
}

extension MosaicSheetViewController {
  var panelFrameForTesting: NSRect { panel.frame }
  var panelLayerForTesting: CALayer? { panel.layer }
  var isMaximizeControlVisibleForTesting: Bool { allowsMaximize && !maximizeButton.isHidden }
  var isCloseControlVisibleForTesting: Bool { showsCloseButton && !closeButton.isHidden }
  var footerNoteForTesting: String { footerNoteLabel.stringValue }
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
