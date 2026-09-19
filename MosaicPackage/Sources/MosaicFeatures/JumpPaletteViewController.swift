import AppKit
import MosaicCanvas
import MosaicComponents
import MosaicCore

@MainActor
public final class JumpPaletteViewController: NSViewController {
  static let pickAccessibilityIdentifier = "mosaic.jump-palette"
  static let searchAccessibilityIdentifier = "mosaic.jump-palette.search"

  private let onPick: (JumpPalettePick) -> Void
  private let onCancelled: () -> Void

  private let host = MosaicSheetHostView(frame: .zero)
  private let backdrop = NSView(frame: .zero)
  private let panel = NSView(frame: .zero)
  private let searchField = MosaicTextField(frame: .zero)
  private let scrollView = NSScrollView(frame: .zero)
  private let listStack = NSStackView()
  private let emptyLabel = NSTextField(wrappingLabelWithString: "")
  private let footer = NSTextField(labelWithString: "")

  private var theme: MosaicTheme
  private var items: [JumpPaletteItem] = []
  private var visibleItems: [JumpPaletteItem] = []
  private var highlightedID: String?
  private var rows: [String: JumpPaletteRowView] = [:]
  private var listHeightConstraint: NSLayoutConstraint?
  private var ignoreMouseHighlight = false

  public init(
    theme: MosaicTheme,
    onPick: @escaping (JumpPalettePick) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.theme = theme
    self.onPick = onPick
    self.onCancelled = onCancel
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override func loadView() {
    host.wantsLayer = true
    host.onAppearanceChange = { [weak self] in self?.applyTheme() }
    host.onBackdropClick = { [weak self] in self?.onCancelled() }
    host.panel = panel
    view = host
  }

  public override func viewDidLoad() {
    super.viewDidLoad()
    build()
    applyTheme()
    apply(items: items)
  }

  public override func viewDidAppear() {
    super.viewDidAppear()
    searchField.focus()
  }

  public override func cancelOperation(_ sender: Any?) {
    onCancelled()
  }

  func apply(items: [JumpPaletteItem]) {
    guard items != self.items else { return }
    self.items = items
    rebuildVisible()
  }

  func apply(theme: MosaicTheme) {
    self.theme = theme
    applyTheme()
  }

  func visibleIDsForTesting() -> [String] { visibleItems.map(\.id) }
  func highlightedIDForTesting() -> String? { highlightedID }
  func showsEmptyForTesting() -> Bool { !emptyLabel.isHidden }

  func applySearchForTesting(_ query: String) {
    searchField.text = query
    rebuildVisible()
  }

  func moveHighlightForTesting(delta: Int) {
    moveHighlight(delta: delta)
  }

  func hoverForTesting(_ id: String) {
    resumeMouseHighlight(id)
  }

  func confirmHighlighted(fullscreen: Bool) {
    activateHighlighted(fullscreen: fullscreen)
  }

  func confirmForTesting(fullscreen: Bool = false) {
    confirmHighlighted(fullscreen: fullscreen)
  }

  func pickForTesting(_ id: String, fullscreen: Bool = false) {
    guard let item = visibleItems.first(where: { $0.id == id }) else { return }
    commit(item, fullscreen: fullscreen)
  }

  func hitTestVisibleRowForTesting(_ id: String) -> Bool {
    guard let row = rows[id] else { return false }
    return row.hitTest(NSPoint(x: row.frame.midX, y: row.frame.midY)) != nil
  }

  func clickVisibleRowForTesting(_ id: String) {
    guard let row = rows[id] else { return }
    let pointInSuperview = NSPoint(x: row.frame.midX, y: row.frame.midY)
    guard row.hitTest(pointInSuperview) != nil else { return }
    let event = NSEvent.mouseEvent(
      with: .leftMouseDown,
      location: .zero,
      modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: 0,
      context: nil,
      eventNumber: 0,
      clickCount: 1,
      pressure: 1
    )
    if let event {
      row.mouseDown(with: event)
    }
  }

  private func build() {
    view.setAccessibilityElement(true)
    view.setAccessibilityRole(.group)
    view.setAccessibilityIdentifier(Self.pickAccessibilityIdentifier)
    view.setAccessibilityLabel("Jump to")

    backdrop.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(backdrop)

    panel.wantsLayer = true
    panel.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(panel)

    searchField.placeholder = "Jump to a tile, workspace, room, or action…"
    searchField.leadingSystemImage = "magnifyingglass"
    searchField.translatesAutoresizingMaskIntoConstraints = false
    searchField.setAccessibilityIdentifier(Self.searchAccessibilityIdentifier)
    searchField.onChange = { [weak self] _ in
      self?.rebuildVisible()
    }
    searchField.onCommit = { [weak self] _ in
      let fullscreen = NSApp.currentEvent?.modifierFlags.contains(.command) == true
      self?.activateHighlighted(fullscreen: fullscreen)
    }
    searchField.onCommand = { [weak self] command in
      guard let self else { return false }
      switch command {
      case .moveDown:
        self.moveHighlight(delta: 1)
        return true
      case .moveUp:
        self.moveHighlight(delta: -1)
        return true
      case .moveLeft, .moveRight:
        return false
      }
    }
    panel.addSubview(searchField)

    listStack.orientation = .vertical
    listStack.alignment = .width
    listStack.spacing = 0
    listStack.translatesAutoresizingMaskIntoConstraints = false

    scrollView.drawsBackground = false
    scrollView.hasVerticalScroller = true
    scrollView.hasHorizontalScroller = false
    scrollView.autohidesScrollers = true
    scrollView.documentView = listStack
    scrollView.translatesAutoresizingMaskIntoConstraints = false
    panel.addSubview(scrollView)

    emptyLabel.stringValue = "Nothing matches"
    emptyLabel.alignment = .center
    emptyLabel.translatesAutoresizingMaskIntoConstraints = false
    panel.addSubview(emptyLabel)

    footer.stringValue = "↑↓ Select    ↵ Jump    ⌘↵ Maximize    esc Close"
    footer.translatesAutoresizingMaskIntoConstraints = false
    panel.addSubview(footer)

    NSLayoutConstraint.activate([
      backdrop.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      backdrop.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      backdrop.topAnchor.constraint(equalTo: view.topAnchor),
      backdrop.bottomAnchor.constraint(equalTo: view.bottomAnchor),

      panel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      panel.topAnchor.constraint(equalTo: view.topAnchor, constant: 64),
      panel.widthAnchor.constraint(equalToConstant: 560),
      panel.heightAnchor.constraint(lessThanOrEqualTo: view.heightAnchor, constant: -96),

      searchField.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 16),
      searchField.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -16),
      searchField.topAnchor.constraint(equalTo: panel.topAnchor, constant: 14),
      searchField.heightAnchor.constraint(equalToConstant: theme.controlHeight),

      scrollView.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
      scrollView.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
      scrollView.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 10),

      emptyLabel.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 16),
      emptyLabel.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -16),
      emptyLabel.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 20),

      footer.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 16),
      footer.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -16),
      footer.topAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: 10),
      footer.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -12),
    ])

    let listLeading = listStack.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor)
    let listTrailing = listStack.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor)
    let listTop = listStack.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor)
    let listWidth = listStack.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor)
    let listHeight = scrollView.heightAnchor.constraint(equalToConstant: 36)
    listHeightConstraint = listHeight
    NSLayoutConstraint.activate([listLeading, listTrailing, listTop, listWidth, listHeight])
  }

  private func applyTheme() {
    view.layer?.backgroundColor = .clear
    backdrop.layer?.backgroundColor = theme.colors.elevatedBackground.withAlphaComponent(0.46).cgColor
    panel.layer?.backgroundColor = theme.colors.panelBackground.cgColor
    panel.layer?.cornerRadius = theme.cornerRadiusLarge
    panel.layer?.borderWidth = 1
    panel.layer?.borderColor = theme.colors.subtleBorder.cgColor
    theme.paintShadow(theme.shadowLarge, on: panel.layer ?? CALayer())
    searchField.theme = theme
    emptyLabel.font = theme.fontRegular
    emptyLabel.textColor = theme.colors.tertiaryText
    footer.font = theme.fontCaption
    footer.textColor = theme.colors.tertiaryText
    for row in rows.values {
      row.apply(theme: theme)
    }
  }

  private func rebuildVisible() {
    let next = JumpPaletteCatalog.filter(items, query: searchField.text)
    visibleItems = next
    if highlightedID == nil || !next.contains(where: { $0.id == highlightedID }) {
      highlightedID = next.first?.id
    }
    rebuildRows()
  }

  private func rebuildRows() {
    listStack.arrangedSubviews.forEach {
      listStack.removeArrangedSubview($0)
      $0.removeFromSuperview()
    }
    rows.removeAll()
    emptyLabel.isHidden = !visibleItems.isEmpty
    scrollView.isHidden = visibleItems.isEmpty
    let rowHeight: CGFloat = 36
    let emptyHeight: CGFloat = 48
    listHeightConstraint?.constant = visibleItems.isEmpty
      ? emptyHeight
      : min(320, rowHeight * CGFloat(visibleItems.count))

    for item in visibleItems {
      let row = JumpPaletteRowView(item: item, theme: theme)
      row.isSelected = item.id == highlightedID
      row.onHover = { [weak self] in
        self?.highlightFromMouse(item.id)
      }
      row.onMouseMoved = { [weak self] in
        self?.resumeMouseHighlight(item.id)
      }
      row.onActivate = { [weak self] fullscreen in
        self?.highlightedID = item.id
        self?.commit(item, fullscreen: fullscreen)
      }
      listStack.addArrangedSubview(row)
      rows[item.id] = row
    }
    refreshRowSelection()
  }

  private func moveHighlight(delta: Int) {
    guard !visibleItems.isEmpty else { return }
    let current = visibleItems.firstIndex(where: { $0.id == highlightedID }) ?? 0
    let next = min(max(current + delta, 0), visibleItems.count - 1)
    highlightedID = visibleItems[next].id
    ignoreMouseHighlight = true
    refreshRowSelection()
    if let row = rows[visibleItems[next].id] {
      row.scrollToVisible(row.bounds)
    }
  }

  private func resumeMouseHighlight(_ id: String) {
    ignoreMouseHighlight = false
    highlightFromMouse(id)
  }

  private func highlightFromMouse(_ id: String) {
    guard !ignoreMouseHighlight else { return }
    guard visibleItems.contains(where: { $0.id == id }) else { return }
    guard highlightedID != id else { return }
    highlightedID = id
    refreshRowSelection()
  }

  private func refreshRowSelection() {
    for (id, row) in rows {
      row.isSelected = id == highlightedID
    }
  }

  private func activateHighlighted(fullscreen: Bool) {
    guard let highlightedID,
      let item = visibleItems.first(where: { $0.id == highlightedID })
    else { return }
    commit(item, fullscreen: fullscreen)
  }

  private func commit(_ item: JumpPaletteItem, fullscreen: Bool) {
    switch item.destination {
    case let .tile(id):
      onPick(.tile(id, fullscreen: fullscreen))
    case let .workspace(id):
      onPick(.workspace(id))
    case let .elsewhere(roomID, tileID):
      onPick(.elsewhere(roomID: roomID, tileID: tileID, fullscreen: fullscreen))
    case let .room(id):
      onPick(.room(id))
    case let .action(action):
      onPick(.action(action))
    }
  }
}

@MainActor
private final class JumpPaletteRowView: NSView {
  var onActivate: ((Bool) -> Void)?
  var onHover: (() -> Void)?
  var onMouseMoved: (() -> Void)?
  var isSelected = false {
    didSet { paint() }
  }

  private let item: JumpPaletteItem
  private var theme: MosaicTheme
  private let icon = NSImageView(frame: .zero)
  private let avatar = AgentAvatarView(frame: .zero)
  private let title = NSTextField(labelWithString: "")
  private let meta = NSTextField(labelWithString: "")
  private let shortcut = NSTextField(labelWithString: "")
  private let dot = TileAttentionDot(frame: .zero)

  init(item: JumpPaletteItem, theme: MosaicTheme) {
    self.item = item
    self.theme = theme
    super.init(frame: .zero)
    wantsLayer = true
    translatesAutoresizingMaskIntoConstraints = false

    icon.translatesAutoresizingMaskIntoConstraints = false
    title.translatesAutoresizingMaskIntoConstraints = false
    title.lineBreakMode = .byTruncatingTail
    title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    meta.translatesAutoresizingMaskIntoConstraints = false
    meta.lineBreakMode = .byTruncatingTail
    shortcut.translatesAutoresizingMaskIntoConstraints = false
    dot.translatesAutoresizingMaskIntoConstraints = false

    addSubview(icon)
    avatar.translatesAutoresizingMaskIntoConstraints = false
    addSubview(avatar)
    addSubview(title)
    addSubview(dot)
    addSubview(meta)
    addSubview(shortcut)

    NSLayoutConstraint.activate([
      heightAnchor.constraint(equalToConstant: 36),
      icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
      icon.centerYAnchor.constraint(equalTo: centerYAnchor),
      icon.widthAnchor.constraint(equalToConstant: 16),
      icon.heightAnchor.constraint(equalToConstant: 16),
      avatar.centerXAnchor.constraint(equalTo: icon.centerXAnchor),
      avatar.centerYAnchor.constraint(equalTo: icon.centerYAnchor),
      avatar.widthAnchor.constraint(equalToConstant: 22),
      avatar.heightAnchor.constraint(equalToConstant: 22),

      title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
      title.centerYAnchor.constraint(equalTo: centerYAnchor),

      shortcut.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
      shortcut.centerYAnchor.constraint(equalTo: centerYAnchor),

      meta.trailingAnchor.constraint(equalTo: shortcut.leadingAnchor, constant: -8),
      meta.centerYAnchor.constraint(equalTo: centerYAnchor),

      dot.trailingAnchor.constraint(equalTo: meta.leadingAnchor, constant: -8),
      dot.centerYAnchor.constraint(equalTo: centerYAnchor),
      dot.widthAnchor.constraint(equalToConstant: TileAttentionDot.side),
      dot.heightAnchor.constraint(equalToConstant: TileAttentionDot.side),

      title.trailingAnchor.constraint(lessThanOrEqualTo: dot.leadingAnchor, constant: -10),
    ])

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeAlways, .mouseEnteredAndExited, .mouseMoved, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )

    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    setAccessibilityLabel(item.title)
    setAccessibilityIdentifier("mosaic.jump-palette.row.\(item.id)")
    apply(theme: theme)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(theme: MosaicTheme) {
    self.theme = theme
    title.font = theme.fontMedium
    meta.font = theme.fontCaption
    shortcut.font = theme.fontMonoCaption
    title.stringValue = item.title
    avatar.profile = item.profile
    avatar.theme = theme
    avatar.isHidden = item.profile == nil
    icon.isHidden = item.profile != nil
    meta.stringValue = item.subtitle ?? ""
    meta.isHidden = item.subtitle == nil
    refreshShortcut()
    icon.image = NSImage(systemSymbolName: item.systemImage, accessibilityDescription: item.title)
    icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
    if let status = item.status {
      dot.isHidden = false
      dot.apply(status: status, theme: theme)
    } else {
      dot.isHidden = true
    }
    paint()
  }

  override func hitTest(_ point: NSPoint) -> NSView? {
    frame.contains(point) ? self : nil
  }

  override func mouseEntered(with event: NSEvent) {
    onHover?()
  }

  override func mouseMoved(with event: NSEvent) {
    onMouseMoved?()
  }

  override func mouseDown(with event: NSEvent) {
    commit(event)
  }

  override func accessibilityPerformPress() -> Bool {
    onActivate?(false)
    return true
  }

  private func refreshShortcut() {
    if let chord = item.shortcut {
      shortcut.stringValue = chord.label
      shortcut.isHidden = false
    } else {
      shortcut.stringValue = ""
      shortcut.isHidden = true
    }
  }

  private func commit(_ event: NSEvent) {
    onActivate?(event.modifierFlags.contains(.command))
  }

  private func paint() {
    withEffectiveAppearance {
      if isSelected {
        layer?.backgroundColor = theme.colors.accent.withAlphaComponent(0.14).cgColor
        title.textColor = theme.colors.text
      } else {
        layer?.backgroundColor = NSColor.clear.cgColor
        title.textColor = theme.colors.grayText
      }
      meta.textColor = theme.colors.tertiaryText
      shortcut.textColor = theme.colors.tertiaryText
      icon.contentTintColor = theme.colors.grayText
    }
  }
}
