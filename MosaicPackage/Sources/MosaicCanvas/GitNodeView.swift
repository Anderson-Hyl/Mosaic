import AppKit
import MosaicComponents
import MosaicCore

/// Serialize blocking, read-only git probes off the main actor. Superseded
/// queued tasks are skipped; an already-running process is allowed to finish.
private actor GitSnapshotWorker {
  static let shared = GitSnapshotWorker()
  func load(path: String, base: String?) -> GitSnapshot {
    guard !Task.isCancelled else { return GitSnapshot(repositoryRoot: path) }
    return GitInspect.snapshot(probePath: path, preferredBase: base)
  }
  func preview(root: String, selection: GitSelection) -> GitPreview? {
    guard !Task.isCancelled else { return nil }
    return GitInspect.preview(repositoryRoot: root, selection: selection)
  }
}

@MainActor
final class GitNodeView: NSView {
  var onRequestToggleMaximize: (() -> Void)?
  var onRequestClose: (() -> Void)?
  var onRequestSettings: (() -> Void)?
  var onStateChange: ((CanvasNodeID, String) -> Void)?
  var onPathFocused: ((CanvasNodeID, String) -> Void)?
  var onFollowContainer: ((CanvasNodeID) -> Void)?
  var onMoveIntoWorkspace: ((CanvasNodeID, UUID) -> Void)?
  var onBindContainer: ((CanvasNodeID) -> Void)?
  var workingDirectory: ((CanvasNodeID) -> String?)?
  var defaultDirectory: String?
  var placementContext: ((CanvasNodeID) -> GitPlacementContext)?

  private(set) var nodeID: CanvasNodeID
  private var tier: NodeRenderTier
  private var theme: MosaicTheme
  private var isSelected = false
  private var isMaximized = false
  private var configuration = GitTileConfiguration()
  private var snapshot: GitSnapshot?
  private var snapshotTask: Task<Void, Never>?
  private var snapshotRevision = 0
  private var previewTask: Task<Void, Never>?
  private var previewRevision = 0
  private let loadSnapshot: @Sendable (String, String?) async -> GitSnapshot
  var snapshotForTesting: GitSnapshot? { snapshot }
  var pendingSnapshotForTesting: Task<Void, Never>? { snapshotTask }
  private var lastProbePath = ""
  private var lastPreferredBase: String?
  private var previewedItem: String?
  private var cachedPreview: GitPreview?
  private var listRoots: [GitListNode] = []
  private var listFingerprint = ""

  private let titleLabel = NSTextField(labelWithString: "")
  private let profileChrome = TileProfileChrome()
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
    hoverTint: MosaicTheme.standard.colors.danger
  )
  private let refreshButton = TileTitleBarButton(
    systemImage: "arrow.clockwise",
    accessibilityLabel: "Refresh"
  )

  private let branchLabel = NSTextField(labelWithString: "")
  private let trackingLabel = NSTextField(labelWithString: "")
  private let countsLabel = NSTextField(labelWithString: "")
  private let outline = NSOutlineView()
  private let outlineScroll = NSScrollView()
  private let divider = NSView()
  private let headerDivider = NSView()
  private let headingLabel = NSTextField(wrappingLabelWithString: "")
  private let bodyLabel = NSTextField(wrappingLabelWithString: "")
  private let previewScroll = NSScrollView()
  private let previewText = NSTextView()
  private let previewPlaceholder = NSTextField(labelWithString: "")
  private let previewStack = NSStackView()
  private let placementStack = NSStackView()
  private let placementHeadline = NSTextField(wrappingLabelWithString: "")
  private let placementDetail = NSTextField(wrappingLabelWithString: "")
  private let placementPath = NSTextField(labelWithString: "")
  private let placementActions = NSStackView()
  private var lastPlacementFingerprint = ""

  private let padding: CGFloat = 12
  private let titleToBody: CGFloat = 6
  private let treeFraction: CGFloat = 0.38

  init(node: CanvasNode, tier: NodeRenderTier, theme: MosaicTheme,
    loadSnapshot: @escaping @Sendable (String, String?) async -> GitSnapshot = { path, base in
      await GitSnapshotWorker.shared.load(path: path, base: base)
    }) {
    self.loadSnapshot = loadSnapshot
    self.nodeID = node.id
    self.tier = tier
    self.theme = theme
    super.init(frame: .zero)
    wantsLayer = true
    layer?.cornerRadius = theme.cornerRadiusMedium
    layer?.masksToBounds = true

    titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.maximumNumberOfLines = 1
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(titleLabel)

    shortcutBadge.font = theme.fontMonoCaptionMedium
    shortcutBadge.translatesAutoresizingMaskIntoConstraints = false
    shortcutBadge.setContentCompressionResistancePriority(.required, for: .horizontal)
    addSubview(shortcutBadge)

    for button in [refreshButton, settingsButton, maximizeButton, closeButton] {
      button.translatesAutoresizingMaskIntoConstraints = false
      addSubview(button)
    }
    refreshButton.onActivate = { [weak self] in self?.reload(force: true) }
    settingsButton.onActivate = { [weak self] in self?.onRequestSettings?() }
    maximizeButton.onActivate = { [weak self] in self?.onRequestToggleMaximize?() }
    closeButton.onActivate = { [weak self] in self?.onRequestClose?() }

    branchLabel.font = .systemFont(ofSize: 12, weight: .semibold)
    branchLabel.lineBreakMode = .byTruncatingTail
    branchLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(branchLabel)

    countsLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    countsLabel.lineBreakMode = .byTruncatingTail
    countsLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
    countsLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(countsLabel)

    trackingLabel.font = theme.fontCaption
    trackingLabel.lineBreakMode = .byTruncatingMiddle
    trackingLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(trackingLabel)

    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("git"))
    column.resizingMask = .autoresizingMask
    outline.addTableColumn(column)
    outline.outlineTableColumn = column
    outline.headerView = nil
    outline.rowHeight = 22
    outline.indentationPerLevel = 10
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

    for line in [divider, headerDivider] {
      line.wantsLayer = true
      line.translatesAutoresizingMaskIntoConstraints = false
      addSubview(line)
    }

    headingLabel.font = .systemFont(ofSize: 12, weight: .semibold)
    headingLabel.setContentHuggingPriority(.required, for: .vertical)

    bodyLabel.font = .systemFont(ofSize: 11, weight: .regular)
    bodyLabel.setContentHuggingPriority(.required, for: .vertical)

    previewText.isEditable = false
    previewText.isSelectable = true
    previewText.isRichText = true
    previewText.drawsBackground = true
    previewText.isVerticallyResizable = true
    previewText.isHorizontallyResizable = true
    previewText.textContainerInset = NSSize(width: 0, height: 4)
    previewText.textContainer?.widthTracksTextView = false
    previewText.textContainer?.containerSize = NSSize(
      width: CGFloat.greatestFiniteMagnitude,
      height: CGFloat.greatestFiniteMagnitude
    )
    previewText.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
    previewScroll.documentView = previewText
    previewScroll.hasVerticalScroller = true
    previewScroll.hasHorizontalScroller = true
    previewScroll.autohidesScrollers = true
    previewScroll.scrollerStyle = .overlay
    previewScroll.drawsBackground = true
    previewScroll.borderType = .noBorder
    previewScroll.setContentHuggingPriority(.defaultLow, for: .vertical)
    previewScroll.setContentCompressionResistancePriority(.defaultLow, for: .vertical)

    previewPlaceholder.font = .systemFont(ofSize: 11, weight: .regular)
    previewPlaceholder.alignment = .center

    previewStack.orientation = .vertical
    previewStack.alignment = .leading
    previewStack.spacing = 4
    previewStack.translatesAutoresizingMaskIntoConstraints = false
    previewStack.addArrangedSubview(headingLabel)
    previewStack.addArrangedSubview(bodyLabel)
    previewStack.addArrangedSubview(previewScroll)
    previewStack.addArrangedSubview(previewPlaceholder)
    addSubview(previewStack)

    placementHeadline.font = .systemFont(ofSize: 13, weight: .semibold)
    placementHeadline.setContentHuggingPriority(.required, for: .vertical)
    placementDetail.font = .systemFont(ofSize: 11, weight: .regular)
    placementPath.font = .systemFont(ofSize: 11, weight: .regular)
    placementPath.lineBreakMode = .byTruncatingMiddle
    placementActions.orientation = .vertical
    placementActions.alignment = .leading
    placementActions.spacing = 6
    placementStack.orientation = .vertical
    placementStack.alignment = .leading
    placementStack.spacing = 6
    placementStack.translatesAutoresizingMaskIntoConstraints = false
    placementStack.addArrangedSubview(placementHeadline)
    placementStack.addArrangedSubview(placementDetail)
    placementStack.addArrangedSubview(placementPath)
    placementStack.addArrangedSubview(placementActions)
    placementStack.setCustomSpacing(10, after: placementPath)
    addSubview(placementStack)
    placementStack.isHidden = true
    headingLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
    bodyLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
    previewPlaceholder.setContentHuggingPriority(.defaultLow, for: .horizontal)

    NSLayoutConstraint.activate([
      profileChrome.titleLeadingConstraint(title: titleLabel, in: self, padding: padding),
      titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: padding),
      titleLabel.trailingAnchor.constraint(
        lessThanOrEqualTo: refreshButton.leadingAnchor,
        constant: -TileChrome.titleToButtons
      ),

      shortcutBadge.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
      shortcutBadge.firstBaselineAnchor.constraint(equalTo: titleLabel.firstBaselineAnchor),
      shortcutBadge.trailingAnchor.constraint(
        lessThanOrEqualTo: refreshButton.leadingAnchor,
        constant: -TileChrome.titleToButtons
      ),

      closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
      closeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      maximizeButton.trailingAnchor.constraint(equalTo: closeButton.leadingAnchor, constant: -2),
      maximizeButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      settingsButton.trailingAnchor.constraint(equalTo: maximizeButton.leadingAnchor, constant: -2),
      settingsButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
      refreshButton.trailingAnchor.constraint(equalTo: settingsButton.leadingAnchor, constant: -2),
      refreshButton.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),

      branchLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      branchLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: titleToBody),
      branchLabel.trailingAnchor.constraint(
        lessThanOrEqualTo: countsLabel.leadingAnchor,
        constant: -8
      ),

      countsLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      countsLabel.centerYAnchor.constraint(equalTo: branchLabel.centerYAnchor),

      trackingLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      trackingLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      trackingLabel.topAnchor.constraint(equalTo: branchLabel.bottomAnchor, constant: 2),

      headerDivider.leadingAnchor.constraint(equalTo: leadingAnchor),
      headerDivider.trailingAnchor.constraint(equalTo: trailingAnchor),
      headerDivider.topAnchor.constraint(equalTo: trackingLabel.bottomAnchor, constant: 6),
      headerDivider.heightAnchor.constraint(equalToConstant: 1),

      divider.topAnchor.constraint(equalTo: headerDivider.bottomAnchor),
      divider.bottomAnchor.constraint(equalTo: bottomAnchor),
      divider.widthAnchor.constraint(equalToConstant: 1),

      outlineScroll.leadingAnchor.constraint(equalTo: leadingAnchor),
      outlineScroll.trailingAnchor.constraint(equalTo: divider.leadingAnchor),
      outlineScroll.topAnchor.constraint(equalTo: headerDivider.bottomAnchor),
      outlineScroll.bottomAnchor.constraint(equalTo: bottomAnchor),

      previewStack.leadingAnchor.constraint(equalTo: divider.trailingAnchor, constant: 10),
      previewStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      previewStack.topAnchor.constraint(equalTo: headerDivider.bottomAnchor, constant: 8),
      previewStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -padding),
      headingLabel.trailingAnchor.constraint(equalTo: previewStack.trailingAnchor),
      bodyLabel.trailingAnchor.constraint(equalTo: previewStack.trailingAnchor),
      previewScroll.trailingAnchor.constraint(equalTo: previewStack.trailingAnchor),
      previewPlaceholder.trailingAnchor.constraint(equalTo: previewStack.trailingAnchor),

      placementStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: padding),
      placementStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -padding),
      placementStack.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: titleToBody),
      placementStack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -padding),
      placementHeadline.trailingAnchor.constraint(equalTo: placementStack.trailingAnchor),
      placementDetail.trailingAnchor.constraint(equalTo: placementStack.trailingAnchor),
      placementPath.trailingAnchor.constraint(equalTo: placementStack.trailingAnchor),
      placementActions.trailingAnchor.constraint(equalTo: placementStack.trailingAnchor),
    ])

    NSLayoutConstraint(
      item: divider, attribute: .leading, relatedBy: .equal,
      toItem: self, attribute: .trailing, multiplier: treeFraction, constant: 0
    ).isActive = true


    apply(node: node, tier: tier, theme: theme, isSelected: false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  deinit {
    snapshotTask?.cancel()
    previewTask?.cancel()
  }

  func detachOutline() {
    snapshotTask?.cancel()
    snapshotTask = nil
    snapshotRevision += 1
    invalidatePreview()
    outline.dataSource = nil
    outline.delegate = nil
    outline.removeFromSuperview()
    outlineScroll.removeFromSuperview()
  }

  override var isFlipped: Bool { true }

  override func hitTest(_ point: NSPoint) -> NSView? {
    let local = convert(point, from: superview)
    if refreshButton.frame.contains(local) || settingsButton.frame.contains(local)
      || maximizeButton.frame.contains(local) || closeButton.frame.contains(local)
    {
      return super.hitTest(point)
    }
    if titleBarRect.contains(local) { return nil }
    if !isMaximized, resizeHandleRect.contains(local) { return nil }
    if !placementStack.isHidden, placementStack.frame.contains(local) {
      return super.hitTest(point)
    }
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
    if nodeID != node.id {
      nodeID = node.id
      snapshot = nil
      lastProbePath = ""
      lastPreferredBase = nil
      invalidatePreview()
      listRoots = []
      listFingerprint = ""
    }
    self.tier = tier
    self.theme = theme
    self.isSelected = isSelected
    self.isMaximized = isMaximized
    configuration = GitTileConfiguration.parse(content: node.content)

    titleLabel.stringValue = node.title.isEmpty ? "Git" : node.title
    profileChrome.apply(node: node, title: titleLabel, theme: theme, hidden: false)
    TileChrome.applyShortcut(
      shortcutBadge,
      digit: node.shortcutDigit,
      hidden: tier == .thumbnail,
      theme: theme
    )

    let hideChrome = tier == .thumbnail
    refreshButton.isHidden = hideChrome
    settingsButton.isHidden = hideChrome
    maximizeButton.isHidden = hideChrome
    closeButton.isHidden = hideChrome
    refreshButton.setProminent(isMaximized)
    settingsButton.setProminent(isMaximized)
    maximizeButton.setProminent(isMaximized)
    closeButton.setProminent(isMaximized)
    maximizeButton.setSystemImage(
      isMaximized ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
      accessibilityLabel: isMaximized ? "Restore" : "Maximize"
    )

    reload(force: false)
    renderCurrentState()
  }

  private func renderCurrentState() {
    let placement = currentPlacement()
    let showPlacement = tier != .thumbnail && placement != nil
    let bodyHidden = tier == .thumbnail || showPlacement
    for view in [
      trackingLabel, countsLabel, outlineScroll, divider, headerDivider,
      previewStack,
    ] as [NSView] {
      view.isHidden = bodyHidden
    }
    branchLabel.isHidden = showPlacement
    placementStack.isHidden = !showPlacement

    renderHeaders()
    renderPlacement(placement)
    if bodyHidden, !showPlacement, let snapshot {
      branchLabel.stringValue = snapshot.headline
    }
    if !bodyHidden {
      renderList()
      renderPreview()
    }

    applyColors()
  }

  private func currentPlacement() -> GitPlacementGuidance? {
    guard let error = snapshot?.error else { return nil }
    let workspace = workingDirectory?(nodeID)
    let context = placementContext?(nodeID) ?? GitPlacementContext()
    let source = GitDirectorySource.resolve(
      isPinned: configuration.isPinned,
      workspaceDirectory: workspace,
      roomDirectory: defaultDirectory
    )
    return GitPlacementGuidance.make(
      error: error,
      probePath: lastProbePath,
      source: source,
      currentWorkspaceID: context.currentWorkspaceID,
      gitWorkspaces: context.gitWorkspaces
    )
  }

  private func renderPlacement(_ guidance: GitPlacementGuidance?) {
    guard let guidance else {
      lastPlacementFingerprint = ""
      placementHeadline.stringValue = ""
      placementDetail.stringValue = ""
      placementPath.stringValue = ""
      placementActions.arrangedSubviews.forEach { $0.removeFromSuperview() }
      return
    }
    placementHeadline.stringValue = guidance.headline
    placementDetail.stringValue = guidance.detail
    placementPath.stringValue = guidance.probePath
    let fingerprint = guidance.actions.map(\.title).joined(separator: "\u{1e}")
    guard fingerprint != lastPlacementFingerprint else { return }
    lastPlacementFingerprint = fingerprint
    placementActions.arrangedSubviews.forEach { $0.removeFromSuperview() }
    for action in guidance.actions {
      let button = MosaicButton(title: action.title, style: action.isPrimary ? .primary : .secondary)
      button.theme = theme
      button.onActivate = { [weak self] in
        self?.performPlacement(action)
      }
      placementActions.addArrangedSubview(button)
      button.translatesAutoresizingMaskIntoConstraints = false
      button.widthAnchor.constraint(equalTo: placementActions.widthAnchor).isActive = true
    }
  }

  private func performPlacement(_ action: GitPlacementAction) {
    switch action {
    case .followContainer:
      onFollowContainer?(nodeID)
    case let .moveInto(workspace):
      onMoveIntoWorkspace?(nodeID, workspace.id)
    case .bindWorkspace, .bindRoom:
      onBindContainer?(nodeID)
    }
  }

  private func reload(force: Bool) {
    let base =
      TileDirectory.inherited(workspace: workingDirectory?(nodeID), room: defaultDirectory)
      ?? FileManager.default.homeDirectoryForCurrentUser.path
    let probe = configuration.resolvedProbePath(base: base)
    let preferred = configuration.baseRef
    if !force, probe == lastProbePath, preferred == lastPreferredBase,
      snapshot != nil || snapshotTask != nil { return }
    snapshotTask?.cancel()
    snapshotRevision += 1
    let revision = snapshotRevision
    lastProbePath = probe
    lastPreferredBase = preferred
    snapshot = nil
    invalidatePreview()
    let load = loadSnapshot
    snapshotTask = Task { [weak self] in
      guard !Task.isCancelled else { return }
      let result = await load(probe, preferred)
      guard !Task.isCancelled, let self, self.snapshotRevision == revision else { return }
      self.snapshotTask = nil
      self.snapshot = result
      self.invalidatePreview()
      self.renderCurrentState()
    }
  }

  private func renderHeaders() {
    guard let snapshot else {
      branchLabel.stringValue = "Git"
      trackingLabel.stringValue = lastProbePath
      countsLabel.stringValue = ""
      return
    }
    if let error = snapshot.error {
      branchLabel.stringValue = error
      trackingLabel.stringValue = snapshot.repositoryRoot.isEmpty ? lastProbePath : snapshot.repositoryRoot
      countsLabel.stringValue = ""
      return
    }
    if snapshot.isDetached {
      branchLabel.stringValue = snapshot.branch.map { "detached @ \($0)" } ?? "detached HEAD"
    } else {
      branchLabel.stringValue = snapshot.branch ?? "—"
    }

    var countParts: [String] = []
    if let ahead = snapshot.aheadOfBase ?? snapshot.ahead, ahead > 0 {
      countParts.append("↑\(ahead)")
    }
    if let behind = snapshot.behindBase ?? snapshot.behind, behind > 0 {
      countParts.append("↓\(behind)")
    }
    if let base = snapshot.baseRef {
      countParts.append(GitInspect.shortBaseName(base))
    }
    countsLabel.stringValue = countParts.joined(separator: " ")

    if let upstream = snapshot.upstream, !upstream.isEmpty {
      trackingLabel.stringValue = upstream
    } else {
      trackingLabel.stringValue = snapshot.repositoryRoot
    }
  }

  private func renderList() {
    let fingerprint = listIdentity()
    if fingerprint != listFingerprint {
      listFingerprint = fingerprint
      listRoots = makeListRoots()
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      outline.reloadData()
      for root in listRoots {
        outline.expandItem(root)
      }
      CATransaction.commit()
    }
    restoreSelection()
  }

  private func listIdentity() -> String {
    guard let snapshot else { return "" }
    return [
      snapshot.branch ?? "",
      snapshot.baseRef ?? "",
      snapshot.upstream ?? "",
      "\(snapshot.aheadOfBase ?? -1)",
      "\(snapshot.behindBase ?? -1)",
      snapshot.statusLines.joined(separator: "\n"),
      snapshot.recentCommits.joined(separator: "\n"),
      snapshot.error ?? "",
    ].joined(separator: "\u{1e}")
  }

  private func makeListRoots() -> [GitListNode] {
    guard let snapshot, snapshot.error == nil else { return [] }
    var roots: [GitListNode] = []
    let files = snapshot.statusEntries
    let untracked = files.filter(\.isUntracked)
    let changed = files.filter { !$0.isUntracked }

    if !untracked.isEmpty {
      let children = untracked.map { entry in
        GitListNode(
          id: GitSelection.untracked(path: entry.path).itemID,
          title: entry.path,
          detail: "??",
          kind: .leaf
        )
      }
      roots.append(
        GitListNode(
          id: "group:untracked",
          title: "Untracked",
          detail: "\(untracked.count)",
          kind: .group,
          children: children
        )
      )
    }

    if !changed.isEmpty {
      let children = changed.map { entry in
        GitListNode(
          id: GitSelection.changed(path: entry.path).itemID,
          title: entry.path,
          detail: entry.code,
          kind: .leaf
        )
      }
      roots.append(
        GitListNode(
          id: "group:changed",
          title: "Changed",
          detail: "\(changed.count)",
          kind: .group,
          children: children
        )
      )
    }

    if !snapshot.branchCommits.isEmpty {
      let baseName = snapshot.baseRef.map(GitInspect.shortBaseName) ?? "HEAD"
      let children = snapshot.branchCommits.map { commit in
        GitListNode(
          id: GitSelection.commit(sha: commit.sha).itemID,
          title: commit.subject,
          detail: commit.sha,
          kind: .commit
        )
      }
      roots.append(
        GitListNode(
          id: "group:branch",
          title: snapshot.baseRef == nil ? "Recent" : "On this branch (vs \(baseName))",
          detail: "\(snapshot.branchCommits.count)",
          kind: .group,
          children: children
        )
      )
    }
    return roots
  }

  private func restoreSelection() {
    let desired = resolvedSelectionID()
    guard let desired, let node = listNode(id: desired) else {
      outline.deselectAll(nil)
      return
    }
    let row = outline.row(forItem: node)
    guard row >= 0, outline.selectedRow != row else { return }
    outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
  }

  private func resolvedSelectionID() -> String? {
    if let selected = configuration.selectedItem, listNode(id: selected) != nil {
      return selected
    }
    return listRoots.flatMap(\.children).first?.id
  }

  private func listNode(id: String) -> GitListNode? {
    for root in listRoots {
      if root.id == id { return root }
      if let child = root.children.first(where: { $0.id == id }) { return child }
    }
    return nil
  }

  private func renderPreview() {
    let itemID = resolvedSelectionID()
    guard itemID != previewedItem else { return }
    previewTask?.cancel()
    previewRevision += 1
    let revision = previewRevision
    previewedItem = itemID
    cachedPreview = nil

    headingLabel.stringValue = ""
    bodyLabel.stringValue = ""
    previewText.string = ""
    previewText.textStorage?.setAttributedString(NSAttributedString())
    previewPlaceholder.isHidden = false
    previewScroll.isHidden = true

    guard let snapshot else {
      previewPlaceholder.stringValue = ""
      return
    }
    if let error = snapshot.error {
      headingLabel.stringValue = error
      previewPlaceholder.stringValue = ""
      return
    }
    guard let itemID, let selection = GitSelection.parse(itemID: itemID) else {
      previewPlaceholder.stringValue = snapshot.isClean ? "clean working tree" : "Select a file"
      return
    }

    let root = snapshot.repositoryRoot
    previewPlaceholder.stringValue = "Loading…"
    previewTask = Task { [weak self] in
      guard let preview = await GitSnapshotWorker.shared.preview(root: root, selection: selection),
        !Task.isCancelled, let self, self.previewRevision == revision else { return }
      self.previewTask = nil
      self.cachedPreview = preview
      self.paintPreview(preview)
    }
  }

  private func restyleCachedPreview() {
    guard let cachedPreview else { return }
    paintPreview(cachedPreview)
  }

  private func paintPreview(_ preview: GitPreview) {
    headingLabel.stringValue = preview.heading
    headingLabel.isHidden = preview.heading.isEmpty
    bodyLabel.stringValue = preview.body
    bodyLabel.isHidden = preview.body.isEmpty

    var rendered = NSAttributedString()
    withEffectiveAppearance {
      rendered = GitDiffRenderer.attributedString(from: preview, theme: theme)
    }
    if rendered.length == 0 {
      previewText.textStorage?.setAttributedString(NSAttributedString())
      previewScroll.isHidden = true
      previewPlaceholder.isHidden = false
      previewPlaceholder.stringValue = "No diff"
      return
    }
    previewText.textStorage?.setAttributedString(rendered)
    previewScroll.isHidden = false
    previewPlaceholder.isHidden = true
  }

  private func persistSelection(_ itemID: String) {
    guard configuration.selectedItem != itemID else { return }
    configuration.selectedItem = itemID
    invalidatePreview()
    renderPreview()
    onStateChange?(nodeID, configuration.contentValue)
    if let relative = GitSelection.parse(itemID: itemID)?.relativePath,
      let root = snapshot?.repositoryRoot
    {
      onPathFocused?(nodeID, (root as NSString).appendingPathComponent(relative))
    }
  }

  private func invalidatePreview() {
    previewTask?.cancel()
    previewTask = nil
    previewRevision += 1
    previewedItem = nil
    cachedPreview = nil
  }

  private func applyColors() {
    withEffectiveAppearance {
      divider.layer?.backgroundColor = theme.colors.subtleBorder.cgColor
      headerDivider.layer?.backgroundColor = theme.colors.subtleBorder.cgColor

      titleLabel.textColor = theme.colors.text
      shortcutBadge.textColor = theme.colors.tertiaryText
      trackingLabel.textColor = theme.colors.tertiaryText
      placementHeadline.textColor = theme.colors.danger
      placementDetail.textColor = theme.colors.grayText
      placementPath.textColor = theme.colors.tertiaryText
      headingLabel.textColor = theme.colors.text
      bodyLabel.textColor = theme.colors.grayText
      previewPlaceholder.textColor = theme.colors.tertiaryText
      previewText.backgroundColor = theme.colors.controlTrack
      previewScroll.backgroundColor = theme.colors.controlTrack

      if let snapshot, snapshot.error != nil {
        branchLabel.textColor = theme.colors.danger
        countsLabel.textColor = theme.colors.danger
      } else {
        branchLabel.textColor = theme.colors.text
        countsLabel.textColor = theme.colors.accent
      }

      TileSelectionChrome.apply(
        to: layer,
        theme: theme,
        tier: tier,
        isSelected: isSelected
      )
    }
    refreshButton.apply(tint: theme.colors.grayText)
    settingsButton.apply(tint: theme.colors.grayText)
    maximizeButton.apply(tint: theme.colors.grayText)
    closeButton.apply(tint: theme.colors.grayText)
    for view in placementActions.arrangedSubviews {
      (view as? MosaicButton)?.theme = theme
    }
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    applyColors()
    if tier != .thumbnail {
      restyleCachedPreview()
    }
  }
}

extension GitNodeView: NSOutlineViewDataSource, NSOutlineViewDelegate {
  func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
    guard let node = item as? GitListNode else { return listRoots.count }
    return node.children.count
  }

  func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
    guard let node = item as? GitListNode else { return listRoots[index] }
    return node.children[index]
  }

  func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
    (item as? GitListNode)?.kind == .group
  }

  func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
    (item as? GitListNode)?.kind != .group
  }

  func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool {
    false
  }

  func outlineView(_ outlineView: NSOutlineView, shouldShowOutlineCellForItem item: Any) -> Bool {
    false
  }

  func outlineView(_ outlineView: NSOutlineView, shouldCollapseItem item: Any) -> Bool {
    false
  }

  func outlineView(
    _ outlineView: NSOutlineView,
    viewFor tableColumn: NSTableColumn?,
    item: Any
  ) -> NSView? {
    guard let node = item as? GitListNode else { return nil }
    let identifier = NSUserInterfaceItemIdentifier("git.row")
    let cell =
      outlineView.makeView(withIdentifier: identifier, owner: nil) as? GitRowView
      ?? GitRowView(identifier: identifier)
    cell.configure(with: node, theme: theme)
    return cell
  }

  func outlineViewSelectionDidChange(_ notification: Notification) {
    guard let node = outline.item(atRow: outline.selectedRow) as? GitListNode,
      node.kind != .group
    else { return }
    persistSelection(node.id)
  }
}

@MainActor
private final class GitListNode: NSObject {
  enum Kind {
    case group
    case leaf
    case commit
  }

  let id: String
  let title: String
  let detail: String
  let kind: Kind
  let children: [GitListNode]

  init(
    id: String,
    title: String,
    detail: String,
    kind: Kind,
    children: [GitListNode] = []
  ) {
    self.id = id
    self.title = title
    self.detail = detail
    self.kind = kind
    self.children = children
  }
}

@MainActor
private final class GitRowView: NSTableCellView {
  private let detailLabel = NSTextField(labelWithString: "")
  private let nameLabel = NSTextField(labelWithString: "")

  init(identifier: NSUserInterfaceItemIdentifier) {
    super.init(frame: .zero)
    self.identifier = identifier
    detailLabel.translatesAutoresizingMaskIntoConstraints = false
    detailLabel.lineBreakMode = .byTruncatingTail
    detailLabel.setContentHuggingPriority(.required, for: .horizontal)
    nameLabel.translatesAutoresizingMaskIntoConstraints = false
    nameLabel.lineBreakMode = .byTruncatingMiddle
    addSubview(detailLabel)
    addSubview(nameLabel)
    NSLayoutConstraint.activate([
      detailLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
      detailLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
      nameLabel.leadingAnchor.constraint(equalTo: detailLabel.trailingAnchor, constant: 6),
      nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -6),
      nameLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func configure(with node: GitListNode, theme: MosaicTheme) {
    switch node.kind {
    case .group:
      detailLabel.stringValue = ""
      detailLabel.isHidden = true
      nameLabel.stringValue = "\(node.title) (\(node.detail))"
      nameLabel.font = .systemFont(ofSize: 11, weight: .semibold)
      nameLabel.textColor = theme.colors.tertiaryText
    case .leaf:
      detailLabel.isHidden = false
      detailLabel.stringValue = node.detail
      detailLabel.font = theme.fontMonoMedium
      detailLabel.textColor = theme.colors.accent
      nameLabel.stringValue = node.title
      nameLabel.font = .systemFont(ofSize: 11, weight: .regular)
      nameLabel.textColor = theme.colors.text
    case .commit:
      detailLabel.isHidden = false
      detailLabel.stringValue = String(node.detail.prefix(8))
      detailLabel.font = theme.fontMonoMedium
      detailLabel.textColor = theme.colors.accent
      nameLabel.stringValue = node.title
      nameLabel.font = .systemFont(ofSize: 11, weight: .regular)
      nameLabel.textColor = theme.colors.text
    }
  }
}

@MainActor
enum GitDiffRenderer {
  static func attributedString(from preview: GitPreview, theme: MosaicTheme) -> NSAttributedString {
    let result = NSMutableAttributedString()
    for (index, section) in preview.sections.enumerated() {
      if preview.sections.count > 1 || section.path != preview.heading {
        if result.length > 0 {
          result.append(NSAttributedString(string: "\n"))
        }
        result.append(
          NSAttributedString(
            string: section.path + "\n",
            attributes: [
              .font: NSFont.systemFont(ofSize: 11, weight: .medium),
              .foregroundColor: MosaicPalette.resolved(theme.colors.grayText),
            ]
          )
        )
      } else if index > 0 {
        result.append(NSAttributedString(string: "\n"))
      }
      result.append(attributedDiff(section.diff, theme: theme))
    }
    return result
  }

  static func attributedDiff(_ diff: String, theme: MosaicTheme) -> NSAttributedString {
    let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
    let numberFont = theme.fontMonoCaption
    let result = NSMutableAttributedString()
    let well = MosaicPalette.resolved(theme.colors.controlTrack)
    let text = MosaicPalette.resolved(theme.colors.text)
    let tertiary = MosaicPalette.resolved(theme.colors.tertiaryText)
    let additionFill = theme.selectionFill(
      plate: well,
      washAlpha: theme.alphaPressed,
      accent: theme.colors.success
    )
    let deletionFill = theme.selectionFill(
      plate: well,
      washAlpha: theme.alphaPressed,
      accent: theme.colors.danger
    )
    for line in GitInspect.parseDiff(diff) {
      if line.kind == .header { continue }
      let prefix: String
      let color: NSColor
      let fill: NSColor?
      switch line.kind {
      case .hunk, .meta:
        prefix = "         "
        color = tertiary
        fill = nil
      case .addition:
        prefix = "\(pad(line.oldLine)) \(pad(line.newLine)) "
        color = text
        fill = additionFill
      case .deletion:
        prefix = "\(pad(line.oldLine)) \(pad(line.newLine)) "
        color = text
        fill = deletionFill
      case .context:
        prefix = "\(pad(line.oldLine)) \(pad(line.newLine)) "
        color = text
        fill = nil
      case .header:
        continue
      }
      var attributes: [NSAttributedString.Key: Any] = [
        .font: line.kind == .hunk || line.kind == .meta ? numberFont : font,
        .foregroundColor: color,
      ]
      if let fill {
        attributes[.backgroundColor] = fill
      }
      result.append(NSAttributedString(string: prefix + line.text + "\n", attributes: attributes))
    }
    return result
  }

  private static func pad(_ number: Int?) -> String {
    guard let number, number > 0 else { return "    " }
    return String(format: "%4d", number)
  }
}
