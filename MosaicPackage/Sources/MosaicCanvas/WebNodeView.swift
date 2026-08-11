import AppKit
import MosaicComponents
import MosaicCore
import WebKit

/// Web tile: a real page on the canvas.
///
/// Thin like the terminal and window-stream tiles — the page itself lives in
/// `WebSessionStore`, and this shell only borrows it. Culling and tier changes
/// rebuild the shell without reloading the page.
///
/// `node.content` is the homepage: what the user or an agent set. Following a
/// link moves only the session; the address bar shows where the page is now,
/// and typing Return in it rewrites the homepage.
@MainActor
final class WebNodeView: NSView {
  var onRequestToggleMaximize: (() -> Void)?
  var onRequestClose: (() -> Void)?
  var onRequestSettings: (() -> Void)?
  /// Address bar Return: the durable homepage is about to change.
  var onAddressSubmitted: ((WebAddress) -> Void)?
  /// Esc from the page or the address bar — hand the keyboard back to the canvas.
  var onEndEditing: (() -> Void)?

  private(set) var nodeID: CanvasNodeID
  private var tier: NodeRenderTier
  private var theme: MosaicTheme
  private var isSelected = false
  private var isMaximized = false
  private let sessions: WebSessionStore

  private let titleLabel = NSTextField(labelWithString: "")
  private let shortcutBadge = NSTextField(labelWithString: "")
  private let reloadButton = TileTitleBarButton(
    systemImage: "arrow.clockwise",
    accessibilityLabel: "Reload Page"
  )
  private let settingsButton = TileTitleBarButton(
    systemImage: "gearshape",
    accessibilityLabel: "Tile Settings"
  )
  private let maximizeButton = TileTitleBarButton(
    systemImage: "arrow.up.left.and.arrow.down.right",
    accessibilityLabel: "Maximize"
  )
  private let closeButton = TileTitleBarButton(
    systemImage: "xmark",
    accessibilityLabel: "Close",
    hoverTint: NSColor.systemRed
  )

  private let backButton = TileTitleBarButton(
    systemImage: "chevron.left",
    accessibilityLabel: "Back"
  )
  private let forwardButton = TileTitleBarButton(
    systemImage: "chevron.right",
    accessibilityLabel: "Forward"
  )
  private let lockIcon = NSImageView(frame: .zero)
  private let addressField = WebAddressField(frame: .zero)
  private let addressBar = NSView(frame: .zero)

  private let pageHost = NSView(frame: .zero)
  private let snapshotView = NSImageView(frame: .zero)
  private let placeholderStack = NSStackView()
  private let placeholderIcon = NSImageView(frame: .zero)
  private let placeholderLabel = NSTextField(labelWithString: "")

  private var homepage: WebAddress?
  private var status: WebSessionStore.Status = .blank
  private var pageState = WebSessionStore.PageState()
  private weak var attachedPage: WKWebView?
  private var isObserving = false
  /// The field is being typed in; do not clobber it with navigation updates.
  private var addressFieldIsEditing = false

  private let padding: CGFloat = 12
  private let titleToBody: CGFloat = 6
  private let addressBarHeight: CGFloat = 24
  private let titleBarButtonSize: CGFloat = 18
  private let maximizedTitleBarButtonSize: CGFloat = 24
  private var titleBarButtonSizeConstraints: [NSLayoutConstraint] = []
  private var reloadWidthConstraint: NSLayoutConstraint?
  private var addressBarHeightConstraint: NSLayoutConstraint?

  init(
    node: CanvasNode,
    tier: NodeRenderTier,
    theme: MosaicTheme,
    sessions: WebSessionStore
  ) {
    self.nodeID = node.id
    self.tier = tier
    self.theme = theme
    self.sessions = sessions
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = 10
    layer?.masksToBounds = true

    buildChrome()
    apply(node: node, tier: tier, theme: theme, isSelected: false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool { true }

  deinit {
    MainActor.assumeIsolated {
      detachPage()
      sessions.deactivate(nodeID, from: self)
      sessions.observe(nodeID, from: self, with: nil)
    }
  }

  private func buildChrome() {
    titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.maximumNumberOfLines = 1
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)

    shortcutBadge.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
    shortcutBadge.setContentCompressionResistancePriority(.required, for: .horizontal)
    shortcutBadge.translatesAutoresizingMaskIntoConstraints = false
    addSubview(shortcutBadge)

    for button in [reloadButton, settingsButton, maximizeButton, closeButton] {
      button.translatesAutoresizingMaskIntoConstraints = false
      addSubview(button)
    }
    reloadButton.onActivate = { [weak self] in
      guard let self else { return }
      self.sessions.reload(self.nodeID)
    }
    settingsButton.onActivate = { [weak self] in self?.onRequestSettings?() }
    maximizeButton.onActivate = { [weak self] in self?.onRequestToggleMaximize?() }
    closeButton.onActivate = { [weak self] in self?.onRequestClose?() }

    addressBar.translatesAutoresizingMaskIntoConstraints = false
    addressBar.wantsLayer = true
    addressBar.layer?.cornerRadius = 6
    addressBar.layer?.masksToBounds = true
    addSubview(addressBar)

    for button in [backButton, forwardButton] {
      button.translatesAutoresizingMaskIntoConstraints = false
      addressBar.addSubview(button)
    }
    backButton.onActivate = { [weak self] in
      guard let self, self.pageState.canGoBack else { return }
      self.sessions.goBack(self.nodeID)
    }
    forwardButton.onActivate = { [weak self] in
      guard let self, self.pageState.canGoForward else { return }
      self.sessions.goForward(self.nodeID)
    }

    lockIcon.imageScaling = .scaleProportionallyUpOrDown
    lockIcon.symbolConfiguration = .init(pointSize: 10, weight: .medium)
    lockIcon.translatesAutoresizingMaskIntoConstraints = false
    addressBar.addSubview(lockIcon)

    addressField.translatesAutoresizingMaskIntoConstraints = false
    addressField.placeholderString = "Search or enter address"
    addressField.onCommit = { [weak self] text in self?.submitAddress(text) }
    addressField.onBeginEditing = { [weak self] in self?.addressFieldIsEditing = true }
    addressField.onEndEditing = { [weak self] in
      self?.addressFieldIsEditing = false
      self?.refreshAddressField()
    }
    addressField.onCancel = { [weak self] in self?.cancelAddressEditing() }
    addressBar.addSubview(addressField)

    pageHost.translatesAutoresizingMaskIntoConstraints = false
    pageHost.wantsLayer = true
    pageHost.layer?.cornerRadius = 6
    pageHost.layer?.masksToBounds = true
    addSubview(pageHost)

    snapshotView.imageScaling = .scaleProportionallyUpOrDown
    snapshotView.translatesAutoresizingMaskIntoConstraints = false
    pageHost.addSubview(snapshotView)

    placeholderIcon.imageScaling = .scaleProportionallyUpOrDown
    placeholderIcon.symbolConfiguration = .init(pointSize: 22, weight: .regular)
    placeholderLabel.font = .systemFont(ofSize: 11, weight: .medium)
    placeholderLabel.alignment = .center
    placeholderLabel.lineBreakMode = .byTruncatingTail
    placeholderLabel.maximumNumberOfLines = 2

    placeholderStack.orientation = .vertical
    placeholderStack.alignment = .centerX
    placeholderStack.spacing = 8
    placeholderStack.translatesAutoresizingMaskIntoConstraints = false
    placeholderStack.addArrangedSubview(placeholderIcon)
    placeholderStack.addArrangedSubview(placeholderLabel)
    pageHost.addSubview(placeholderStack)

    let reloadWidth = reloadButton.widthAnchor.constraint(equalToConstant: titleBarButtonSize)
    reloadWidthConstraint = reloadWidth
    let addressHeight = addressBar.heightAnchor.constraint(equalToConstant: addressBarHeight)
    addressBarHeightConstraint = addressHeight

    NSLayoutConstraint.activate([
      titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: padding),

      shortcutBadge.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
      shortcutBadge.firstBaselineAnchor.constraint(equalTo: titleLabel.firstBaselineAnchor),
      shortcutBadge.trailingAnchor.constraint(
        lessThanOrEqualTo: reloadButton.leadingAnchor,
        constant: -8
      ),

      closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
      closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      maximizeButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -2),
      maximizeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      settingsButton.trailingAnchor.constraint(equalTo: maximizeButton.leadingAnchor, constant: -2),
      settingsButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      reloadButton.trailingAnchor.constraint(equalTo: settingsButton.leadingAnchor, constant: -2),
      reloadButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      reloadWidth,
      reloadButton.heightAnchor.constraint(equalTo: reloadButton.widthAnchor),

      addressBar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      addressBar.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      addressBar.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: titleToBody),
      addressHeight,

      backButton.leadingAnchor.constraint(equalTo: addressBar.leadingAnchor, constant: 4),
      backButton.centerYAnchor.constraint(equalTo: addressBar.centerYAnchor),
      backButton.widthAnchor.constraint(equalToConstant: 16),
      backButton.heightAnchor.constraint(equalToConstant: 16),

      forwardButton.leadingAnchor.constraint(equalTo: backButton.trailingAnchor, constant: 2),
      forwardButton.centerYAnchor.constraint(equalTo: addressBar.centerYAnchor),
      forwardButton.widthAnchor.constraint(equalToConstant: 16),
      forwardButton.heightAnchor.constraint(equalToConstant: 16),

      lockIcon.leadingAnchor.constraint(equalTo: forwardButton.trailingAnchor, constant: 4),
      lockIcon.centerYAnchor.constraint(equalTo: addressBar.centerYAnchor),
      lockIcon.widthAnchor.constraint(equalToConstant: 12),
      lockIcon.heightAnchor.constraint(equalToConstant: 12),

      addressField.leadingAnchor.constraint(equalTo: lockIcon.trailingAnchor, constant: 4),
      addressField.trailingAnchor.constraint(equalTo: addressBar.trailingAnchor, constant: -6),
      addressField.centerYAnchor.constraint(equalTo: addressBar.centerYAnchor),
      addressField.heightAnchor.constraint(equalToConstant: 18),

      pageHost.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      pageHost.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      pageHost.topAnchor.constraint(equalTo: addressBar.bottomAnchor, constant: 6),
      pageHost.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding),

      snapshotView.leadingAnchor.constraint(equalTo: pageHost.leadingAnchor),
      snapshotView.trailingAnchor.constraint(equalTo: pageHost.trailingAnchor),
      snapshotView.topAnchor.constraint(equalTo: pageHost.topAnchor),
      snapshotView.bottomAnchor.constraint(equalTo: pageHost.bottomAnchor),

      placeholderStack.centerXAnchor.constraint(equalTo: pageHost.centerXAnchor),
      placeholderStack.centerYAnchor.constraint(equalTo: pageHost.centerYAnchor),
      placeholderStack.leadingAnchor.constraint(
        greaterThanOrEqualTo: pageHost.leadingAnchor,
        constant: 8
      ),
      placeholderStack.trailingAnchor.constraint(
        lessThanOrEqualTo: pageHost.trailingAnchor,
        constant: -8
      ),
    ])
    titleBarButtonSizeConstraints = [settingsButton, maximizeButton, closeButton].flatMap {
      button in
      [
        button.widthAnchor.constraint(equalToConstant: titleBarButtonSize),
        button.heightAnchor.constraint(equalToConstant: titleBarButtonSize),
      ]
    }
    NSLayoutConstraint.activate(titleBarButtonSizeConstraints)
  }

  // MARK: - Model

  func apply(
    node: CanvasNode,
    tier: NodeRenderTier,
    theme: MosaicTheme,
    isSelected: Bool,
    isMaximized: Bool = false
  ) {
    if nodeID != node.id {
      detachPage()
      sessions.deactivate(nodeID, from: self)
      sessions.observe(nodeID, from: self, with: nil)
      isObserving = false
      addressFieldIsEditing = false
      status = .blank
      pageState = WebSessionStore.PageState()
    }
    let isNewNode = nodeID != node.id
    nodeID = node.id
    self.tier = tier
    self.theme = theme
    self.isSelected = isSelected
    self.isMaximized = isMaximized
    homepage = WebAddress(content: node.content)

    titleLabel.stringValue = node.title
    shortcutBadge.stringValue = node.shortcutDigit.map { "⌘\($0)" } ?? ""

    let isThumbnail = tier == .thumbnail
    let hasPage = sessions.hasLoadedPage(for: node.id)
    settingsButton.isHidden = isThumbnail
    maximizeButton.isHidden = isThumbnail
    closeButton.isHidden = isThumbnail
    shortcutBadge.isHidden = isThumbnail
    addressBar.isHidden = isThumbnail
    addressBarHeightConstraint?.constant = isThumbnail ? 0 : addressBarHeight

    let canReload = hasPage && !isThumbnail
    reloadButton.isHidden = !canReload
    reloadWidthConstraint?.constant = canReload
      ? (isMaximized ? maximizedTitleBarButtonSize : titleBarButtonSize)
      : 0

    let buttonSize = isMaximized ? maximizedTitleBarButtonSize : titleBarButtonSize
    for constraint in titleBarButtonSizeConstraints {
      constraint.constant = buttonSize
    }
    reloadButton.setProminent(isMaximized)
    settingsButton.setProminent(isMaximized)
    maximizeButton.setProminent(isMaximized)
    closeButton.setProminent(isMaximized)
    maximizeButton.setSystemImage(
      isMaximized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
      accessibilityLabel: isMaximized ? "Restore" : "Maximize"
    )

    addressField.isEditable = WebPolicy.editsAddress(for: tier)
    addressField.isEnabled = !isThumbnail

    if isNewNode || !isObserving {
      startObserving()
    }

    // Homepage rewritten from outside (agent, undo, or a sibling address-bar
    // submit that already opened the page): re-navigate only when the store's
    // recorded homepage disagrees.
    if let homepage, sessions.homepage(for: node.id) != homepage {
      if hasPage || tier == .live {
        openHomepage(homepage)
      }
    } else if let homepage, tier == .live, !hasPage {
      openHomepage(homepage)
    }

    sessions.activate(node.id, tier: tier, isFocused: tier == .live)
    status = sessions.status(for: node.id)
    pageState = sessions.state(for: node.id)
    syncPageAttachment()
    refreshAddressField()
    refreshNavButtons()
    refreshPlaceholder()
    applyColors()
    restoreFirstResponderIfNeeded()
  }

  private func startObserving() {
    isObserving = true
    sessions.observe(
      nodeID,
      from: self,
      with: WebSessionStore.Observer { [weak self] status, state in
        guard let self else { return }
        self.status = status
        self.pageState = state
        self.syncPageAttachment()
        self.refreshAddressField()
        self.refreshNavButtons()
        self.refreshPlaceholder()
      }
    )
  }

  private func openHomepage(_ address: WebAddress) {
    let size = pageHost.bounds.size
    let initial = size.width > 1 && size.height > 1
      ? size
      : CGSize(width: 480, height: 320)
    let webView = sessions.open(nodeID, address: address, initialSize: initial)
    attach(webView)
  }

  private func submitAddress(_ text: String) {
    guard let address = WebAddress(text) else { return }
    addressFieldIsEditing = false
    openHomepage(address)
    onAddressSubmitted?(address)
    // Prefer the page after a successful go — like a browser.
    if let page = attachedPage {
      window?.makeFirstResponder(page)
    }
  }

  private func cancelAddressEditing() {
    addressFieldIsEditing = false
    refreshAddressField()
    window?.makeFirstResponder(attachedPage ?? enclosingCanvas ?? window?.contentView)
    if attachedPage == nil {
      onEndEditing?()
    }
  }

  // MARK: - Page attachment

  private func syncPageAttachment() {
    let mayRender = sessions.mayRender(nodeID) && WebPolicy.rendersPage(for: tier)
    if mayRender, let page = sessions.page(for: nodeID) {
      attach(page)
      snapshotView.isHidden = true
      snapshotView.image = nil
    } else {
      detachPage()
      if tier == .thumbnail || status == .suspended {
        snapshotView.image = sessions.snapshot(for: nodeID)
        snapshotView.isHidden = snapshotView.image == nil
      } else {
        snapshotView.isHidden = true
        snapshotView.image = nil
      }
    }
  }

  private func attach(_ webView: WKWebView) {
    if attachedPage === webView, webView.superview === pageHost { return }
    detachPage()
    webView.translatesAutoresizingMaskIntoConstraints = true
    webView.autoresizingMask = [.width, .height]
    webView.frame = pageHost.bounds
    webView.layer?.cornerRadius = 6
    webView.layer?.masksToBounds = true
    pageHost.addSubview(webView, positioned: .below, relativeTo: placeholderStack)
    attachedPage = webView
  }

  private func detachPage() {
    guard let page = attachedPage else { return }
    if page.superview === pageHost {
      page.removeFromSuperview()
    }
    attachedPage = nil
  }

  // MARK: - Address / chrome state

  private func refreshAddressField() {
    guard !addressFieldIsEditing else { return }
    if !pageState.currentURL.isEmpty {
      addressField.stringValue = displayURL(pageState.currentURL)
    } else if let homepage {
      addressField.stringValue = homepage.url.absoluteString
    } else {
      addressField.stringValue = ""
    }

    let secure: Bool
    if let url = URL(string: pageState.currentURL), let scheme = url.scheme?.lowercased() {
      secure = scheme == "https"
    } else {
      secure = homepage?.isSecure ?? false
    }
    let symbol = secure ? "lock.fill" : "globe"
    lockIcon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
  }

  private func displayURL(_ absolute: String) -> String {
    guard let url = URL(string: absolute) else { return absolute }
    return url.absoluteString
  }

  private func refreshNavButtons() {
    let hasPage = sessions.hasLoadedPage(for: nodeID)
    let canBack = hasPage && pageState.canGoBack
    let canForward = hasPage && pageState.canGoForward
    backButton.alphaValue = canBack ? 1 : 0.35
    forwardButton.alphaValue = canForward ? 1 : 0.35
  }

  struct Placeholder: Equatable {
    var symbol: String
    var message: String
  }

  static func placeholder(
    status: WebSessionStore.Status,
    homepage: WebAddress?,
    hasPage: Bool
  ) -> Placeholder? {
    if hasPage {
      switch status {
      case .failed(let message):
        return Placeholder(symbol: "exclamationmark.triangle", message: message)
      case .interrupted:
        return Placeholder(
          symbol: "arrow.clockwise",
          message: "Page stopped. It will reload when you look again."
        )
      case .loading where homepage != nil:
        return Placeholder(symbol: "globe", message: "Loading…")
      default:
        return nil
      }
    }
    switch status {
    case .failed(let message):
      return Placeholder(symbol: "exclamationmark.triangle", message: message)
    case .loading:
      return Placeholder(symbol: "globe", message: "Loading…")
    default:
      if homepage == nil {
        return Placeholder(
          symbol: "globe",
          message: "Put a page on the canvas."
        )
      }
      return Placeholder(symbol: "globe", message: "Open to load this page.")
    }
  }

  private func refreshPlaceholder() {
    // Once WebKit is on screen, the page itself is the progress indicator —
    // only failures and a dead content process still need a cover.
    if attachedPage != nil {
      switch status {
      case .failed, .interrupted:
        break
      default:
        placeholderStack.isHidden = true
        return
      }
    }

    guard
      let placeholder = Self.placeholder(
        status: status,
        homepage: homepage,
        hasPage: sessions.hasLoadedPage(for: nodeID)
      )
    else {
      placeholderStack.isHidden = true
      return
    }
    placeholderStack.isHidden = false
    placeholderIcon.image = NSImage(
      systemSymbolName: placeholder.symbol,
      accessibilityDescription: nil
    )
    placeholderLabel.stringValue = placeholder.message
    let compact = pageHost.bounds.height < 80 || pageHost.bounds.width < 140
    placeholderLabel.isHidden = compact
  }

  // MARK: - Input

  override func hitTest(_ point: NSPoint) -> NSView? {
    let local = convert(point, from: superview)
    if settingsButton.frame.contains(local) || maximizeButton.frame.contains(local)
      || closeButton.frame.contains(local)
      || (!reloadButton.isHidden && reloadButton.frame.contains(local))
    {
      return super.hitTest(point)
    }
    if !addressBar.isHidden, addressBar.frame.contains(local) {
      return super.hitTest(point)
    }
    if titleBarRect.contains(local) { return nil }
    if !isMaximized, resizeHandleRect.contains(local) { return nil }
    guard tier == .live, WebPolicy.takesInput(for: tier) else { return nil }
    return super.hitTest(point) ?? (bounds.contains(local) ? self : nil)
  }

  private var titleBarRect: NSRect {
    NSRect(x: 0, y: 0, width: bounds.width, height: titleLabel.frame.maxY + titleToBody)
  }

  private var resizeHandleRect: NSRect {
    NSRect(x: bounds.maxX - 16, y: bounds.maxY - 16, width: 16, height: 16)
  }

  func beginEditing() {
    if sessions.hasLoadedPage(for: nodeID), let page = attachedPage ?? sessions.page(for: nodeID) {
      if page.superview !== pageHost {
        attach(page)
      }
      window?.makeFirstResponder(page)
    } else if WebPolicy.editsAddress(for: tier) {
      addressField.focus()
    }
  }

  private func restoreFirstResponderIfNeeded() {
    guard tier == .live,
      let window,
      let page = attachedPage,
      window.firstResponder !== page,
      window.firstResponder !== addressField.field,
      !(window.firstResponder is NSText)
    else { return }
    // Keep the page keyboard when focus returns to the tile, unless the
    // address field or some other field already has it.
    if sessions.hasLoadedPage(for: nodeID), WebPolicy.takesInput(for: tier) {
      window.makeFirstResponder(page)
    }
  }

  private var enclosingCanvas: NSView? {
    var view: NSView? = superview
    while let current = view {
      if String(describing: type(of: current)).contains("InfiniteCanvas") {
        return current
      }
      view = current.superview
    }
    return nil
  }

  // MARK: - Layout / appearance

  override func layout() {
    super.layout()
    if let page = attachedPage {
      page.frame = pageHost.bounds
    }
    refreshPlaceholder()
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    applyColors()
  }

  private func applyColors() {
    withEffectiveAppearance {
      layer?.backgroundColor = theme.colors.background.cgColor
      switch tier {
      case .thumbnail:
        layer?.borderWidth = isSelected ? 2 : 1
        layer?.borderColor =
          (isSelected ? theme.colors.accent : theme.colors.subtleBorder).cgColor
      case .preview:
        layer?.borderWidth = isSelected ? 2 : 1
        layer?.borderColor = (isSelected ? theme.colors.accent : theme.colors.border).cgColor
      case .live:
        layer?.borderWidth = 2
        layer?.borderColor = theme.colors.accent.cgColor
      }
      pageHost.layer?.backgroundColor = theme.colors.controlTrack.cgColor
      addressBar.layer?.backgroundColor = theme.colors.controlTrack.cgColor
    }
    titleLabel.textColor = theme.colors.text
    shortcutBadge.textColor = theme.colors.tertiaryText
    placeholderLabel.textColor = theme.colors.grayText
    placeholderIcon.contentTintColor = theme.colors.tertiaryText
    lockIcon.contentTintColor = theme.colors.tertiaryText
    addressField.apply(theme: theme)
    reloadButton.apply(tint: theme.colors.grayText)
    settingsButton.apply(tint: theme.colors.grayText)
    maximizeButton.apply(tint: theme.colors.grayText)
    closeButton.apply(tint: theme.colors.grayText)
    backButton.apply(tint: theme.colors.grayText)
    forwardButton.apply(tint: theme.colors.grayText)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyColors()
  }
}

// MARK: - Address field

/// Compact single-line field for the tile address bar. `MosaicTextField` is the
/// sheet control (34pt); this is the 18pt strip that sits under the title.
@MainActor
final class WebAddressField: NSView, NSTextFieldDelegate {
  var onCommit: ((String) -> Void)?
  var onBeginEditing: (() -> Void)?
  var onEndEditing: (() -> Void)?
  var onCancel: (() -> Void)?

  var stringValue: String {
    get { field.stringValue }
    set { field.stringValue = newValue }
  }

  var placeholderString: String = "" {
    didSet { field.placeholderString = placeholderString }
  }

  var isEditable: Bool = true {
    didSet {
      field.isEditable = isEditable
      field.isSelectable = true
    }
  }

  var isEnabled: Bool = true {
    didSet { field.isEnabled = isEnabled }
  }

  fileprivate let field = NSTextField(string: "")

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    field.isBordered = false
    field.isBezeled = false
    field.drawsBackground = false
    field.focusRingType = .none
    field.font = .systemFont(ofSize: 11, weight: .regular)
    field.lineBreakMode = .byTruncatingMiddle
    field.delegate = self
    field.translatesAutoresizingMaskIntoConstraints = false
    addSubview(field)
    NSLayoutConstraint.activate([
      field.leadingAnchor.constraint(equalTo: leadingAnchor),
      field.trailingAnchor.constraint(equalTo: trailingAnchor),
      field.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(theme: MosaicTheme) {
    field.textColor = theme.colors.text
    field.placeholderAttributedString = NSAttributedString(
      string: placeholderString,
      attributes: [
        .foregroundColor: theme.colors.tertiaryText,
        .font: NSFont.systemFont(ofSize: 11, weight: .regular),
      ]
    )
  }

  @discardableResult
  func focus() -> Bool {
    window?.makeFirstResponder(field) ?? false
  }

  func controlTextDidBeginEditing(_ obj: Notification) {
    onBeginEditing?()
  }

  func controlTextDidEndEditing(_ obj: Notification) {
    onEndEditing?()
  }

  func control(
    _ control: NSControl,
    textView: NSTextView,
    doCommandBy commandSelector: Selector
  ) -> Bool {
    if commandSelector == #selector(NSResponder.insertNewline(_:)) {
      onCommit?(field.stringValue)
      return true
    }
    if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
      onCancel?()
      return true
    }
    return false
  }
}
