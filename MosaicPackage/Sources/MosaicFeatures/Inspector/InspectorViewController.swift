import AppKit
import MosaicComponents
import MosaicCore

/// Content for the system Inspector. Actions delegate to existing app semantics;
/// attention is supplied by the existing runtime, not inferred here.
@MainActor
final class InspectorViewController: NSViewController {
  private(set) var subject: InspectorSubject = .empty
  var onFitWorkspace: ((UUID) -> Void)?
  var onMoveToOpenSpace: ((UUID) -> Void)?
  var onArrangeRadially: ((UUID) -> Void)?
  var onDeleteWorkspace: ((UUID) -> Void)?
  var onMoveToRoom: ((UUID, UUID) -> Void)?
  let morePicker = NSPopUpButton(frame: .zero, pullsDown: true)
  private var moreMenuWorkspaceID: UUID?
  private var moreMenuRooms: [InspectorSubject.Destination] = []
  private struct RoomMoveTarget {
    var workspaceID: UUID
    var roomID: UUID
  }
  var onEditIdentity: ((UUID) -> Void)?
  var onShortcutChanged: ((UUID, Int?) -> Void)?
  var onAccentChanged: ((UUID, WorkspaceAccent) -> Void)?
  let accentPicker = NSScrollView(frame: .zero)
  private(set) var accentButtons: [InspectorAccentButton] = []
  private var accentMenuWorkspaceID: UUID?
  private var accentMenuValue: WorkspaceAccent?
  let shortcutPicker = NSPopUpButton(frame: .zero, pullsDown: false)
  private var shortcutMenuState: ShortcutMenuState?
  private struct ShortcutMenuState: Equatable {
    var id: UUID
    var digit: Int?
    var owners: [Int: String]
  }
  var onWorkspaceFoldChanged: ((UUID, Bool) -> Void)?
  var onMemberNavigation: ((UUID, CanvasNodeID) -> Void)?
  var onMemberDisconnect: ((UUID, CanvasNodeID) -> Void)?
  var onMemberMove: ((UUID, CanvasNodeID, UUID) -> Void)?
  var onMemberHide: ((UUID, CanvasNodeID) -> Void)?
  var onAddTile: ((UUID, WorkspaceMemberCreation.Choice) -> Void)?
  /// Tile actions. The pane never mutates state directly: each fires its
  /// callback into the root controller, which sends the same store action
  /// the tile settings menu already uses. Every handler guards on a
  /// .tile subject, mirroring the .workspace guards on hub callbacks.
  var onFitTile: ((CanvasNodeID) -> Void)?
  var onRenameTile: ((CanvasNodeID) -> Void)?
  var onCloneTile: ((CanvasNodeID, TileCloneEdge) -> Void)?
  /// Set by the root controller in refreshInspector from canvas state.
  /// Fit tile hides while a maximize presentation is up, exactly as the
  /// settings menu hides it. It participates in apply()'s change
  /// detection (see appliedIsPresentingMaximize) so a maximize change
  /// with an unchanged subject still re-renders the action row.
  var isPresentingMaximize = false
  private var appliedIsPresentingMaximize = false
  let addTilePicker = NSPopUpButton(frame: .zero, pullsDown: true)
  private var addMenuWorkspaceID: UUID?
  private struct AddTileTarget {
    var workspaceID: UUID
    var choice: WorkspaceMemberCreation.Choice
  }
  let memberList = InspectorMemberListView(frame: .zero)
  private(set) var fitButton = NSButton(title: "Fit", target: nil, action: nil)
  private(set) var editIdentityButton = NSButton(title: "Edit…", target: nil, action: nil)
  private(set) var foldButton = NSButton(title: "Fold", target: nil, action: nil)
  /// Tile action row entries. They share the hub buttons' actions stack
  /// and button styles but are never the hub buttons: the hub buttons'
  /// labels and guards are workspace-shaped. Hidden outside the .tile
  /// branch, like the hub buttons are hidden for tiles.
  private(set) var tileFitButton = NSButton(title: "Fit tile", target: nil, action: nil)
  private(set) var tileRenameButton = NSButton(title: "Rename…", target: nil, action: nil)
  let tileClonePicker = NSPopUpButton(frame: .zero, pullsDown: true)
  private var statusText = ""
  private var memberStatuses: [CanvasNodeID: TileAttentionStatus] = [:]
  private var theme: MosaicTheme = .standard
  private let titleLabel = NSTextField(labelWithString: "Inspector")
  private let messageLabel = NSTextField(wrappingLabelWithString: "")
  private let nameLabel = NSTextField(wrappingLabelWithString: "")
  private let summaryLabel = NSTextField(wrappingLabelWithString: "")
  private let directoryLabel = NSTextField(wrappingLabelWithString: "")
  private let gitLabel = NSTextField(wrappingLabelWithString: "")
  let gitRefreshButton = NSButton(title: "Load Git Context", target: nil, action: nil)
  let gitMetadata: InspectorGitMetadata
  private(set) var gitTask: Task<Void, Never>?
  private let membersLabel = NSTextField(wrappingLabelWithString: "")
  private let attentionLabel = NSTextField(wrappingLabelWithString: "")
  private let details = InspectorDocumentStack()
  private let actions = NSStackView()
  private let actionSeparator = NSBox()
  private var propertyRows: [(value: NSTextField, caption: NSTextField, row: NSStackView)] = []
  private var pickerRows: [(caption: NSTextField, row: NSStackView)] = []
  /// Read-only kind-specific rows for tile subjects, built in loadView.
  /// Never more than 6; an agent member tile with a shortcut uses 5
  /// (attribution + Profile + kind + Size + Shortcut).
  private var tilePropertyRows: [(value: NSTextField, caption: NSTextField, row: NSStackView, swatch: NSView)] = []

  init(gitMetadata: InspectorGitMetadata = InspectorGitMetadata()) {
    self.gitMetadata = gitMetadata
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  deinit { gitTask?.cancel() }

  override func loadView() {
    view = NSView(frame: NSRect(x: 0, y: 0, width: 270, height: 600))
    view.setAccessibilityIdentifier("mosaic-inspector")
    titleLabel.font = theme.fontHeadline
    let header = NSStackView(views: [titleLabel, NSView(), morePicker])
    header.orientation = .horizontal
    header.spacing = theme.spacingS
    header.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(header)
    morePicker.setAccessibilityIdentifier("mosaic-inspector-more")
    morePicker.setAccessibilityLabel("More workspace actions")
    morePicker.imagePosition = .imageOnly
    morePicker.bezelStyle = .circular
    NSLayoutConstraint.activate([
      morePicker.widthAnchor.constraint(equalToConstant: 32),
      morePicker.heightAnchor.constraint(equalToConstant: 32),
    ])
    morePicker.toolTip = "More workspace actions"
    (morePicker.cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow

    let scroll = NSScrollView()
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(scroll)
    details.orientation = .vertical
    details.alignment = .leading
    details.spacing = theme.spacingL
    details.translatesAutoresizingMaskIntoConstraints = false
    scroll.documentView = details
    for (label, identifier, captionText) in [
      (messageLabel, "message", ""), (nameLabel, "name", ""), (summaryLabel, "summary", ""),
      (directoryLabel, "directory", "Directory"),
      (gitLabel, "git", "Git Context"),
      (membersLabel, "members", "Members"),
      (attentionLabel, "attention", "Activity"),
    ] {
      label.setAccessibilityIdentifier("mosaic-inspector-\(identifier)")
      label.maximumNumberOfLines = 0
      label.alignment = .natural
      label.isSelectable = true
      label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      if captionText.isEmpty {
        details.addArrangedSubview(label)
        label.widthAnchor.constraint(equalTo: details.widthAnchor).isActive = true
      } else {
        let caption = NSTextField(labelWithString: captionText)
        caption.alignment = .natural
        caption.setAccessibilityIdentifier("mosaic-inspector-\(identifier)-caption")
        let row = NSStackView(views: [caption, label])
        row.orientation = .vertical
        row.alignment = .leading
        row.spacing = theme.spacingXS
        details.addArrangedSubview(row)
        NSLayoutConstraint.activate([
          caption.widthAnchor.constraint(equalTo: row.widthAnchor),
          label.widthAnchor.constraint(equalTo: row.widthAnchor),
          row.widthAnchor.constraint(equalTo: details.widthAnchor),
        ])
        propertyRows.append((label, caption, row))
        if label === membersLabel {
          row.addArrangedSubview(addTilePicker)
          row.addArrangedSubview(memberList)
          memberList.widthAnchor.constraint(equalTo: row.widthAnchor).isActive = true
        }
        if label === directoryLabel {
          for (picker, title) in [(shortcutPicker as NSView, "Shortcut"), (accentPicker as NSView, "Identity Color")] {
            let caption = NSTextField(labelWithString: title)
            let pickerRow = NSStackView(views: [caption, picker])
            pickerRow.orientation = .vertical
            pickerRow.alignment = .leading
            pickerRow.spacing = theme.spacingXS
            details.addArrangedSubview(pickerRow)
            NSLayoutConstraint.activate([
              pickerRow.widthAnchor.constraint(equalTo: details.widthAnchor),
              picker.widthAnchor.constraint(equalTo: pickerRow.widthAnchor),
            ])
            pickerRows.append((caption, pickerRow))
          }
        }
        if label === gitLabel { row.addArrangedSubview(gitRefreshButton) }
      }
    }
    // Pool rows sit immediately below the name label, before Directory /
    // Git / Activity, so a thin tile pane reads as designed rather than
    // as a tall empty scroll area. Hub / empty / unsupported subjects
    // hide the whole pool, so their layout is unchanged.
    let nameIndex = details.arrangedSubviews.firstIndex(where: { $0 === nameLabel }) ?? 0
    for index in 0..<6 {
      let caption = NSTextField(labelWithString: "")
      caption.alignment = .natural
      caption.setAccessibilityIdentifier("mosaic-inspector-tile-property-\(index)-caption")
      let value = NSTextField(wrappingLabelWithString: "")
      value.setAccessibilityIdentifier("mosaic-inspector-tile-property-\(index)")
      value.maximumNumberOfLines = 0
      value.alignment = .natural
      value.isSelectable = true
      value.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
      // Read-only color chip, shown only by swatch rows (sticky Color).
      // Size and corner reuse the app's swatch language
      // (AccentSwatchButton); it is a plain view, not a button, because
      // the Inspector row is display-only.
      let swatch = NSView()
      swatch.wantsLayer = true
      swatch.translatesAutoresizingMaskIntoConstraints = false
      swatch.setAccessibilityIdentifier("mosaic-inspector-tile-property-\(index)-swatch")
      swatch.layer?.cornerRadius = 7
      swatch.layer?.borderWidth = 1
      swatch.isHidden = true
      let row = NSStackView(views: [caption, value, swatch])
      row.orientation = .vertical
      row.alignment = .leading
      row.spacing = theme.spacingXS
      details.insertArrangedSubview(row, at: nameIndex + 1 + index)
      NSLayoutConstraint.activate([
        caption.widthAnchor.constraint(equalTo: row.widthAnchor),
        value.widthAnchor.constraint(equalTo: row.widthAnchor),
        row.widthAnchor.constraint(equalTo: details.widthAnchor),
        swatch.widthAnchor.constraint(equalToConstant: AccentSwatchButton.side),
        swatch.heightAnchor.constraint(equalToConstant: AccentSwatchButton.side),
      ])
      tilePropertyRows.append((value, caption, row, swatch))
    }
    details.setCustomSpacing(theme.spacingS, after: nameLabel)
    directoryLabel.lineBreakMode = .byCharWrapping
    addTilePicker.setAccessibilityIdentifier("mosaic-inspector-add-tile")
    addTilePicker.setAccessibilityLabel("Add tile to workspace")
    addTilePicker.toolTip = "Create a member near this workspace without moving existing tiles."
    shortcutPicker.target = self
    shortcutPicker.action = #selector(changeShortcut(_:))
    shortcutPicker.setAccessibilityIdentifier("mosaic-inspector-shortcut-picker")
    shortcutPicker.setAccessibilityLabel("Change workspace shortcut")
    accentPicker.drawsBackground = false
    accentPicker.borderType = .noBorder
    accentPicker.hasHorizontalScroller = true
    accentPicker.autohidesScrollers = true
    accentPicker.heightAnchor.constraint(equalToConstant: 32).isActive = true
    accentPicker.setAccessibilityIdentifier("mosaic-inspector-accent-picker")
    accentPicker.setAccessibilityLabel("Change workspace identity color")
    accentPicker.toolTip = "Workspace identity color. Selection and attention use their own colors."
    gitRefreshButton.bezelStyle = .rounded
    gitRefreshButton.target = self
    gitRefreshButton.action = #selector(refreshGit(_:))
    gitRefreshButton.setAccessibilityIdentifier("mosaic-inspector-git-refresh")
    gitRefreshButton.setAccessibilityLabel(gitRefreshButton.title)
    gitRefreshButton.toolTip = "Read a local Git snapshot in the background. Refresh after repository changes."
    memberList.onNavigate = { [weak self] id in
      guard let self, case let .workspace(workspace) = self.subject,
        workspace.members.contains(where: { $0.id == id }) else { return }
      self.onMemberNavigation?(workspace.value.id, id)
    }
    memberList.onDisconnect = { [weak self] id in
      guard let self, case let .workspace(workspace) = self.subject,
        workspace.members.contains(where: { $0.id == id }) else { return }
      self.onMemberDisconnect?(workspace.value.id, id)
    }
    memberList.onHide = { [weak self] id in
      guard let self, case let .workspace(workspace) = self.subject, workspace.value.isFolded,
        workspace.members.contains(where: { $0.id == id && !$0.isHidden }) else { return }
      self.onMemberHide?(workspace.value.id, id)
    }
    memberList.onMove = { [weak self] id, destination in
      guard let self, case let .workspace(workspace) = self.subject,
        workspace.members.contains(where: { $0.id == id }),
        workspace.destinations.contains(where: { $0.id == destination }) else { return }
      self.onMemberMove?(workspace.value.id, id, destination)
    }
    fitButton.bezelStyle = .rounded
    fitButton.controlSize = .regular
    fitButton.target = self
    fitButton.action = #selector(fitWorkspace(_:))
    fitButton.setAccessibilityIdentifier("mosaic-inspector-fit-workspace")
    fitButton.setAccessibilityLabel("Fit Workspace")
    fitButton.toolTip = "Show this workspace on the canvas without changing its layout."
    foldButton.bezelStyle = .rounded
    foldButton.controlSize = .regular
    foldButton.target = self
    foldButton.action = #selector(changeWorkspaceFold(_:))
    foldButton.setAccessibilityIdentifier("mosaic-inspector-fold-workspace")
    editIdentityButton.bezelStyle = .rounded
    editIdentityButton.controlSize = .regular
    editIdentityButton.target = self
    editIdentityButton.action = #selector(editIdentity(_:))
    editIdentityButton.setAccessibilityIdentifier("mosaic-inspector-edit-identity")
    editIdentityButton.setAccessibilityLabel("Edit Name and Summary")
    editIdentityButton.toolTip = "Edit workspace name and summary."
    tileFitButton.bezelStyle = .rounded
    tileFitButton.controlSize = .regular
    tileFitButton.target = self
    tileFitButton.action = #selector(fitTile(_:))
    tileFitButton.setAccessibilityIdentifier("mosaic-inspector-fit-tile")
    tileFitButton.setAccessibilityLabel("Fit Tile")
    tileFitButton.toolTip = "Show this tile on the canvas without changing its layout."
    tileRenameButton.bezelStyle = .rounded
    tileRenameButton.controlSize = .regular
    tileRenameButton.target = self
    tileRenameButton.action = #selector(renameTile(_:))
    tileRenameButton.setAccessibilityIdentifier("mosaic-inspector-rename-tile")
    tileRenameButton.setAccessibilityLabel("Rename Tile")
    tileRenameButton.toolTip = "Rename this tile."
    let cloneMenu = NSMenu()
    cloneMenu.addItem(withTitle: "Clone", action: nil, keyEquivalent: "")
    let cloneRight = NSMenuItem(title: "Clone right", action: #selector(cloneTileRight(_:)), keyEquivalent: "")
    cloneRight.target = self
    cloneMenu.addItem(cloneRight)
    let cloneBelow = NSMenuItem(title: "Clone below", action: #selector(cloneTileBelow(_:)), keyEquivalent: "")
    cloneBelow.target = self
    cloneMenu.addItem(cloneBelow)
    tileClonePicker.menu = cloneMenu
    tileClonePicker.setAccessibilityIdentifier("mosaic-inspector-clone-tile")
    tileClonePicker.setAccessibilityLabel("Clone Tile")
    tileClonePicker.toolTip = "Clone this tile."
    actionSeparator.boxType = .separator
    actionSeparator.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(actionSeparator)
    actions.orientation = .horizontal
    actions.alignment = .centerY
    actions.spacing = theme.spacingM
    actions.translatesAutoresizingMaskIntoConstraints = false
    actions.setAccessibilityIdentifier("mosaic-inspector-actions")
    actions.addArrangedSubview(fitButton)
    actions.addArrangedSubview(foldButton)
    actions.addArrangedSubview(editIdentityButton)
    actions.addArrangedSubview(tileFitButton)
    actions.addArrangedSubview(tileRenameButton)
    actions.addArrangedSubview(tileClonePicker)
    view.addSubview(actions)
    NSLayoutConstraint.activate([
      header.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: theme.spacingM),
      header.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: theme.spacingL),
      header.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -theme.spacingL),
      scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: theme.spacingL),
      scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: theme.spacingL),
      scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -theme.spacingL),
      scroll.bottomAnchor.constraint(equalTo: actionSeparator.topAnchor, constant: -theme.spacingM),
      actionSeparator.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
      actionSeparator.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
      actionSeparator.bottomAnchor.constraint(equalTo: actions.topAnchor, constant: -theme.spacingM),
      actions.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
      actions.trailingAnchor.constraint(lessThanOrEqualTo: scroll.trailingAnchor),
      actions.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -theme.spacingM),
      details.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
      details.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
      details.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
    ])
    render()
  }

  func apply(subject: InspectorSubject, statusText: String, theme: MosaicTheme,
    memberStatuses: [CanvasNodeID: TileAttentionStatus] = [:]) {
    guard self.subject != subject || self.statusText != statusText || self.theme != theme
      || self.memberStatuses != memberStatuses
      || self.appliedIsPresentingMaximize != isPresentingMaximize else { return }
    self.subject = subject
    self.statusText = statusText
    self.theme = theme
    self.memberStatuses = memberStatuses
    self.appliedIsPresentingMaximize = isPresentingMaximize
    if isViewLoaded { render() }
  }

  static func attentionText(
    for subject: InspectorSubject,
    status: (CanvasNodeID) -> TileAttentionStatus
  ) -> String {
    let ids = subject.processNodeIDs
    guard !ids.isEmpty else { return "" }
    let counts = Dictionary(grouping: ids, by: status).mapValues(\.count)
    let statuses: [TileAttentionStatus] = [.waiting, .running, .failed, .succeeded, .quiet]
    return statuses.compactMap { value in
      guard let count = counts[value], count > 0 else { return nil }
      return "\(count) \(value.rawValue)"
    }.joined(separator: " · ")
  }

  static func memberAttention(for subject: InspectorSubject,
    status: (CanvasNodeID) -> TileAttentionStatus) -> [CanvasNodeID: TileAttentionStatus] {
    Dictionary(uniqueKeysWithValues: subject.processNodeIDs.map { ($0, status($0)) })
  }

  @objc private func fitWorkspace(_ sender: Any?) {
    guard case let .workspace(workspace) = subject else { return }
    onFitWorkspace?(workspace.value.id)
  }

  @objc private func fitTile(_ sender: Any?) {
    guard case let .tile(tile) = subject else { return }
    onFitTile?(tile.id)
  }

  @objc private func renameTile(_ sender: Any?) {
    // Mirror the settings menu: a self-titling tile names itself from
    // its first line, so a rename would be overwritten by the next
    // keystroke. The button is hidden for those kinds; the handler
    // guards too, so a stale invocation cannot rename one.
    guard case let .tile(tile) = subject, !tile.kind.isSelfTitling else { return }
    onRenameTile?(tile.id)
  }

  @objc private func cloneTileRight(_ item: NSMenuItem) {
    guard case let .tile(tile) = subject else { return }
    onCloneTile?(tile.id, .right)
  }

  @objc private func cloneTileBelow(_ item: NSMenuItem) {
    guard case let .tile(tile) = subject else { return }
    onCloneTile?(tile.id, .bottom)
  }

  @objc private func moveWorkspaceToOpenSpace(_ item: NSMenuItem) {
    guard let id = item.representedObject as? UUID,
      case let .workspace(workspace) = subject, workspace.value.id == id else { return }
    onMoveToOpenSpace?(id)
  }

  @objc private func arrangeWorkspaceRadially(_ item: NSMenuItem) {
    guard let id = item.representedObject as? UUID,
      case let .workspace(workspace) = subject, workspace.value.id == id else { return }
    onArrangeRadially?(id)
  }

  @objc private func deleteWorkspace(_ item: NSMenuItem) {
    guard let id = item.representedObject as? UUID,
      case let .workspace(workspace) = subject, workspace.value.id == id else { return }
    onDeleteWorkspace?(id)
  }

  @objc private func moveWorkspaceToRoom(_ item: NSMenuItem) {
    guard let target = item.representedObject as? RoomMoveTarget,
      case let .workspace(workspace) = subject,
      workspace.value.id == target.workspaceID,
      workspace.roomDestinations.contains(where: { $0.id == target.roomID }) else { return }
    onMoveToRoom?(target.workspaceID, target.roomID)
  }

  private func updateMoreMenu() {
    guard case let .workspace(workspace) = subject else {
      moreMenuWorkspaceID = nil
      moreMenuRooms = []
      morePicker.removeAllItems()
      morePicker.isHidden = true
      return
    }
    morePicker.isHidden = false
    guard moreMenuWorkspaceID != workspace.value.id
      || moreMenuRooms != workspace.roomDestinations else { return }
    moreMenuWorkspaceID = workspace.value.id
    moreMenuRooms = workspace.roomDestinations
    let menu = NSMenu()
    menu.addItem(withTitle: "More", action: nil, keyEquivalent: "")
    menu.items.first?.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: nil)
    let move = NSMenuItem(title: "Move to Open Space", action: #selector(moveWorkspaceToOpenSpace(_:)), keyEquivalent: "")
    move.target = self
    move.representedObject = workspace.value.id
    menu.addItem(move)
    let radial = NSMenuItem(title: "Arrange Radially", action: #selector(arrangeWorkspaceRadially(_:)), keyEquivalent: "")
    radial.target = self
    radial.representedObject = workspace.value.id
    menu.addItem(radial)
    let rooms = NSMenuItem(title: "Move to Room", action: nil, keyEquivalent: "")
    let destinations = NSMenu()
    for destination in workspace.roomDestinations {
      let item = NSMenuItem(title: destination.name, action: #selector(moveWorkspaceToRoom(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = RoomMoveTarget(workspaceID: workspace.value.id, roomID: destination.id)
      destinations.addItem(item)
    }
    if destinations.items.isEmpty {
      destinations.addItem(withTitle: "No other rooms", action: nil, keyEquivalent: "")
    }
    rooms.submenu = destinations
    menu.addItem(rooms)
    menu.addItem(.separator())
    let delete = NSMenuItem(title: "Delete Workspace…", action: #selector(deleteWorkspace(_:)), keyEquivalent: "")
    delete.target = self
    delete.representedObject = workspace.value.id
    menu.addItem(delete)
    morePicker.menu = menu
  }

  @objc private func editIdentity(_ sender: Any?) {
    guard case let .workspace(workspace) = subject else { return }
    onEditIdentity?(workspace.value.id)
  }

  @objc private func changeShortcut(_ sender: Any?) {
    defer { updateShortcutMenu() }
    guard let item = shortcutPicker.selectedItem,
      let id = item.representedObject as? UUID,
      case let .workspace(workspace) = subject, workspace.value.id == id else { return }
    let digit: Int? = item.tag == -1 ? nil : item.tag
    guard CanvasWorkspace.isValidShortcut(digit), digit != workspace.value.shortcutDigit,
      digit.map({ workspace.shortcutOwners[$0] == nil }) ?? true else { return }
    onShortcutChanged?(id, digit)
  }

  @objc private func addTile(_ item: NSMenuItem) {
    guard let target = item.representedObject as? AddTileTarget,
      case let .workspace(workspace) = subject, workspace.value.id == target.workspaceID,
      WorkspaceMemberCreation.choices.contains(target.choice) else { return }
    onAddTile?(target.workspaceID, target.choice)
  }

  private func updateAddMenu() {
    guard case let .workspace(workspace) = subject else {
      addMenuWorkspaceID = nil
      addTilePicker.removeAllItems()
      addTilePicker.isEnabled = false
      return
    }
    guard addMenuWorkspaceID != workspace.value.id else { return }
    addMenuWorkspaceID = workspace.value.id
    let menu = NSMenu()
    menu.addItem(withTitle: "Add Tile", action: nil, keyEquivalent: "")
    let agents = NSMenu()
    for choice in WorkspaceMemberCreation.choices {
      let item = NSMenuItem(title: choice.title, action: #selector(addTile(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = AddTileTarget(workspaceID: workspace.value.id, choice: choice)
      (choice.kind == .agent ? agents : menu).addItem(item)
    }
    let agentItem = NSMenuItem(title: "Agent", action: nil, keyEquivalent: "")
    agentItem.submenu = agents
    menu.addItem(agentItem)
    addTilePicker.menu = menu
    addTilePicker.isEnabled = true
  }

  private func updateShortcutMenu() {
    guard case let .workspace(workspace) = subject else {
      shortcutMenuState = nil
      shortcutPicker.removeAllItems()
      shortcutPicker.isEnabled = false
      return
    }
    let state = ShortcutMenuState(id: workspace.value.id, digit: workspace.value.shortcutDigit,
      owners: workspace.shortcutOwners)
    defer { shortcutPicker.selectItem(withTag: state.digit ?? -1) }
    guard shortcutMenuState != state else { return }
    shortcutMenuState = state
    shortcutPicker.removeAllItems()
    shortcutPicker.menu?.autoenablesItems = false
    for digit in [Int?.none] + CanvasWorkspace.shortcutDigits.map(Optional.some) {
      let owner = digit.flatMap { state.owners[$0] }
      let title = digit.map { "⌘⇧\($0)" } ?? "None"
      shortcutPicker.addItem(withTitle: title + (owner.map { " — \($0)" } ?? ""))
      guard let item = shortcutPicker.lastItem else { continue }
      item.tag = digit ?? -1
      item.representedObject = state.id
      item.state = digit == state.digit ? .on : .off
      item.isEnabled = owner == nil
    }
    shortcutPicker.isEnabled = true
  }

  @objc private func changeAccent(_ sender: Any?) {
    defer { updateAccentMenu() }
    guard let item = sender as? InspectorAccentButton,
      let id = item.workspaceID,
      case let .workspace(workspace) = subject, workspace.value.id == id,
      let raw = item.identifier?.rawValue, let accent = WorkspaceAccent(rawValue: raw),
      accent != workspace.value.accent else { return }
    onAccentChanged?(id, accent)
  }

  private func updateAccentMenu() {
    guard case let .workspace(workspace) = subject else {
      accentMenuWorkspaceID = nil
      accentMenuValue = nil
      accentButtons = []
      accentPicker.documentView = nil
      return
    }
    defer {
      accentPicker.setAccessibilityValue(workspace.value.accent.title)
      accentPicker.toolTip = "Identity color: \(workspace.value.accent.title)"
    }
    guard accentMenuWorkspaceID != workspace.value.id || accentMenuValue != workspace.value.accent else { return }
    accentMenuWorkspaceID = workspace.value.id
    accentMenuValue = workspace.value.accent
    accentButtons = []
    for accent in WorkspaceAccent.allCases {
      let button = InspectorAccentButton(frame: .zero)
      button.identifier = .init(accent.rawValue)
      button.workspaceID = workspace.value.id
      button.accent = accent
      button.state = accent == workspace.value.accent ? .on : .off
      button.target = self
      button.action = #selector(changeAccent(_:))
      button.setAccessibilityLabel(accent.title)
      button.setAccessibilityValue(button.state == .on ? "Selected" : "Not selected")
      button.toolTip = accent.title
      accentButtons.append(button)
    }
    let strip = NSView(frame: NSRect(x: 0, y: 0,
      width: CGFloat(accentButtons.count) * AccentSwatchButton.pitch,
      height: AccentSwatchButton.side))
    for (index, button) in accentButtons.enumerated() {
      button.frame = NSRect(x: CGFloat(index) * AccentSwatchButton.pitch, y: 0,
        width: AccentSwatchButton.side, height: AccentSwatchButton.side)
      strip.addSubview(button)
    }
    accentPicker.documentView = strip
  }

  @objc private func refreshGit(_ sender: Any?) {
    guard gitMetadata.context != nil, gitTask == nil, gitRefreshButton.isEnabled else { return }
    gitRefreshButton.isEnabled = false
    gitLabel.stringValue = "Loading…"
    gitTask?.cancel()
    gitTask = Task { [weak self, gitMetadata] in
      await gitMetadata.refreshButtonTapped()
      guard !Task.isCancelled else { return }
      self?.gitTask = nil
      self?.renderGitMetadata()
    }
  }

  private func updateGitContext() {
    let changed: Bool
    switch subject {
    case let .workspace(workspace):
      changed = gitMetadata.inspectedWorkspaceChanged(id: workspace.value.id, path: workspace.value.directoryPath)
    case let .tile(tile):
      // The id may be a tile node id, not a workspace id: the cache is
      // keyed by UUID + path, and renaming it to a subject-flavored
      // name is deferred cleanup, not part of this change.
      changed = gitMetadata.inspectedWorkspaceChanged(id: tile.id.rawValue, path: tile.gitRootPath)
    case .empty, .unsupportedSelection:
      changed = gitMetadata.inspectedWorkspaceChanged(id: nil, path: nil)
    }
    if changed {
      gitTask?.cancel()
      gitTask = nil
    }
    renderGitMetadata()
  }

  private func renderGitMetadata() {
    let hasContext = gitMetadata.context != nil
    let text: String
    switch gitMetadata.status {
    case .empty: text = hasContext ? "Not loaded" : ""
    case .loading: text = "Loading…"
    case .unavailable: text = "Unavailable"
    case let .ready(caption): text = caption
    }
    let displayedText = gitTask == nil ? text : "Loading…"
    if gitLabel.stringValue != displayedText { gitLabel.stringValue = displayedText }
    gitLabel.toolTip = displayedText
    gitLabel.font = theme.fontRegular
    gitLabel.textColor = theme.colors.grayText
    gitRefreshButton.title = gitMetadata.status == .empty ? "Load Git Context" : "Refresh Git Context"
    gitRefreshButton.setAccessibilityLabel(gitRefreshButton.title)
    gitRefreshButton.isEnabled = hasContext && gitTask == nil && gitMetadata.status != .loading
    propertyRows.first(where: { $0.value === gitLabel })?.row.isHidden = !hasContext
  }

  @objc private func changeWorkspaceFold(_ sender: Any?) {
    guard case let .workspace(workspace) = subject, workspace.memberCount > 0 else { return }
    onWorkspaceFoldChanged?(workspace.value.id, !workspace.value.isFolded)
  }

  private func applyTileProperties(_ properties: [InspectorSubject.Tile.Property]) {
    for (index, row) in tilePropertyRows.enumerated() {
      if index < properties.count {
        let property = properties[index]
        row.caption.stringValue = property.caption
        row.value.stringValue = property.value
        if let fill = property.swatch {
          // Visual row: the color is the chip, not text. The title
          // survives only as the chip's VoiceOver label.
          row.value.isHidden = true
          row.swatch.isHidden = false
          row.swatch.layer?.backgroundColor = MosaicPalette.color(fill).cgColor
          row.swatch.layer?.borderColor = NSColor.black.withAlphaComponent(0.2).cgColor
          row.swatch.setAccessibilityLabel(property.swatchLabel)
        } else {
          row.value.isHidden = false
          row.swatch.isHidden = true
        }
        row.row.isHidden = false
      } else {
        row.caption.stringValue = ""
        row.value.stringValue = ""
        row.swatch.isHidden = true
        row.row.isHidden = true
      }
    }
  }

  private func render() {
    titleLabel.font = theme.fontRegular
    titleLabel.textColor = theme.colors.grayText
    for label in [messageLabel, nameLabel, summaryLabel, directoryLabel, membersLabel, attentionLabel] {
      label.font = theme.fontRegular
      label.textColor = label === messageLabel ? theme.colors.grayText : theme.colors.text
    }
    nameLabel.font = theme.fontTitle
    summaryLabel.textColor = theme.colors.grayText
    for property in propertyRows {
      property.caption.font = theme.fontCaption
      property.caption.textColor = theme.colors.grayText
    }
    for property in pickerRows {
      property.caption.font = theme.fontCaption
      property.caption.textColor = theme.colors.grayText
      property.row.isHidden = true
    }
    // The fixed property rows hide via value emptiness at the tail of
    // render(); the tile pool needs its own explicit hide here, so no
    // stale row can survive a subject change.
    for property in tilePropertyRows {
      property.caption.font = theme.fontCaption
      property.caption.textColor = theme.colors.grayText
      property.value.font = theme.fontRegular
      property.value.textColor = theme.colors.text
      property.swatch.isHidden = true
      property.row.isHidden = true
    }
    var message = "", name = "", summary = "", directory = "", members = "", attention = ""
    titleLabel.stringValue = "Inspector"
    directoryLabel.toolTip = nil
    fitButton.isHidden = true
    actions.isHidden = true
    actionSeparator.isHidden = true
    fitButton.isEnabled = false
    foldButton.isHidden = true
    foldButton.isEnabled = false
    editIdentityButton.isHidden = true
    editIdentityButton.isEnabled = false
    tileFitButton.isHidden = true
    tileRenameButton.isHidden = true
    tileClonePicker.isHidden = true
    var listedMembers: [InspectorSubject.Member] = []
    switch subject {
    case .empty:
      message = "Select a workspace to inspect its details."
    case .unsupportedSelection:
      message = "Select a single tile or workspace to inspect its details."
    case let .workspace(workspace):
      for property in pickerRows { property.row.isHidden = false }
      fitButton.isHidden = false
      actions.isHidden = false
      actionSeparator.isHidden = false
      fitButton.isEnabled = true
      editIdentityButton.isHidden = false
      editIdentityButton.isEnabled = true
      let value = workspace.value
      listedMembers = workspace.members
      foldButton.isHidden = false
      foldButton.isEnabled = workspace.memberCount > 0
      foldButton.title = value.isFolded ? "Unfold" : "Fold"
      foldButton.setAccessibilityLabel(value.isFolded ? "Unfold Workspace" : "Fold Workspace")
      foldButton.toolTip = value.isFolded
        ? "Restore the member layout. Zoomed-out views may still aggregate tiles."
        : "Hide member tiles without moving them or stopping their sessions."
      titleLabel.stringValue = "Workspace"
      name = value.name.isEmpty ? "Untitled Workspace" : value.name
      summary = value.summary
      directory = value.directoryPath ?? ""
      directoryLabel.toolTip = value.directoryPath
      members = "\(workspace.memberCount) \(workspace.memberCount == 1 ? "tile" : "tiles") · \(value.isFolded ? "Folded" : "Unfolded")"
      attention = statusText
    case let .tile(tile):
      titleLabel.stringValue = tile.kind == .windowStream ? "Window" : tile.kind.rawValue.capitalized
      name = tile.title
      directory = tile.primaryPath ?? ""
      directoryLabel.toolTip = tile.primaryPath
      attention = statusText
      applyTileProperties(tile.properties)
      actions.isHidden = false
      actionSeparator.isHidden = false
      tileFitButton.isHidden = isPresentingMaximize
      tileRenameButton.isHidden = tile.kind.isSelfTitling
      tileClonePicker.isHidden = false
    }
    for (label, text) in [
      (messageLabel, message), (nameLabel, name), (summaryLabel, summary),
      (directoryLabel, directory),
      (membersLabel, members), (attentionLabel, attention),
    ] {
      // Runtime attention updates must not reset selection in an unchanged path.
      if label.stringValue != text { label.stringValue = text }
      label.isHidden = text.isEmpty
    }
    for property in propertyRows { property.row.isHidden = property.value.isHidden }
    let memberWorkspaceID: UUID?
    let destinations: [InspectorSubject.Destination]
    let isWorkspaceFolded: Bool
    if case let .workspace(workspace) = subject {
      memberWorkspaceID = workspace.value.id
      destinations = workspace.destinations
      isWorkspaceFolded = workspace.value.isFolded
    } else {
      memberWorkspaceID = nil
      destinations = []
      isWorkspaceFolded = false
    }
    memberList.apply(members: listedMembers, theme: theme, statuses: memberStatuses,
      workspaceID: memberWorkspaceID, destinations: destinations, isWorkspaceFolded: isWorkspaceFolded)
    updateShortcutMenu()
    updateAddMenu()
    updateMoreMenu()
    updateAccentMenu()
    updateGitContext()
  }
}

@MainActor
final class InspectorAccentButton: AccentSwatchButton {
  var workspaceID: UUID?
}

/// A short document must start at the top of the scroll viewport, not rest on
/// its lower edge. This also keeps long descriptions in normal reading order.
private final class InspectorDocumentStack: NSStackView {
  override var isFlipped: Bool { true }
}
