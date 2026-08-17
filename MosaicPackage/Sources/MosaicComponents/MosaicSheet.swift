import AppKit

/// Modal sheet: a centred panel over a dimmed backdrop.
///
/// Deliberately not `NSViewController.presentAsSheet` — that slides a sheet from
/// the title bar and takes its chrome from the system. This follows TGUIKit's
/// `Modal`: the app owns the plate, so it carries the palette.
///
/// Subclass and fill `contentView`; the header and footer are provided.
@MainActor
open class MosaicSheetViewController: NSViewController {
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

  private let sheetTitle: String
  private let sheetSubtitle: String?
  private let sheetSymbol: String?
  private let panelWidth: CGFloat

  private let backdrop = NSView(frame: .zero)
  private let panel = NSView(frame: .zero)
  private let titleLabel = NSTextField(labelWithString: "")
  private let subtitleLabel = NSTextField(wrappingLabelWithString: "")
  private let iconView = NSImageView(frame: .zero)
  private let closeButton = MosaicButton(title: "", systemImage: "xmark", style: .plain)
  private let footerStack = NSStackView()
  private var footerLeadingEqual: NSLayoutConstraint?
  private var titleLeadingToIcon: NSLayoutConstraint?
  private var titleLeadingToPanel: NSLayoutConstraint?
  private var contentTopToSubtitle: NSLayoutConstraint?
  private var contentTopToTitle: NSLayoutConstraint?

  private var onCancel: (() -> Void)?

  public init(
    title: String,
    subtitle: String? = nil,
    systemImage: String? = nil,
    width: CGFloat = 480,
    theme: MosaicTheme = .standard
  ) {
    self.sheetTitle = title
    self.sheetSubtitle = subtitle
    self.sheetSymbol = systemImage
    self.panelWidth = width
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

    backdrop.wantsLayer = true
    backdrop.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(backdrop)

    panel.wantsLayer = true
    panel.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(panel)

    titleLabel.stringValue = sheetTitle
    titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
    titleLabel.translatesAutoresizingMaskIntoConstraints = false

    subtitleLabel.stringValue = sheetSubtitle ?? ""
    subtitleLabel.font = .systemFont(ofSize: 12, weight: .regular)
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

    contentView.translatesAutoresizingMaskIntoConstraints = false

    footerStack.orientation = .horizontal
    footerStack.alignment = .centerY
    footerStack.spacing = 8
    footerStack.translatesAutoresizingMaskIntoConstraints = false

    panel.addSubview(iconView)
    panel.addSubview(titleLabel)
    panel.addSubview(subtitleLabel)
    panel.addSubview(closeButton)
    panel.addSubview(contentView)
    panel.addSubview(footerStack)

    let titleToIcon = titleLabel.leadingAnchor.constraint(
      equalTo: iconView.trailingAnchor,
      constant: 8
    )
    let titleToPanel = titleLabel.leadingAnchor.constraint(
      equalTo: panel.leadingAnchor,
      constant: 22
    )
    titleLeadingToIcon = titleToIcon
    titleLeadingToPanel = titleToPanel
    titleToIcon.isActive = sheetSymbol != nil
    titleToPanel.isActive = sheetSymbol == nil

    let footerLeading = footerStack.leadingAnchor.constraint(
      equalTo: panel.leadingAnchor,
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

    NSLayoutConstraint.activate([
      backdrop.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      backdrop.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      backdrop.topAnchor.constraint(equalTo: root.topAnchor),
      backdrop.bottomAnchor.constraint(equalTo: root.bottomAnchor),

      panel.centerXAnchor.constraint(equalTo: root.centerXAnchor),
      panel.centerYAnchor.constraint(equalTo: root.centerYAnchor),
      panel.widthAnchor.constraint(equalToConstant: panelWidth),
      panel.topAnchor.constraint(greaterThanOrEqualTo: root.topAnchor, constant: 24),
      panel.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -24),

      iconView.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 20),
      iconView.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      iconView.widthAnchor.constraint(equalToConstant: 20),
      iconView.heightAnchor.constraint(equalToConstant: 20),

      titleLabel.topAnchor.constraint(equalTo: panel.topAnchor, constant: 20),
      titleLabel.trailingAnchor.constraint(
        lessThanOrEqualTo: closeButton.leadingAnchor,
        constant: -8
      ),

      closeButton.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -14),
      closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      closeButton.widthAnchor.constraint(equalToConstant: 28),

      subtitleLabel.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 20),
      subtitleLabel.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -20),
      subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 6),

      contentView.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 22),
      contentView.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -22),

      footerStack.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -20),
      footerStack.leadingAnchor.constraint(
        greaterThanOrEqualTo: panel.leadingAnchor,
        constant: 20
      ),
      footerStack.topAnchor.constraint(equalTo: contentView.bottomAnchor, constant: 20),
      footerStack.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -20),
    ])

    view = root
  }

  open override func viewDidLoad() {
    super.viewDidLoad()
    applyTheme()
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

  open func applyTheme() {
    guard isViewLoaded else { return }
    view.withEffectiveAppearance {
      backdrop.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.42).cgColor
      panel.layer?.cornerRadius = 14
      panel.layer?.backgroundColor = theme.colors.panelBackground.cgColor
      panel.layer?.shadowColor = NSColor.black.cgColor
      panel.layer?.shadowOpacity = 0.34
      panel.layer?.shadowRadius = 30
      panel.layer?.shadowOffset = CGSize(width: 0, height: -8)
    }
    titleLabel.textColor = theme.colors.text
    subtitleLabel.textColor = theme.colors.grayText
    iconView.contentTintColor = theme.colors.grayText
    closeButton.theme = theme
    cancelButton?.theme = theme
    confirmButton?.theme = theme
  }

  public func cancel() {
    onCancel?()
  }

  /// Esc dismisses, matching every other modal on the platform.
  open override func cancelOperation(_ sender: Any?) {
    cancel()
  }

  open override func viewDidAppear() {
    super.viewDidAppear()
    view.window?.makeFirstResponder(self)
  }
}

/// Swallows everything behind the sheet: clicks must not reach the canvas, and
/// it forwards appearance changes since `NSViewController` has no hook for them.
@MainActor
public final class MosaicSheetHostView: NSView {
  public var onAppearanceChange: (() -> Void)?

  public override func hitTest(_ point: NSPoint) -> NSView? {
    super.hitTest(point) ?? self
  }

  public override func mouseDown(with event: NSEvent) {}
  public override func rightMouseDown(with event: NSEvent) {}

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    onAppearanceChange?()
  }
}
