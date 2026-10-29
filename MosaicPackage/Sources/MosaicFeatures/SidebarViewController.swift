import AppKit
import ComposableArchitecture
import IdentifiedCollections
import MosaicComponents
import MosaicCore
import MosaicPersistence

/// Room → Workspace (+ free-tile) tree.
///
/// Workspace tiles are counted on the workspace row; free tiles each get a row.
@MainActor
public final class SidebarViewController: NSViewController {
  public enum ChromePresentation: Equatable {
    case column
    case overlay
  }

  private let store: StoreOf<AppFeature>
  private var theme: MosaicTheme
  private let hostView = SidebarHostView(frame: NSRect(x: 0, y: 0, width: 240, height: 600))
  private let panel = NSView(frame: .zero)
  private let outlineView = MosaicOutlineView(frame: .zero)
  private let emptyState = SidebarEmptyState(frame: .zero)
  private let feedbackButton = MosaicButton(
    title: "Send Feedback…", systemImage: "envelope", style: .plain
  )
  private let feedbackDivider = NSBox()
  public var onSendFeedback: (() -> Void)?
  private let headerLabel = NSTextField(labelWithString: "Rooms")
  private let pinSidebarButton = MosaicGlyphButton(
    systemImage: "pin",
    accessibilityLabel: "Pin sidebar",
    size: .large,
    toolTip: "Keep sidebar open"
  )
  private let addRoomButton = MosaicGlyphButton(
    systemImage: "plus",
    accessibilityLabel: "Add room",
    size: .large,
    toolTip: "New Room"
  )
  /// Live shell / agent check lives above the sidebar (session stores do).
  /// Returning a non-nil string means the caller should confirm before delete.
  public var liveShellWarning: ((CanvasNodeID) -> String?)?
  /// Ends sessions for a tile about to be removed — only the root owns stores.
  public var onWillDeleteTile: ((CanvasNodeID) -> Void)?
  /// Live-shell tiles need a Mosaic confirm sheet, presented by the root.
  public var onConfirmDeleteTile: ((CanvasNodeID, String, String) -> Void)?
  /// Pin lives on the root (split item ownership); the button only signals.
  public var onToggleSidebarPin: (() -> Void)?
  /// A room, workspace or free-tile row: the user picked something on the canvas.
  /// The overlay collapses; a pinned column stays.
  public var onChoseCanvasDestination: (() -> Void)?
  /// Session-only pin: when true the pin glyph is filled and the split cannot
  /// collapse. Pushed down from the root.
  public var isSidebarPinned: Bool = false {
    didSet {
      guard isSidebarPinned != oldValue else { return }
      refreshPinButton()
    }
  }

  public var chromePresentation: ChromePresentation = .column {
    didSet {
      guard chromePresentation != oldValue else { return }
      applyChromePresentation()
    }
  }

  private var columnFillConstraints: [NSLayoutConstraint] = []
  private var overlayHugConstraints: [NSLayoutConstraint] = []
  private var outlineHeightConstraint: NSLayoutConstraint?

  public init(store: StoreOf<AppFeature>, theme: MosaicTheme = .standard) {
    self.store = store
    self.theme = theme
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override func loadView() {
    hostView.wantsLayer = true

    // The panel floats on the canvas colour rather than filling the column, so
    // the sidebar reads as a card instead of a grey gutter.
    panel.wantsLayer = true
    panel.translatesAutoresizingMaskIntoConstraints = false
    hostView.addSubview(panel)

    headerLabel.translatesAutoresizingMaskIntoConstraints = false
    pinSidebarButton.translatesAutoresizingMaskIntoConstraints = false
    addRoomButton.translatesAutoresizingMaskIntoConstraints = false
    outlineView.translatesAutoresizingMaskIntoConstraints = false
    feedbackButton.translatesAutoresizingMaskIntoConstraints = false
    feedbackButton.toolTip = "Send feedback by email"
    feedbackButton.onActivate = { [weak self] in self?.onSendFeedback?() }
    feedbackDivider.boxType = .separator
    feedbackDivider.translatesAutoresizingMaskIntoConstraints = false

    pinSidebarButton.onActivate = { [weak self] in
      self?.onToggleSidebarPin?()
    }
    addRoomButton.onActivate = { [weak self] in
      self?.store.send(.createRoomTapped)
    }

    outlineView.onSelect = { [weak self] id in
      guard let self else { return }
      if let selection = SidebarID.workspace(from: id) {
        self.store.send(
          .workspaceSelected(
            roomID: selection.roomID,
            workspaceID: selection.workspaceID,
            source: .sidebar
          )
        )
      } else if let selection = SidebarID.tile(from: id) {
        self.store.send(
          .tileSelected(roomID: selection.roomID, tileID: CanvasNodeID(rawValue: selection.tileID))
        )
      } else if let roomID = SidebarID.pureRoomID(from: id) {
        // Room row: open the room without forcing a workspace — free-tile-only
        // rooms have no workspace child to click.
        self.store.send(
          .workspaceSelected(roomID: roomID, workspaceID: nil, source: .sidebar)
        )
      }
      if Self.collapsesOverlay(afterSelecting: id) {
        self.onChoseCanvasDestination?()
      }
    }
    outlineView.onContextMenu = { [weak self] id, event in
      self?.presentContextMenu(for: id, event: event)
    }

    emptyState.onCreateRoom = { [weak self] in
      self?.store.send(.createRoomTapped)
    }
    emptyState.translatesAutoresizingMaskIntoConstraints = false

    panel.addSubview(headerLabel)
    panel.addSubview(pinSidebarButton)
    panel.addSubview(addRoomButton)
    panel.addSubview(outlineView)
    panel.addSubview(emptyState)
    panel.addSubview(feedbackDivider)
    panel.addSubview(feedbackButton)

    let inset: CGFloat = 8
    let outlineHeight = outlineView.heightAnchor.constraint(equalToConstant: 0)
    outlineHeight.priority = .defaultHigh
    outlineHeightConstraint = outlineHeight

    columnFillConstraints = [
      panel.leadingAnchor.constraint(equalTo: hostView.leadingAnchor, constant: inset),
      panel.trailingAnchor.constraint(equalTo: hostView.trailingAnchor, constant: -inset),
      panel.topAnchor.constraint(equalTo: hostView.topAnchor, constant: inset),
      panel.bottomAnchor.constraint(equalTo: hostView.bottomAnchor, constant: -inset),
      outlineView.bottomAnchor.constraint(equalTo: feedbackDivider.topAnchor, constant: -8),
    ]
    overlayHugConstraints = [
      panel.leadingAnchor.constraint(equalTo: hostView.leadingAnchor),
      panel.trailingAnchor.constraint(equalTo: hostView.trailingAnchor),
      panel.topAnchor.constraint(equalTo: hostView.topAnchor),
      panel.bottomAnchor.constraint(equalTo: hostView.bottomAnchor),
      outlineView.bottomAnchor.constraint(equalTo: feedbackDivider.topAnchor, constant: -8),
      outlineHeight,
    ]

    NSLayoutConstraint.activate([
      feedbackDivider.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 12),
      feedbackDivider.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -12),
      feedbackDivider.heightAnchor.constraint(equalToConstant: 1),
      feedbackButton.topAnchor.constraint(equalTo: feedbackDivider.bottomAnchor, constant: 8),
      feedbackButton.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 8),
      feedbackButton.trailingAnchor.constraint(lessThanOrEqualTo: panel.trailingAnchor, constant: -8),
      feedbackButton.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -8),
      headerLabel.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 14),
      headerLabel.topAnchor.constraint(equalTo: panel.topAnchor, constant: 12),

      addRoomButton.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -8),
      addRoomButton.centerYAnchor.constraint(equalTo: headerLabel.centerYAnchor),
      pinSidebarButton.trailingAnchor.constraint(equalTo: addRoomButton.leadingAnchor, constant: -2),
      pinSidebarButton.centerYAnchor.constraint(equalTo: headerLabel.centerYAnchor),

      outlineView.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 4),
      outlineView.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -4),
      outlineView.topAnchor.constraint(equalTo: headerLabel.bottomAnchor, constant: 8),

      emptyState.leadingAnchor.constraint(equalTo: outlineView.leadingAnchor),
      emptyState.trailingAnchor.constraint(equalTo: outlineView.trailingAnchor),
      emptyState.topAnchor.constraint(equalTo: outlineView.topAnchor),
      emptyState.bottomAnchor.constraint(equalTo: outlineView.bottomAnchor),
    ])

    view = hostView
    hostView.onAppearanceChange = { [weak self] in
      self?.applyPanelChrome()
      self?.applyHostFill()
    }
    refreshPinButton()
    applyChromePresentation()
    refreshEmptyState()
  }

  var overlayHeightForTesting: CGFloat {
    hostView.intrinsicContentSize.height
  }

  private func refreshPinButton() {
    pinSidebarButton.systemImage = isSidebarPinned ? "pin.fill" : "pin"
    pinSidebarButton.toolTip = isSidebarPinned ? "Unpin sidebar" : "Keep sidebar open"
    pinSidebarButton.setAccessibilityLabel(isSidebarPinned ? "Unpin sidebar" : "Pin sidebar")
    pinSidebarButton.apply(
      tint: isSidebarPinned ? theme.colors.accent : theme.colors.grayText
    )
  }

  private func applyChromePresentation() {
    guard isViewLoaded else { return }
    let overlay = chromePresentation == .overlay
    NSLayoutConstraint.deactivate(overlay ? columnFillConstraints : overlayHugConstraints)
    NSLayoutConstraint.activate(overlay ? overlayHugConstraints : columnFillConstraints)
    view.setContentHuggingPriority(overlay ? .required : .defaultLow, for: .vertical)
    view.setContentCompressionResistancePriority(
      overlay ? .defaultHigh : .defaultLow,
      for: .vertical
    )
    hostView.usesOverlaySize = overlay
    refreshOverlayContentHeight()
    applyPanelChrome()
    applyHostFill()
    view.invalidateIntrinsicContentSize()
  }

  private func refreshOverlayContentHeight() {
    let empty = outlineView.items.isEmpty
    let outlineHeight =
      empty ? SidebarEmptyState.preferredHeight : outlineView.contentHeight
    outlineHeightConstraint?.constant = outlineHeight
    hostView.usesOverlaySize = chromePresentation == .overlay
    let headerHeight = max(headerLabel.intrinsicContentSize.height, 13)
    hostView.overlayHeight = Self.overlayHeight(
      outlineHeight: outlineHeight,
      headerHeight: headerHeight,
      feedbackHeight: theme.controlHeight
    )
    view.invalidateIntrinsicContentSize()
  }

  static func overlayHeight(
    outlineHeight: CGFloat, headerHeight: CGFloat = 13, feedbackHeight: CGFloat = 28
  ) -> CGFloat {
    12 + headerHeight + 8 + outlineHeight + 8 + 1 + 8 + feedbackHeight + 8
  }

  private func applyPanelChrome() {
    view.withEffectiveAppearance {
      panel.layer?.cornerRadius = theme.cornerRadiusMedium
      panel.layer?.backgroundColor = theme.colors.panelBackground.cgColor
      if let layer = panel.layer {
        let shadow =
          chromePresentation == .overlay ? theme.shadowMedium : theme.shadowSmall
        theme.paintFloatingChrome(
          on: layer,
          plate: theme.colors.panelBackground,
          cornerRadius: theme.cornerRadiusMedium,
          shadow: shadow
        )
      }
    }
  }

  private func applyHostFill() {
    let overlay = chromePresentation == .overlay
    view.withEffectiveAppearance {
      view.layer?.backgroundColor =
        overlay ? NSColor.clear.cgColor : theme.colors.canvasBackground.cgColor
    }
  }

  private func refreshEmptyState() {
    let empty = outlineView.items.isEmpty
    emptyState.isHidden = !empty
    outlineView.isHidden = empty
    refreshOverlayContentHeight()
  }

  public override func viewDidLoad() {
    super.viewDidLoad()
    apply(theme: theme)

    observe { [weak self] in
      guard let self else { return }
      self.outlineView.items = Self.outlineItems(for: self.store.outlineWithLiveCounts)
      self.refreshEmptyState()
      self.outlineView.selectedItemID = Self.selectedItemID(
        roomID: self.store.roomID,
        activeWorkspaceID: self.store.activeWorkspaceID,
        freeTileID: Self.freeTileHighlightID(
          nodes: self.store.canvas.nodes,
          workspaces: self.store.canvas.workspaces,
          focusedNodeID: self.store.canvas.focusedNodeID,
          selection: self.store.canvas.selection
        )
      )
      self.refreshOverlayContentHeight()
    }
  }

  /// Sidebar highlight: free tile when focused; else active workspace; else
  /// the room header (free-tile-only rooms have no workspace row to light).
  static func selectedItemID(
    roomID: UUID?,
    activeWorkspaceID: UUID?,
    freeTileID: UUID?
  ) -> String? {
    if let roomID, let freeTileID {
      return SidebarID.tile(roomID: roomID, tileID: freeTileID)
    }
    if let roomID, let activeWorkspaceID {
      return SidebarID.workspace(roomID: roomID, workspaceID: activeWorkspaceID)
    }
    if let roomID {
      return SidebarID.room(roomID: roomID)
    }
    return nil
  }

  /// Which free tile, if any, should light up in the sidebar.
  static func freeTileHighlightID(
    nodes: IdentifiedArrayOf<CanvasNode>,
    workspaces: [CanvasWorkspacePresentation],
    focusedNodeID: CanvasNodeID?,
    selection: Set<CanvasNodeID>
  ) -> UUID? {
    let candidate = focusedNodeID ?? (selection.count == 1 ? selection.first : nil)
    guard let candidate, let node = nodes[id: candidate] else { return nil }
    guard node.workspaceID == nil else { return nil }
    return node.id.rawValue
  }

  public func apply(theme: MosaicTheme) {
    feedbackButton.theme = theme
    self.theme = theme
    outlineView.theme = theme
    pinSidebarButton.theme = theme
    addRoomButton.theme = theme
    emptyState.apply(theme: theme)
    headerLabel.font = theme.fontCaption
    headerLabel.font = .systemFont(ofSize: theme.fontSizeCaption, weight: .semibold)
    headerLabel.textColor = theme.colors.tertiaryText
    refreshPinButton()
    applyPanelChrome()
    applyHostFill()
  }

  static func collapsesOverlay(afterSelecting id: String) -> Bool {
    SidebarID.workspace(from: id) != nil || SidebarID.tile(from: id) != nil
      || SidebarID.pureRoomID(from: id) != nil
  }

  /// Maps the persistence outline onto generic tree rows.
  static func outlineItems(for outline: [RoomOutline]) -> [MosaicOutlineItem] {
    outline.map { room in
      var children = room.workspaces.map { workspace in
        MosaicOutlineItem(
          id: SidebarID.workspace(roomID: room.id, workspaceID: workspace.id),
          title: workspace.name.isEmpty ? "Untitled Workspace" : workspace.name,
          systemImage: "folder",
          // The tree stops here: tiles are counted, not listed.
          badge: workspace.tileCount,
          tint: workspace.accent.rgba,
          kind: .leaf
        )
      }
      // Tiles outside every workspace still exist; each gets its own row, or
      // the sidebar never adds up to what the canvas shows.
      for tile in room.freeTiles {
        children.append(
          MosaicOutlineItem(
            id: SidebarID.tile(roomID: room.id, tileID: tile.id),
            // TODO: localize once a String Catalog is in place.
            title: tile.title.isEmpty ? "Untitled Tile" : tile.title,
            systemImage: Self.tileSymbol(for: tile.kind),
            kind: .leaf
          )
        )
      }
      return MosaicOutlineItem(
        id: SidebarID.room(roomID: room.id),
        title: room.name.isEmpty ? "Untitled Room" : room.name,
        systemImage: room.isLobby ? "house.fill" : (room.isPinned ? "pin.fill" : "square.grid.2x2"),
        tint: room.isLobby ? nil : room.tint?.rgba,
        kind: .group,
        children: children
      )
    }
  }

  /// The same glyphs the canvas create menu uses for these kinds.
  static func tileSymbol(for kind: CanvasNodeKind) -> String {
    kind.systemImage
  }

  private func presentContextMenu(for id: String?, event: NSEvent) {
    let tileRef = id.flatMap(SidebarID.tile(from:))
    let tileNode = tileRef.flatMap {
      store.canvas.nodes[id: CanvasNodeID(rawValue: $0.tileID)]
    }
    let tileKind = tileNode?.kind
    let roomID = id.flatMap(SidebarID.roomID(from:))
    let isRoomRow = id.flatMap(SidebarID.pureRoomID(from:)) != nil
    let roomTint = id.flatMap(SidebarID.pureRoomID(from:)).flatMap { id in
      store.outline.first(where: { $0.id == id })?.tint
    }
    let destinations = Self.moveDestinations(from: store.outline, excluding: roomID)
    let isLobby = id.flatMap(SidebarID.pureRoomID(from:)).flatMap { id in
      store.outline.first(where: { $0.id == id })?.isLobby
    } ?? false
    let workspaceDestinations = store.canvas.workspaceDomains.map { ($0.id, $0.name) }
    let entries = Self.contextMenuEntries(
      for: id,
      tileKind: tileKind,
      destinations: destinations,
      roomTint: roomTint,
      isLobby: isLobby,
      workspaceMembership: tileNode?.workspaceID,
      workspaceDestinations: workspaceDestinations
    )

    outlineView.contextAnchoredItemID = id
    MosaicContextMenu.present(
      entries: entries,
      theme: theme,
      relativeTo: outlineView,
      event: event,
      onSelect: { [weak self] selected in
        guard let self else { return }
        switch selected {
        case "new-room":
          self.store.send(.createRoomTapped)
        case "new-workspace":
          if let roomID {
            self.store.send(.createWorkspaceTapped(roomID: roomID, frame: nil))
          }
        case "room-settings":
          if let roomID, isRoomRow {
            self.store.send(.roomSettingsTapped(roomID: roomID))
          }
        case "delete-room":
          if let roomID, isRoomRow {
            self.store.send(.closeRoomTapped(roomID: roomID))
          }
        case "unpin-room":
          if let roomID, isRoomRow {
            self.store.send(.roomPinChanged(roomID: roomID, tint: nil))
          }
        case "delete-workspace":
          if let workspace = id.flatMap(SidebarID.workspace(from:)) {
            self.store.send(.closeWorkspaceTapped(workspaceID: workspace.workspaceID))
          }
        case "rename-tile":
          if let tile = id.flatMap(SidebarID.tile(from:)) {
            self.store.send(.renameTileTapped(CanvasNodeID(rawValue: tile.tileID)))
          }
        case "delete-tile":
          if let tile = id.flatMap(SidebarID.tile(from:)) {
            self.requestDeleteTile(CanvasNodeID(rawValue: tile.tileID))
          }
        default:
          if let membership = WorkspaceMembershipMenu.membershipTarget(from: selected),
            let tile = id.flatMap(SidebarID.tile(from:))
          {
            self.store.send(
              .setWorkspaceMembership(
                nodeIDs: [CanvasNodeID(rawValue: tile.tileID)],
                workspaceID: membership
              )
            )
          } else if let accent = Self.pinTint(from: selected), let roomID, isRoomRow {
            self.store.send(.roomPinChanged(roomID: roomID, tint: accent))
          } else if let destination = CanvasWorkspaceViewController.moveDestination(from: selected) {
            if let workspace = id.flatMap(SidebarID.workspace(from:)) {
              self.store.send(
                .moveWorkspaceToRoom(
                  workspaceID: workspace.workspaceID,
                  destinationRoomID: destination
                )
              )
            } else if let tile = id.flatMap(SidebarID.tile(from:)) {
              self.store.send(
                .moveTilesToRoom(
                  tileIDs: [CanvasNodeID(rawValue: tile.tileID)],
                  destinationRoomID: destination
                )
              )
            }
          }
        }
      },
      onDismiss: { [weak self] in
        self?.outlineView.contextAnchoredItemID = nil
      }
    )
  }

  /// Sidebar context menu: always offers New Room; room / workspace / free-tile
  /// rows get the actions that apply to that row. `tileKind` is resolved by
  /// the caller for tile rows — a note self-titles, so it gets no rename.
  static func moveDestinations(
    from outline: [RoomOutline],
    excluding roomID: UUID?
  ) -> [(id: UUID, name: String)] {
    outline.compactMap { room in
      guard room.id != roomID else { return nil }
      return (room.id, room.name)
    }
  }

  static let pinTintPrefix = "pin-room:"

  static func pinTint(from id: String) -> WorkspaceAccent? {
    guard id.hasPrefix(pinTintPrefix) else { return nil }
    return WorkspaceAccent(rawValue: String(id.dropFirst(pinTintPrefix.count)))
  }

  static func contextMenuEntries(
    for id: String?,
    tileKind: CanvasNodeKind? = nil,
    destinations: [(id: UUID, name: String)] = [],
    roomTint: WorkspaceAccent? = nil,
    isLobby: Bool = false,
    workspaceMembership: UUID? = nil,
    workspaceDestinations: [(id: UUID, name: String)] = []
  ) -> [MosaicContextMenuEntry] {
    var entries: [MosaicContextMenuEntry] = [
      .item(MosaicContextMenuItem(id: "new-room", title: "New Room", systemImage: "plus.square"))
    ]
    guard let id else { return entries }

    if SidebarID.roomID(from: id) != nil {
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: "new-workspace",
            title: "New Workspace",
            systemImage: "folder.badge.plus"
          )
        )
      )
    }

    if SidebarID.pureRoomID(from: id) != nil {
      entries.append(.separator)
      if !isLobby {
        entries.append(contentsOf: pinMenuEntries(current: roomTint))
      }
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: "room-settings",
            title: "Room Settings",
            systemImage: "gearshape"
          )
        )
      )
      if !isLobby {
        entries.append(
          .item(
            MosaicContextMenuItem(
              id: "delete-room",
              title: "Delete Room",
              systemImage: "trash",
              isDestructive: true
            )
          )
        )
      }
    } else if SidebarID.workspace(from: id) != nil {
      entries.append(.separator)
      if let move = CanvasWorkspaceViewController.moveToRoomMenu(destinations: destinations) {
        entries.append(move)
      }
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: "delete-workspace",
            title: "Delete Workspace",
            systemImage: "trash",
            isDestructive: true
          )
        )
      )
    } else if SidebarID.tile(from: id) != nil {
      entries.append(.separator)
      if tileKind?.isSelfTitling != true {
        entries.append(
          .item(
            MosaicContextMenuItem(
              id: "rename-tile",
              title: "Rename Tile…",
              systemImage: "pencil"
            )
          )
        )
      }
      entries.append(
        contentsOf: WorkspaceMembershipMenu.entries(
          selectedMemberships: [workspaceMembership],
          workspaces: workspaceDestinations
        )
      )
      if let move = CanvasWorkspaceViewController.moveToRoomMenu(destinations: destinations) {
        entries.append(move)
      }
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: "delete-tile",
            title: "Delete Tile",
            systemImage: "trash",
            isDestructive: true
          )
        )
      )
    }
    return entries
  }

  static func pinMenuEntries(current: WorkspaceAccent?) -> [MosaicContextMenuEntry] {
    let swatches = WorkspaceAccent.allCases.map { accent in
      MosaicContextMenuEntry.item(
        MosaicContextMenuItem(
          id: "\(pinTintPrefix)\(accent.rawValue)",
          title: accent.title,
          swatch: accent.rgba,
          isChecked: accent == current
        )
      )
    }
    if current == nil {
      return [
        .item(
          MosaicContextMenuItem(
            id: "pin-room",
            title: "Pin Room",
            systemImage: "pin",
            submenu: swatches
          )
        )
      ]
    }
    return [
      .item(
        MosaicContextMenuItem(
          id: "unpin-room",
          title: "Unpin Room",
          systemImage: "pin.slash"
        )
      ),
      .item(
        MosaicContextMenuItem(
          id: "room-color",
          title: "Color",
          submenu: swatches
        )
      ),
    ]
  }

  private func requestDeleteTile(_ id: CanvasNodeID) {
    let name = store.canvas.nodes[id: id]?.title
    let display = (name?.isEmpty == false) ? name! : "Untitled Tile"
    if let warning = liveShellWarning?(id) {
      onConfirmDeleteTile?(id, display, warning)
      return
    }
    deleteTile(id)
  }

  func deleteTile(_ id: CanvasNodeID) {
    onWillDeleteTile?(id)
    store.send(.canvas(.closeNode(id)))
  }
}

@MainActor
private final class SidebarHostView: NSView {
  var usesOverlaySize = false {
    didSet {
      guard usesOverlaySize != oldValue else { return }
      invalidateIntrinsicContentSize()
    }
  }

  var overlayHeight: CGFloat = 0 {
    didSet {
      guard overlayHeight != oldValue else { return }
      invalidateIntrinsicContentSize()
    }
  }

  var onAppearanceChange: (() -> Void)?

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    onAppearanceChange?()
  }

  override var intrinsicContentSize: NSSize {
    guard usesOverlaySize else {
      return NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric)
    }
    return NSSize(width: 248, height: max(overlayHeight, 1))
  }
}

@MainActor
private final class SidebarEmptyState: NSView {
  static let preferredHeight: CGFloat = 120
  var onCreateRoom: (() -> Void)?

  private let iconView = NSImageView(frame: .zero)
  private let label = NSTextField(labelWithString: "No rooms yet.")
  private let button = MosaicButton(title: "New Room", style: .secondary)
  private let stack = NSStackView()

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    iconView.image = NSImage(
      systemSymbolName: "plus.square",
      accessibilityDescription: nil
    )
    iconView.symbolConfiguration = .init(pointSize: 22, weight: .regular)
    iconView.translatesAutoresizingMaskIntoConstraints = false

    label.alignment = .center
    label.font = .systemFont(ofSize: MosaicTheme.standard.fontSizeCaption, weight: .medium)

    button.onActivate = { [weak self] in self?.onCreateRoom?() }

    stack.orientation = .vertical
    stack.alignment = .centerX
    stack.spacing = 8
    stack.translatesAutoresizingMaskIntoConstraints = false
    stack.addArrangedSubview(iconView)
    stack.addArrangedSubview(label)
    stack.addArrangedSubview(button)
    addSubview(stack)
    NSLayoutConstraint.activate([
      stack.centerXAnchor.constraint(equalTo: centerXAnchor),
      stack.centerYAnchor.constraint(equalTo: centerYAnchor),
      stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 12),
      stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(theme: MosaicTheme) {
    label.font = .systemFont(ofSize: theme.fontSizeCaption, weight: .medium)
    label.textColor = theme.colors.grayText
    iconView.contentTintColor = theme.colors.tertiaryText
    button.theme = theme
  }
}

/// Encodes tree identity as a string, which is what `NSOutlineView` wants.
enum SidebarID {
  static func room(roomID: UUID) -> String { "room:\(roomID.uuidString)" }

  static func workspace(roomID: UUID, workspaceID: UUID) -> String {
    "workspace:\(roomID.uuidString):\(workspaceID.uuidString)"
  }

  /// A free tile's row: a tile that belongs to the room rather than to any
  /// workspace. Picking one points the camera at it.
  static func tile(roomID: UUID, tileID: UUID) -> String {
    "tile:\(roomID.uuidString):\(tileID.uuidString)"
  }

  static func tile(from id: String) -> (roomID: UUID, tileID: UUID)? {
    let parts = id.split(separator: ":")
    guard parts.count == 3, parts[0] == "tile",
      let roomID = UUID(uuidString: String(parts[1])),
      let tileID = UUID(uuidString: String(parts[2]))
    else { return nil }
    return (roomID, tileID)
  }

  /// The room a row belongs to, whether the row is the room or one of its
  /// workspaces.
  static func roomID(from id: String) -> UUID? {
    let parts = id.split(separator: ":")
    guard parts.count >= 2 else { return nil }
    return UUID(uuidString: String(parts[1]))
  }

  /// Only the room header row itself (`room:…`), not a workspace or tile child.
  static func pureRoomID(from id: String) -> UUID? {
    let parts = id.split(separator: ":")
    guard parts.count == 2, parts[0] == "room" else { return nil }
    return UUID(uuidString: String(parts[1]))
  }

  static func workspace(from id: String) -> (roomID: UUID, workspaceID: UUID)? {
    let parts = id.split(separator: ":")
    guard parts.count == 3, parts[0] == "workspace",
      let roomID = UUID(uuidString: String(parts[1])),
      let workspaceID = UUID(uuidString: String(parts[2]))
    else { return nil }
    return (roomID, workspaceID)
  }
}
