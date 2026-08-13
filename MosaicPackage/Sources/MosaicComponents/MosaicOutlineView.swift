import AppKit

/// One row of the sidebar tree.
public struct MosaicOutlineItem: Equatable, Identifiable, Sendable {
  public enum Kind: Equatable, Sendable {
    case group
    case leaf
    /// Listed for completeness but not a destination — cannot be selected.
    case info
  }

  public var id: String
  public var title: String
  public var systemImage: String?
  /// Shown right-aligned. The sidebar counts children rather than listing them.
  public var badge: Int?
  public var kind: Kind
  public var children: [MosaicOutlineItem]

  public init(
    id: String,
    title: String,
    systemImage: String? = nil,
    badge: Int? = nil,
    kind: Kind = .leaf,
    children: [MosaicOutlineItem] = []
  ) {
    self.id = id
    self.title = title
    self.systemImage = systemImage
    self.badge = badge
    self.kind = kind
    self.children = children
  }
}

/// Themed source-list built on `NSOutlineView`.
///
/// Kept generic — it knows about groups, leaves and badges, not about rooms and
/// workspaces — so the feature layer decides what a row means.
@MainActor
public final class MosaicOutlineView: NSView {
  public var theme: MosaicTheme = .standard {
    didSet { applyTheme() }
  }

  public var items: [MosaicOutlineItem] = [] {
    didSet {
      guard items != oldValue else { return }
      // The cache must be current *before* reloadData: the data source resolves
      // children through it, so a stale cache re-registers rows for items that
      // no longer exist — and they render blank once the cache catches up.
      applyingSelection {
        rebuildCache()
        outlineView.reloadData()
        expandGroups()
        restoreSelection()
      }
    }
  }

  /// Selected leaf id, or nil when nothing is selected.
  public var selectedItemID: String? {
    didSet {
      guard selectedItemID != oldValue else { return }
      applyingSelection { restoreSelection() }
    }
  }

  public var onSelect: ((String) -> Void)?
  /// Right-click on a row (or on empty space, where `id` is nil).
  public var onContextMenu: ((_ id: String?, _ event: NSEvent) -> Void)?

  private let scrollView = NSScrollView(frame: .zero)
  private let outlineView = SidebarOutlineView()
  private var flatCache: [String: MosaicOutlineItem] = [:]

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

    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("main"))
    column.resizingMask = .autoresizingMask
    outlineView.addTableColumn(column)
    outlineView.outlineTableColumn = column
    outlineView.headerView = nil
    outlineView.rowSizeStyle = .custom
    outlineView.rowHeight = 28
    outlineView.indentationPerLevel = 14
    outlineView.floatsGroupRows = false
    outlineView.selectionHighlightStyle = .regular
    outlineView.backgroundColor = .clear
    outlineView.gridStyleMask = []
    outlineView.autoresizesOutlineColumn = false
    outlineView.dataSource = self
    outlineView.delegate = self
    outlineView.onContextMenu = { [weak self] row, event in
      guard let self else { return }
      let id = row.flatMap { self.outlineView.item(atRow: $0) as? String }
      self.onContextMenu?(id, event)
    }

    scrollView.documentView = outlineView
    scrollView.hasVerticalScroller = true
    scrollView.hasHorizontalScroller = false
    scrollView.autohidesScrollers = true
    scrollView.drawsBackground = false
    scrollView.borderType = .noBorder
    scrollView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(scrollView)

    NSLayoutConstraint.activate([
      scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
      scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
      scrollView.topAnchor.constraint(equalTo: topAnchor),
      scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])

    applyTheme()
  }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyTheme()
  }

  private func applyTheme() {
    // Transparent: the hosting panel paints the surface, so the list doesn't
    // stack a second plate on top of it.
    withEffectiveAppearance {
      layer?.backgroundColor = NSColor.clear.cgColor
    }
    applyingSelection {
      outlineView.reloadData()
      expandGroups()
      restoreSelection()
    }
  }

  private func expandGroups() {
    for item in items where !item.children.isEmpty {
      outlineView.expandItem(item.id)
    }
  }

  private func rebuildCache() {
    flatCache = [:]
    func visit(_ item: MosaicOutlineItem) {
      flatCache[item.id] = item
      item.children.forEach(visit)
    }
    items.forEach(visit)
  }

  private var isApplyingSelection = false

  private func applyingSelection(_ body: () -> Void) {
    isApplyingSelection = true
    defer { isApplyingSelection = false }
    body()
  }

  private func restoreSelection() {
    guard let selectedItemID else {
      outlineView.deselectAll(nil)
      return
    }
    let row = outlineView.row(forItem: selectedItemID)
    guard row >= 0 else { return }
    guard outlineView.selectedRow != row else { return }
    outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
  }

  private func item(for id: String) -> MosaicOutlineItem? {
    flatCache[id]
  }
}

// MARK: - Data source

extension MosaicOutlineView: NSOutlineViewDataSource {
  public func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
    guard let id = item as? String else { return items.count }
    return self.item(for: id)?.children.count ?? 0
  }

  public func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
    guard let id = item as? String else { return items[index].id }
    return self.item(for: id)?.children[index].id ?? ""
  }

  public func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
    guard let id = item as? String else { return false }
    return !(self.item(for: id)?.children.isEmpty ?? true)
  }
}

// MARK: - Delegate

extension MosaicOutlineView: NSOutlineViewDelegate {
  public func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
    guard let id = item as? String, let model = self.item(for: id) else { return nil }
    let identifier = NSUserInterfaceItemIdentifier("MosaicOutlineRow")
    let view =
      outlineView.makeView(withIdentifier: identifier, owner: self) as? MosaicOutlineRowView
      ?? MosaicOutlineRowView(identifier: identifier)
    view.configure(with: model, theme: theme)
    return view
  }

  public func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
    MosaicOutlineTableRowView(theme: theme)
  }

  /// Leaves and groups navigate (a room header opens the room, including
  /// free-tile-only rooms with no workspace child). Info rows only list.
  public func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
    guard let id = item as? String, let model = self.item(for: id) else { return false }
    switch model.kind {
    case .leaf, .group: return true
    case .info: return false
    }
  }

  public func outlineViewSelectionDidChange(_ notification: Notification) {
    guard !isApplyingSelection else { return }
    let row = outlineView.selectedRow
    guard row >= 0, let id = outlineView.item(atRow: row) as? String else { return }
    guard id != selectedItemID else { return }
    selectedItemID = id
    onSelect?(id)
  }
}

// MARK: - Row views

/// Forwards right-clicks with the row index so the feature layer can show a menu.
@MainActor
private final class SidebarOutlineView: NSOutlineView {
  var onContextMenu: ((Int?, NSEvent) -> Void)?

  override func menu(for event: NSEvent) -> NSMenu? {
    let point = convert(event.locationInWindow, from: nil)
    let row = self.row(at: point)
    onContextMenu?(row >= 0 ? row : nil, event)
    return nil
  }

  override var acceptsFirstResponder: Bool { true }
}

/// Draws the selection pill; `NSTableRowView` otherwise paints a system colour.
@MainActor
private final class MosaicOutlineTableRowView: NSTableRowView {
  private let theme: MosaicTheme

  init(theme: MosaicTheme) {
    self.theme = theme
    super.init(frame: .zero)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func drawSelection(in dirtyRect: NSRect) {
    guard selectionHighlightStyle != .none else { return }
    let inset = bounds.insetBy(dx: 6, dy: 2)
    let path = NSBezierPath(roundedRect: inset, xRadius: 6, yRadius: 6)
    effectiveAppearance.performAsCurrentDrawingAppearance {
      theme.colors.accent.setFill()
      path.fill()
    }
  }
}

@MainActor
private final class MosaicOutlineRowView: NSTableCellView {
  private let iconView = NSImageView(frame: .zero)
  private let titleLabel = NSTextField(labelWithString: "")
  private let badgeLabel = NSTextField(labelWithString: "")
  private var kind = MosaicOutlineItem.Kind.leaf

  init(identifier: NSUserInterfaceItemIdentifier) {
    super.init(frame: .zero)
    self.identifier = identifier

    iconView.imageScaling = .scaleProportionallyDown
    iconView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(iconView)

    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)

    badgeLabel.alignment = .right
    badgeLabel.translatesAutoresizingMaskIntoConstraints = false
    badgeLabel.setContentHuggingPriority(.required, for: .horizontal)
    badgeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
    addSubview(badgeLabel)

    NSLayoutConstraint.activate([
      iconView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
      iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
      iconView.widthAnchor.constraint(equalToConstant: 16),
      iconView.heightAnchor.constraint(equalToConstant: 16),

      titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
      titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

      badgeLabel.leadingAnchor.constraint(
        greaterThanOrEqualTo: titleLabel.trailingAnchor,
        constant: 8
      ),
      badgeLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
      badgeLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func configure(with item: MosaicOutlineItem, theme: MosaicTheme) {
    kind = item.kind
    textField = titleLabel

    titleLabel.stringValue = item.title
    titleLabel.font =
      kind == .group
      ? .systemFont(ofSize: 11, weight: .semibold)
      : .systemFont(ofSize: 13, weight: .regular)

    if let systemImage = item.systemImage {
      iconView.image = NSImage(systemSymbolName: systemImage, accessibilityDescription: item.title)
      iconView.symbolConfiguration = .init(pointSize: kind == .group ? 11 : 13, weight: .regular)
      iconView.isHidden = false
    } else {
      iconView.image = nil
      iconView.isHidden = true
    }

    if let badge = item.badge {
      badgeLabel.stringValue = "\(badge)"
      badgeLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
      badgeLabel.isHidden = false
    } else {
      badgeLabel.isHidden = true
    }

    applyColors(theme: theme)
  }

  private func applyColors(theme: MosaicTheme) {
    // A selected row sits on the solid accent, so its content flips to light.
    let selected = (superview as? NSTableRowView)?.isSelected ?? false
    let normal: NSColor =
      switch kind {
      case .group: theme.colors.tertiaryText
      case .leaf: theme.colors.text
      // Quieter than a destination: the row informs, it does not navigate.
      case .info: theme.colors.grayText
      }
    let content = selected ? MosaicPalette.color(MosaicPalette.slate50) : normal
    titleLabel.textColor = content
    iconView.contentTintColor = selected ? content : theme.colors.grayText
    badgeLabel.textColor = selected ? content : theme.colors.tertiaryText
  }

  override var backgroundStyle: NSView.BackgroundStyle {
    didSet { needsDisplay = true }
  }
}
