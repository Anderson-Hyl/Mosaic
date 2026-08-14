import AppKit
import MosaicComponents
import MosaicCore
import UniformTypeIdentifiers

/// Files tile: a directory tree with a side-by-side read-only preview.
///
/// The tree lists the configured root — the tile's own pinned folder if one
/// was dropped in, else the workspace/room directory plus the configured
/// subdirectory. Reading is lazy and capped the way the code tile's is: a
/// tile is a window onto a folder, not a file manager.
@MainActor
final class FilesNodeView: NSView {
  var onRequestToggleMaximize: (() -> Void)?
  var onRequestClose: (() -> Void)?
  var onRequestSettings: (() -> Void)?
  /// The durable half of an interaction — selecting a file rewrites the
  /// tile's configuration JSON, same debounced path a note's typing takes.
  var onStateChange: ((CanvasNodeID, String) -> Void)?
  /// Directory of the workspace region holding this tile; nil for a free tile.
  var workingDirectory: ((CanvasNodeID) -> String?)?

  private(set) var nodeID: CanvasNodeID
  private var tier: NodeRenderTier
  private var theme: MosaicTheme
  private let sessions: FilesSessionStore
  private var isSelected = false
  private var isMaximized = false
  private var configuration = FilesTileConfiguration()
  private var rootItem: FileSystemItem?

  private let titleLabel = NSTextField(labelWithString: "")
  private let shortcutBadge = NSTextField(labelWithString: "")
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

  private let rootLabel = NSTextField(labelWithString: "")
  private let refreshButton = TileTitleBarButton(
    systemImage: "arrow.clockwise",
    accessibilityLabel: "Refresh"
  )
  private let pathLabel = NSTextField(labelWithString: "")
  private let outline = NSOutlineView()
  private let outlineScroll = NSScrollView()
  private let divider = NSView()
  private let headerDivider = NSView()
  private let previewScroll = NSScrollView()
  private let previewText = NSTextView()
  private let previewImage = NSImageView()
  private let previewPlaceholder = NSTextField(labelWithString: "")
  private let treeCap = NSTextField(labelWithString: "")

  private var previewedPath: String?

  private let padding: CGFloat = 12
  private let titleToBody: CGFloat = 6
  private let titleBarButtonSize: CGFloat = 18
  private let maximizedTitleBarButtonSize: CGFloat = 24
  private var titleBarButtonSizeConstraints: [NSLayoutConstraint] = []
  /// The tree pane's share of the width — the sample's proportions.
  private let treeFraction: CGFloat = 0.44

  init(
    node: CanvasNode,
    tier: NodeRenderTier,
    theme: MosaicTheme,
    sessions: FilesSessionStore
  ) {
    self.nodeID = node.id
    self.tier = tier
    self.theme = theme
    self.sessions = sessions
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = 10
    layer?.masksToBounds = true

    titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.maximumNumberOfLines = 1
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)

    shortcutBadge.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
    shortcutBadge.translatesAutoresizingMaskIntoConstraints = false
    shortcutBadge.setContentCompressionResistancePriority(.required, for: .horizontal)
    addSubview(shortcutBadge)

    for button in [settingsButton, maximizeButton, closeButton] {
      button.translatesAutoresizingMaskIntoConstraints = false
      addSubview(button)
    }
    settingsButton.onActivate = { [weak self] in self?.onRequestSettings?() }
    maximizeButton.onActivate = { [weak self] in self?.onRequestToggleMaximize?() }
    closeButton.onActivate = { [weak self] in self?.onRequestClose?() }

    rootLabel.font = .systemFont(ofSize: 11, weight: .semibold)
    rootLabel.lineBreakMode = .byTruncatingMiddle
    rootLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(rootLabel)

    refreshButton.translatesAutoresizingMaskIntoConstraints = false
    refreshButton.onActivate = { [weak self] in self?.refresh() }
    addSubview(refreshButton)

    pathLabel.font = .systemFont(ofSize: 11, weight: .regular)
    pathLabel.lineBreakMode = .byTruncatingMiddle
    pathLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(pathLabel)

    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("file"))
    column.resizingMask = .autoresizingMask
    outline.addTableColumn(column)
    outline.outlineTableColumn = column
    outline.headerView = nil
    outline.rowHeight = 22
    outline.indentationPerLevel = 12
    outline.autoresizesOutlineColumn = false
    outline.selectionHighlightStyle = .regular
    outline.style = .plain
    outline.indentationMarkerFollowsCell = false
    outline.backgroundColor = .clear
    outline.floatsGroupRows = false
    outline.dataSource = self
    outline.delegate = self

    outlineScroll.documentView = outline
    outlineScroll.hasVerticalScroller = true
    outlineScroll.autohidesScrollers = true
    outlineScroll.scrollerStyle = .overlay
    outlineScroll.drawsBackground = false
    outlineScroll.borderType = .noBorder
    outlineScroll.translatesAutoresizingMaskIntoConstraints = false
    addSubview(outlineScroll)

    treeCap.font = .systemFont(ofSize: 10, weight: .regular)
    treeCap.translatesAutoresizingMaskIntoConstraints = false
    addSubview(treeCap)

    for line in [divider, headerDivider] {
      line.wantsLayer = true
      line.translatesAutoresizingMaskIntoConstraints = false
      addSubview(line)
    }

    previewText.isEditable = false
    previewText.isSelectable = true
    previewText.drawsBackground = false
    previewText.isVerticallyResizable = true
    previewText.isHorizontallyResizable = false
    previewText.textContainerInset = NSSize(width: 0, height: 4)
    previewText.textContainer?.widthTracksTextView = true
    previewText.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
    previewScroll.documentView = previewText
    previewScroll.hasVerticalScroller = true
    previewScroll.autohidesScrollers = true
    previewScroll.scrollerStyle = .overlay
    previewScroll.drawsBackground = false
    previewScroll.borderType = .noBorder
    previewScroll.translatesAutoresizingMaskIntoConstraints = false
    addSubview(previewScroll)

    previewImage.imageScaling = .scaleProportionallyUpOrDown
    previewImage.imageAlignment = .alignCenter
    previewImage.translatesAutoresizingMaskIntoConstraints = false
    for axis in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
      previewImage.setContentCompressionResistancePriority(.defaultLow, for: axis)
      previewImage.setContentHuggingPriority(.defaultLow, for: axis)
    }
    addSubview(previewImage)

    previewPlaceholder.font = .systemFont(ofSize: 11, weight: .regular)
    previewPlaceholder.lineBreakMode = .byTruncatingMiddle
    previewPlaceholder.alignment = .center
    previewPlaceholder.translatesAutoresizingMaskIntoConstraints = false
    addSubview(previewPlaceholder)

    NSLayoutConstraint.activate([
      titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: padding),

      shortcutBadge.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
      shortcutBadge.firstBaselineAnchor.constraint(equalTo: titleLabel.firstBaselineAnchor),
      shortcutBadge.trailingAnchor.constraint(
        lessThanOrEqualTo: settingsButton.leadingAnchor,
        constant: -8
      ),

      closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
      closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      maximizeButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -2),
      maximizeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      settingsButton.trailingAnchor.constraint(equalTo: maximizeButton.leadingAnchor, constant: -2),
      settingsButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

      rootLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      rootLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: titleToBody + 2),
      rootLabel.trailingAnchor.constraint(
        lessThanOrEqualTo: refreshButton.leadingAnchor,
        constant: -4
      ),

      refreshButton.centerYAnchor.constraint(equalTo: rootLabel.centerYAnchor),
      refreshButton.trailingAnchor.constraint(equalTo: divider.leadingAnchor, constant: -6),
      refreshButton.widthAnchor.constraint(equalToConstant: 18),
      refreshButton.heightAnchor.constraint(equalToConstant: 18),

      pathLabel.leadingAnchor.constraint(equalTo: divider.trailingAnchor, constant: 10),
      pathLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      pathLabel.centerYAnchor.constraint(equalTo: rootLabel.centerYAnchor),

      headerDivider.leadingAnchor.constraint(equalTo: leadingAnchor),
      headerDivider.trailingAnchor.constraint(equalTo: trailingAnchor),
      headerDivider.topAnchor.constraint(equalTo: rootLabel.bottomAnchor, constant: 6),
      headerDivider.heightAnchor.constraint(equalToConstant: 1),

      divider.topAnchor.constraint(equalTo: headerDivider.bottomAnchor),
      divider.bottomAnchor.constraint(equalTo: bottomAnchor),
      divider.widthAnchor.constraint(equalToConstant: 1),

      outlineScroll.leadingAnchor.constraint(equalTo: leadingAnchor),
      outlineScroll.trailingAnchor.constraint(equalTo: divider.leadingAnchor),
      outlineScroll.topAnchor.constraint(equalTo: headerDivider.bottomAnchor),
      outlineScroll.bottomAnchor.constraint(equalTo: treeCap.topAnchor),

      treeCap.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      treeCap.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),

      previewScroll.leadingAnchor.constraint(equalTo: divider.trailingAnchor, constant: 10),
      previewScroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      previewScroll.topAnchor.constraint(equalTo: headerDivider.bottomAnchor, constant: 4),
      previewScroll.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding),

      previewImage.leadingAnchor.constraint(equalTo: divider.trailingAnchor, constant: 10),
      previewImage.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      previewImage.topAnchor.constraint(equalTo: headerDivider.bottomAnchor, constant: 8),
      previewImage.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding),

      previewPlaceholder.centerYAnchor.constraint(equalTo: previewScroll.centerYAnchor),
      previewPlaceholder.leadingAnchor.constraint(
        equalTo: divider.trailingAnchor, constant: 10
      ),
      previewPlaceholder.trailingAnchor.constraint(
        equalTo: trailingAnchor, constant: -padding
      ),
    ])
    // The divider sits at a fixed fraction of the width, which needs the
    // multiplier form rather than an anchor constant.
    NSLayoutConstraint(
      item: divider, attribute: .leading, relatedBy: .equal,
      toItem: self, attribute: .trailing, multiplier: treeFraction, constant: 0
    ).isActive = true

    titleBarButtonSizeConstraints = [settingsButton, maximizeButton, closeButton]
      .flatMap { button in
        [
          button.widthAnchor.constraint(equalToConstant: titleBarButtonSize),
          button.heightAnchor.constraint(equalToConstant: titleBarButtonSize),
        ]
      }
    NSLayoutConstraint.activate(titleBarButtonSizeConstraints)

    apply(node: node, tier: tier, theme: theme, isSelected: false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func detachOutline() {
    outline.dataSource = nil
    outline.delegate = nil
    outline.removeFromSuperview()
    outlineScroll.removeFromSuperview()
  }

  override var isFlipped: Bool { true }

  override func hitTest(_ point: NSPoint) -> NSView? {
    let local = convert(point, from: superview)
    if settingsButton.frame.contains(local) || maximizeButton.frame.contains(local)
      || closeButton.frame.contains(local)
    {
      return super.hitTest(point)
    }
    if titleBarRect.contains(local) { return nil }
    if !isMaximized, resizeHandleRect.contains(local) { return nil }
    guard tier == .live else { return nil }
    return super.hitTest(point)
  }

  private var titleBarRect: NSRect {
    NSRect(x: 0, y: 0, width: bounds.width, height: titleLabel.frame.maxY + titleToBody)
  }

  private var resizeHandleRect: NSRect {
    NSRect(x: bounds.maxX - 16, y: bounds.maxY - 16, width: 16, height: 16)
  }

  func apply(
    node: CanvasNode,
    tier: NodeRenderTier,
    theme: MosaicTheme,
    isSelected: Bool,
    isMaximized: Bool = false
  ) {
    // Host views are recycled onto different nodes; runtime tree state must
    // not leak across tiles.
    if nodeID != node.id {
      nodeID = node.id
      rootItem = nil
      previewedPath = nil
    }
    self.tier = tier
    self.theme = theme
    self.isSelected = isSelected
    self.isMaximized = isMaximized
    configuration = FilesTileConfiguration.parse(content: node.content)

    titleLabel.stringValue = node.title
    shortcutBadge.stringValue = node.shortcutDigit.map { "⌘\($0)" } ?? ""
    let chromeHidden = tier == .thumbnail
    shortcutBadge.isHidden = chromeHidden
    settingsButton.isHidden = chromeHidden
    maximizeButton.isHidden = chromeHidden
    closeButton.isHidden = chromeHidden
    let buttonSize = isMaximized ? maximizedTitleBarButtonSize : titleBarButtonSize
    for constraint in titleBarButtonSizeConstraints {
      constraint.constant = buttonSize
    }
    settingsButton.setProminent(isMaximized)
    maximizeButton.setProminent(isMaximized)
    closeButton.setProminent(isMaximized)
    maximizeButton.setSystemImage(
      isMaximized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
      accessibilityLabel: isMaximized ? "Restore" : "Maximize"
    )

    let bodyHidden = tier == .thumbnail
    for view in [
      rootLabel, refreshButton, pathLabel, outlineScroll, divider, headerDivider,
      previewScroll, previewImage, previewPlaceholder, treeCap,
    ] as [NSView] {
      view.isHidden = bodyHidden
    }

    if !bodyHidden {
      reloadTreeIfRootChanged()
      updatePreview()
    }

    applyColors()
  }

  // MARK: - Tree

  /// Base directory when the tile pins no folder of its own: the workspace
  /// region's directory, else the room's, else home.
  private var baseDirectory: String {
    workingDirectory?(nodeID)
      ?? sessions.defaultDirectory
      ?? FileManager.default.homeDirectoryForCurrentUser.path
  }

  private var resolvedRoot: String {
    configuration.resolvedRoot(base: baseDirectory)
  }

  private func reloadTreeIfRootChanged() {
    let root = resolvedRoot
    if rootItem?.path != root {
      rootItem = FileSystemItem(path: root)
      outline.reloadData()
      restoreExpansion()
    }
    rootLabel.stringValue = (root as NSString).lastPathComponent.uppercased()
    rootLabel.toolTip = root
    var isDirectory: ObjCBool = false
    let exists = FileManager.default.fileExists(atPath: root, isDirectory: &isDirectory)
    treeCap.isHidden = true
    if !exists || !isDirectory.boolValue {
      treeCap.isHidden = false
      // TODO: localize once a String Catalog is in place.
      treeCap.stringValue = "no such folder"
    }
  }

  private func refresh() {
    rootItem = FileSystemItem(path: resolvedRoot)
    outline.reloadData()
    restoreExpansion()
    previewedPath = nil
    updatePreview()
  }

  private func restoreExpansion() {
    // Parents first, or a child's row does not exist yet to expand.
    let paths = sessions.expandedPaths(for: nodeID).sorted { $0.count < $1.count }
    for path in paths {
      guard let item = rootItem?.descendant(at: path) else { continue }
      outline.expandItem(item)
    }
    highlightSelectedFile()
  }

  private func highlightSelectedFile() {
    guard let selected = configuration.selectedPath,
      let item = rootItem?.descendant(at: selected)
    else { return }
    let row = outline.row(forItem: item)
    guard row >= 0, outline.selectedRow != row else { return }
    outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
  }

  // MARK: - Preview

  private func updatePreview() {
    let selected = configuration.selectedPath
    pathLabel.stringValue = selected.map(relativeDisplayPath(for:)) ?? ""
    guard previewedPath != selected else { return }
    previewedPath = selected

    previewScroll.isHidden = true
    previewImage.isHidden = true
    previewImage.image = nil
    previewText.string = ""
    previewPlaceholder.isHidden = false
    // TODO: localize once a String Catalog is in place.
    previewPlaceholder.stringValue = "Select a file"

    guard let selected else { return }
    guard FileManager.default.fileExists(atPath: selected) else {
      previewPlaceholder.stringValue = "file not found"
      return
    }
    let type = UTType(filenameExtension: (selected as NSString).pathExtension)
    if type?.conforms(to: .image) == true, let image = NSImage(contentsOfFile: selected) {
      previewImage.image = image
      previewImage.isHidden = false
      previewPlaceholder.isHidden = true
      return
    }
    if let text = CanvasFileDrop.text(atPath: selected) {
      previewText.string = text
      previewScroll.isHidden = false
      previewPlaceholder.isHidden = true
      return
    }
    previewPlaceholder.stringValue = "no preview · binary file"
  }

  private func relativeDisplayPath(for path: String) -> String {
    let root = resolvedRoot
    guard path.hasPrefix(root + "/") else { return (path as NSString).lastPathComponent }
    return String(path.dropFirst(root.count + 1))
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
        layer?.borderColor =
          (isSelected ? theme.colors.accent : theme.colors.border).cgColor
      case .live:
        layer?.borderWidth = 2
        layer?.borderColor = theme.colors.accent.cgColor
      }
      divider.layer?.backgroundColor = theme.colors.subtleBorder.cgColor
      headerDivider.layer?.backgroundColor = theme.colors.subtleBorder.cgColor
    }
    titleLabel.textColor = theme.colors.text
    shortcutBadge.textColor = theme.colors.tertiaryText
    rootLabel.textColor = theme.colors.grayText
    pathLabel.textColor = theme.colors.grayText
    treeCap.textColor = theme.colors.tertiaryText
    previewText.textColor = theme.colors.text
    previewPlaceholder.textColor = theme.colors.tertiaryText
    settingsButton.apply(tint: theme.colors.grayText)
    maximizeButton.apply(tint: theme.colors.grayText)
    closeButton.apply(tint: theme.colors.grayText)
    refreshButton.apply(tint: theme.colors.grayText)
    outline.reloadData()
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyColors()
  }
}

// MARK: - Outline data source / delegate

extension FilesNodeView: NSOutlineViewDataSource, NSOutlineViewDelegate {
  func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
    guard let node = (item as? FileSystemItem) ?? rootItem else { return 0 }
    return node.children.count
  }

  func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
    let node = (item as? FileSystemItem) ?? rootItem
    return node!.children[index]
  }

  func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
    (item as? FileSystemItem)?.isDirectory ?? false
  }

  func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool {
    false
  }

  func outlineView(
    _ outlineView: NSOutlineView,
    viewFor tableColumn: NSTableColumn?,
    item: Any
  ) -> NSView? {
    guard let node = item as? FileSystemItem else { return nil }
    let identifier = NSUserInterfaceItemIdentifier("files.row")
    let cell =
      outlineView.makeView(withIdentifier: identifier, owner: nil) as? FilesRowView
      ?? FilesRowView(identifier: identifier)
    cell.configure(with: node, theme: theme)
    return cell
  }

  func outlineViewItemDidExpand(_ notification: Notification) {
    guard let item = notification.userInfo?["NSObject"] as? FileSystemItem else { return }
    sessions.setExpanded(item.path, true, for: nodeID)
  }

  func outlineViewItemDidCollapse(_ notification: Notification) {
    guard let item = notification.userInfo?["NSObject"] as? FileSystemItem else { return }
    sessions.setExpanded(item.path, false, for: nodeID)
  }

  func outlineViewSelectionDidChange(_ notification: Notification) {
    guard let item = outline.item(atRow: outline.selectedRow) as? FileSystemItem,
      !item.isDirectory
    else { return }
    guard configuration.selectedPath != item.path else { return }
    configuration.selectedPath = item.path
    updatePreview()
    onStateChange?(nodeID, configuration.contentValue)
  }
}

/// One tree row: a glyph and a name in the tile's own type ramp.
@MainActor
private final class FilesRowView: NSTableCellView {
  private let icon = NSImageView()
  private let name = NSTextField(labelWithString: "")

  init(identifier: NSUserInterfaceItemIdentifier) {
    super.init(frame: .zero)
    self.identifier = identifier
    icon.translatesAutoresizingMaskIntoConstraints = false
    name.font = .systemFont(ofSize: 11.5, weight: .regular)
    name.lineBreakMode = .byTruncatingMiddle
    name.translatesAutoresizingMaskIntoConstraints = false
    addSubview(icon)
    addSubview(name)
    NSLayoutConstraint.activate([
      icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
      icon.centerYAnchor.constraint(equalTo: centerYAnchor),
      icon.widthAnchor.constraint(equalToConstant: 14),
      icon.heightAnchor.constraint(equalToConstant: 14),
      name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 5),
      name.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4),
      name.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func configure(with item: FileSystemItem, theme: MosaicTheme) {
    name.stringValue = item.name
    name.textColor = theme.colors.text
    icon.image = NSImage(
      systemSymbolName: item.isDirectory ? "folder" : "doc",
      accessibilityDescription: nil
    )
    icon.contentTintColor = item.isDirectory ? theme.colors.accent : theme.colors.grayText
  }
}

/// A lazily listed directory entry. Children are read once and cached; the
/// refresh button rebuilds the whole tree.
@MainActor
final class FileSystemItem {
  /// Entries per directory before the listing cuts off — a tile is a window
  /// onto a folder, and a 10k-entry node_modules would stall the canvas.
  static let childLimit = 300

  let path: String
  let name: String
  let isDirectory: Bool

  private var cachedChildren: [FileSystemItem]?

  init(path: String) {
    self.path = path
    self.name = (path as NSString).lastPathComponent
    var directory: ObjCBool = false
    FileManager.default.fileExists(atPath: path, isDirectory: &directory)
    self.isDirectory = directory.boolValue
  }

  var children: [FileSystemItem] {
    if let cachedChildren { return cachedChildren }
    guard isDirectory else { return [] }
    let names =
      (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
    let built = names
      .prefix(Self.childLimit)
      .map { FileSystemItem(path: (path as NSString).appendingPathComponent($0)) }
      .sorted {
        if $0.isDirectory != $1.isDirectory { return $0.isDirectory }
        return $0.name.localizedStandardCompare($1.name) == .orderedAscending
      }
    cachedChildren = built
    return built
  }

  /// Finds the cached item for an absolute path, descending only through
  /// directories that were already listed — restoration must not force a walk
  /// of the whole tree.
  func descendant(at target: String) -> FileSystemItem? {
    if target == path { return self }
    guard target.hasPrefix(path + "/") else { return nil }
    var current = self
    let relative = target.dropFirst(path.count + 1)
    for component in relative.split(separator: "/") {
      let next = (current.path as NSString).appendingPathComponent(String(component))
      guard let child = current.children.first(where: { $0.path == next }) else { return nil }
      current = child
    }
    return current
  }
}
