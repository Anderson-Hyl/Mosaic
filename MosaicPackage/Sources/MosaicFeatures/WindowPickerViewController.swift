import AppKit
import MosaicCanvas
import MosaicComponents
import MosaicCore

/// "Choose a window": the sheet a window-stream tile opens when its centre
/// button is pressed.
///
/// Deliberately Mosaic's own list rather than `SCContentSharingPicker`. The
/// system picker hands back a content filter with no stable window id, which
/// leaves the tile unable to say what it is bound to, unable to re-bind after a
/// relaunch, and unable to bring the source app forward — see
/// `Documentation/Mosaic · Window Stream Investigation.md`.
@MainActor
public final class WindowPickerViewController: MosaicSheetViewController {
  private let windowStreams: WindowStreamSessionStore
  private let onPicked: (WindowStreamSource) -> Void
  private let onCancelled: () -> Void

  private let searchField = MosaicTextField(frame: .zero)
  private let refreshButton = MosaicButton(title: "Refresh", systemImage: "arrow.clockwise", style: .secondary)
  private let scrollView = NSScrollView(frame: .zero)
  private let listStack = NSStackView()
  private let messageLabel = NSTextField(wrappingLabelWithString: "")
  private let settingsButton = MosaicButton(title: "Allow Screen Recording…", style: .primary)
  private let messageStack = NSStackView()

  private var sources: [WindowStreamSource] = []
  private var selectedID: WindowStreamSource.ID?
  private var cards: [WindowStreamSource.ID: WindowPickerCardView] = [:]
  /// Stills already fetched, so retyping in the search field does not
  /// re-screenshot every window.
  private var thumbnails: [WindowStreamSource.ID: CGImage] = [:]
  private var isLoading = false

  public init(
    theme: MosaicTheme,
    windowStreams: WindowStreamSessionStore,
    currentBinding: WindowStreamBinding?,
    onPicked: @escaping (WindowStreamSource) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.windowStreams = windowStreams
    self.onPicked = onPicked
    self.onCancelled = onCancel
    super.init(
      title: "Choose a window",
      subtitle: currentBinding.map { "Currently showing \($0.displayName)." }
        ?? "Pick a window to place on the canvas. Mosaic shows the window's picture. Clicking the tile brings the real app forward.",
      systemImage: "macwindow.on.rectangle",
      width: 720,
      theme: theme
    )
    contentBottomInset = 0
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override func viewDidLoad() {
    super.viewDidLoad()
    buildContent()
    setFooterNote("Pick a window to show in the tile.")
    setActions(
      cancel: .init(title: "Cancel", style: .secondary) { [weak self] in
        self?.onCancelled()
      },
      confirm: .init(title: "Show window", style: .primary, isEnabledInitially: false) {
        [weak self] in
        self?.submit()
      }
    )
    reload(forceRefresh: false)
  }

  public override func viewDidAppear() {
    super.viewDidAppear()
    searchField.focus()
  }

  // MARK: - Layout

  private func buildContent() {
    searchField.theme = theme
    searchField.placeholder = "Filter by app or window title"
    searchField.translatesAutoresizingMaskIntoConstraints = false
    searchField.onChange = { [weak self] _ in self?.rebuildList() }

    refreshButton.theme = theme
    refreshButton.translatesAutoresizingMaskIntoConstraints = false
    refreshButton.onActivate = { [weak self] in self?.reload(forceRefresh: true) }

    let toolbar = NSStackView(views: [searchField, refreshButton])
    toolbar.orientation = .horizontal
    toolbar.alignment = .centerY
    toolbar.spacing = 8
    toolbar.translatesAutoresizingMaskIntoConstraints = false

    listStack.orientation = .vertical
    listStack.alignment = .leading
    listStack.spacing = 14
    listStack.translatesAutoresizingMaskIntoConstraints = false

    scrollView.drawsBackground = false
    scrollView.hasVerticalScroller = true
    scrollView.hasHorizontalScroller = false
    scrollView.autohidesScrollers = true
    scrollView.borderType = .noBorder
    scrollView.documentView = listStack
    scrollView.translatesAutoresizingMaskIntoConstraints = false

    messageLabel.font = .systemFont(ofSize: 12, weight: .regular)
    messageLabel.alignment = .center
    messageLabel.translatesAutoresizingMaskIntoConstraints = false
    settingsButton.theme = theme
    settingsButton.onActivate = { [weak self] in
      guard let self else { return }
      // Prompts, or opens Settings when macOS will not prompt again. If it
      // somehow comes back granted, list straight away.
      if self.windowStreams.requestScreenRecordingAccess() {
        self.reload(forceRefresh: true)
      }
    }

    messageStack.orientation = .vertical
    messageStack.alignment = .centerX
    messageStack.spacing = 10
    messageStack.isHidden = true
    messageStack.translatesAutoresizingMaskIntoConstraints = false
    messageStack.addArrangedSubview(messageLabel)
    messageStack.addArrangedSubview(settingsButton)

    contentView.addSubview(toolbar)
    contentView.addSubview(scrollView)
    contentView.addSubview(messageStack)

    NSLayoutConstraint.activate([
      toolbar.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      toolbar.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      toolbar.topAnchor.constraint(equalTo: contentView.topAnchor),

      scrollView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      scrollView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      scrollView.topAnchor.constraint(equalTo: toolbar.bottomAnchor, constant: 12),
      scrollView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
      scrollView.heightAnchor.constraint(equalToConstant: 380),

      // The document view must be exactly as wide as the clip view, or the flow
      // rows have no width to wrap against.
      listStack.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),

      messageStack.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
      messageStack.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
      messageStack.leadingAnchor.constraint(
        greaterThanOrEqualTo: contentView.leadingAnchor,
        constant: 24
      ),
      messageStack.trailingAnchor.constraint(
        lessThanOrEqualTo: contentView.trailingAnchor,
        constant: -24
      ),
    ])
  }

  public override func applyTheme() {
    super.applyTheme()
    guard isViewLoaded else { return }
    searchField.theme = theme
    refreshButton.theme = theme
    settingsButton.theme = theme
    messageLabel.textColor = theme.colors.grayText
    for card in cards.values { card.apply(theme: theme) }
  }

  // MARK: - Loading

  private func reload(forceRefresh: Bool) {
    guard !isLoading else { return }
    isLoading = true
    // TODO: localize once a String Catalog is in place.
    showMessage("Looking for windows…", showsSettings: false)
    Task { [weak self] in
      guard let self else { return }
      do {
        let sources = try await self.windowStreams.availableSources(forceRefresh: forceRefresh)
        self.isLoading = false
        self.sources = sources
        if forceRefresh { self.thumbnails.removeAll() }
        if let selectedID = self.selectedID,
          !sources.contains(where: { $0.id == selectedID })
        {
          // The window the user had highlighted closed while the sheet was up.
          self.selectedID = nil
        }
        self.rebuildList()
      } catch {
        self.isLoading = false
        self.sources = []
        self.rebuildList()
        self.showMessage(
          """
          Mosaic needs Screen Recording permission to list other apps' windows.

          Allow it below — or enable Mosaic under Privacy & Security → Screen \
          Recording. The grant usually only takes effect after Mosaic is quit \
          and reopened.
          """,
          showsSettings: true
        )
      }
    }
  }

  private func showMessage(_ text: String, showsSettings: Bool) {
    messageLabel.stringValue = text
    settingsButton.isHidden = !showsSettings
    messageStack.isHidden = false
    scrollView.isHidden = true
  }

  private func hideMessage() {
    messageStack.isHidden = true
    scrollView.isHidden = false
  }

  // MARK: - List

  private func rebuildList() {
    for view in listStack.arrangedSubviews {
      listStack.removeArrangedSubview(view)
      view.removeFromSuperview()
    }
    cards.removeAll()

    let filtered = WindowStreamCatalog.filter(sources, query: searchField.text)
    guard !filtered.isEmpty else {
      // TODO: localize once a String Catalog is in place.
      showMessage(
        sources.isEmpty
          ? "No other app windows are open right now."
          : "No window matches “\(searchField.text)”.",
        showsSettings: false
      )
      refreshConfirmState()
      return
    }
    hideMessage()

    for group in WindowStreamCatalog.grouped(filtered) {
      let header = makeSectionHeader(for: group)
      listStack.addArrangedSubview(header)
      header.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true

      let flow = WindowPickerFlowView(frame: .zero)
      for source in group.windows {
        let card = WindowPickerCardView(source: source, theme: theme)
        card.isPicked = source.id == selectedID
        card.image = thumbnails[source.id]
        card.onSelect = { [weak self] in self?.select(source.id) }
        card.onActivate = { [weak self] in
          self?.select(source.id)
          self?.submit()
        }
        flow.addCard(card)
        cards[source.id] = card
        loadThumbnailIfNeeded(for: source)
      }
      listStack.addArrangedSubview(flow)
      flow.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true
    }
    refreshConfirmState()
  }

  private func makeSectionHeader(for group: WindowStreamGroup) -> NSView {
    let icon = NSImageView(frame: .zero)
    icon.image = group.windows.first.flatMap {
      NSRunningApplication(processIdentifier: $0.processIdentifier)?.icon
    }
    icon.imageScaling = .scaleProportionallyDown
    icon.translatesAutoresizingMaskIntoConstraints = false

    let label = NSTextField(labelWithString: group.applicationName)
    label.font = .systemFont(ofSize: 12, weight: .semibold)
    label.textColor = theme.colors.grayText
    label.translatesAutoresizingMaskIntoConstraints = false

    let container = NSView(frame: .zero)
    container.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(icon)
    container.addSubview(label)
    NSLayoutConstraint.activate([
      icon.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      icon.centerYAnchor.constraint(equalTo: container.centerYAnchor),
      icon.widthAnchor.constraint(equalToConstant: 16),
      icon.heightAnchor.constraint(equalToConstant: 16),
      label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
      label.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor),
      label.centerYAnchor.constraint(equalTo: container.centerYAnchor),
      container.heightAnchor.constraint(equalToConstant: 18),
    ])
    return container
  }

  private func loadThumbnailIfNeeded(for source: WindowStreamSource) {
    guard thumbnails[source.id] == nil else { return }
    Task { [weak self] in
      guard let self else { return }
      guard let image = await self.windowStreams.thumbnail(for: source) else { return }
      self.thumbnails[source.id] = image
      self.cards[source.id]?.image = image
    }
  }

  private func select(_ id: WindowStreamSource.ID) {
    selectedID = id
    for (cardID, card) in cards {
      card.isPicked = cardID == id
    }
    refreshConfirmState()
  }

  private func refreshConfirmState() {
    confirmButton?.isEnabled = selectedID != nil
  }

  private func submit() {
    guard let selectedID,
      let source = sources.first(where: { $0.id == selectedID })
    else { return }
    onPicked(source)
  }
}

/// Lays cards out in rows, wrapping at the available width.
///
/// `NSStackView` cannot wrap, and `NSCollectionView` is a lot of machinery for
/// one sheet's worth of cards.
@MainActor
final class WindowPickerFlowView: NSView {
  private var cards: [WindowPickerCardView] = []
  private var heightConstraint: NSLayoutConstraint?

  static let cardSize = NSSize(width: 196, height: 146)
  static let spacing: CGFloat = 12

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    translatesAutoresizingMaskIntoConstraints = false
    let height = heightAnchor.constraint(equalToConstant: Self.cardSize.height)
    height.priority = .defaultHigh
    height.isActive = true
    heightConstraint = height
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool { true }

  func addCard(_ card: WindowPickerCardView) {
    cards.append(card)
    card.translatesAutoresizingMaskIntoConstraints = true
    addSubview(card)
    needsLayout = true
  }

  /// How many rows `count` cards take at `width`. Pulled out so the height is
  /// decided in one place and can be reasoned about without laying out.
  static func rowCount(forCards count: Int, width: CGFloat) -> Int {
    guard count > 0 else { return 0 }
    let perRow = max(1, Int((width + spacing) / (cardSize.width + spacing)))
    return Int(ceil(Double(count) / Double(perRow)))
  }

  override func layout() {
    super.layout()
    let width = bounds.width
    guard width > 0 else { return }
    let perRow = max(1, Int((width + Self.spacing) / (Self.cardSize.width + Self.spacing)))
    for (index, card) in cards.enumerated() {
      let row = index / perRow
      let column = index % perRow
      card.frame = NSRect(
        x: CGFloat(column) * (Self.cardSize.width + Self.spacing),
        y: CGFloat(row) * (Self.cardSize.height + Self.spacing),
        width: Self.cardSize.width,
        height: Self.cardSize.height
      )
    }
    let rows = Self.rowCount(forCards: cards.count, width: width)
    let height =
      rows == 0
      ? 0
      : CGFloat(rows) * Self.cardSize.height + CGFloat(rows - 1) * Self.spacing
    if heightConstraint?.constant != height {
      heightConstraint?.constant = height
    }
  }
}

/// One window in the picker: its picture, its title, and whether it is the one
/// about to be shown.
@MainActor
final class WindowPickerCardView: NSView {
  var onSelect: (() -> Void)?
  /// Double-click: pick it and close the sheet.
  var onActivate: (() -> Void)?

  var isPicked = false {
    didSet {
      guard isPicked != oldValue else { return }
      refresh()
    }
  }

  var image: CGImage? {
    didSet { imageLayer.contents = image }
  }

  private let source: WindowStreamSource
  private var theme: MosaicTheme
  private var isHovered = false
  private let preview = NSView(frame: .zero)
  private let imageLayer = CALayer()
  private let titleLabel = NSTextField(labelWithString: "")
  private let subtitleLabel = NSTextField(labelWithString: "")

  init(source: WindowStreamSource, theme: MosaicTheme) {
    self.source = source
    self.theme = theme
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = theme.cornerRadiusSmall
    layer?.masksToBounds = true

    preview.wantsLayer = true
    preview.layer?.cornerRadius = theme.cornerRadiusSmall
    preview.layer?.masksToBounds = true
    imageLayer.contentsGravity = .resizeAspect
    preview.layer?.addSublayer(imageLayer)
    preview.translatesAutoresizingMaskIntoConstraints = false
    addSubview(preview)

    titleLabel.stringValue = source.windowTitle.isEmpty ? source.applicationName : source.windowTitle
    titleLabel.font = .systemFont(ofSize: 11, weight: .medium)
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.maximumNumberOfLines = 1
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)

    subtitleLabel.stringValue =
      source.width > 0 ? "\(Int(source.width))×\(Int(source.height))" : source.applicationName
    subtitleLabel.font = theme.fontCaption
    subtitleLabel.lineBreakMode = .byTruncatingTail
    subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(subtitleLabel)

    NSLayoutConstraint.activate([
      preview.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
      preview.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
      preview.topAnchor.constraint(equalTo: topAnchor, constant: 6),
      preview.heightAnchor.constraint(equalToConstant: 100),

      titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
      titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
      titleLabel.topAnchor.constraint(equalTo: preview.bottomAnchor, constant: 6),

      subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
      subtitleLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
      subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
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
    setAccessibilityLabel(source.displayName)
    toolTip = source.displayName
    refresh()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func layout() {
    super.layout()
    imageLayer.frame = preview.bounds
  }

  func apply(theme: MosaicTheme) {
    self.theme = theme
    refresh()
  }

  private func refresh() {
    withEffectiveAppearance {
      layer?.backgroundColor =
        (isPicked ? theme.colors.selectedFill : isHovered ? theme.colors.hoverFill : .clear).cgColor
      layer?.borderWidth = isPicked ? 2 : 1
      layer?.borderColor = (isPicked ? theme.colors.accent : theme.colors.subtleBorder).cgColor
      preview.layer?.backgroundColor = theme.colors.controlTrack.cgColor
    }
    titleLabel.textColor = theme.colors.text
    subtitleLabel.textColor = theme.colors.tertiaryText
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refresh()
  }

  override func mouseEntered(with event: NSEvent) {
    isHovered = true
    refresh()
    MosaicHoverLift.apply(to: self, lifted: true)
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    refresh()
    MosaicHoverLift.apply(to: self, lifted: false)
  }

  override func mouseDown(with event: NSEvent) {
    if event.clickCount >= 2 {
      onActivate?()
    } else {
      onSelect?()
    }
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
