import AppKit
import MosaicCore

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
  public var tint: MosaicRGBA?
  public var kind: Kind
  public var children: [MosaicOutlineItem]

  public init(
    id: String,
    title: String,
    systemImage: String? = nil,
    badge: Int? = nil,
    tint: MosaicRGBA? = nil,
    kind: Kind = .leaf,
    children: [MosaicOutlineItem] = []
  ) {
    self.id = id
    self.title = title
    self.systemImage = systemImage
    self.badge = badge
    self.tint = tint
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

  public static let groupIconLeading: CGFloat = 12
  public static let leafIconLeading: CGFloat = 4

  private let scrollView = NSScrollView(frame: .zero)
  private let outlineView = SidebarOutlineView()
  private var flatCache: [String: MosaicOutlineItem] = [:]
  private var collapsedItemIDs: Set<String> = []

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
    outlineView.style = .plain
    outlineView.indentationMarkerFollowsCell = false
    outlineView.intercellSpacing = NSSize(width: 0, height: 2)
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
      let live = liveItem(matching: item.id) ?? item.id
      if collapsedItemIDs.contains(item.id) {
        outlineView.collapseItem(live)
      } else {
        outlineView.expandItem(live)
      }
    }
  }

  private func rebuildCache() {
    flatCache = [:]
    func visit(_ item: MosaicOutlineItem) {
      flatCache[item.id] = item
      item.children.forEach(visit)
    }
    items.forEach(visit)
    collapsedItemIDs = collapsedItemIDs.intersection(flatCache.keys)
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

  private func liveItem(matching id: String) -> Any? {
    for row in 0..<outlineView.numberOfRows {
      if outlineView.item(atRow: row) as? String == id {
        return outlineView.item(atRow: row)
      }
    }
    return nil
  }

  private func recordExpansion() {
    for item in items where !item.children.isEmpty {
      let live = liveItem(matching: item.id) ?? item.id
      if outlineView.isItemExpanded(live) {
        collapsedItemIDs.remove(item.id)
      } else {
        collapsedItemIDs.insert(item.id)
      }
    }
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
  public func outlineView(_ outlineView: NSOutlineView, shouldShowOutlineCellForItem item: Any) -> Bool {
    guard let id = item as? String, let model = self.item(for: id) else { return false }
    return !model.children.isEmpty
  }

  public func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
    guard let id = item as? String, let model = self.item(for: id) else { return nil }
    let identifier = NSUserInterfaceItemIdentifier("MosaicOutlineRow")
    let view =
      outlineView.makeView(withIdentifier: identifier, owner: self) as? MosaicOutlineRowView
      ?? MosaicOutlineRowView(identifier: identifier)
    view.configure(
      with: model,
      theme: theme,
      isExpandable: !model.children.isEmpty
    )
    return view
  }

  public func outlineViewItemDidExpand(_ notification: Notification) {
    recordExpansion()
  }

  public func outlineViewItemDidCollapse(_ notification: Notification) {
    recordExpansion()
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

  override func frameOfCell(atColumn column: Int, row: Int) -> NSRect {
    var frame = super.frameOfCell(atColumn: column, row: row)
    let indent = indentationPerLevel * CGFloat(level(forRow: row))
    frame.origin.x = indent
    frame.size.width = max(0, bounds.width - indent)
    return frame
  }

  override func frameOfOutlineCell(atRow row: Int) -> NSRect {
    guard
      let cell = view(atColumn: 0, row: row, makeIfNecessary: false) as? MosaicOutlineRowView,
      let slot = cell.disclosureSlotFrame(in: self)
    else {
      return .zero
    }
    return slot
  }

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
    let path = NSBezierPath(
      roundedRect: inset,
      xRadius: theme.cornerRadiusSmall,
      yRadius: theme.cornerRadiusSmall
    )
    effectiveAppearance.performAsCurrentDrawingAppearance {
      let chrome = theme.selectionChrome(isSelected: true)
      theme.selectionFill(plate: .clear, washAlpha: chrome.washAlpha).setFill()
      path.fill()
      theme.colors.accent.setStroke()
      path.lineWidth = chrome.borderWidth
      path.stroke()
    }
  }
}

@MainActor
private final class MosaicOutlineRowView: NSTableCellView {
  private let iconView = NSImageView(frame: .zero)
  private let titleLabel = NSTextField(labelWithString: "")
  private let disclosureSlot = NSView(frame: .zero)
  private let badgeLabel = NSTextField(labelWithString: "")
  private var kind = MosaicOutlineItem.Kind.leaf
  private var theme: MosaicTheme = .standard
  private var tint: MosaicRGBA?
  private var iconLeading: NSLayoutConstraint!
  private var titleToDisclosure: NSLayoutConstraint!
  private var disclosureWidth: NSLayoutConstraint!

  init(identifier: NSUserInterfaceItemIdentifier) {
    super.init(frame: .zero)
    self.identifier = identifier

    iconView.imageScaling = .scaleProportionallyDown
    iconView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(iconView)

    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)

    disclosureSlot.translatesAutoresizingMaskIntoConstraints = false
    addSubview(disclosureSlot)

    badgeLabel.alignment = .right
    badgeLabel.translatesAutoresizingMaskIntoConstraints = false
    badgeLabel.setContentHuggingPriority(.required, for: .horizontal)
    badgeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
    addSubview(badgeLabel)

    iconLeading = iconView.leadingAnchor.constraint(
      equalTo: leadingAnchor,
      constant: MosaicOutlineView.leafIconLeading
    )
    titleToDisclosure = disclosureSlot.leadingAnchor.constraint(
      equalTo: titleLabel.trailingAnchor,
      constant: 2
    )
    disclosureWidth = disclosureSlot.widthAnchor.constraint(equalToConstant: 14)

    NSLayoutConstraint.activate([
      iconLeading,
      iconView.centerYAnchor.constraint(equalTo: centerYAnchor),
      iconView.widthAnchor.constraint(equalToConstant: 16),
      iconView.heightAnchor.constraint(equalToConstant: 16),

      titleLabel.leadingAnchor.constraint(equalTo: iconView.trailingAnchor, constant: 6),
      titleLabel.centerYAnchor.constraint(equalTo: centerYAnchor),

      titleToDisclosure,
      disclosureSlot.centerYAnchor.constraint(equalTo: centerYAnchor),
      disclosureWidth,
      disclosureSlot.heightAnchor.constraint(equalToConstant: 14),

      badgeLabel.leadingAnchor.constraint(
        greaterThanOrEqualTo: disclosureSlot.trailingAnchor,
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

  func configure(
    with item: MosaicOutlineItem,
    theme: MosaicTheme,
    isExpandable: Bool
  ) {
    self.theme = theme
    kind = item.kind
    tint = item.tint
    textField = titleLabel

    titleLabel.stringValue = item.title
    titleLabel.font =
      kind == .group
      ? .systemFont(ofSize: 11, weight: .semibold)
      : .systemFont(ofSize: 13, weight: .regular)
    iconLeading.constant =
      kind == .group
      ? MosaicOutlineView.groupIconLeading
      : MosaicOutlineView.leafIconLeading

    if let systemImage = item.systemImage {
      iconView.image = NSImage(systemSymbolName: systemImage, accessibilityDescription: item.title)
      iconView.symbolConfiguration = .init(pointSize: kind == .group ? 11 : 13, weight: .regular)
      iconView.isHidden = false
    } else {
      iconView.image = nil
      iconView.isHidden = true
    }

    if isExpandable {
      disclosureWidth.constant = 14
      titleToDisclosure.constant = 2
    } else {
      disclosureWidth.constant = 0
      titleToDisclosure.constant = 0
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

  func disclosureSlotFrame(in outline: NSView) -> NSRect? {
    guard disclosureWidth.constant > 0 else { return nil }
    layoutSubtreeIfNeeded()
    return convert(disclosureSlot.frame, to: outline)
  }

  private func applyColors(theme: MosaicTheme) {
    let selected = backgroundStyle == .emphasized
      || (superview as? NSTableRowView)?.isSelected == true
    let normal: NSColor =
      switch kind {
      case .group: theme.colors.tertiaryText
      case .leaf: theme.colors.text
      case .info: theme.colors.grayText
      }
    let content = selected ? theme.colors.text : normal
    titleLabel.textColor = content
    let iconColor: NSColor
    if let tint {
      iconColor = NSColor(
        srgbRed: tint.red,
        green: tint.green,
        blue: tint.blue,
        alpha: tint.alpha
      )
    } else {
      iconColor = selected ? theme.colors.text : theme.colors.grayText
    }
    iconView.contentTintColor = iconColor
    badgeLabel.textColor = selected ? theme.colors.text : theme.colors.tertiaryText
  }

  override var backgroundStyle: NSView.BackgroundStyle {
    didSet { applyColors(theme: theme) }
  }
}
