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
    didSet {
      guard theme != oldValue else { return }
      restyleVisibleRows()
    }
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
      invalidateIntrinsicContentSize()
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
  /// Row the open context menu is anchored on — wash + stroke while the menu lives.
  public var contextAnchoredItemID: String? {
    didSet {
      guard contextAnchoredItemID != oldValue else { return }
      outlineView.enumerateAvailableRowViews { rowView, _ in
        (rowView as? MosaicOutlineTableRowView)?.isContextAnchored = false
      }
      guard let contextAnchoredItemID else { return }
      let row = outlineView.row(forItem: contextAnchoredItemID)
      guard row >= 0,
        let rowView = outlineView.rowView(atRow: row, makeIfNecessary: false)
          as? MosaicOutlineTableRowView
      else { return }
      rowView.isContextAnchored = true
    }
  }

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
    outlineView.owner = self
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

    restyleVisibleRows()
  }

  public func performKeyDownForTesting(_ event: NSEvent) {
    outlineView.keyDown(with: event)
  }

  public func performContextMenuForTesting(_ event: NSEvent) {
    outlineView.rightMouseDown(with: event)
  }

  public override var intrinsicContentSize: NSSize {
    NSSize(width: NSView.noIntrinsicMetric, height: contentHeight)
  }

  public var contentHeight: CGFloat {
    let rows = CGFloat(outlineView.numberOfRows)
    guard rows > 0 else { return 0 }
    return rows * outlineView.rowHeight
      + max(0, rows - 1) * outlineView.intercellSpacing.height
  }

  public override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    restyleVisibleRows()
  }

  private func restyleVisibleRows() {
    withEffectiveAppearance {
      layer?.backgroundColor = NSColor.clear.cgColor
    }
    outlineView.needsDisplay = true
    outlineView.enumerateAvailableRowViews { rowView, _ in
      (rowView as? MosaicOutlineTableRowView)?.apply(theme: theme)
      (rowView.view(atColumn: 0) as? MosaicOutlineRowView)?.apply(theme: theme)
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

  fileprivate func item(for id: String) -> MosaicOutlineItem? {
    flatCache[id]
  }

  fileprivate func highlightWithoutActivating(_ id: String) {
    selectedItemID = id
  }

  fileprivate func noteKeyboardActivate(_ id: String) {
    selectedItemID = id
    onSelect?(id)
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
    invalidateIntrinsicContentSize()
  }

  public func outlineViewItemDidCollapse(_ notification: Notification) {
    recordExpansion()
    invalidateIntrinsicContentSize()
  }

  public func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
    let id = item as? String
    let kind = id.flatMap(self.item(for:))?.kind ?? .leaf
    let row = MosaicOutlineTableRowView(theme: theme)
    row.allowsInteraction = kind != .info
    row.isContextAnchored = id == contextAnchoredItemID
    return row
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
  weak var owner: MosaicOutlineView?
  private var lastContextMenuEvent: (TimeInterval, Int)?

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

  override func rightMouseDown(with event: NSEvent) {
    presentContextMenu(for: event)
  }

  override func menu(for event: NSEvent) -> NSMenu? {
    presentContextMenu(for: event)
    return nil
  }

  fileprivate func presentContextMenu(for event: NSEvent) {
    let key = (event.timestamp, event.eventNumber)
    if let last = lastContextMenuEvent, last == key { return }
    lastContextMenuEvent = key
    let point = convert(event.locationInWindow, from: nil)
    let row = self.row(at: point)
    onContextMenu?(row >= 0 ? row : nil, event)
  }

  override var acceptsFirstResponder: Bool { true }

  override func keyDown(with event: NSEvent) {
    switch event.keyCode {
    case 125:
      moveSelectableSelection(by: 1)
    case 126:
      moveSelectableSelection(by: -1)
    case 123:
      collapseOrSelectParent()
    case 124:
      expandCurrentGroup()
    case 36, 76:
      activateCurrentRow()
    default:
      super.keyDown(with: event)
    }
  }

  private func isSelectable(_ item: Any) -> Bool {
    guard let owner, let id = item as? String, let model = owner.item(for: id) else {
      return false
    }
    switch model.kind {
    case .leaf, .group: return true
    case .info: return false
    }
  }

  private func moveSelectableSelection(by delta: Int) {
    let start = selectedRow >= 0 ? selectedRow : (delta > 0 ? -1 : numberOfRows)
    var row = start + delta
    while row >= 0, row < numberOfRows {
      if let item = item(atRow: row), isSelectable(item), let id = item as? String {
        owner?.highlightWithoutActivating(id)
        scrollRowToVisible(row)
        return
      }
      row += delta
    }
  }

  private func collapseOrSelectParent() {
    guard selectedRow >= 0, let item = item(atRow: selectedRow) else { return }
    if isExpandable(item), isItemExpanded(item) {
      animator().collapseItem(item)
      return
    }
    let parent = parent(forItem: item)
    guard let parent else { return }
    let row = self.row(forItem: parent)
    guard row >= 0 else { return }
    if let id = parent as? String {
      owner?.highlightWithoutActivating(id)
    }
    scrollRowToVisible(row)
  }

  private func expandCurrentGroup() {
    guard selectedRow >= 0, let item = item(atRow: selectedRow) else { return }
    guard isExpandable(item), !isItemExpanded(item) else { return }
    animator().expandItem(item)
  }

  private func activateCurrentRow() {
    guard selectedRow >= 0, let id = item(atRow: selectedRow) as? String else { return }
    owner?.noteKeyboardActivate(id)
  }
}

/// List rows use a filled pill, not the canvas 2px-border grammar.
@MainActor
private final class MosaicOutlineTableRowView: NSTableRowView {
  private var theme: MosaicTheme
  var allowsInteraction = true
  var isContextAnchored = false {
    didSet {
      guard isContextAnchored != oldValue else { return }
      needsDisplay = true
      refreshCell()
    }
  }

  private(set) var isHovered = false {
    didSet {
      guard isHovered != oldValue else { return }
      needsDisplay = true
      refreshCell()
    }
  }

  private var isPressed = false {
    didSet {
      guard isPressed != oldValue else { return }
      needsDisplay = true
      refreshCell()
    }
  }

  init(theme: MosaicTheme) {
    self.theme = theme
    super.init(frame: .zero)
  }

  func apply(theme: MosaicTheme) {
    self.theme = theme
    needsDisplay = true
    refreshCell()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeInKeyWindow, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )
  }

  override func mouseEntered(with event: NSEvent) {
    guard allowsInteraction else { return }
    isHovered = true
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    isPressed = false
  }

  override func mouseDown(with event: NSEvent) {
    if allowsInteraction { isPressed = true }
    super.mouseDown(with: event)
  }

  override func mouseUp(with event: NSEvent) {
    isPressed = false
    super.mouseUp(with: event)
  }

  override func rightMouseDown(with event: NSEvent) {
    (superview as? SidebarOutlineView)?.rightMouseDown(with: event)
  }

  override func drawBackground(in dirtyRect: NSRect) {
    super.drawBackground(in: dirtyRect)
    guard !isSelected, allowsInteraction else { return }
    if isPressed {
      fillPill(theme.colors.pressedFill, stroke: nil)
    } else if isHovered || isContextAnchored {
      fillPill(
        theme.colors.hoverFill,
        stroke: isContextAnchored ? theme.colors.accent : nil
      )
    }
  }

  override func drawSelection(in dirtyRect: NSRect) {
    guard selectionHighlightStyle != .none else { return }
    fillPill(theme.colors.accent, stroke: nil)
  }

  private func fillPill(_ fill: NSColor, stroke: NSColor?) {
    let inset = bounds.insetBy(dx: 6, dy: 2)
    let path = NSBezierPath(
      roundedRect: inset,
      xRadius: theme.cornerRadiusSmall,
      yRadius: theme.cornerRadiusSmall
    )
    effectiveAppearance.performAsCurrentDrawingAppearance {
      fill.setFill()
      path.fill()
      if let stroke {
        stroke.setStroke()
        path.lineWidth = 1.5
        path.stroke()
      }
    }
  }

  private func refreshCell() {
    (view(atColumn: 0) as? MosaicOutlineRowView)?.refreshInteraction()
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

  func refreshInteraction() {
    applyColors(theme: theme)
  }

  func apply(theme: MosaicTheme) {
    self.theme = theme
    applyColors(theme: theme)
  }

  private func applyColors(theme: MosaicTheme) {
    let row = superview as? MosaicOutlineTableRowView
    let selected = backgroundStyle == .emphasized || row?.isSelected == true
    let engaged = row?.isHovered == true || row?.isContextAnchored == true
    let selectedInk = MosaicPalette.color(MosaicPalette.slate50)
    let normal: NSColor =
      switch kind {
      case .group: theme.colors.tertiaryText
      case .leaf: theme.colors.text
      case .info: theme.colors.grayText
      }
    let content: NSColor
    if selected {
      content = selectedInk
    } else if engaged, kind != .info {
      content = theme.colors.text
    } else {
      content = normal
    }
    titleLabel.textColor = content
    let iconColor: NSColor
    if selected {
      iconColor = selectedInk
    } else if let tint {
      iconColor = NSColor(
        srgbRed: CGFloat(tint.red),
        green: CGFloat(tint.green),
        blue: CGFloat(tint.blue),
        alpha: CGFloat(tint.alpha)
      )
    } else {
      iconColor = theme.colors.grayText
    }
    iconView.contentTintColor = iconColor
    badgeLabel.textColor = selected ? selectedInk : theme.colors.tertiaryText
  }

  override var backgroundStyle: NSView.BackgroundStyle {
    didSet { applyColors(theme: theme) }
  }
}
