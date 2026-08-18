import AppKit
import MosaicComponents
import MosaicCore

public struct NewItemSheetSection: Equatable, Sendable {
  public var title: String
  public var items: [MosaicContextMenuItem]

  public init(title: String, items: [MosaicContextMenuItem]) {
    self.title = title
    self.items = items
  }
}

@MainActor
public final class NewItemSheetViewController: MosaicSheetViewController {
  static let columnCount = 5

  private let sections: [NewItemSheetSection]
  private let onSelect: (String) -> Void
  private let onCancelled: () -> Void

  private let searchField = MosaicTextField(frame: .zero)
  private let scrollView = NSScrollView(frame: .zero)
  private let listStack = NSStackView()
  private let emptyLabel = NSTextField(wrappingLabelWithString: "")
  private var listHeightConstraint: NSLayoutConstraint?
  private var sectionHeaders: [NewItemSectionHeaderView] = []

  private var highlightedID: String?
  private var cellViews: [String: NewItemSheetCellView] = [:]
  private var visibleItemIDs: [String] = []
  private var slots: [GridSlot] = []

  public init(
    theme: MosaicTheme,
    sections: [NewItemSheetSection],
    onSelect: @escaping (String) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.sections = sections
    self.onSelect = onSelect
    self.onCancelled = onCancel
    super.init(
      title: "Choose what to place on the canvas",
      width: 660,
      theme: theme
    )
    showsCloseButton = false
    contentBottomInset = 0
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override func viewDidLoad() {
    super.viewDidLoad()
    buildContent()
    setFooterNote("Double-click an item to add it instantly")
    setActions(
      cancel: .init(title: "Cancel", style: .secondary) { [weak self] in
        self?.onCancelled()
      },
      confirm: .init(
        title: "Add to Canvas",
        style: .primary,
        isEnabledInitially: false
      ) { [weak self] in
        self?.activateHighlightedOrFirst()
      }
    )
    rebuildGrid()
  }

  public override func viewDidAppear() {
    super.viewDidAppear()
    searchField.focus()
  }

  public override func applyTheme() {
    super.applyTheme()
    searchField.theme = theme
    emptyLabel.textColor = theme.colors.tertiaryText
    for header in sectionHeaders {
      header.apply(theme: theme)
    }
    for cell in cellViews.values {
      cell.apply(theme: theme)
    }
  }

  func visibleItemIDsForTesting() -> [String] {
    visibleItemIDs
  }

  func visibleSectionTitlesForTesting() -> [String] {
    displayedSections().map(\.title)
  }

  func highlightedIDForTesting() -> String? {
    highlightedID
  }

  func showsEmptyFilterForTesting() -> Bool {
    !emptyLabel.isHidden
  }

  func cellFramesForTesting() -> [String: CGRect] {
    view.layoutSubtreeIfNeeded()
    return Dictionary(uniqueKeysWithValues: cellViews.map { ($0.key, $0.value.frame) })
  }

  func applySearchForTesting(_ query: String) {
    searchField.text = query
    rebuildGrid()
  }

  func selectForTesting(_ id: String) {
    activate(id)
  }

  func highlightForTesting(_ id: String) {
    setHighlighted(id)
  }

  func confirmForTesting() {
    activateHighlightedOrFirst()
  }

  var isConfirmEnabledForTesting: Bool { confirmButton?.isEnabled ?? false }

  func moveHighlightForTesting(dRow: Int, dCol: Int) {
    moveHighlight(dRow: dRow, dCol: dCol)
  }

  func layoutForTesting() {
    view.setFrameSize(NSSize(width: 900, height: 800))
    view.layoutSubtreeIfNeeded()
  }

  private func buildContent() {
    searchField.theme = theme
    searchField.placeholder = "Search"
    searchField.leadingSystemImage = "magnifyingglass"
    searchField.translatesAutoresizingMaskIntoConstraints = false
    searchField.onChange = { [weak self] _ in
      self?.rebuildGrid()
    }
    searchField.onCommit = { [weak self] _ in
      self?.activateHighlightedOrFirst()
    }
    searchField.onCommand = { [weak self] command in
      guard let self else { return false }
      switch command {
      case .moveDown:
        self.moveHighlight(dRow: 1, dCol: 0)
        return true
      case .moveUp:
        self.moveHighlight(dRow: -1, dCol: 0)
        return true
      case .moveLeft:
        self.moveHighlight(dRow: 0, dCol: -1)
        return true
      case .moveRight:
        self.moveHighlight(dRow: 0, dCol: 1)
        return true
      }
    }

    listStack.orientation = .vertical
    listStack.alignment = .leading
    listStack.spacing = 8
    listStack.translatesAutoresizingMaskIntoConstraints = false

    scrollView.drawsBackground = false
    scrollView.hasVerticalScroller = true
    scrollView.hasHorizontalScroller = false
    scrollView.autohidesScrollers = true
    scrollView.scrollerStyle = .overlay
    scrollView.borderType = .noBorder
    scrollView.documentView = listStack
    scrollView.translatesAutoresizingMaskIntoConstraints = false

    emptyLabel.font = .systemFont(ofSize: 13, weight: .regular)
    emptyLabel.alignment = .center
    emptyLabel.isHidden = true
    emptyLabel.translatesAutoresizingMaskIntoConstraints = false

    let height = scrollView.heightAnchor.constraint(equalToConstant: 460)
    listHeightConstraint = height

    contentView.addSubview(searchField)
    contentView.addSubview(scrollView)
    contentView.addSubview(emptyLabel)
    NSLayoutConstraint.activate([
      searchField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      searchField.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      searchField.topAnchor.constraint(equalTo: contentView.topAnchor),

      scrollView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      scrollView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      scrollView.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 8),
      scrollView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
      height,

      listStack.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
      listStack.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),
      listStack.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
      listStack.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),

      emptyLabel.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
      emptyLabel.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
      emptyLabel.leadingAnchor.constraint(
        greaterThanOrEqualTo: contentView.leadingAnchor,
        constant: 24
      ),
      emptyLabel.trailingAnchor.constraint(
        lessThanOrEqualTo: contentView.trailingAnchor,
        constant: -24
      ),
    ])
  }

  private func displayedSections() -> [NewItemSheetSection] {
    let query = searchField.text.trimmingCharacters(in: .whitespacesAndNewlines)
    if query.isEmpty { return sections.filter { !$0.items.isEmpty } }
    return sections.compactMap { section in
      if section.title.localizedCaseInsensitiveContains(query) {
        return section.items.isEmpty ? nil : section
      }
      let items = section.items.filter { $0.title.localizedCaseInsensitiveContains(query) }
      guard !items.isEmpty else { return nil }
      return NewItemSheetSection(title: section.title, items: items)
    }
  }

  private func rebuildGrid() {
    listStack.arrangedSubviews.forEach {
      listStack.removeArrangedSubview($0)
      $0.removeFromSuperview()
    }
    cellViews.removeAll()
    sectionHeaders.removeAll()
    visibleItemIDs = []
    slots = []

    let shown = displayedSections()
    let query = searchField.text.trimmingCharacters(in: .whitespacesAndNewlines)
    let isEmpty = shown.isEmpty
    emptyLabel.stringValue =
      isEmpty
      ? (query.isEmpty ? "Nothing to place." : "No results for “\(query)”")
      : ""
    emptyLabel.isHidden = !isEmpty
    scrollView.isHidden = isEmpty

    var rowBase = 0
    for section in shown {
      let header = NewItemSectionHeaderView(title: section.title, theme: theme)
      sectionHeaders.append(header)
      listStack.addArrangedSubview(header)
      header.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true
      listStack.setCustomSpacing(8, after: header)

      let flow = NewItemSheetFlowView(frame: .zero)
      for (index, item) in section.items.enumerated() {
        let cell = NewItemSheetCellView(item: item, theme: theme)
        cell.onHighlight = { [weak self] id in
          self?.setHighlighted(id)
        }
        cell.onActivate = { [weak self] id in
          self?.activate(id)
        }
        cellViews[item.id] = cell
        if item.isEnabled {
          visibleItemIDs.append(item.id)
          slots.append(
            GridSlot(
              id: item.id,
              row: rowBase + index / Self.columnCount,
              col: index % Self.columnCount
            )
          )
        }
        flow.addCell(cell)
      }
      listStack.addArrangedSubview(flow)
      flow.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true
      listStack.setCustomSpacing(14, after: flow)
      rowBase += Self.rowCount(for: section.items.count)
    }

    if let highlightedID, visibleItemIDs.contains(highlightedID) {
      setHighlighted(highlightedID)
    } else {
      setHighlighted(nil)
    }

    let fitted = min(
      460,
      max(
        180,
        CGFloat(shown.count) * (NewItemSectionHeaderView.height + 18)
          + shown.reduce(0) { $0 + NewItemSheetFlowView.height(forCount: $1.items.count) }
          + 8
      )
    )
    listHeightConstraint?.constant = fitted
    view.layoutSubtreeIfNeeded()
    scrollHighlightVisible()
  }

  private static func rowCount(for itemCount: Int) -> Int {
    guard itemCount > 0 else { return 0 }
    return (itemCount + columnCount - 1) / columnCount
  }

  private func setHighlighted(_ id: String?) {
    highlightedID = id
    confirmButton?.isEnabled = id != nil
    for (cellID, cell) in cellViews {
      cell.setHighlighted(cellID == id)
    }
    scrollHighlightVisible()
  }

  private func moveHighlight(dRow: Int, dCol: Int) {
    guard !slots.isEmpty else { return }
    if highlightedID == nil {
      setHighlighted((dRow < 0 || dCol < 0) ? slots.last?.id : slots.first?.id)
      return
    }
    let current = slots.first(where: { $0.id == highlightedID }) ?? slots[0]
    if dCol != 0 {
      guard let index = slots.firstIndex(where: { $0.id == current.id }) else { return }
      var next = index + dCol
      if next < 0 { next = slots.count - 1 }
      if next >= slots.count { next = 0 }
      setHighlighted(slots[next].id)
      return
    }
    guard dRow != 0 else { return }
    let column = slots.filter { $0.col == current.col }
    if dRow > 0 {
      if let next = column.filter({ $0.row > current.row }).min(by: { $0.row < $1.row }) {
        setHighlighted(next.id)
      } else if let wrap = column.min(by: { $0.row < $1.row }) {
        setHighlighted(wrap.id)
      }
    } else if let next = column.filter({ $0.row < current.row }).max(by: { $0.row < $1.row }) {
      setHighlighted(next.id)
    } else if let wrap = column.max(by: { $0.row < $1.row }) {
      setHighlighted(wrap.id)
    }
  }

  private func scrollHighlightVisible() {
    guard let highlightedID, let cell = cellViews[highlightedID] else { return }
    let clip = scrollView.contentView
    var rect = cell.convert(cell.bounds, to: clip)
    guard !rect.isNull, !rect.isInfinite, rect.width > 0, rect.height > 0 else { return }
    rect = rect.insetBy(dx: 0, dy: -32)
    clip.scrollToVisible(rect)
  }

  private func activateHighlightedOrFirst() {
    if let highlightedID {
      activate(highlightedID)
      return
    }
    guard let first = visibleItemIDs.first else { return }
    activate(first)
  }

  private func activate(_ id: String) {
    onSelect(id)
  }
}

private struct GridSlot: Equatable {
  var id: String
  var row: Int
  var col: Int
}

@MainActor
private final class NewItemSectionHeaderView: NSView {
  static let height: CGFloat = 28

  private let title: String
  private let titleLabel = NSTextField(labelWithString: "")

  init(title: String, theme: MosaicTheme) {
    self.title = title
    super.init(frame: .zero)
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)
    NSLayoutConstraint.activate([
      heightAnchor.constraint(equalToConstant: Self.height),
      titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
      titleLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
    ])
    apply(theme: theme)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(theme: MosaicTheme) {
    titleLabel.attributedStringValue = NSAttributedString(
      string: title.uppercased(),
      attributes: [
        .font: NSFont.systemFont(ofSize: 11, weight: .semibold),
        .foregroundColor: theme.colors.tertiaryText,
        .kern: 0.77,
      ]
    )
  }
}

@MainActor
private final class NewItemSheetFlowView: NSView {
  static let columns = NewItemSheetViewController.columnCount
  static let cellHeight: CGFloat = 108
  static let spacing: CGFloat = 6

  private var cells: [NewItemSheetCellView] = []
  private var heightConstraint: NSLayoutConstraint?

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    translatesAutoresizingMaskIntoConstraints = false
    let height = heightAnchor.constraint(equalToConstant: 0)
    height.isActive = true
    heightConstraint = height
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var isFlipped: Bool { true }

  static func height(forCount count: Int) -> CGFloat {
    guard count > 0 else { return 0 }
    let rows = (count + columns - 1) / columns
    return CGFloat(rows) * cellHeight + CGFloat(max(0, rows - 1)) * spacing
  }

  func addCell(_ cell: NewItemSheetCellView) {
    cells.append(cell)
    cell.translatesAutoresizingMaskIntoConstraints = true
    addSubview(cell)
    heightConstraint?.constant = Self.height(forCount: cells.count)
    needsLayout = true
  }

  override func layout() {
    super.layout()
    let width = bounds.width
    guard width > 0 else { return }
    let cellWidth = floor(
      (width - CGFloat(Self.columns - 1) * Self.spacing) / CGFloat(Self.columns)
    )
    for (index, cell) in cells.enumerated() {
      let row = index / Self.columns
      let column = index % Self.columns
      cell.frame = NSRect(
        x: CGFloat(column) * (cellWidth + Self.spacing),
        y: CGFloat(row) * (Self.cellHeight + Self.spacing),
        width: cellWidth,
        height: Self.cellHeight
      )
    }
  }
}

@MainActor
private final class NewItemSheetCellView: NSView {
  let item: MosaicContextMenuItem
  var onHighlight: ((String) -> Void)?
  var onActivate: ((String) -> Void)?

  private var theme: MosaicTheme
  private let well = NSView(frame: .zero)
  private let iconView = NSImageView(frame: .zero)
  private let titleLabel = NSTextField(wrappingLabelWithString: "")
  private var isHighlighted = false
  private var isPressed = false
  private var isHovered = false

  init(item: MosaicContextMenuItem, theme: MosaicTheme) {
    self.item = item
    self.theme = theme
    super.init(frame: .zero)
    wantsLayer = true

    well.wantsLayer = true
    well.translatesAutoresizingMaskIntoConstraints = false

    if let systemImage = item.systemImage {
      iconView.image = NSImage(systemSymbolName: systemImage, accessibilityDescription: item.title)
      iconView.symbolConfiguration = .init(pointSize: 20, weight: .regular)
    }
    iconView.imageScaling = .scaleProportionallyDown
    iconView.translatesAutoresizingMaskIntoConstraints = false
    well.addSubview(iconView)

    titleLabel.stringValue = item.title
    titleLabel.font = theme.fontRegular
    titleLabel.alignment = .center
    titleLabel.maximumNumberOfLines = 2
    titleLabel.lineBreakMode = .byWordWrapping
    titleLabel.translatesAutoresizingMaskIntoConstraints = false

    addSubview(well)
    addSubview(titleLabel)

    NSLayoutConstraint.activate([
      well.centerXAnchor.constraint(equalTo: centerXAnchor),
      well.topAnchor.constraint(equalTo: topAnchor, constant: 13),
      well.widthAnchor.constraint(equalToConstant: 52),
      well.heightAnchor.constraint(equalToConstant: 52),

      iconView.centerXAnchor.constraint(equalTo: well.centerXAnchor),
      iconView.centerYAnchor.constraint(equalTo: well.centerYAnchor),
      iconView.widthAnchor.constraint(equalToConstant: 26),
      iconView.heightAnchor.constraint(equalToConstant: 26),

      titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
      titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
      titleLabel.topAnchor.constraint(equalTo: well.bottomAnchor, constant: 8),
    ])

    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    setAccessibilityLabel(item.title)
    setAccessibilityIdentifier(item.id)

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeInKeyWindow, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )

    apply(theme: theme)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(theme: MosaicTheme) {
    self.theme = theme
    refreshAppearance()
  }

  func setHighlighted(_ highlighted: Bool) {
    isHighlighted = highlighted
    setAccessibilitySelected(highlighted)
    refreshAppearance()
  }

  private func refreshAppearance() {
    let enabled = item.isEnabled
    let selected = isHighlighted && enabled
    let content: NSColor =
      if !enabled {
        theme.colors.tertiaryText
      } else {
        theme.colors.text
      }
    iconView.contentTintColor = content
    titleLabel.textColor = content

    withEffectiveAppearance {
      layer?.cornerRadius = theme.cornerRadiusMedium
      if let layer {
        theme.paintSelection(
          on: layer,
          isSelected: selected,
          isHovered: isHovered && enabled && !selected,
          isPressed: isPressed && enabled && !selected,
          plate: .clear,
          idleBorder: .clear,
          idleBorderWidth: 0
        )
      }
      well.layer?.cornerRadius = theme.cornerRadiusMedium
      well.layer?.borderWidth = 1
      well.layer?.borderColor = theme.colors.sheetHairline.cgColor
      let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
      well.layer?.backgroundColor = (
        selected
          ? theme.colors.controlSurfaceHover
          : NSColor.white.withAlphaComponent(isDark ? 0.07 : 0.62)
      ).cgColor
    }
    MosaicHoverLift.apply(to: self, lifted: isHovered && enabled && !isPressed)
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    refreshAppearance()
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func mouseEntered(with event: NSEvent) {
    isHovered = true
    refreshAppearance()
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    isPressed = false
    refreshAppearance()
  }

  override func mouseDown(with event: NSEvent) {
    guard item.isEnabled else { return }
    isPressed = true
    refreshAppearance()
  }

  override func mouseUp(with event: NSEvent) {
    guard item.isEnabled else { return }
    let wasPressed = isPressed
    isPressed = false
    refreshAppearance()
    let location = convert(event.locationInWindow, from: nil)
    guard wasPressed, bounds.contains(location) else { return }
    if event.clickCount >= 2 {
      onActivate?(item.id)
    } else {
      onHighlight?(item.id)
    }
  }
}
