import AppKit
import os

private let menuLogger = Logger(
  subsystem: "com.stareraadaspace.mosaic",
  category: "ContextMenu"
)

// MARK: - Model

public struct MosaicContextMenuItem: Equatable, Identifiable, Sendable {
  public enum Accessory: Equatable, Sendable {
    case none
    case chevron
    case external
  }

  public var id: String
  public var title: String
  public var systemImage: String?
  public var isEnabled: Bool
  public var accessory: Accessory

  public init(
    id: String,
    title: String,
    systemImage: String? = nil,
    isEnabled: Bool = true,
    accessory: Accessory = .none
  ) {
    self.id = id
    self.title = title
    self.systemImage = systemImage
    self.isEnabled = isEnabled
    self.accessory = accessory
  }
}

public enum MosaicContextMenuEntry: Equatable, Identifiable, Sendable {
  case section(String)
  case item(MosaicContextMenuItem)
  case separator

  public var id: String {
    switch self {
    case let .section(title): "section:\(title)"
    case let .item(item): "item:\(item.id)"
    case .separator: "separator"
    }
  }

  public var item: MosaicContextMenuItem? {
    if case let .item(item) = self { return item }
    return nil
  }
}

// MARK: - Presentation

/// Floating menu styled after Telegram macOS / TGUIKit AppMenu:
/// opaque rounded panel, icon + label rows, thin separators, quiet hover.
@MainActor
public enum MosaicContextMenu {
  private static var active: MosaicContextMenuController?

  public static func present(
    entries: [MosaicContextMenuEntry],
    showsSearch: Bool = false,
    searchPlaceholder: String = "Filter…",
    theme: MosaicTheme = .standard,
    relativeTo view: NSView,
    event: NSEvent,
    onSelect: @escaping (String) -> Void,
    onDismiss: (() -> Void)? = nil
  ) {
    dismiss()

    guard let hostWindow = view.window else {
      menuLogger.error("present: anchor view has no window; menu not shown")
      return
    }
    menuLogger.notice("present: \(entries.count) entries")

    let controller = MosaicContextMenuController(
      entries: entries,
      showsSearch: showsSearch,
      searchPlaceholder: searchPlaceholder,
      theme: theme,
      hostWindow: hostWindow,
      onSelect: { id in
        onSelect(id)
        dismiss()
      },
      onDismiss: {
        active = nil
        onDismiss?()
      }
    )
    active = controller
    controller.show(relativeTo: view, event: event)
  }

  public static func dismiss() {
    active?.close()
    active = nil
  }
}

// MARK: - Controller / Window

/// Borderless windows refuse key status by default, which would leave the menu
/// deaf to Esc/arrow keys and the optional search field. This subclass opts in.
@MainActor
private final class MosaicContextMenuPanel: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
}

@MainActor
private final class MosaicContextMenuController: NSObject, NSWindowDelegate {
  private let panel: NSPanel
  private let content: MosaicContextMenuView
  private weak var hostWindow: NSWindow?
  private var localMonitor: Any?
  private var globalMonitor: Any?
  private var resignActiveObserver: (any NSObjectProtocol)?
  private let onDismiss: () -> Void
  private var didDismiss = false
  /// Ignore dismiss for the opening click cycle.
  private var acceptsDismissEvents = false

  init(
    entries: [MosaicContextMenuEntry],
    showsSearch: Bool,
    searchPlaceholder: String,
    theme: MosaicTheme,
    hostWindow: NSWindow,
    onSelect: @escaping (String) -> Void,
    onDismiss: @escaping () -> Void
  ) {
    self.hostWindow = hostWindow
    self.onDismiss = onDismiss
    self.content = MosaicContextMenuView(
      entries: entries,
      showsSearch: showsSearch,
      searchPlaceholder: searchPlaceholder,
      theme: theme,
      onSelect: onSelect,
      onRequestClose: {}
    )

    let size = content.preferredSize
    self.panel = MosaicContextMenuPanel(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.borderless],
      backing: .buffered,
      defer: false
    )
    super.init()

    content.onRequestClose = { [weak self] in
      self?.close()
    }

    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.isFloatingPanel = true
    panel.level = .popUpMenu
    panel.animationBehavior = .none
    panel.becomesKeyOnlyIfNeeded = false
    panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
    panel.delegate = self
    panel.contentView = content
    panel.setContentSize(size)
    panel.isReleasedWhenClosed = false
  }

  func show(relativeTo view: NSView, event: NSEvent) {
    guard let hostWindow else { return }

    let size = content.preferredSize
    panel.setContentSize(size)

    // Convert click to screen coordinates (bottom-left origin).
    var origin = hostWindow.convertPoint(toScreen: event.locationInWindow)
    origin.y -= size.height
    // Open slightly offset so the cursor sits just outside the top-left edge.
    origin.x += 1
    origin.y -= 1

    if let screen = hostWindow.screen ?? NSScreen.main {
      let visible = screen.visibleFrame
      origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
      origin.y = min(max(origin.y, visible.minY + 8), visible.maxY - size.height - 8)
    }

    panel.setFrame(NSRect(origin: origin, size: size), display: true)

    // Keep the menu tied to the host window so it stays above the canvas.
    if panel.parent == nil {
      hostWindow.addChildWindow(panel, ordered: .above)
    }
    panel.makeKeyAndOrderFront(nil)
    content.becomeActive()

    menuLogger.notice(
      """
      show: frame=\(String(describing: self.panel.frame)) \
      visible=\(self.panel.isVisible) key=\(self.panel.isKeyWindow)
      """
    )

    // The menu should not outlive app activation.
    resignActiveObserver = NotificationCenter.default.addObserver(
      forName: NSApplication.willResignActiveNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        self?.close()
      }
    }

    // Defer dismiss monitors so the opening right-click cannot instantly close us.
    DispatchQueue.main.async { [weak self] in
      guard let self, !self.didDismiss else { return }
      self.acceptsDismissEvents = true
      self.installDismissMonitors()
    }
  }

  private func installDismissMonitors() {
    localMonitor = NSEvent.addLocalMonitorForEvents(
      matching: [.leftMouseDown, .rightMouseDown]
    ) { [weak self] event in
      guard let self, self.acceptsDismissEvents else { return event }
      // Clicks inside the menu stay; anything else dismisses.
      if event.window !== self.panel {
        self.close()
      }
      return event
    }

    globalMonitor = NSEvent.addGlobalMonitorForEvents(
      matching: [.leftMouseDown, .rightMouseDown]
    ) { [weak self] _ in
      guard let self, self.acceptsDismissEvents else { return }
      self.close()
    }
  }

  func close() {
    guard !didDismiss else { return }
    didDismiss = true
    acceptsDismissEvents = false

    if let localMonitor {
      NSEvent.removeMonitor(localMonitor)
      self.localMonitor = nil
    }
    if let globalMonitor {
      NSEvent.removeMonitor(globalMonitor)
      self.globalMonitor = nil
    }
    if let resignActiveObserver {
      NotificationCenter.default.removeObserver(resignActiveObserver)
      self.resignActiveObserver = nil
    }

    let wasKey = panel.isKeyWindow
    if let hostWindow, panel.parent === hostWindow {
      hostWindow.removeChildWindow(panel)
    }
    panel.orderOut(nil)
    if wasKey {
      hostWindow?.makeKey()
    }
    onDismiss()
  }

  func windowDidResignKey(_ notification: Notification) {
    // Focus moved elsewhere (host window click, another window): menu goes away.
    guard acceptsDismissEvents else { return }
    close()
  }
}

// MARK: - Metrics

/// Measured off the Telegram macOS message context menu (2x screenshot, values
/// converted to points). Retune the menu from here rather than inline.
@MainActor
private enum MenuMetrics {
  static let cornerRadius: CGFloat = 10
  static let rowHeight: CGFloat = 28
  static let rowCornerRadius: CGFloat = 6
  static let plateInsetH: CGFloat = 6
  static let plateInsetV: CGFloat = 4
  static let rowLeading: CGFloat = 10
  static let rowTrailing: CGFloat = 10
  static let iconSize: CGFloat = 18
  static let iconPointSize: CGFloat = 13
  static let iconToTitle: CGFloat = 10
  static let accessorySize: CGFloat = 12
  static let titleToAccessory: CGFloat = 8
  /// Separator band is 4pt tall with a hairline centred in it.
  static let separatorBandHeight: CGFloat = 4
  static let separatorInset: CGFloat = 9
  static let minWidth: CGFloat = 168
  static let maxWidth: CGFloat = 320
  static let maxListHeight: CGFloat = 400
  static let searchHeight: CGFloat = 28

  static var titleFont: NSFont { .systemFont(ofSize: 13, weight: .regular) }
  static var sectionFont: NSFont { .systemFont(ofSize: 11, weight: .medium) }
}

// MARK: - Surface tokens (Telegram dark/light adaptive)

/// Resolved eagerly against a concrete appearance rather than via a dynamic
/// provider: the menu view is coloured through CALayer `cgColor`, which does not
/// re-resolve on its own. `applyColors()` rebuilds this on appearance changes.
///
/// Values come straight off `MosaicPalette` — the ramp was designed from this
/// menu's plate, so the two stay in step by construction.
@MainActor
private struct MenuSurface {
  let isDark: Bool

  init(appearance: NSAppearance) {
    isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
  }

  private func step(dark: UInt32, light: UInt32) -> NSColor {
    MosaicPalette.color(isDark ? dark : light)
  }

  /// Flat and fully opaque — Telegram menus are solid plates, not glassy HUDs.
  var panelFill: NSColor { step(dark: MosaicPalette.slate800, light: MosaicPalette.white) }
  var separator: NSColor { step(dark: MosaicPalette.slate700, light: MosaicPalette.slate100) }
  var title: NSColor { step(dark: MosaicPalette.slate50, light: MosaicPalette.slate950) }
  /// Icons read at the same weight as their label, not as dimmed glyphs.
  var icon: NSColor { title }
  var accessory: NSColor { title.withAlphaComponent(0.55) }
  var disabled: NSColor { title.withAlphaComponent(0.35) }
  var section: NSColor { title.withAlphaComponent(0.5) }

  var rowHover: NSColor {
    isDark
      ? NSColor.white.withAlphaComponent(0.10)
      : NSColor.black.withAlphaComponent(0.05)
  }

  var rowActive: NSColor {
    isDark
      ? NSColor.white.withAlphaComponent(0.14)
      : NSColor.black.withAlphaComponent(0.08)
  }

  var searchFill: NSColor { rowHover }
}

// MARK: - Content View

@MainActor
private final class MosaicContextMenuView: NSView {
  var onRequestClose: () -> Void

  private let theme: MosaicTheme
  private var surface: MenuSurface
  private let allEntries: [MosaicContextMenuEntry]
  private let onSelect: (String) -> Void
  private let showsSearch: Bool

  private let fillView = NSView(frame: .zero)
  private let searchField = NSTextField(string: "")
  private let searchContainer = NSView(frame: .zero)
  private let scrollView = NSScrollView(frame: .zero)
  private let listStack = NSStackView()

  private var rowViews: [String: MosaicContextMenuRowView] = [:]
  private var separatorLines: [NSView] = []
  private var sectionLabels: [NSTextField] = []
  private var filteredItemIDs: [String] = []
  private var highlightedID: String?

  /// Sized to the widest label so short create menus don't float in dead space.
  private let menuWidth: CGFloat

  /// Widest label plus the fixed icon column, clamped to the Telegram range.
  private static func fittingWidth(entries: [MosaicContextMenuEntry]) -> CGFloat {
    let attributes: [NSAttributedString.Key: Any] = [.font: MenuMetrics.titleFont]
    var widest: CGFloat = 0
    for item in entries.compactMap(\.item) {
      var width = (item.title as NSString).size(withAttributes: attributes).width
      if item.accessory != .none {
        width += MenuMetrics.titleToAccessory + MenuMetrics.accessorySize
      }
      widest = max(widest, width.rounded(.up))
    }
    let chrome =
      MenuMetrics.plateInsetH * 2 + MenuMetrics.rowLeading + MenuMetrics.iconSize
      + MenuMetrics.iconToTitle + MenuMetrics.rowTrailing
    return min(max(widest + chrome, MenuMetrics.minWidth), MenuMetrics.maxWidth)
  }

  var preferredSize: NSSize {
    layoutSubtreeIfNeeded()
    let listHeight = min(
      MenuMetrics.maxListHeight,
      max(listStack.fittingSize.height, MenuMetrics.rowHeight)
    )
    var height = MenuMetrics.plateInsetV * 2 + listHeight
    if showsSearch {
      height += MenuMetrics.searchHeight + 4
    }
    return NSSize(width: menuWidth, height: max(40, height.rounded(.up)))
  }

  init(
    entries: [MosaicContextMenuEntry],
    showsSearch: Bool,
    searchPlaceholder: String,
    theme: MosaicTheme,
    onSelect: @escaping (String) -> Void,
    onRequestClose: @escaping () -> Void
  ) {
    self.allEntries = entries
    self.showsSearch = showsSearch
    self.theme = theme
    self.surface = MenuSurface(appearance: NSApp?.effectiveAppearance ?? .currentDrawing())
    self.onSelect = onSelect
    self.onRequestClose = onRequestClose
    self.menuWidth = Self.fittingWidth(entries: entries)
    super.init(frame: NSRect(x: 0, y: 0, width: menuWidth, height: 200))
    wantsLayer = true

    // Opaque rounded plate (Telegram): no border stroke, depth comes from the
    // shadow alone.
    fillView.wantsLayer = true
    fillView.layer?.cornerRadius = MenuMetrics.cornerRadius
    fillView.layer?.masksToBounds = true
    fillView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(fillView)

    wantsLayer = true
    shadow = NSShadow()
    shadow?.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow?.shadowBlurRadius = 22
    shadow?.shadowOffset = NSSize(width: 0, height: -4)

    searchField.placeholderString = searchPlaceholder
    searchField.font = MenuMetrics.titleFont
    searchField.isBordered = false
    searchField.isBezeled = false
    searchField.focusRingType = .none
    searchField.backgroundColor = .clear
    searchField.drawsBackground = false
    searchField.delegate = self
    searchField.translatesAutoresizingMaskIntoConstraints = false

    searchContainer.wantsLayer = true
    searchContainer.layer?.cornerRadius = MenuMetrics.rowCornerRadius
    searchContainer.translatesAutoresizingMaskIntoConstraints = false
    searchContainer.isHidden = !showsSearch
    searchContainer.addSubview(searchField)

    listStack.orientation = .vertical
    listStack.alignment = .leading
    listStack.spacing = 0
    listStack.translatesAutoresizingMaskIntoConstraints = false

    scrollView.drawsBackground = false
    scrollView.hasVerticalScroller = true
    scrollView.hasHorizontalScroller = false
    scrollView.autohidesScrollers = true
    scrollView.scrollerStyle = .overlay
    scrollView.borderType = .noBorder
    scrollView.documentView = listStack
    scrollView.translatesAutoresizingMaskIntoConstraints = false

    let root = NSStackView()
    root.orientation = .vertical
    root.alignment = .leading
    root.spacing = 4
    root.translatesAutoresizingMaskIntoConstraints = false
    if showsSearch {
      root.addArrangedSubview(searchContainer)
    }
    root.addArrangedSubview(scrollView)
    fillView.addSubview(root)

    var constraints: [NSLayoutConstraint] = [
      fillView.leadingAnchor.constraint(equalTo: leadingAnchor),
      fillView.trailingAnchor.constraint(equalTo: trailingAnchor),
      fillView.topAnchor.constraint(equalTo: topAnchor),
      fillView.bottomAnchor.constraint(equalTo: bottomAnchor),

      root.leadingAnchor.constraint(equalTo: fillView.leadingAnchor, constant: MenuMetrics.plateInsetH),
      root.trailingAnchor.constraint(equalTo: fillView.trailingAnchor, constant: -MenuMetrics.plateInsetH),
      root.topAnchor.constraint(equalTo: fillView.topAnchor, constant: MenuMetrics.plateInsetV),
      root.bottomAnchor.constraint(equalTo: fillView.bottomAnchor, constant: -MenuMetrics.plateInsetV),

      scrollView.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      scrollView.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      scrollView.heightAnchor.constraint(lessThanOrEqualToConstant: MenuMetrics.maxListHeight),

      listStack.widthAnchor.constraint(equalTo: scrollView.widthAnchor),
    ]
    // The search bar only joins the hierarchy when enabled; constraining it to
    // `root` while unparented throws NSGenericException mid-event and the menu
    // silently never appears.
    if showsSearch {
      constraints += [
        searchContainer.leadingAnchor.constraint(equalTo: root.leadingAnchor),
        searchContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor),
        searchContainer.heightAnchor.constraint(equalToConstant: MenuMetrics.searchHeight),

        searchField.leadingAnchor.constraint(equalTo: searchContainer.leadingAnchor, constant: 8),
        searchField.trailingAnchor.constraint(equalTo: searchContainer.trailingAnchor, constant: -8),
        searchField.centerYAnchor.constraint(equalTo: searchContainer.centerYAnchor),
      ]
    }
    NSLayoutConstraint.activate(constraints)

    rebuildList(filter: "")
    applyColors()
  }

  /// CALayer colours are resolved snapshots, so re-resolve them whenever the
  /// effective appearance changes (light ⇄ dark) or the view enters a window.
  private func applyColors() {
    surface = MenuSurface(appearance: effectiveAppearance)
    fillView.layer?.backgroundColor = surface.panelFill.cgColor
    searchContainer.layer?.backgroundColor = surface.searchFill.cgColor
    searchField.textColor = surface.title
    for line in separatorLines {
      line.layer?.backgroundColor = surface.separator.cgColor
    }
    for label in sectionLabels {
      label.textColor = surface.section
    }
    for row in rowViews.values {
      row.apply(surface: surface)
    }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyColors()
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    applyColors()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func becomeActive() {
    if showsSearch {
      window?.makeFirstResponder(searchField)
    } else {
      window?.makeFirstResponder(self)
    }
  }

  private func rebuildList(filter: String) {
    listStack.arrangedSubviews.forEach {
      listStack.removeArrangedSubview($0)
      $0.removeFromSuperview()
    }
    rowViews.removeAll()
    separatorLines.removeAll()
    sectionLabels.removeAll()
    filteredItemIDs = []

    let query = filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    var pendingSection: String?
    let rowWidth = menuWidth - MenuMetrics.plateInsetH * 2

    for entry in allEntries {
      switch entry {
      case let .section(title):
        if query.isEmpty {
          listStack.addArrangedSubview(makeSectionHeader(title, width: rowWidth))
          pendingSection = nil
        } else {
          pendingSection = title
        }
      case .separator:
        if query.isEmpty {
          listStack.addArrangedSubview(makeSeparator(width: rowWidth))
        }
      case let .item(item):
        if !query.isEmpty, !item.title.lowercased().contains(query) {
          continue
        }
        if let section = pendingSection {
          listStack.addArrangedSubview(makeSectionHeader(section, width: rowWidth))
          pendingSection = nil
        }

        let row = MosaicContextMenuRowView(item: item, surface: surface)
        row.onActivate = { [weak self] id in
          self?.onSelect(id)
        }
        row.onHover = { [weak self] id in
          self?.setHighlighted(id)
        }
        row.translatesAutoresizingMaskIntoConstraints = false
        row.widthAnchor.constraint(equalToConstant: rowWidth).isActive = true
        listStack.addArrangedSubview(row)
        rowViews[item.id] = row
        if item.isEnabled {
          filteredItemIDs.append(item.id)
        }
      }
    }

    if highlightedID == nil || !filteredItemIDs.contains(where: { $0 == highlightedID }) {
      setHighlighted(nil)
    } else {
      setHighlighted(highlightedID)
    }

    invalidateIntrinsicContentSize()
    window?.setContentSize(preferredSize)
  }

  private func makeSectionHeader(_ title: String, width: CGFloat) -> NSView {
    let label = NSTextField(labelWithString: title)
    label.font = MenuMetrics.sectionFont
    label.textColor = surface.section
    label.translatesAutoresizingMaskIntoConstraints = false
    sectionLabels.append(label)

    let container = NSView(frame: .zero)
    container.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(label)
    NSLayoutConstraint.activate([
      label.leadingAnchor.constraint(
        equalTo: container.leadingAnchor,
        constant: MenuMetrics.rowLeading
      ),
      label.trailingAnchor.constraint(
        equalTo: container.trailingAnchor,
        constant: -MenuMetrics.rowTrailing
      ),
      label.topAnchor.constraint(equalTo: container.topAnchor, constant: 8),
      label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -4),
      container.widthAnchor.constraint(equalToConstant: width),
    ])
    return container
  }

  /// Hairline inset to the icon column, centred in a short band — Telegram
  /// separates groups with air, not with a full-bleed rule.
  private func makeSeparator(width: CGFloat) -> NSView {
    let line = NSView(frame: .zero)
    line.wantsLayer = true
    line.layer?.backgroundColor = surface.separator.cgColor
    line.translatesAutoresizingMaskIntoConstraints = false
    separatorLines.append(line)

    let container = NSView(frame: .zero)
    container.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(line)
    NSLayoutConstraint.activate([
      line.leadingAnchor.constraint(
        equalTo: container.leadingAnchor,
        constant: MenuMetrics.separatorInset
      ),
      line.trailingAnchor.constraint(
        equalTo: container.trailingAnchor,
        constant: -MenuMetrics.separatorInset
      ),
      line.centerYAnchor.constraint(equalTo: container.centerYAnchor),
      line.heightAnchor.constraint(equalToConstant: 1),
      container.heightAnchor.constraint(equalToConstant: MenuMetrics.separatorBandHeight),
      container.widthAnchor.constraint(equalToConstant: width),
    ])
    return container
  }

  private func setHighlighted(_ id: String?) {
    highlightedID = id
    for (rowID, row) in rowViews {
      row.setHighlighted(rowID == id)
    }
  }

  private func moveHighlight(delta: Int) {
    guard !filteredItemIDs.isEmpty else { return }
    let current = highlightedID.flatMap { filteredItemIDs.firstIndex(of: $0) } ?? -1
    let next = (current + delta + filteredItemIDs.count) % filteredItemIDs.count
    setHighlighted(filteredItemIDs[next])
  }

  private func activateHighlighted() {
    guard let highlightedID,
      let item = allEntries.compactMap(\.item).first(where: { $0.id == highlightedID }),
      item.isEnabled
    else { return }
    onSelect(highlightedID)
  }

  override func keyDown(with event: NSEvent) {
    switch event.keyCode {
    case 125:
      moveHighlight(delta: 1)
    case 126:
      moveHighlight(delta: -1)
    case 36, 76:
      activateHighlighted()
    case 53:
      onRequestClose()
    default:
      super.keyDown(with: event)
    }
  }

  override var acceptsFirstResponder: Bool { true }

  /// Menus take the first click even when their window isn't key yet;
  /// otherwise the opening click order swallows the user's row click.
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

extension MosaicContextMenuView: NSTextFieldDelegate {
  func controlTextDidChange(_ obj: Notification) {
    rebuildList(filter: searchField.stringValue)
  }

  func control(
    _ control: NSControl,
    textView: NSTextView,
    doCommandBy commandSelector: Selector
  ) -> Bool {
    if commandSelector == #selector(moveDown(_:)) {
      moveHighlight(delta: 1)
      return true
    }
    if commandSelector == #selector(moveUp(_:)) {
      moveHighlight(delta: -1)
      return true
    }
    if commandSelector == #selector(insertNewline(_:)) {
      activateHighlighted()
      return true
    }
    if commandSelector == #selector(cancelOperation(_:)) {
      onRequestClose()
      return true
    }
    return false
  }
}

// MARK: - Row

@MainActor
private final class MosaicContextMenuRowView: NSView {
  let item: MosaicContextMenuItem
  var onActivate: ((String) -> Void)?
  var onHover: ((String) -> Void)?

  private var surface: MenuSurface
  private let iconView = NSImageView(frame: .zero)
  private let titleLabel = NSTextField(labelWithString: "")
  private let accessoryView = NSImageView(frame: .zero)
  private var isHighlighted = false
  private var isHovered = false

  init(item: MosaicContextMenuItem, surface: MenuSurface) {
    self.item = item
    self.surface = surface
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = MenuMetrics.rowCornerRadius

    if let systemImage = item.systemImage {
      iconView.image = NSImage(systemSymbolName: systemImage, accessibilityDescription: item.title)
      iconView.symbolConfiguration = .init(
        pointSize: MenuMetrics.iconPointSize,
        weight: .regular
      )
    }
    iconView.imageScaling = .scaleProportionallyDown
    iconView.translatesAutoresizingMaskIntoConstraints = false

    titleLabel.stringValue = item.title
    titleLabel.font = MenuMetrics.titleFont
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.translatesAutoresizingMaskIntoConstraints = false

    switch item.accessory {
    case .none:
      accessoryView.isHidden = true
    case .chevron:
      accessoryView.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
      accessoryView.symbolConfiguration = .init(pointSize: 11, weight: .semibold)
    case .external:
      accessoryView.image = NSImage(
        systemSymbolName: "arrow.up.right",
        accessibilityDescription: nil
      )
      accessoryView.symbolConfiguration = .init(pointSize: 11, weight: .semibold)
    }
    accessoryView.translatesAutoresizingMaskIntoConstraints = false

    addSubview(iconView)
    addSubview(titleLabel)
    addSubview(accessoryView)

    NSLayoutConstraint.activate([
      heightAnchor.constraint(equalToConstant: MenuMetrics.rowHeight),

      iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: MenuMetrics.rowLeading),
      iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
      iconView.widthAnchor.constraint(equalToConstant: MenuMetrics.iconSize),
      iconView.heightAnchor.constraint(equalToConstant: MenuMetrics.iconSize),

      titleLabel.leadingAnchor.constraint(
        equalTo: iconView.trailingAnchor,
        constant: MenuMetrics.iconToTitle
      ),
      titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
      titleLabel.trailingAnchor.constraint(
        lessThanOrEqualTo: accessoryView.leadingAnchor,
        constant: -MenuMetrics.titleToAccessory
      ),

      accessoryView.trailingAnchor.constraint(
        equalTo: trailingAnchor,
        constant: -MenuMetrics.rowTrailing
      ),
      accessoryView.centerYAnchor.constraint(equalTo: centerYAnchor),
      accessoryView.widthAnchor.constraint(equalToConstant: MenuMetrics.accessorySize),
      accessoryView.heightAnchor.constraint(equalToConstant: MenuMetrics.accessorySize),
    ])

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeInKeyWindow, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )

    apply(surface: surface)
  }

  func apply(surface: MenuSurface) {
    self.surface = surface
    iconView.contentTintColor = item.isEnabled ? surface.icon : surface.disabled
    titleLabel.textColor = item.isEnabled ? surface.title : surface.disabled
    accessoryView.contentTintColor = surface.accessory
    refreshBackground()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func setHighlighted(_ highlighted: Bool) {
    isHighlighted = highlighted
    refreshBackground()
  }

  private func refreshBackground() {
    if isHighlighted || isHovered {
      layer?.backgroundColor = (isHighlighted ? surface.rowActive : surface.rowHover).cgColor
    } else {
      layer?.backgroundColor = NSColor.clear.cgColor
    }
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func mouseEntered(with event: NSEvent) {
    guard item.isEnabled else { return }
    isHovered = true
    onHover?(item.id)
    refreshBackground()
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    if !isHighlighted {
      refreshBackground()
    }
  }

  override func mouseDown(with event: NSEvent) {
    guard item.isEnabled else { return }
    // Highlight on press for immediate feedback.
    isHovered = true
    refreshBackground()
  }

  override func mouseUp(with event: NSEvent) {
    guard item.isEnabled else { return }
    let location = convert(event.locationInWindow, from: nil)
    if bounds.contains(location) {
      onActivate?(item.id)
    }
  }
}
