import AppKit
import MosaicComponents
import MosaicCore

/// Reusable native rows keep large workspaces from materializing a stack of controls.
@MainActor
final class InspectorMemberListView: NSScrollView, NSTableViewDataSource, NSTableViewDelegate {
  private(set) var members: [InspectorSubject.Member] = []
  var onNavigate: ((CanvasNodeID) -> Void)?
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
    table.setAccessibilityLabel("Workspace members")
    documentView = table
    listHeight = heightAnchor.constraint(equalToConstant: 0)
    listHeight.isActive = true
    isHidden = true
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  func apply(members: [InspectorSubject.Member], theme: MosaicTheme,
    statuses: [CanvasNodeID: TileAttentionStatus] = [:]) {
    guard self.members != members || self.theme != theme || self.statuses != statuses else { return }
    if self.members == members, self.theme == theme {
      let changed = IndexSet(members.indices.filter {
        members[$0].kind.carriesProcess && self.statuses[members[$0].id] != statuses[members[$0].id]
      })
      self.statuses = statuses
      // Runtime status refresh must not move the user's list selection or scroll position.
      if !changed.isEmpty { table.reloadData(forRowIndexes: changed, columnIndexes: IndexSet(integer: 0)) }
      return
    }
    let selectedID = self.members.indices.contains(table.selectedRow) ? self.members[table.selectedRow].id : nil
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
      cell.addSubview(label)
      cell.textField = label
      NSLayoutConstraint.activate([
        label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: theme.spacingS),
        label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -theme.spacingS),
        label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
      ])
    }
    let member = members[row]
    let kind = member.kind == .windowStream ? "Window" : member.kind == .git ? "Git" : member.kind.rawValue.capitalized
    let name = member.title.isEmpty ? "Untitled \(kind)" : member.title
    let status = member.kind.carriesProcess ? statuses[member.id] : nil
    let detail = [kind, status?.rawValue.capitalized, member.isHidden ? "Folded" : nil]
      .compactMap { $0 }.joined(separator: " · ")
    let text = NSMutableAttributedString(string: name + "\n", attributes: [.font: theme.fontRegular, .foregroundColor: theme.colors.text])
    text.append(NSAttributedString(string: detail, attributes: [.font: theme.fontCaption,
      .foregroundColor: status == .waiting ? theme.colors.waiting : theme.colors.grayText]))
    cell.textField?.attributedStringValue = text
    cell.toolTip = "\(name) — \(detail). Click or press Return to navigate."
    cell.setAccessibilityLabel("\(name), \(detail)")
    return cell
  }
}

@MainActor
private final class MemberTableView: NSTableView {
  var onReturn: (() -> Void)?
  override func keyDown(with event: NSEvent) {
    if (event.keyCode == 36 || event.keyCode == 76),
      event.modifierFlags.intersection([.shift, .command, .option, .control]).isEmpty {
      if !event.isARepeat { onReturn?() }
      return
    }
    super.keyDown(with: event)
  }
}
