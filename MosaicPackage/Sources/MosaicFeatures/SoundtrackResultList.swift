import AppKit
import MosaicComponents
import MosaicCore

/// One line of the picker. Headers and separators are laid out with the picks
/// so scrolling, hit-testing, and arrow-key travel all read the same array.
enum SoundtrackListItem: Equatable {
  case header(String)
  /// `namesKind` is on only under a header that mixes kinds — under "Albums"
  /// the column would repeat what the group already said.
  case pick(SoundtrackPick, namesKind: Bool)
  case more(SoundtrackBrowse)
  case moreFeed(SoundtrackFeed)
  case seeAll(SoundtrackFeed)
  case retry(SoundtrackFeed)
  case skeleton

  var isSelectable: Bool {
    switch self {
    case .pick, .more, .moreFeed, .seeAll, .retry: true
    case .header, .skeleton: false
    }
  }

  var height: CGFloat {
    switch self {
    case .header: 24
    case .pick, .skeleton: 42
    case .more, .moreFeed, .seeAll, .retry: 32
    }
  }

  var pick: SoundtrackPick? {
    guard case .pick(let pick, _) = self else { return nil }
    return pick
  }
}

@MainActor
final class SoundtrackResultRow: NSView, SoundtrackArtworkHost {
  var onActivate: (() -> Void)?
  var onOpen: (() -> Void)?
  /// Hover-play on the thumbnail binds a container without drilling into it.
  var onPlayNow: (() -> Void)? {
    didSet { poster.onPlay = onPlayNow }
  }
  var artworkURL: URL?

  private let poster = SoundtrackPosterView(frame: .zero)
  private let titleField = NSTextField(labelWithString: "")
  private let detailField = NSTextField(labelWithString: "")
  private let kindField = NSTextField(labelWithString: "")
  private let chevron = NSImageView(frame: .zero)
  private let titleBar = NSView(frame: .zero)
  private let detailBar = NSView(frame: .zero)
  private var titleBarWidth: NSLayoutConstraint?
  private var detailBarWidth: NSLayoutConstraint?
  private var theme = MosaicTheme.standard
  private var isHovered = false
  private var isPressed = false
  private var isSelected = false
  private var opensTracks = false
  private var isSkeleton = false

  static let artSize: CGFloat = 34

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true

    poster.cornerRadius = 4
    poster.translatesAutoresizingMaskIntoConstraints = false

    titleField.lineBreakMode = .byTruncatingTail
    titleField.translatesAutoresizingMaskIntoConstraints = false
    titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    detailField.lineBreakMode = .byTruncatingTail
    detailField.translatesAutoresizingMaskIntoConstraints = false
    detailField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    kindField.alignment = .right
    kindField.translatesAutoresizingMaskIntoConstraints = false
    kindField.setContentHuggingPriority(.required, for: .horizontal)
    kindField.setContentCompressionResistancePriority(.required, for: .horizontal)

    chevron.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
    chevron.imageScaling = .scaleProportionallyDown
    chevron.translatesAutoresizingMaskIntoConstraints = false
    chevron.setContentHuggingPriority(.required, for: .horizontal)

    addSubview(poster)
    addSubview(titleField)
    addSubview(detailField)
    addSubview(kindField)
    addSubview(chevron)

    for bar in [titleBar, detailBar] {
      bar.wantsLayer = true
      bar.isHidden = true
      bar.translatesAutoresizingMaskIntoConstraints = false
      addSubview(bar)
    }
    let titleBarWidth = titleBar.widthAnchor.constraint(equalToConstant: 120)
    let detailBarWidth = detailBar.widthAnchor.constraint(equalToConstant: 80)
    self.titleBarWidth = titleBarWidth
    self.detailBarWidth = detailBarWidth

    NSLayoutConstraint.activate([
      titleBar.leadingAnchor.constraint(equalTo: titleField.leadingAnchor),
      titleBar.centerYAnchor.constraint(equalTo: titleField.centerYAnchor),
      titleBar.heightAnchor.constraint(equalToConstant: 9),
      titleBarWidth,

      detailBar.leadingAnchor.constraint(equalTo: detailField.leadingAnchor),
      detailBar.centerYAnchor.constraint(equalTo: detailField.centerYAnchor),
      detailBar.heightAnchor.constraint(equalToConstant: 7),
      detailBarWidth,

      poster.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
      poster.centerYAnchor.constraint(equalTo: centerYAnchor),
      poster.widthAnchor.constraint(equalToConstant: Self.artSize),
      poster.heightAnchor.constraint(equalToConstant: Self.artSize),

      chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
      chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
      chevron.widthAnchor.constraint(equalToConstant: 10),

      kindField.trailingAnchor.constraint(equalTo: chevron.leadingAnchor, constant: -8),
      kindField.centerYAnchor.constraint(equalTo: centerYAnchor),

      titleField.leadingAnchor.constraint(equalTo: poster.trailingAnchor, constant: 10),
      titleField.trailingAnchor.constraint(equalTo: kindField.leadingAnchor, constant: -10),
      titleField.topAnchor.constraint(equalTo: poster.topAnchor, constant: -1),

      detailField.leadingAnchor.constraint(equalTo: titleField.leadingAnchor),
      detailField.trailingAnchor.constraint(equalTo: titleField.trailingAnchor),
      detailField.topAnchor.constraint(equalTo: titleField.bottomAnchor, constant: 1),
    ])

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(pick: SoundtrackPick, theme: MosaicTheme, selected: Bool, namesKind: Bool) {
    self.theme = theme
    isSelected = selected
    opensTracks = pick.kind == .album || pick.kind == .playlist
    titleField.font = theme.fontHeadline
    detailField.font = theme.fontCaption
    kindField.font = theme.fontCaption
    titleField.stringValue = pick.title
    let artist = pick.artistName.trimmingCharacters(in: .whitespacesAndNewlines)
    detailField.stringValue = artist
    detailField.isHidden = artist.isEmpty
    let badge = pick.isLive ? "LIVE" : (namesKind ? pick.kindLabel : "")
    kindField.stringValue = badge
    kindField.isHidden = badge.isEmpty
    chevron.isHidden = !opensTracks
    poster.setArtwork(nil, placeholderTint: theme.colors.grayText)
    poster.setSkeleton(false, fill: theme.colors.controlTrack)
    isSkeleton = false
    refresh()
  }

  /// Widths a real row would land on, so the wait reads as rows about to fill
  /// in rather than one grey block.
  private static let skeletonTitleWidths: [CGFloat] = [142, 96, 178, 118, 156, 84]
  private static let skeletonDetailWidths: [CGFloat] = [74, 108, 62, 92, 70, 118]

  func applySkeleton(theme: MosaicTheme, seed: Int = 0) {
    self.theme = theme
    isSelected = false
    opensTracks = false
    onActivate = nil
    onOpen = nil
    onPlayNow = nil
    artworkURL = nil
    titleField.font = theme.fontHeadline
    detailField.font = theme.fontCaption
    titleField.stringValue = ""
    detailField.stringValue = ""
    detailField.isHidden = false
    kindField.stringValue = ""
    kindField.isHidden = true
    chevron.isHidden = true
    let slot = abs(seed) % Self.skeletonTitleWidths.count
    titleBarWidth?.constant = Self.skeletonTitleWidths[slot]
    detailBarWidth?.constant = Self.skeletonDetailWidths[slot]
    isSkeleton = true
    poster.setSkeleton(true, fill: theme.colors.controlTrack)
    refresh()
  }

  func setArtwork(_ image: NSImage?) {
    poster.setArtwork(image)
  }

  func setSelected(_ selected: Bool) {
    guard selected != isSelected else { return }
    isSelected = selected
    refresh()
  }

  private func refresh() {
    withEffectiveAppearance {
      let fill: NSColor?
      if isSelected {
        fill = theme.colors.accentMuted
      } else if isPressed {
        fill = theme.colors.text.withAlphaComponent(theme.alphaPressed)
      } else if isHovered {
        fill = theme.colors.text.withAlphaComponent(theme.alphaHover)
      } else {
        fill = nil
      }
      layer?.backgroundColor = fill?.cgColor
      layer?.cornerRadius = theme.cornerRadiusSmall
    }
    titleField.textColor = theme.colors.text
    detailField.textColor = theme.colors.grayText
    kindField.textColor = theme.colors.tertiaryText
    chevron.contentTintColor = theme.colors.tertiaryText
    titleBar.isHidden = !isSkeleton
    detailBar.isHidden = !isSkeleton
    guard isSkeleton else { return }
    withEffectiveAppearance {
      for bar in [titleBar, detailBar] {
        bar.layer?.backgroundColor = theme.colors.controlTrack.cgColor
        bar.layer?.cornerRadius = 3
      }
    }
  }

  override func mouseEntered(with event: NSEvent) {
    setHovered(true)
  }

  override func mouseExited(with event: NSEvent) {
    guard let window else {
      setHovered(false)
      return
    }
    setHovered(bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)))
  }

  func setHovered(_ hovered: Bool) {
    guard hovered != isHovered else { return }
    isHovered = hovered
    if !hovered { isPressed = false }
    refresh()
  }

  override func mouseDown(with event: NSEvent) {
    isPressed = true
    refresh()
  }

  override func mouseUp(with event: NSEvent) {
    let wasPressed = isPressed
    isPressed = false
    refresh()
    guard wasPressed else { return }
    let local = convert(event.locationInWindow, from: nil)
    guard bounds.contains(local) else { return }
    if opensTracks, local.x >= chevron.frame.minX - 8 {
      onOpen?()
    } else {
      onActivate?()
    }
  }

  override func resetCursorRects() {
    addCursorRect(bounds, cursor: .pointingHand)
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  var titleForTesting: String { titleField.stringValue }
  var detailForTesting: String { detailField.stringValue }
  var kindForTesting: String { kindField.stringValue }
  var showsChevronForTesting: Bool { !chevron.isHidden }
  var isSelectedForTesting: Bool { isSelected }
  var posterForTesting: SoundtrackPosterView { poster }
  var posterLeadingForTesting: CGFloat { poster.frame.minX }
  var titleLeadingForTesting: CGFloat { titleField.frame.minX }

  func setHoveredForTesting(_ hovered: Bool) {
    setHovered(hovered)
  }
}

@MainActor
final class SoundtrackSectionHeader: NSView {
  private let field = NSTextField(labelWithString: "")

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    field.translatesAutoresizingMaskIntoConstraints = false
    addSubview(field)
    NSLayoutConstraint.activate([
      field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
      field.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8),
      field.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(title: String, theme: MosaicTheme) {
    field.stringValue = title.uppercased()
    field.font = .systemFont(ofSize: theme.fontSizeCaption, weight: .semibold)
    field.textColor = theme.colors.tertiaryText
  }

  var titleForTesting: String { field.stringValue }
}

@MainActor
final class SoundtrackMoreRow: NSView {
  var onActivate: (() -> Void)?

  private let field = NSTextField(labelWithString: "")
  private var theme = MosaicTheme.standard
  private var isHovered = false
  private var isSelected = false

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    field.translatesAutoresizingMaskIntoConstraints = false
    addSubview(field)
    NSLayoutConstraint.activate([
      field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8 + 34 + 10),
      field.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(section: SoundtrackBrowse, theme: MosaicTheme, selected: Bool) {
    self.theme = theme
    isSelected = selected
    field.stringValue = "More \(section.title.lowercased())"
    field.font = theme.fontMedium
    refresh()
  }

  func setSelected(_ selected: Bool) {
    guard selected != isSelected else { return }
    isSelected = selected
    refresh()
  }

  private func refresh() {
    withEffectiveAppearance {
      let fill: NSColor? =
        isSelected
        ? theme.colors.accentMuted
        : (isHovered ? theme.colors.text.withAlphaComponent(theme.alphaHover) : nil)
      layer?.backgroundColor = fill?.cgColor
      layer?.cornerRadius = theme.cornerRadiusSmall
    }
    field.textColor = theme.colors.accent
  }

  override func mouseEntered(with event: NSEvent) {
    isHovered = true
    refresh()
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    refresh()
  }

  override func mouseUp(with event: NSEvent) {
    guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
    onActivate?()
  }

  override func resetCursorRects() {
    addCursorRect(bounds, cursor: .pointingHand)
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  var titleForTesting: String { field.stringValue }
}

@MainActor
final class SoundtrackFeedActionRow: NSView {
  var onActivate: (() -> Void)?

  private let field = NSTextField(labelWithString: "")
  private let chevron = NSImageView(frame: .zero)
  private var theme = MosaicTheme.standard
  private var isHovered = false
  private var isSelected = false
  private var isPressed = false
  private var pressStartedInside = false

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    setAccessibilityRole(.button)
    field.translatesAutoresizingMaskIntoConstraints = false
    chevron.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: nil)
    chevron.imageScaling = .scaleProportionallyDown
    chevron.translatesAutoresizingMaskIntoConstraints = false
    addSubview(field)
    addSubview(chevron)
    NSLayoutConstraint.activate([
      field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
      field.centerYAnchor.constraint(equalTo: centerYAnchor),
      chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
      chevron.centerYAnchor.constraint(equalTo: centerYAnchor),
      chevron.widthAnchor.constraint(equalToConstant: 10),
      field.trailingAnchor.constraint(lessThanOrEqualTo: chevron.leadingAnchor, constant: -8),
    ])
    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(
    title: String,
    theme: MosaicTheme,
    selected: Bool,
    accessibilityLabel: String? = nil
  ) {
    self.theme = theme
    isSelected = selected
    field.stringValue = title
    field.font = theme.fontMedium
    setAccessibilityLabel(accessibilityLabel ?? title)
    refresh()
  }

  func setSelected(_ selected: Bool) {
    guard selected != isSelected else { return }
    isSelected = selected
    refresh()
  }

  private func refresh() {
    withEffectiveAppearance {
      let fill: NSColor? =
        isSelected
        ? theme.colors.accentMuted
        : (isPressed ? theme.colors.text.withAlphaComponent(theme.alphaPressed)
        : (isHovered ? theme.colors.text.withAlphaComponent(theme.alphaHover) : nil)
        )
      layer?.backgroundColor = fill?.cgColor
      layer?.cornerRadius = theme.cornerRadiusSmall
    }
    field.textColor = theme.colors.accent
    chevron.contentTintColor = theme.colors.accent
  }

  override func mouseEntered(with event: NSEvent) {
    isHovered = true
    refresh()
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    refresh()
  }

  override func hitTest(_ point: NSPoint) -> NSView? {
    // `NSView.hitTest(_:)` is asked with the point in the superview's
    // coordinate space here. Using bounds would only work while a row sat at
    // the origin and would let a click fall through to the sheet backdrop.
    frame.contains(point) ? self : nil
  }

  override func mouseDown(with event: NSEvent) {
    pressStartedInside = bounds.contains(convert(event.locationInWindow, from: nil))
    isPressed = pressStartedInside
    refresh()
  }

  override func mouseUp(with event: NSEvent) {
    let releasedInside = bounds.contains(convert(event.locationInWindow, from: nil))
    let shouldActivate = pressStartedInside && releasedInside
    pressStartedInside = false
    isPressed = false
    refresh()
    guard shouldActivate else { return }
    onActivate?()
  }

  override func resetCursorRects() {
    addCursorRect(bounds, cursor: .pointingHand)
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  var titleForTesting: String { field.stringValue }
  var contentLeadingForTesting: CGFloat { field.frame.minX }
  var isPressedForTesting: Bool { isPressed }
}

/// The picker's one list. Every state — library, search results, recents,
/// loading — is the same array of rows, so there is nothing to swap when the
/// content changes: only the items differ.
@MainActor
final class SoundtrackResultListView: NSView {
  var theme: MosaicTheme = .standard
  var onActivate: ((Int) -> Void)?
  var onOpen: ((Int) -> Void)?
  var onPlayNow: ((Int) -> Void)?
  var onReveal: ((Int) -> Void)?
  var onSeeAll: ((Int) -> Void)?
  var onRetry: ((Int) -> Void)?

  private(set) var items: [SoundtrackListItem] = []
  private var rowViews: [NSView] = []
  private var heightConstraint: NSLayoutConstraint?

  private(set) var selectedIndex: Int?

  override var isFlipped: Bool { true }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    translatesAutoresizingMaskIntoConstraints = false
    let height = heightAnchor.constraint(equalToConstant: 1)
    height.priority = .required
    heightConstraint = height
    height.isActive = true
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
  }

  var isShowingSkeletons: Bool { items.contains(.skeleton) }

  func apply(items next: [SoundtrackListItem], selecting: Int? = nil) {
    items = next
    rowViews.forEach { $0.removeFromSuperview() }
    rowViews = next.map { item in
      switch item {
      case .header: SoundtrackSectionHeader(frame: .zero)
      case .pick, .skeleton: SoundtrackResultRow(frame: .zero)
      case .more: SoundtrackMoreRow(frame: .zero)
      case .moreFeed, .seeAll, .retry: SoundtrackFeedActionRow(frame: .zero)
      }
    }
    rowViews.forEach(addSubview)
    selectedIndex = selecting ?? firstSelectableIndex()
    refreshRows()
    refreshHeight()
    needsLayout = true
  }

  private func refreshRows() {
    for (index, item) in items.enumerated() {
      let selected = index == selectedIndex
      switch item {
      case .header(let title):
        (rowViews[index] as? SoundtrackSectionHeader)?.apply(title: title, theme: theme)
      case .pick(let pick, let namesKind):
        guard let row = rowViews[index] as? SoundtrackResultRow else { continue }
        row.apply(pick: pick, theme: theme, selected: selected, namesKind: namesKind)
        row.onActivate = { [weak self] in self?.onActivate?(index) }
        row.onOpen = { [weak self] in self?.onOpen?(index) }
        row.onPlayNow = pick.kind == .song ? nil : { [weak self] in self?.onPlayNow?(index) }
      case .more(let section):
        guard let row = rowViews[index] as? SoundtrackMoreRow else { continue }
        row.apply(section: section, theme: theme, selected: selected)
        row.onActivate = { [weak self] in self?.onActivate?(index) }
      case .seeAll(let feed):
        guard let row = rowViews[index] as? SoundtrackFeedActionRow else { continue }
        row.apply(
          title: "See all \(feed.title.lowercased())",
          theme: theme,
          selected: selected,
          accessibilityLabel: "See all \(feed.title)"
        )
        row.onActivate = { [weak self] in self?.onSeeAll?(index) }
      case .moreFeed(let feed):
        guard let row = rowViews[index] as? SoundtrackFeedActionRow else { continue }
        row.apply(
          title: "Load more \(feed.title.lowercased())",
          theme: theme,
          selected: selected,
          accessibilityLabel: "Load more \(feed.title)"
        )
        row.onActivate = { [weak self] in self?.onActivate?(index) }
      case .retry(let feed):
        guard let row = rowViews[index] as? SoundtrackFeedActionRow else { continue }
        row.apply(
          title: "Retry \(feed.title.lowercased())",
          theme: theme,
          selected: selected,
          accessibilityLabel: "Retry \(feed.title)"
        )
        row.onActivate = { [weak self] in self?.onRetry?(index) }
      case .skeleton:
        (rowViews[index] as? SoundtrackResultRow)?.applySkeleton(theme: theme, seed: index)
      }
    }
  }

  // MARK: - Selection

  func firstSelectableIndex() -> Int? {
    items.firstIndex(where: \.isSelectable)
  }

  func select(_ index: Int?) {
    guard index != selectedIndex else { return }
    if let previous = selectedIndex, rowViews.indices.contains(previous) {
      (rowViews[previous] as? SoundtrackResultRow)?.setSelected(false)
      (rowViews[previous] as? SoundtrackMoreRow)?.setSelected(false)
      (rowViews[previous] as? SoundtrackFeedActionRow)?.setSelected(false)
    }
    selectedIndex = index
    guard let index, rowViews.indices.contains(index) else { return }
    (rowViews[index] as? SoundtrackResultRow)?.setSelected(true)
    (rowViews[index] as? SoundtrackMoreRow)?.setSelected(true)
    (rowViews[index] as? SoundtrackFeedActionRow)?.setSelected(true)
    scrollSelectionIntoView()
  }

  /// Walks past headers so a arrow press always lands on something you can act
  /// on, and stops at the ends rather than wrapping.
  @discardableResult
  func moveSelection(by step: Int) -> Bool {
    guard step != 0 else { return false }
    var cursor = selectedIndex ?? (step > 0 ? -1 : items.count)
    while true {
      cursor += step
      guard items.indices.contains(cursor) else { return false }
      if items[cursor].isSelectable {
        select(cursor)
        return true
      }
    }
  }

  func selectedItem() -> SoundtrackListItem? {
    guard let selectedIndex, items.indices.contains(selectedIndex) else { return nil }
    return items[selectedIndex]
  }

  private func scrollSelectionIntoView() {
    guard let selectedIndex, rowViews.indices.contains(selectedIndex) else { return }
    let frame = rowViews[selectedIndex].frame.insetBy(dx: 0, dy: -8)
    scrollToVisible(frame)
  }

  // MARK: - Layout

  override func layout() {
    super.layout()
    let width = bounds.width
    guard width > 0 else { return }
    var y: CGFloat = 0
    for (index, item) in items.enumerated() {
      let height = item.height
      rowViews[index].frame = NSRect(x: 0, y: y, width: width, height: height)
      y += height
    }
    refreshHeight()
    revealVisibleRows()
  }

  private func refreshHeight() {
    let height = items.reduce(CGFloat(0)) { $0 + $1.height }
    if abs((heightConstraint?.constant ?? 0) - height) > 0.5 {
      heightConstraint?.constant = max(height, 1)
    }
  }

  func contentHeight() -> CGFloat {
    items.reduce(CGFloat(0)) { $0 + $1.height }
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    NotificationCenter.default.removeObserver(
      self,
      name: NSView.boundsDidChangeNotification,
      object: nil
    )
    guard window != nil, let clip = enclosingScrollView?.contentView else { return }
    clip.postsBoundsChangedNotifications = true
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(clipViewBoundsChanged),
      name: NSView.boundsDidChangeNotification,
      object: clip
    )
    revealVisibleRows()
  }

  @objc private func clipViewBoundsChanged(_ notification: Notification) {
    revealVisibleRows()
  }

  func revealVisibleRows() {
    let visible = visibleRect
    guard visible.width > 0, visible.height > 0 else { return }
    for index in rowViews.indices where rowViews[index].frame.intersects(visible) {
      onReveal?(index)
    }
  }

  func hosts(matching url: URL) -> [SoundtrackArtworkHost] {
    rowViews.compactMap { $0 as? SoundtrackResultRow }.filter { $0.artworkURL == url }
  }

  func host(at index: Int) -> SoundtrackArtworkHost? {
    guard rowViews.indices.contains(index) else { return nil }
    return rowViews[index] as? SoundtrackResultRow
  }

  var rowsForTesting: [NSView] { rowViews }
  var pickRowsForTesting: [SoundtrackResultRow] {
    rowViews.compactMap { $0 as? SoundtrackResultRow }
  }
  var headersForTesting: [SoundtrackSectionHeader] {
    rowViews.compactMap { $0 as? SoundtrackSectionHeader }
  }
  var moreRowsForTesting: [SoundtrackMoreRow] {
    rowViews.compactMap { $0 as? SoundtrackMoreRow }
  }
  var feedActionRowsForTesting: [SoundtrackFeedActionRow] {
    rowViews.compactMap { $0 as? SoundtrackFeedActionRow }
  }

  func syncHoverFromMouse() {
    guard let window else { return }
    let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
    for view in rowViews {
      guard let row = view as? SoundtrackResultRow else { continue }
      row.setHovered(row.frame.contains(point))
    }
  }
}

/// The bound soundtrack, as one line above the list. It is the only place the
/// picker states what the room is on, so nothing else has to move to make room
/// for it — it is simply detached from the header stack when nothing is bound.
@MainActor
final class SoundtrackNowPlayingRow: NSView {
  var onClear: (() -> Void)?

  private let poster = SoundtrackPosterView(frame: .zero)
  private let captionField = NSTextField(labelWithString: "Now playing")
  private let titleField = NSTextField(labelWithString: "")
  private let clearButton = MosaicButton(title: "Clear", style: .plain)

  static let artSize: CGFloat = 32

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true

    poster.cornerRadius = 4
    poster.translatesAutoresizingMaskIntoConstraints = false
    captionField.translatesAutoresizingMaskIntoConstraints = false
    titleField.lineBreakMode = .byTruncatingTail
    titleField.translatesAutoresizingMaskIntoConstraints = false
    titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    clearButton.translatesAutoresizingMaskIntoConstraints = false
    clearButton.setContentHuggingPriority(.required, for: .horizontal)
    clearButton.onActivate = { [weak self] in self?.onClear?() }

    addSubview(poster)
    addSubview(captionField)
    addSubview(titleField)
    addSubview(clearButton)

    NSLayoutConstraint.activate([
      heightAnchor.constraint(equalToConstant: 46),
      poster.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
      poster.centerYAnchor.constraint(equalTo: centerYAnchor),
      poster.widthAnchor.constraint(equalToConstant: Self.artSize),
      poster.heightAnchor.constraint(equalToConstant: Self.artSize),

      clearButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
      clearButton.centerYAnchor.constraint(equalTo: centerYAnchor),

      captionField.leadingAnchor.constraint(equalTo: poster.trailingAnchor, constant: 10),
      captionField.topAnchor.constraint(equalTo: poster.topAnchor),

      titleField.leadingAnchor.constraint(equalTo: captionField.leadingAnchor),
      titleField.trailingAnchor.constraint(
        equalTo: clearButton.leadingAnchor,
        constant: -10
      ),
      titleField.topAnchor.constraint(equalTo: captionField.bottomAnchor, constant: 1),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(_ soundtrack: RoomSoundtrack, theme: MosaicTheme) {
    captionField.font = theme.fontCaption
    captionField.textColor = theme.colors.grayText
    titleField.font = theme.fontHeadline
    titleField.textColor = theme.colors.text
    titleField.stringValue = soundtrack.displayName
    clearButton.theme = theme
    poster.setArtwork(nil, placeholderTint: theme.colors.grayText)
    withEffectiveAppearance {
      layer?.backgroundColor = theme.colors.controlTrack.cgColor
      layer?.cornerRadius = theme.cornerRadiusMedium
    }
  }

  func setArtwork(_ image: NSImage?) {
    poster.setArtwork(image)
  }

  var titleForTesting: String { titleField.stringValue }
  var captionForTesting: String { captionField.stringValue }
  var posterForTesting: SoundtrackPosterView { poster }
  var clearButtonForTesting: MosaicButton { clearButton }
}

/// The trail back out of a record. Present only while one is open, so the list
/// and the record page never fight over where the scroll view starts.
@MainActor
final class SoundtrackCrumbRow: NSView {
  var onBack: (() -> Void)?

  private let backButton = MosaicButton(
    title: "All music",
    systemImage: "chevron.left",
    style: .plain
  )
  private let separatorField = NSTextField(labelWithString: "/")
  private let currentField = NSTextField(labelWithString: "")

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    backButton.translatesAutoresizingMaskIntoConstraints = false
    backButton.setContentHuggingPriority(.required, for: .horizontal)
    backButton.onActivate = { [weak self] in self?.onBack?() }
    separatorField.translatesAutoresizingMaskIntoConstraints = false
    separatorField.setContentHuggingPriority(.required, for: .horizontal)
    currentField.lineBreakMode = .byTruncatingTail
    currentField.translatesAutoresizingMaskIntoConstraints = false

    addSubview(backButton)
    addSubview(separatorField)
    addSubview(currentField)
    NSLayoutConstraint.activate([
      heightAnchor.constraint(equalToConstant: 24),
      backButton.leadingAnchor.constraint(equalTo: leadingAnchor),
      backButton.centerYAnchor.constraint(equalTo: centerYAnchor),
      separatorField.leadingAnchor.constraint(equalTo: backButton.trailingAnchor, constant: 6),
      separatorField.centerYAnchor.constraint(equalTo: centerYAnchor),
      currentField.leadingAnchor.constraint(equalTo: separatorField.trailingAnchor, constant: 6),
      currentField.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
      currentField.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(current: String, theme: MosaicTheme) {
    backButton.theme = theme
    separatorField.font = theme.fontCaption
    separatorField.textColor = theme.colors.tertiaryText
    currentField.font = theme.fontMedium
    currentField.textColor = theme.colors.text
    currentField.stringValue = current
  }

  var currentForTesting: String { currentField.stringValue }
  var backButtonForTesting: MosaicButton { backButton }
}
