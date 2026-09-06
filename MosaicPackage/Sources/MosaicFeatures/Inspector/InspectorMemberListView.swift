import AppKit
import MosaicComponents
import MosaicCore

/// Reusable native rows keep large workspaces from materializing a stack of controls.
@MainActor
final class InspectorMemberListView: NSScrollView, NSTableViewDataSource, NSTableViewDelegate {
  private(set) var members: [InspectorSubject.Member] = []
  var onNavigate: ((CanvasNodeID) -> Void)?
  var onDisconnect: ((CanvasNodeID) -> Void)?
  var onMove: ((CanvasNodeID, UUID) -> Void)?
  var onHide: ((CanvasNodeID) -> Void)?
  private var isWorkspaceFolded = false
  private var destinations: [InspectorSubject.Destination] = []
  private(set) var workspaceID: UUID?
  private struct CommandContext {
    var workspaceID: UUID
    var nodeID: CanvasNodeID
    var destinationID: UUID?
  }
  private let table = MemberTableView()
  private var theme = MosaicTheme.standard
  private var statuses: [CanvasNodeID: TileAttentionStatus] = [:]
  private var listHeight: NSLayoutConstraint!

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    drawsBackground = false
    hasVerticalScroller = true
    autohidesScrollers = true
    borderType = .noBorder
    table.headerView = nil
    table.autoresizingMask = [.width]
    table.backgroundColor = .clear
    table.rowHeight = 44
    table.intercellSpacing = .zero
    table.allowsMultipleSelection = false
    table.allowsEmptySelection = true
    let column = NSTableColumn(identifier: .init("member"))
    column.resizingMask = .autoresizingMask
    table.addTableColumn(column)
    table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
    table.dataSource = self
    table.delegate = self
    table.target = self
    table.action = #selector(activateSelectedMember(_:))
    table.onReturn = { [weak self] in self?.activateSelectedMember(nil) }
    table.onMenu = { [weak self] row in
      guard let self, self.members.indices.contains(row) else { return nil }
      return self.menu(forMember: self.members[row].id)
    }
    table.setAccessibilityLabel("Workspace members")
    documentView = table
    listHeight = heightAnchor.constraint(equalToConstant: 0)
    listHeight.isActive = true
    isHidden = true
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  func apply(members: [InspectorSubject.Member], theme: MosaicTheme,
    statuses: [CanvasNodeID: TileAttentionStatus] = [:], workspaceID: UUID? = nil,
    destinations: [InspectorSubject.Destination] = [], isWorkspaceFolded: Bool = false) {
    let destinationsChanged = self.destinations != destinations
    let foldChanged = self.isWorkspaceFolded != isWorkspaceFolded
    self.destinations = destinations
    self.isWorkspaceFolded = isWorkspaceFolded
    guard self.members != members || self.theme != theme || self.statuses != statuses
      || self.workspaceID != workspaceID || destinationsChanged || foldChanged else { return }
    if self.members == members, self.theme == theme, self.workspaceID == workspaceID {
      let changed = IndexSet(members.indices.filter {
        destinationsChanged || foldChanged || (members[$0].kind.carriesProcess
          && self.statuses[members[$0].id] != statuses[members[$0].id])
      })
      self.statuses = statuses
      // Runtime status refresh must not move the user's list selection or scroll position.
      if !changed.isEmpty { table.reloadData(forRowIndexes: changed, columnIndexes: IndexSet(integer: 0)) }
      return
    }
    let selectedID = self.workspaceID == workspaceID && self.members.indices.contains(table.selectedRow)
      ? self.members[table.selectedRow].id : nil
    self.workspaceID = workspaceID
    self.members = members
    self.theme = theme
    self.statuses = statuses
    isHidden = members.isEmpty
    listHeight.constant = CGFloat(min(6, members.count)) * table.rowHeight
    table.reloadData()
    if let selectedID, let index = members.firstIndex(where: { $0.id == selectedID }) {
      table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
    } else {
      table.deselectAll(nil)
      contentView.scroll(to: .zero)
    }
  }

  func navigate(to id: CanvasNodeID) {
    guard members.contains(where: { $0.id == id }) else { return }
    onNavigate?(id)
  }

  func menu(forMember id: CanvasNodeID) -> NSMenu? {
    guard let workspaceID, members.contains(where: { $0.id == id }) else { return nil }
    let context = CommandContext(workspaceID: workspaceID, nodeID: id, destinationID: nil)
    let menu = NSMenu()
    for (title, action) in [
      ("Show on Canvas", #selector(showMenuMember(_:))),
      ("Disconnect from Workspace", #selector(disconnectMenuMember(_:))),
    ] {
      let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
      item.target = self
      item.representedObject = context
      menu.addItem(item)
    }
    if canHide(id) {
      let item = NSMenuItem(title: "Hide on Canvas", action: #selector(hideMenuMember(_:)), keyEquivalent: "")
      item.target = self
      item.representedObject = context
      item.toolTip = "Hide this temporarily shown member. Its session keeps running."
      menu.insertItem(item, at: 1)
    }
    if !destinations.isEmpty {
      let move = NSMenuItem(title: "Move to Workspace", action: nil, keyEquivalent: "")
      let submenu = NSMenu()
      for destination in destinations {
        let item = NSMenuItem(title: destination.name, action: #selector(moveMenuMember(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = CommandContext(workspaceID: workspaceID, nodeID: id,
          destinationID: destination.id)
        submenu.addItem(item)
      }
      move.submenu = submenu
      menu.addItem(move)
    }
    return menu
  }

  private func currentMember(from item: NSMenuItem) -> CanvasNodeID? {
    guard let context = item.representedObject as? CommandContext,
      context.workspaceID == workspaceID,
      members.contains(where: { $0.id == context.nodeID }) else { return nil }
    return context.nodeID
  }

  @objc private func showMenuMember(_ item: NSMenuItem) {
    guard let id = currentMember(from: item) else { return }
    navigate(to: id)
  }

  @objc private func disconnectMenuMember(_ item: NSMenuItem) {
    guard let id = currentMember(from: item) else { return }
    onDisconnect?(id)
  }

  private func canHide(_ id: CanvasNodeID) -> Bool {
    isWorkspaceFolded && members.contains { $0.id == id && !$0.isHidden }
  }

  @objc private func hideMenuMember(_ item: NSMenuItem) {
    guard let id = currentMember(from: item), canHide(id) else { return }
    onHide?(id)
  }

  @objc private func moveMenuMember(_ item: NSMenuItem) {
    guard let id = currentMember(from: item),
      let context = item.representedObject as? CommandContext,
      let destination = context.destinationID, destination != workspaceID,
      destinations.contains(where: { $0.id == destination }) else { return }
    onMove?(id, destination)
  }

  @objc private func activateSelectedMember(_ sender: Any?) {
    guard members.indices.contains(table.selectedRow) else { return }
    navigate(to: members[table.selectedRow].id)
  }

  func numberOfRows(in tableView: NSTableView) -> Int { members.count }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    guard members.indices.contains(row) else { return nil }
    let identifier = NSUserInterfaceItemIdentifier("member-cell")
    let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView ?? NSTableCellView()
    if cell.textField == nil {
      cell.identifier = identifier
      let label = NSTextField(wrappingLabelWithString: "")
      label.maximumNumberOfLines = 2
      label.lineBreakMode = .byTruncatingTail
      label.translatesAutoresizingMaskIntoConstraints = false
      let icon = NSImageView(frame: .zero)
      icon.imageScaling = .scaleProportionallyDown
      icon.translatesAutoresizingMaskIntoConstraints = false
      icon.setAccessibilityElement(false)
      cell.addSubview(icon)
      cell.imageView = icon
      cell.addSubview(label)
      cell.textField = label
      NSLayoutConstraint.activate([
        icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: theme.spacingS),
        icon.widthAnchor.constraint(equalToConstant: 16),
        icon.heightAnchor.constraint(equalToConstant: 16),
        icon.topAnchor.constraint(equalTo: label.topAnchor),
        label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: theme.spacingS),
        label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -theme.spacingS),
        label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
      ])
    }
    let member = members[row]
    cell.imageView?.image = NSImage(systemSymbolName: member.kind.systemImage, accessibilityDescription: nil)
    cell.imageView?.contentTintColor = theme.colors.grayText
    let kind = member.kind == .windowStream ? "Window" : member.kind == .git ? "Git" : member.kind.rawValue.capitalized
    let name = member.title.isEmpty ? "Untitled \(kind)" : member.title
    let status = member.kind.carriesProcess ? statuses[member.id] : nil
    let visibility = member.isHidden ? "Folded" : canHide(member.id) ? "Shown temporarily" : nil
    let detail = [kind, status?.rawValue.capitalized, visibility]
      .compactMap { $0 }.joined(separator: " · ")
    let text = NSMutableAttributedString(string: name + "\n", attributes: [.font: theme.fontRegular, .foregroundColor: theme.colors.text])
    text.append(NSAttributedString(string: detail, attributes: [.font: theme.fontCaption,
      .foregroundColor: status == .waiting ? theme.colors.waiting : theme.colors.grayText]))
    cell.textField?.attributedStringValue = text
    cell.toolTip = "\(name) — \(detail). Click or press Return to navigate. Right-click for member actions."
    cell.setAccessibilityLabel("\(name), \(detail)")
    if let workspaceID {
      var actions = [
        NSAccessibilityCustomAction(name: "Disconnect from Workspace", handler: { [weak self, id = member.id] in
          guard let self, self.workspaceID == workspaceID,
            self.members.contains(where: { $0.id == id }), let disconnect = self.onDisconnect else { return false }
          disconnect(id)
          return true
        })
      ]
      if canHide(member.id) {
        actions.append(NSAccessibilityCustomAction(name: "Hide on Canvas", handler: { [weak self, id = member.id] in
          guard let self, self.workspaceID == workspaceID, self.canHide(id),
            let hide = self.onHide else { return false }
          hide(id)
          return true
        }))
      }
      if !destinations.isEmpty {
        actions.append(NSAccessibilityCustomAction(name: "Move to Workspace", handler: { [weak self, weak cell, id = member.id] in
          guard let self, let cell, self.workspaceID == workspaceID,
            let menu = self.menu(forMember: id), let destinations = menu.items.last?.submenu else { return false }
          destinations.popUp(positioning: nil, at: CGPoint(x: 0, y: cell.bounds.maxY), in: cell)
          return true
        }))
      }
      cell.setAccessibilityCustomActions(actions)
    } else {
      cell.setAccessibilityCustomActions([])
    }
    return cell
  }
}

@MainActor
private final class MemberTableView: NSTableView {
  var onReturn: (() -> Void)?
  var onMenu: ((Int) -> NSMenu?)?
  override func menu(for event: NSEvent) -> NSMenu? {
    onMenu?(row(at: convert(event.locationInWindow, from: nil)))
  }
  override func keyDown(with event: NSEvent) {
    if (event.keyCode == 36 || event.keyCode == 76),
      event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty {
      if !event.isARepeat { onReturn?() }
      return
    }
    super.keyDown(with: event)
  }
}
