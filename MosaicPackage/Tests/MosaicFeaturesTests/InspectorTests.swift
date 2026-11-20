import AppKit
import ComposableArchitecture
import CustomDump
import DependenciesTestSupport
@testable import MosaicCanvas
import MosaicCore
import MosaicPersistence
import Testing

@testable import MosaicFeatures

@MainActor
@Suite(.serialized, .dependencies {
  $0.uuid = .incrementing
  $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
  try $0.bootstrapDatabase()
})
struct InspectorTests {
  @Test func inspectorKeepsRadialArrangementInMoreMenuWithoutADirectButton() throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    inspector.apply(subject: state().inspectorSubject, statusText: "", theme: .standard)
    func buttons(in view: NSView) -> [NSButton] {
      ([view].compactMap { $0 as? NSButton } + view.subviews.flatMap(buttons))
        .filter { !($0 is NSPopUpButton) }
    }
    #expect(!buttons(in: inspector.view).contains { $0.title == "Arrange Radially" })
    let item = try #require(inspector.morePicker.itemArray.first { $0.title == "Arrange Radially" })
    var requests: [UUID] = []
    inspector.onArrangeRadially = { requests.append($0) }
    _ = NSApp.sendAction(try #require(item.action), to: item.target, from: item)
    expectNoDifference(requests, [workspaceID])
    inspector.apply(subject: .empty, statusText: "", theme: .standard)
    _ = NSApp.sendAction(try #require(item.action), to: item.target, from: item)
    expectNoDifference(requests, [workspaceID])
  }

  @Test(arguments: CanvasNodeKind.allCases)
  func memberRowsUseCanonicalKindIcons(kind: CanvasNodeKind) throws {
    let list = InspectorMemberListView(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
    list.apply(members: [.init(id: tileID, title: "Member", kind: kind, isHidden: false)], theme: .standard)
    let table = try #require(list.documentView as? NSTableView)
    expectNoDifference(table.style, .plain)
    let cell = try #require(list.tableView(table, viewFor: nil, row: 0) as? NSTableCellView)
    let icon = try #require(cell.imageView)
    let image = try #require(icon.image)
    let expected = try #require(NSImage(systemSymbolName: kind.systemImage, accessibilityDescription: nil))
    expectNoDifference(image.tiffRepresentation, expected.tiffRepresentation)
    #expect(!icon.isAccessibilityElement())
    cell.frame = CGRect(x: 0, y: 0, width: 300, height: 44)
    cell.layoutSubtreeIfNeeded()
    expectNoDifference(icon.frame.minX, 0)
    #expect(cell.textField?.stringValue.hasPrefix("Member") == true)
  }

  private let roomID = UUID(uuidString: "00000000-0000-4000-8000-000000000901")!
  private let workspaceID = UUID(uuidString: "00000000-0000-4000-8000-000000000902")!
  private let tileID = CanvasNodeID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000903")!)

  @Test func inspectorRoomMenuRefreshesDestinationsAndRejectsRemovedRoom() throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    var current = state()
    let destinationID = UUID(-20)
    current.outline = [
      RoomOutline(id: roomID, name: "Current", workspaces: []),
      RoomOutline(id: destinationID, name: "Destination", workspaces: [])
    ]
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    let submenu = try #require(inspector.morePicker.itemArray.first { $0.title == "Move to Room" }?.submenu)
    expectNoDifference(submenu.items.map(\.title), ["Destination"])
    let item = try #require(submenu.items.first)
    var requests: [UUID] = []
    inspector.onMoveToRoom = { id, destination in
      expectNoDifference(id, workspaceID)
      requests.append(destination)
    }
    _ = NSApp.sendAction(try #require(item.action), to: item.target, from: item)
    expectNoDifference(requests, [destinationID])
    inspector.apply(subject: current.inspectorSubject, statusText: "1 waiting", theme: .standard)
    #expect(inspector.morePicker.itemArray.first { $0.title == "Move to Room" }?.submenu === submenu)
    current.outline[1].name = "Renamed"
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    expectNoDifference(inspector.morePicker.itemArray.first { $0.title == "Move to Room" }?.submenu?.items.map(\.title), ["Renamed"])
    current.outline.removeLast()
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    _ = NSApp.sendAction(try #require(item.action), to: item.target, from: item)
    expectNoDifference(requests, [destinationID])
    expectNoDifference(inspector.morePicker.itemArray.first { $0.title == "Move to Room" }?.submenu?.items.map(\.title), ["No other rooms"])
  }

  @Test func inspectorRoomMoveRejectsInvalidContextWithoutMutation() {
    let destinationID = UUID(-20)
    var initial = state()
    initial.outline = [RoomOutline(id: destinationID, name: "Other", workspaces: [])]
    let store = Store(initialState: initial) { AppFeature() }
    let root = MosaicRootViewController(store: store)
    root.moveInspectedWorkspaceToRoom(roomID, destinationRoomID: destinationID)
    root.moveInspectedWorkspaceToRoom(workspaceID, destinationRoomID: roomID)
    root.moveInspectedWorkspaceToRoom(workspaceID, destinationRoomID: UUID(-21))
    expectNoDifference(store.state, initial)
    store.send(.closeWorkspaceTapped(workspaceID: workspaceID))
    let confirming = store.state
    root.moveInspectedWorkspaceToRoom(workspaceID, destinationRoomID: destinationID)
    expectNoDifference(store.state, confirming)
  }

  @Test func radialArrangementRejectsStaleAndModalContexts() {
    let initial = state()
    let store = Store(initialState: initial) { AppFeature() }
    let root = MosaicRootViewController(store: store)
    root.arrangeInspectedWorkspaceRadially(roomID)
    expectNoDifference(store.state, initial)
    store.send(.closeWorkspaceTapped(workspaceID: workspaceID))
    let confirming = store.state
    root.arrangeInspectedWorkspaceRadially(workspaceID)
    expectNoDifference(store.state, confirming)
  }

  @Test func inspectorDeleteOnlyRequestsConfirmationAndCancelPreservesEverything() {
    let initial = state()
    let store = Store(initialState: initial) { AppFeature() }
    let root = MosaicRootViewController(store: store)
    root.requestInspectedWorkspaceDeletion(roomID)
    expectNoDifference(store.state, initial)
    expectDifference(store.state) {
      root.requestInspectedWorkspaceDeletion(workspaceID)
    } changes: {
      $0.workspaceDelete = WorkspaceDeleteTarget(workspaceID: workspaceID, name: "Project", tileCount: 1)
      $0.canvas.suspendsTaskInputFocus = true
    }
    let confirming = store.state
    root.requestInspectedWorkspaceDeletion(workspaceID)
    expectNoDifference(store.state, confirming)
    store.send(.workspaceDeleteCancelled)
    expectNoDifference(store.state, initial)
  }

  @Test func inspectorDeleteMenuRejectsOldSubject() throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    inspector.apply(subject: state().inspectorSubject, statusText: "", theme: .standard)
    let item = try #require(inspector.morePicker.itemArray.first { $0.title == "Delete Workspace…" })
    var requests: [UUID] = []
    inspector.onDeleteWorkspace = { requests.append($0) }
    _ = NSApp.sendAction(try #require(item.action), to: item.target, from: item)
    expectNoDifference(requests, [workspaceID])
    inspector.apply(subject: .unsupportedSelection, statusText: "", theme: .standard)
    _ = NSApp.sendAction(try #require(item.action), to: item.target, from: item)
    expectNoDifference(requests, [workspaceID])
  }

  @Test(arguments: [false, true])
  func inspectorMoreMenuCapturesWorkspaceAndRejectsStaleActions(radial: Bool) throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    var current = state()
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    let item = try #require(inspector.morePicker.itemArray.first { $0.title == (radial ? "Arrange Radially" : "Move to Open Space") })
    var requests: [UUID] = []
    inspector.onMoveToOpenSpace = { requests.append($0) }
    inspector.onArrangeRadially = { requests.append($0) }
    _ = NSApp.sendAction(try #require(item.action), to: item.target, from: item)
    expectNoDifference(requests, [workspaceID])
    inspector.apply(subject: current.inspectorSubject, statusText: "1 waiting", theme: .standard)
    #expect(inspector.morePicker.itemArray.contains { $0 === item })
    current.canvas.workspaceDomains.append(CanvasWorkspace(id: roomID, name: "Other", anchor: .zero))
    current.expandedWorkspaceID = roomID
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    _ = NSApp.sendAction(try #require(item.action), to: item.target, from: item)
    expectNoDifference(requests, [workspaceID])
    inspector.apply(subject: .empty, statusText: "", theme: .standard)
    #expect(inspector.morePicker.isHidden)
  }

  @Test func inspectorAddMenuUsesRealChoicesAndRejectsStaleSubject() throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    let current = state()
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    let picker = inspector.addTilePicker
    expectNoDifference(picker.itemTitles, ["Add Tile", "Note", "Shell", "Files", "Git", "Agent"])
    let agents = try #require(picker.lastItem?.submenu)
    expectNoDifference(agents.items.map(\.title), AgentTool.tileChoices.map(\.title))
    let items = Array(picker.itemArray.dropFirst().dropLast()) + agents.items
    var requests: [WorkspaceMemberCreation.Choice] = []
    inspector.onAddTile = { id, choice in
      expectNoDifference(id, workspaceID)
      requests.append(choice)
    }
    for item in items {
      let action = try #require(item.action)
      _ = NSApp.sendAction(action, to: item.target, from: item)
    }
    expectNoDifference(requests, WorkspaceMemberCreation.choices)
    inspector.apply(subject: current.inspectorSubject, statusText: "1 waiting", theme: .standard)
    #expect(picker.itemArray[1] === items[0])
    var other = current
    other.canvas.workspaceDomains.append(CanvasWorkspace(id: roomID, name: "Other", anchor: .zero))
    other.expandedWorkspaceID = roomID
    inspector.apply(subject: other.inspectorSubject, statusText: "", theme: .standard)
    for item in items {
      _ = NSApp.sendAction(try #require(item.action), to: item.target, from: item)
    }
    expectNoDifference(requests, WorkspaceMemberCreation.choices)
    inspector.apply(subject: .empty, statusText: "", theme: .standard)
    #expect(!picker.isEnabled)
    for item in items {
      _ = NSApp.sendAction(try #require(item.action), to: item.target, from: item)
    }
    expectNoDifference(requests, WorkspaceMemberCreation.choices)
  }

  @Test func inspectorAddRootRejectsWrongWorkspaceOrInvalidChoice() {
    let initial = state()
    let store = Store(initialState: initial) { AppFeature() }
    let root = MosaicRootViewController(store: store)
    root.addInspectedTile(workspaceID: roomID, choice: .init(kind: .note, title: "Note"))
    root.addInspectedTile(workspaceID: workspaceID, choice: .init(kind: .web, title: "Web"))
    expectNoDifference(store.state, initial)
  }

  @Test func inspectorCanRehideOnlyTemporarilyShownMembers() throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    var current = state()
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    #expect(inspector.memberList.menu(forMember: tileID)?.items.contains { $0.title == "Hide on Canvas" } == false)
    current.revealedWorkspaceMemberIDs = [tileID]
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    let menu = try #require(inspector.memberList.menu(forMember: tileID))
    let hide = try #require(menu.items.first { $0.title == "Hide on Canvas" })
    let action = try #require(hide.action)
    var hidden: [CanvasNodeID] = []
    inspector.onMemberHide = { id, member in
      expectNoDifference(id, workspaceID)
      hidden.append(member)
    }
    let table = try #require(inspector.memberList.documentView as? NSTableView)
    let cell = try #require(table.view(atColumn: 0, row: 0, makeIfNecessary: true))
    #expect(cell.accessibilityCustomActions()?.contains { $0.name == "Hide on Canvas" } == true)
    #expect(cell.accessibilityLabel()?.contains("Shown temporarily") == true)
    _ = NSApp.sendAction(action, to: hide.target, from: hide)
    expectNoDifference(hidden, [tileID])
    current.revealedWorkspaceMemberIDs = []
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    _ = NSApp.sendAction(action, to: hide.target, from: hide)
    expectNoDifference(hidden, [tileID])
    current.revealedWorkspaceMemberIDs = [tileID]
    current.canvas.workspaceDomains[0].isFolded = false
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    #expect(inspector.memberList.menu(forMember: tileID)?.items.contains { $0.title == "Hide on Canvas" } == false)
    _ = NSApp.sendAction(action, to: hide.target, from: hide)
    expectNoDifference(hidden, [tileID])
  }

  @Test func unfoldingRefreshesMemberActionsEvenWhenMemberValuesAreUnchanged() throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    var current = state()
    current.revealedWorkspaceMemberIDs = [tileID]
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    let table = try #require(inspector.memberList.documentView as? NSTableView)
    table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
    let members = inspector.memberList.members
    current.canvas.workspaceDomains[0].isFolded = false
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    expectNoDifference(inspector.memberList.members, members)
    expectNoDifference(table.selectedRow, 0)
    let cell = try #require(table.view(atColumn: 0, row: 0, makeIfNecessary: true))
    #expect(cell.accessibilityLabel()?.contains("Shown temporarily") == false)
    #expect(cell.accessibilityCustomActions()?.contains { $0.name == "Hide on Canvas" } == false)
  }

  @Test func inspectorHideChangesOnlyRuntimeRevealAndRejectsRepeatOrStaleRequests() {
    var initial = state()
    initial.revealedWorkspaceMemberIDs = [tileID]
    let store = Store(initialState: initial) { AppFeature() }
    let root = MosaicRootViewController(store: store)
    root.hideInspectedMember(tileID, workspaceID: roomID)
    expectNoDifference(store.state, initial)
    expectDifference(store.state) {
      root.hideInspectedMember(tileID, workspaceID: workspaceID)
    } changes: {
      $0.revealedWorkspaceMemberIDs = []
    }
    let hidden = store.state
    root.hideInspectedMember(tileID, workspaceID: workspaceID)
    expectNoDifference(store.state, hidden)
  }

  @Test func inspectorHideRejectsUnfoldedAndModalSubjects() {
    var initial = state()
    initial.canvas.workspaceDomains[0].isFolded = false
    initial.revealedWorkspaceMemberIDs = [tileID]
    let unfolded = Store(initialState: initial) { AppFeature() }
    MosaicRootViewController(store: unfolded).hideInspectedMember(tileID, workspaceID: workspaceID)
    expectNoDifference(unfolded.state, initial)
    initial.canvas.workspaceDomains[0].isFolded = true
    let modal = Store(initialState: initial) { AppFeature() }
    let root = MosaicRootViewController(store: modal)
    root.editInspectedWorkspaceIdentity(workspaceID)
    let editing = modal.state
    root.hideInspectedMember(tileID, workspaceID: workspaceID)
    expectNoDifference(modal.state, editing)
  }

  @Test func inspectorMoveMenuUsesOnlyCurrentRoomDestinationsAndRejectsRemovedTargets() throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    var current = state()
    current.canvas.workspaceDomains.append(CanvasWorkspace(id: roomID, name: "Other"))
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    var requests: [UUID] = []
    inspector.onMemberMove = { source, member, destination in
      expectNoDifference(source, workspaceID)
      expectNoDifference(member, tileID)
      requests.append(destination)
    }
    let menu = try #require(inspector.memberList.menu(forMember: tileID))
    let submenu = try #require(menu.items.last?.submenu)
    expectNoDifference(submenu.items.map(\.title), ["Other"])
    let move = try #require(submenu.items.first)
    let table = try #require(inspector.memberList.documentView as? NSTableView)
    let cell = try #require(table.view(atColumn: 0, row: 0, makeIfNecessary: true))
    #expect(cell.accessibilityCustomActions()?.contains(where: { $0.name == "Move to Workspace" }) == true)
    let action = try #require(move.action)
    _ = NSApp.sendAction(action, to: move.target, from: move)
    expectNoDifference(requests, [roomID])
    current.canvas.workspaceDomains.removeLast()
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    _ = NSApp.sendAction(action, to: move.target, from: move)
    expectNoDifference(requests, [roomID])
    #expect(inspector.memberList.menu(forMember: tileID)?.items.last?.submenu == nil)
  }

  @Test func inspectorMoveRejectsStaleSourceNonMemberAndSameOrMissingDestination() {
    let initial = state()
    let store = Store(initialState: initial) { AppFeature() }
    let root = MosaicRootViewController(store: store)
    root.moveInspectedMember(tileID, workspaceID: workspaceID, destinationID: workspaceID)
    root.moveInspectedMember(tileID, workspaceID: workspaceID, destinationID: roomID)
    root.moveInspectedMember(tileID, workspaceID: roomID, destinationID: workspaceID)
    expectNoDifference(store.withState { $0 }, initial)
  }

  @Test func inspectorMemberMenuUsesCapturedWorkspaceAndDoesNotNavigateOnDisconnect() throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    var current = state()
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    var disconnected: [CanvasNodeID] = []
    var navigated: [CanvasNodeID] = []
    inspector.onMemberDisconnect = { id, nodeID in
      expectNoDifference(id, workspaceID)
      disconnected.append(nodeID)
    }
    inspector.onMemberNavigation = { _, nodeID in navigated.append(nodeID) }
    let menu = try #require(inspector.memberList.menu(forMember: tileID))
    expectNoDifference(menu.items.map(\.title), ["Show on Canvas", "Disconnect from Workspace"])
    let show = menu.items[0], disconnect = menu.items[1]
    _ = NSApp.sendAction(try #require(disconnect.action), to: disconnect.target, from: disconnect)
    expectNoDifference(disconnected, [tileID])
    expectNoDifference(navigated, [])
    _ = NSApp.sendAction(try #require(show.action), to: show.target, from: show)
    expectNoDifference(navigated, [tileID])
    current.canvas.workspaceDomains[0].id = roomID
    current.canvas.nodes[0].workspaceID = roomID
    current.expandedWorkspaceID = roomID
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    _ = NSApp.sendAction(try #require(disconnect.action), to: disconnect.target, from: disconnect)
    _ = NSApp.sendAction(try #require(show.action), to: show.target, from: show)
    expectNoDifference(disconnected, [tileID])
    expectNoDifference(navigated, [tileID])
    inspector.apply(subject: .empty, statusText: "", theme: .standard)
    #expect(inspector.memberList.menu(forMember: tileID) == nil)
  }

  @Test func inspectorDisconnectRejectsStaleWorkspaceAndNonMember() {
    let initial = state()
    let store = Store(initialState: initial) { AppFeature() }
    let root = MosaicRootViewController(store: store)
    root.disconnectInspectedMember(tileID, workspaceID: roomID)
    root.disconnectInspectedMember(CanvasNodeID(rawValue: roomID), workspaceID: workspaceID)
    expectNoDifference(store.withState { $0 }, initial)
  }

  @Test func inspectorGitReadsOnlyOnRequestAndClearsWhenDirectoryChanges() async throws {
    _ = NSApplication.shared
    let model = InspectorGitMetadata { path in
      expectNoDifference(path, "/tmp/project")
      return "main · 2 changed"
    }
    let inspector = InspectorViewController(gitMetadata: model)
    inspector.loadViewIfNeeded()
    var current = state()
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    let git = try #require(label("git", in: inspector.view))
    expectNoDifference(git.stringValue, "Not loaded")
    #expect(inspector.gitTask == nil)
    let action = try #require(inspector.gitRefreshButton.action)
    _ = NSApp.sendAction(action, to: inspector, from: inspector.gitRefreshButton)
    let task = try #require(inspector.gitTask)
    #expect(!inspector.gitRefreshButton.isEnabled)
    inspector.apply(subject: current.inspectorSubject, statusText: "1 waiting", theme: .standard)
    #expect(!inspector.gitRefreshButton.isEnabled)
    expectNoDifference(git.stringValue, "Loading…")
    await task.value
    expectNoDifference(git.stringValue, "main · 2 changed")
    expectNoDifference(inspector.gitRefreshButton.title, "Refresh Git Context")
    current.canvas.workspaceDomains[0].directoryPath = "/tmp/other"
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    expectNoDifference(git.stringValue, "Not loaded")
    #expect(inspector.gitTask == nil)
    inspector.apply(subject: .empty, statusText: "", theme: .standard)
    #expect(git.superview?.isHidden == true)
    #expect(!inspector.gitRefreshButton.isEnabled)
  }

  @Test func inspectorIdentityColorUsesExistingChoicesAndRejectsStaleTargets() throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    let initial = state()
    inspector.apply(subject: initial.inspectorSubject, statusText: "", theme: .standard)
    let picker = inspector.accentPicker
    expectNoDifference(inspector.accentButtons.count, WorkspaceAccent.allCases.count)
    expectNoDifference(inspector.accentButtons.compactMap { $0.identifier?.rawValue }, WorkspaceAccent.allCases.map(\.rawValue))
    expectNoDifference(inspector.accentButtons.first { $0.state == .on }?.identifier?.rawValue, WorkspaceAccent.blue.rawValue)
    #expect(inspector.accentButtons.allSatisfy { $0.image != nil })
    #expect(picker.hasHorizontalScroller)
    expectNoDifference(picker.constraints.first { $0.firstAttribute == .height }?.constant, 32)
    expectNoDifference(inspector.morePicker.imagePosition, .imageOnly)
    expectNoDifference(inspector.morePicker.bezelStyle, .circular)
    expectNoDifference(inspector.morePicker.constraints.first { $0.firstAttribute == .width }?.constant, 32)
    expectNoDifference(inspector.morePicker.constraints.first { $0.firstAttribute == .height }?.constant, 32)
    #expect(inspector.morePicker.itemArray.first?.image != nil)
    expectNoDifference((inspector.morePicker.cell as? NSPopUpButtonCell)?.arrowPosition, .noArrow)
    expectNoDifference(picker.accessibilityValue() as? String, "Blue")
    var requested: [WorkspaceAccent] = []
    inspector.onAccentChanged = { id, accent in
      expectNoDifference(id, workspaceID)
      requested.append(accent)
    }
    let action = try #require(inspector.accentButtons.first?.action)
    for accent in WorkspaceAccent.allCases {
      let item = try #require(inspector.accentButtons.first { $0.identifier?.rawValue == accent.rawValue })
      _ = NSApp.sendAction(action, to: inspector, from: item)
    }
    expectNoDifference(requested, WorkspaceAccent.allCases.filter { $0 != .blue })
    let original = try #require(inspector.accentButtons.last)
    inspector.apply(subject: initial.inspectorSubject, statusText: "1 waiting", theme: .standard)
    #expect(inspector.accentButtons.last === original)
    original.workspaceID = roomID
    _ = NSApp.sendAction(action, to: inspector, from: original)
    expectNoDifference(requested.count, 5)
    expectNoDifference(picker.accessibilityValue() as? String, "Blue")
    inspector.apply(subject: .empty, statusText: "", theme: .standard)
    #expect(inspector.accentButtons.isEmpty)
    #expect(picker.superview?.isHidden == true)
  }

  @Test func inspectorAccentRootRejectsStaleAndUnchangedRequests() {
    let initial = state()
    let store = Store(initialState: initial) { AppFeature() }
    let root = MosaicRootViewController(store: store)
    root.setInspectedWorkspaceAccent(roomID, accent: .pink)
    root.setInspectedWorkspaceAccent(workspaceID, accent: .blue)
    expectNoDifference(store.withState { $0 }, initial)
  }

  @Test func inspectorShortcutPickerPreservesMenuDuringAttentionAndRejectsOccupiedChoices() throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    var current = state()
    current.canvas.workspaceDomains[0].shortcutDigit = 0
    current.canvas.workspaceDomains.append(CanvasWorkspace(id: roomID, name: "Other", shortcut: 3))
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    let picker = inspector.shortcutPicker
    expectNoDifference(picker.numberOfItems, 11)
    let occupied = try #require(picker.itemArray.first { $0.tag == 3 })
    #expect(!occupied.isEnabled)
    #expect(occupied.title.contains("Other"))
    let currentItem = try #require(picker.itemArray.first { $0.tag == 0 && $0.representedObject != nil })
    expectNoDifference(currentItem.state, .on)
    inspector.apply(subject: current.inspectorSubject, statusText: "1 waiting", theme: .standard)
    #expect(picker.itemArray.contains { $0 === occupied })
    var requests: [Int?] = []
    inspector.onShortcutChanged = { id, digit in
      expectNoDifference(id, workspaceID)
      requests.append(digit)
    }
    let action = try #require(picker.action)
    picker.select(occupied)
    _ = NSApp.sendAction(action, to: inspector, from: picker)
    expectNoDifference(picker.titleOfSelectedItem, "⌘⇧0")
    picker.select(currentItem)
    _ = NSApp.sendAction(action, to: inspector, from: picker)
    expectNoDifference(requests, [])
    picker.select(try #require(picker.itemArray.first(where: { $0.tag == 9 })))
    _ = NSApp.sendAction(action, to: inspector, from: picker)
    picker.select(try #require(picker.itemArray.first(where: { $0.tag == -1 })))
    _ = NSApp.sendAction(action, to: inspector, from: picker)
    expectNoDifference(requests, [9, nil])
    inspector.apply(subject: .empty, statusText: "", theme: .standard)
    #expect(!picker.isEnabled)
    expectNoDifference(picker.numberOfItems, 0)
  }

  @Test func inspectorShortcutRootRejectsInvalidOccupiedAndStaleChanges() {
    var initial = state()
    initial.canvas.workspaceDomains.append(CanvasWorkspace(id: roomID, name: "Other", shortcut: 3))
    let store = Store(initialState: initial) { AppFeature() }
    let root = MosaicRootViewController(store: store)
    root.setInspectedWorkspaceShortcut(roomID, digit: 2)
    root.setInspectedWorkspaceShortcut(workspaceID, digit: 10)
    root.setInspectedWorkspaceShortcut(workspaceID, digit: 3)
    root.setInspectedWorkspaceShortcut(workspaceID, digit: nil)
    expectNoDifference(store.withState { $0 }, initial)
  }

  @Test func inspectorIdentityEditUsesCurrentSubjectAndClearsForTiles() throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    var requested: [UUID] = []
    inspector.onEditIdentity = { requested.append($0) }
    let action = try #require(inspector.editIdentityButton.action)
    var current = state()
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    #expect(inspector.editIdentityButton.isEnabled)
    #expect(NSApp.sendAction(action, to: inspector, from: inspector.editIdentityButton))
    let second = UUID(uuidString: "00000000-0000-4000-8000-000000000907")!
    current.canvas.workspaceDomains[0].id = second
    current.expandedWorkspaceID = second
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    #expect(NSApp.sendAction(action, to: inspector, from: inspector.editIdentityButton))
    for subject in [InspectorSubject.empty, .unsupportedSelection] {
      inspector.apply(subject: subject, statusText: "", theme: .standard)
      #expect(inspector.editIdentityButton.isHidden && !inspector.editIdentityButton.isEnabled)
      _ = NSApp.sendAction(action, to: inspector, from: inspector.editIdentityButton)
    }
    expectNoDifference(requested, [workspaceID, second])
  }

  @Test func inspectorIdentityEditReusesRenameAndRejectsStaleOrModalRequests() {
    let initial = state()
    let store = Store(initialState: initial) { AppFeature() }
    let root = MosaicRootViewController(store: store)
    root.editInspectedWorkspaceIdentity(roomID)
    expectNoDifference(store.withState { $0 }, initial)
    root.editInspectedWorkspaceIdentity(workspaceID)
    let opened = store.withState { $0 }
    expectNoDifference(opened.workspaceRename?.workspaceID, workspaceID)
    expectNoDifference(opened.workspaceRename?.name, initial.canvas.workspaceDomains[0].name)
    // The rename sheet is modal, which only suspends Task input focus.
    var expectedCanvas = initial.canvas
    expectedCanvas.suspendsTaskInputFocus = true
    expectNoDifference(opened.canvas, expectedCanvas)
    root.editInspectedWorkspaceIdentity(workspaceID)
    expectNoDifference(store.withState { $0 }, opened)
    store.send(.workspaceRenameCancelled)
    expectNoDifference(store.withState { $0 }, initial)
    var locked = initial
    locked.isAppLocked = true
    let lockedStore = Store(initialState: locked) { AppFeature() }
    MosaicRootViewController(store: lockedStore).editInspectedWorkspaceIdentity(workspaceID)
    expectNoDifference(lockedStore.withState { $0 }, locked)
  }

  @Test func inspectorNavigationAndFoldDoNotInterruptIdentitySheet() {
    let store = Store(initialState: state()) { AppFeature() }
    let root = MosaicRootViewController(store: store)
    root.editInspectedWorkspaceIdentity(workspaceID)
    let editing = store.withState { $0 }
    #expect(editing.workspaceRename != nil)
    root.fitInspectedWorkspace(workspaceID)
    expectNoDifference(store.withState { $0 }, editing)
    root.setInspectedWorkspaceFolded(workspaceID, isFolded: !editing.canvas.workspaceDomains[0].isFolded)
    expectNoDifference(store.withState { $0 }, editing)
    root.navigateToInspectedMember(tileID, workspaceID: workspaceID)
    expectNoDifference(store.withState { $0 }, editing)
  }

  @Test func inspectorShortcutTracksSubjectAndUsesWorkspaceChord() throws {
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    let shortcut = inspector.shortcutPicker
    var current = state()
    for digit in [0, 9] {
      current.canvas.workspaceDomains[0].shortcutDigit = digit
      inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
      expectNoDifference(shortcut.titleOfSelectedItem, "⌘⇧\(digit)")
      #expect(shortcut.superview?.isHidden == false)
      #expect(!shortcut.pullsDown)
    }
    current.canvas.workspaceDomains[0].shortcutDigit = nil
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    expectNoDifference(shortcut.titleOfSelectedItem, "None")
    for subject in [InspectorSubject.empty, .unsupportedSelection] {
      inspector.apply(subject: subject, statusText: "", theme: .standard)
      expectNoDifference(shortcut.numberOfItems, 0)
      #expect(shortcut.superview?.isHidden == true)
    }
  }

  @Test func inspectorMemberAttentionReadsRuntimeWithoutAcknowledgingWaiting() {
    let attention = TileAttentionStore()
    attention.now = { Date(timeIntervalSince1970: 1_700_000_000) }
    attention.bell(for: tileID)
    let before = attention.record(for: tileID)
    let statuses = InspectorViewController.memberAttention(for: state().inspectorSubject, status: attention.status)
    expectNoDifference(statuses, [tileID: .waiting])
    expectNoDifference(attention.record(for: tileID), before)
    var note = state()
    note.canvas.nodes[id: tileID]?.kind = .note
    var reads = 0
    let ignored = InspectorViewController.memberAttention(for: note.inspectorSubject) { _ in
      reads += 1
      return .waiting
    }
    #expect(ignored.isEmpty)
    expectNoDifference(reads, 0)
  }

  @Test(arguments: [TileAttentionStatus.quiet, .running, .waiting, .succeeded, .failed])
  func inspectorMemberStatusRefreshPreservesSelectionAndDoesNotNavigate(status: TileAttentionStatus) throws {
    _ = NSApplication.shared
    let list = InspectorMemberListView(frame: .init(x: 0, y: 0, width: 240, height: 88))
    let noteID = CanvasNodeID(rawValue: roomID)
    let members: [InspectorSubject.Member] = [
      .init(id: tileID, title: "Shell", kind: .terminal, isHidden: true),
      .init(id: noteID, title: "Notes", kind: .note, isHidden: false),
    ]
    list.apply(members: members, theme: .standard, statuses: [tileID: .quiet])
    let table = try #require(list.documentView as? NSTableView)
    table.selectRowIndexes(IndexSet(integer: 1), byExtendingSelection: false)
    var navigations = 0
    list.onNavigate = { _ in navigations += 1 }
    list.apply(members: members, theme: .standard, statuses: [tileID: status, noteID: .waiting])
    expectNoDifference(table.selectedRow, 1)
    expectNoDifference(navigations, 0)
    let shell = try #require(list.tableView(table, viewFor: nil, row: 0) as? NSTableCellView)
    #expect(shell.textField?.stringValue.contains(status.rawValue.capitalized) == true)
    #expect(shell.textField?.stringValue.contains("Folded") == true)
    let note = try #require(list.tableView(table, viewFor: nil, row: 1) as? NSTableCellView)
    #expect(note.textField?.stringValue.contains("Waiting") == false)
    list.apply(members: members, theme: .standard)
    let cleared = try #require(list.tableView(table, viewFor: nil, row: 0) as? NSTableCellView)
    expectNoDifference(cleared.textField?.stringValue, "Shell\nTerminal · Folded")
  }

  @Test func inspectorMembersReflectMembershipFoldAndReveal() {
    var current = state()
    guard case let .workspace(folded) = current.inspectorSubject else { Issue.record("Missing workspace"); return }
    expectNoDifference(folded.members, [.init(id: tileID, title: "Shell", kind: .terminal, isHidden: true)])
    current.revealedWorkspaceMemberIDs = [tileID]
    guard case let .workspace(revealed) = current.inspectorSubject else { Issue.record("Missing workspace"); return }
    #expect(!revealed.members[0].isHidden)
    current.canvas.nodes[id: tileID]?.workspaceID = nil
    guard case let .workspace(empty) = current.inspectorSubject else { Issue.record("Missing workspace"); return }
    #expect(empty.members.isEmpty)
  }

  @Test(arguments: [1, 1000])
  func inspectorMemberListIsBoundedAndNavigationUsesCurrentMembers(count: Int) throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    let members = (0..<count).map { index in
      InspectorSubject.Member(id: .init(rawValue: UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", index + 10000))!),
        title: "Member \(index)", kind: .note, isHidden: true)
    }
    let subject = InspectorSubject.workspace(.init(value: state().canvas.workspaceDomains[0],
      memberCount: count, processMemberIDs: [], members: members))
    inspector.apply(subject: subject, statusText: "", theme: .standard)
    expectNoDifference(inspector.memberList.members, members)
    let height = try #require(inspector.memberList.constraints.first { $0.firstAttribute == .height })
    expectNoDifference(height.constant, CGFloat(min(6, count)) * 44)
    var destinations: [CanvasNodeID] = []
    inspector.onMemberNavigation = { id, memberID in
      expectNoDifference(id, self.workspaceID)
      destinations.append(memberID)
    }
    inspector.memberList.navigate(to: members.last!.id)
    expectNoDifference(destinations, [members.last!.id])
    inspector.apply(subject: .empty, statusText: "", theme: .standard)
    inspector.memberList.navigate(to: members.last!.id)
    expectNoDifference(destinations, [members.last!.id])
    #expect(inspector.memberList.members.isEmpty && inspector.memberList.isHidden)
  }

  @Test func inspectorMemberNavigationRejectsWrongWorkspaceAndNonMember() {
    _ = NSApplication.shared
    let initial = state()
    let store = Store(initialState: initial) { AppFeature() }
    let root = MosaicRootViewController(store: store)
    root.navigateToInspectedMember(tileID, workspaceID: roomID)
    root.navigateToInspectedMember(.init(rawValue: roomID), workspaceID: workspaceID)
    expectNoDifference(store.withState { $0 }, initial)
  }

  @Test func inspectorFoldReflectsPersistentStateAndSendsExplicitIntent() throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    var requestedIDs: [UUID] = []
    var requestedStates: [Bool] = []
    inspector.onWorkspaceFoldChanged = { id, folded in
      requestedIDs.append(id)
      requestedStates.append(folded)
    }
    let action = try #require(inspector.foldButton.action)
    #expect(inspector.foldButton.isHidden)
    var current = state()
    inspector.apply(subject: current.inspectorSubject, statusText: "1 waiting", theme: .standard)
    expectNoDifference(inspector.foldButton.title, "Unfold")
    expectNoDifference(inspector.foldButton.accessibilityLabel(), "Unfold Workspace")
    #expect(inspector.foldButton.isEnabled)
    _ = NSApp.sendAction(action, to: inspector.foldButton.target, from: inspector.foldButton)
    expectNoDifference(requestedStates, [false])
    current.canvas.workspaceDomains[0].isFolded = false
    inspector.apply(subject: current.inspectorSubject, statusText: "1 waiting", theme: .standard)
    expectNoDifference(inspector.foldButton.title, "Fold")
    expectNoDifference(inspector.foldButton.accessibilityLabel(), "Fold Workspace")
    _ = NSApp.sendAction(action, to: inspector.foldButton.target, from: inspector.foldButton)
    expectNoDifference(requestedIDs, [workspaceID, workspaceID])
    expectNoDifference(requestedStates, [false, true])
    current.canvas.nodes = []
    inspector.apply(subject: current.inspectorSubject, statusText: "", theme: .standard)
    #expect(!inspector.foldButton.isEnabled)
    _ = NSApp.sendAction(action, to: inspector.foldButton.target, from: inspector.foldButton)
    for subject in [InspectorSubject.empty, .unsupportedSelection] {
      inspector.apply(subject: subject, statusText: "", theme: .standard)
      #expect(inspector.foldButton.isHidden && !inspector.foldButton.isEnabled)
      _ = NSApp.sendAction(action, to: inspector.foldButton.target, from: inspector.foldButton)
    }
    expectNoDifference(requestedStates, [false, true])
  }

  @Test func inspectorFoldRejectsStaleAndAlreadySatisfiedRequests() {
    _ = NSApplication.shared
    let initial = state()
    let store = Store(initialState: initial) { AppFeature() }
    let root = MosaicRootViewController(store: store)
    root.setInspectedWorkspaceFolded(workspaceID, isFolded: true)
    root.setInspectedWorkspaceFolded(roomID, isFolded: false)
    expectNoDifference(store.withState { $0 }, initial)
    var unsupported = initial
    unsupported.canvas.selection = [CanvasNodeID(rawValue: roomID)]
    let unsupportedStore = Store(initialState: unsupported) { AppFeature() }
    let unsupportedRoot = MosaicRootViewController(store: unsupportedStore)
    unsupportedRoot.setInspectedWorkspaceFolded(workspaceID, isFolded: false)
    expectNoDifference(unsupportedStore.withState { $0 }, unsupported)
  }

  @Test(arguments: [270.0, 320.0])
  func inspectorDetailsUseLeadingSectionsAndFullWidthValues(width: Double) throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    let window = NSWindow(contentRect: .init(x: 0, y: 0, width: width, height: 700),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentViewController = inspector
    window.setContentSize(.init(width: width, height: 700))
    defer { window.close() }
    var initial = state()
    initial.canvas.workspaceDomains[0].name = "A long workspace name that needs room to wrap without a redundant Name caption"
    initial.canvas.workspaceDomains[0].summary = "Project context and purpose."
    initial.canvas.workspaceDomains[0].directoryPath = "/Users/example/" + String(repeating: "LongPathComponent", count: 8)
    inspector.apply(subject: initial.inspectorSubject, statusText: "1 waiting", theme: .standard)
    window.layoutIfNeeded()
    inspector.view.layoutSubtreeIfNeeded()
    let name = try #require(label("name", in: inspector.view))
    #expect(name.font!.pointSize > (try #require(label("directory", in: inspector.view))).font!.pointSize)
    #expect(name.frame.height > name.font!.pointSize * 2)
    #expect(label("name-caption", in: inspector.view) == nil)
    #expect(label("summary-caption", in: inspector.view) == nil)
    for field in ["directory", "members", "attention"] {
      let value = try #require(label(field, in: inspector.view))
      let caption = try #require(label("\(field)-caption", in: inspector.view))
      let section = try #require(value.superview as? NSStackView)
      expectNoDifference(section.orientation, .vertical)
      expectNoDifference(section.alignment, .leading)
      expectNoDifference(caption.alignment, .natural)
      // Auto Layout constrains the alignment rect; NSTextField's drawing
      // frame includes native text overhang and is intentionally wider.
      #expect(abs(value.alignmentRect(forFrame: value.frame).width - section.frame.width) < 0.5)
      let valueRect = value.convert(value.bounds, to: inspector.view)
      let captionRect = caption.convert(caption.bounds, to: inspector.view)
      #expect(abs(valueRect.minX - captionRect.minX) < 0.5)
      #expect(captionRect.minY >= valueRect.maxY)
    }
    let directory = try #require(label("directory", in: inspector.view))
    #expect(directory.frame.height > directory.font!.pointSize * 2)
    #expect(inspector.fitButton.superview?.isHidden == false)
    let actions = try #require(inspector.fitButton.superview as? NSStackView)
    #expect(actions.superview === inspector.view)
    expectNoDifference(actions.orientation, .horizontal)
    let scroll = try #require(inspector.view.subviews.compactMap { $0 as? NSScrollView }.first)
    let actionFrame = actions.convert(actions.bounds, to: inspector.view)
    #expect(actionFrame.maxY < scroll.frame.minY)
    for button in [inspector.fitButton, inspector.foldButton, inspector.editIdentityButton] {
      let frame = button.convert(button.bounds, to: inspector.view)
      #expect(frame.minX >= 0 && frame.maxX <= width)
      #expect(frame.minY >= 0 && frame.height > 0)
    }
    for picker in [inspector.shortcutPicker as NSView, inspector.accentPicker as NSView] {
      let row = try #require(picker.superview as? NSStackView)
      expectNoDifference(row.arrangedSubviews.count, 2)
      let frame = picker.convert(picker.bounds, to: inspector.view)
      #expect(frame.minX >= 0 && frame.maxX <= width)
    }
    scroll.contentView.scroll(to: .init(x: 0, y: 150))
    inspector.view.layoutSubtreeIfNeeded()
    expectNoDifference(actions.convert(actions.bounds, to: inspector.view), actionFrame)
    initial.canvas.workspaceDomains[0].directoryPath = nil
    initial.canvas.workspaceDomains[0].summary = ""
    inspector.apply(subject: initial.inspectorSubject, statusText: "", theme: .standard)
    #expect(directory.superview?.isHidden == true)
    #expect(label("summary", in: inspector.view)?.isHidden == true)
    #expect(label("attention", in: inspector.view)?.superview?.isHidden == true)
    inspector.apply(subject: .empty, statusText: "", theme: .standard)
    #expect(inspector.fitButton.superview?.isHidden == true)
  }

  @Test func inspectorFitUsesCurrentSubjectAndRejectsEmptySelection() throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    var requested: [UUID] = []
    inspector.onFitWorkspace = { requested.append($0) }
    let action = try #require(inspector.fitButton.action)
    #expect(inspector.fitButton.isHidden)
    inspector.apply(subject: state().inspectorSubject, statusText: "", theme: .standard)
    #expect(!inspector.fitButton.isHidden && inspector.fitButton.isEnabled)
    #expect(NSApp.sendAction(action, to: inspector.fitButton.target, from: inspector.fitButton))
    expectNoDifference(requested, [workspaceID])
    var changed = state()
    let nextID = UUID(uuidString: "00000000-0000-4000-8000-000000000905")!
    changed.canvas.workspaceDomains[0].id = nextID
    changed.expandedWorkspaceID = nextID
    inspector.apply(subject: changed.inspectorSubject, statusText: "", theme: .standard)
    #expect(NSApp.sendAction(action, to: inspector.fitButton.target, from: inspector.fitButton))
    expectNoDifference(requested, [workspaceID, nextID])
    for subject in [InspectorSubject.empty, .unsupportedSelection] {
      inspector.apply(subject: subject, statusText: "", theme: .standard)
      #expect(inspector.fitButton.isHidden && !inspector.fitButton.isEnabled)
      _ = NSApp.sendAction(action, to: inspector.fitButton.target, from: inspector.fitButton)
    }
    expectNoDifference(requested, [workspaceID, nextID])
  }

  @Test func inspectorFitRejectsStaleTargetBeforeSendingNavigation() {
    _ = NSApplication.shared
    let initial = state()
    let store = Store(initialState: initial) { AppFeature() }
    let root = MosaicRootViewController(store: store)
    root.fitInspectedWorkspace(UUID(uuidString: "00000000-0000-4000-8000-000000000906")!)
    expectNoDifference(store.withState { $0 }, initial)
    var unsupported = state()
    unsupported.canvas.selection = [CanvasNodeID(rawValue: roomID)]
    let unsupportedStore = Store(initialState: unsupported) { AppFeature() }
    let unsupportedRoot = MosaicRootViewController(store: unsupportedStore)
    unsupportedRoot.fitInspectedWorkspace(workspaceID)
    expectNoDifference(unsupportedStore.withState { $0 }, unsupported)
  }

  // MARK: - Tile subjects (Inspector for regular tiles)

  private let freeTileID = CanvasNodeID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000910")!)
  private let secondTileID = CanvasNodeID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000911")!)

  private func tileState(
    node: CanvasNode, expanded: UUID? = nil,
    selection: Set<CanvasNodeID> = [], focused: CanvasNodeID? = nil
  ) -> AppFeature.State {
    var current = state()
    current.expandedWorkspaceID = expanded
    current.canvas.nodes = [node]
    current.canvas.selection = selection
    current.canvas.focusedNodeID = focused
    return current
  }

  @Test func singleFreeNoteTileYieldsTileSubject() {
    let node = CanvasNode(id: freeTileID, kind: .note, title: "Field notes",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100),
      content: "A body that must not enter the subject.")
    let current = tileState(node: node, selection: [freeTileID], focused: freeTileID)
    guard case let .tile(tile) = current.inspectorSubject else {
      Issue.record("Expected .tile, got \(current.inspectorSubject)"); return
    }
    expectNoDifference(tile.id, freeTileID)
    expectNoDifference(tile.kind, .note)
    expectNoDifference(tile.title, "Field notes")
    #expect(tile.primaryPath == nil)
    #expect(tile.gitRootPath == nil)
    expectNoDifference(tile.processNodeIDs, [])
    expectNoDifference(tile.properties, [
      .init(caption: "Room", value: "Untitled Room"),
      .init(caption: "Size", value: "200 × 100"),
    ])
  }

  @Test func singleFilesTileYieldsTileSubject() {
    let content = FilesTileConfiguration(rootPath: "/tmp/files", selectedPath: "docs/Readme.md").contentValue
    let node = CanvasNode(id: freeTileID, kind: .files, title: "Files",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: content)
    let current = tileState(node: node, selection: [freeTileID], focused: freeTileID)
    guard case let .tile(tile) = current.inspectorSubject else {
      Issue.record("Expected .tile, got \(current.inspectorSubject)"); return
    }
    expectNoDifference(tile.primaryPath, "/tmp/files")
    #expect(tile.gitRootPath == nil)
    expectNoDifference(tile.properties, [
      .init(caption: "Room", value: "Untitled Room"),
      .init(caption: "Selected path", value: "docs/Readme.md"),
      .init(caption: "Size", value: "200 × 100"),
    ])
  }

  @Test func singleGitTileYieldsTileSubject() {
    let content = GitTileConfiguration(rootPath: "/tmp/repo", baseRef: "main").contentValue
    let node = CanvasNode(id: freeTileID, kind: .git, title: "Repo",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: content)
    let current = tileState(node: node, selection: [freeTileID], focused: freeTileID)
    guard case let .tile(tile) = current.inspectorSubject else {
      Issue.record("Expected .tile, got \(current.inspectorSubject)"); return
    }
    expectNoDifference(tile.primaryPath, "/tmp/repo")
    expectNoDifference(tile.gitRootPath, "/tmp/repo")
    expectNoDifference(tile.properties, [
      .init(caption: "Room", value: "Untitled Room"),
      .init(caption: "Base branch", value: "main"),
      .init(caption: "Size", value: "200 × 100"),
    ])
  }

  @Test func singleAgentTileYieldsTileSubject() {
    let content = AgentTileConfiguration(tool: .claude, workingDirectory: "/tmp/agent").contentValue
    let node = CanvasNode(id: freeTileID, kind: .agent, title: "Helper",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: content, shortcutDigit: 3)
    let current = tileState(node: node, selection: [freeTileID], focused: freeTileID)
    guard case let .tile(tile) = current.inspectorSubject else {
      Issue.record("Expected .tile, got \(current.inspectorSubject)"); return
    }
    expectNoDifference(tile.title, "Helper")
    expectNoDifference(tile.primaryPath, "/tmp/agent")
    expectNoDifference(tile.gitRootPath, "/tmp/agent")
    expectNoDifference(tile.properties, [
      .init(caption: "Room", value: "Untitled Room"),
      .init(caption: "Tool", value: "Claude"),
      .init(caption: "Size", value: "200 × 100"),
      .init(caption: "Shortcut", value: "⌘3"),
    ])
  }

  @Test func memberClickWhileHubExpandedStillYieldsHub() {
    var current = state()
    current.canvas.selection = [tileID]
    current.canvas.focusedNodeID = tileID
    guard case let .workspace(workspace) = current.inspectorSubject else {
      Issue.record("Expected .workspace, got \(current.inspectorSubject)"); return
    }
    expectNoDifference(workspace.memberCount, 1)
    expectNoDifference(workspace.processMemberIDs, [tileID])
  }

  @Test func expandedHubWithNoSelectionStillYieldsHub() {
    guard case let .workspace(workspace) = state().inspectorSubject else {
      Issue.record("Expected .workspace, got \(state().inspectorSubject)"); return
    }
    expectNoDifference(workspace.memberCount, 1)
  }

  @Test func marqueeSingleNonMemberUnderExpandedHubStaysUnsupported() {
    var current = state()
    let free = CanvasNode(id: freeTileID, kind: .note, title: "Free",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100))
    current.canvas.nodes.append(free)
    // Selection-only change: no focus update, so the hub does not collapse.
    current.canvas.selection = [freeTileID]
    current.canvas.focusedNodeID = nil
    expectNoDifference(current.inspectorSubject, .unsupportedSelection)
  }

  @Test func tileFocusCollapsesHubThenYieldsTile() {
    var initial = state()
    let free = CanvasNode(id: freeTileID, kind: .note, title: "Free",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100))
    initial.canvas.nodes.append(free)
    let store = Store(initialState: initial) { AppFeature() }
    store.send(.canvas(.focusNode(freeTileID)))
    #expect(store.state.expandedWorkspaceID == nil)
    guard case let .tile(tile) = store.state.inspectorSubject else {
      Issue.record("Expected .tile, got \(store.state.inspectorSubject)"); return
    }
    expectNoDifference(tile.id, freeTileID)
  }

  @Test func memberOfUnexpandedHubYieldsTileWithWorkspaceName() {
    var current = state()
    current.expandedWorkspaceID = nil
    current.canvas.selection = [tileID]
    current.canvas.focusedNodeID = tileID
    guard case let .tile(tile) = current.inspectorSubject else {
      Issue.record("Expected .tile, got \(current.inspectorSubject)"); return
    }
    expectNoDifference(tile.id, tileID)
    expectNoDifference(tile.title, "Shell")
    expectNoDifference(tile.kind, .terminal)
    expectNoDifference(tile.processNodeIDs, [tileID])
    #expect(tile.primaryPath == nil)
    #expect(tile.gitRootPath == nil)
    expectNoDifference(tile.properties, [
      .init(caption: "Workspace", value: "Project"),
      .init(caption: "Size", value: "300 × 200"),
    ])
  }

  @Test func multiSelectYieldsUnsupported() {
    let first = CanvasNode(id: freeTileID, kind: .note, title: "First",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100))
    let second = CanvasNode(id: secondTileID, kind: .note, title: "Second",
      frame: CanvasRect(x: 300, y: 0, width: 200, height: 100))
    var current = state()
    current.expandedWorkspaceID = nil
    current.canvas.nodes = [first, second]
    current.canvas.selection = [freeTileID, secondTileID]
    current.canvas.focusedNodeID = freeTileID
    expectNoDifference(current.inspectorSubject, .unsupportedSelection)
  }

  @Test func focusSelectionMismatchYieldsUnsupported() {
    let first = CanvasNode(id: freeTileID, kind: .note, title: "First",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100))
    let second = CanvasNode(id: secondTileID, kind: .note, title: "Second",
      frame: CanvasRect(x: 300, y: 0, width: 200, height: 100))
    var current = state()
    current.expandedWorkspaceID = nil
    current.canvas.nodes = [first, second]
    current.canvas.selection = [freeTileID]
    current.canvas.focusedNodeID = secondTileID
    expectNoDifference(current.inspectorSubject, .unsupportedSelection)
  }

  @Test func emptySelectionWithNoExpansionYieldsEmpty() {
    var current = state()
    current.expandedWorkspaceID = nil
    current.canvas.nodes = []
    current.canvas.selection = []
    current.canvas.focusedNodeID = nil
    expectNoDifference(current.inspectorSubject, .empty)
  }

  @Test func unparseableTileContentYieldsTileWithoutPathsOrRows() {
    let cases: [(CanvasNodeKind, String)] = [
      (.files, "{{{not json"),
      (.git, "garbage {{{"),
      (.agent, "not-a-tool {{{"),
    ]
    for (kind, content) in cases {
      let node = CanvasNode(id: freeTileID, kind: kind, title: "Broken",
        frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: content)
      let current = tileState(node: node, selection: [freeTileID], focused: freeTileID)
      guard case let .tile(tile) = current.inspectorSubject else {
        Issue.record("Expected .tile for \(kind), got \(current.inspectorSubject)"); return
      }
      #expect(tile.primaryPath == nil)
      #expect(tile.gitRootPath == nil)
      expectNoDifference(tile.properties, [
        .init(caption: "Room", value: "Untitled Room"),
        .init(caption: "Size", value: "200 × 100"),
      ])
    }
  }

  @Test func tileSubjectRendersNameDirectoryAndPoolWithoutPickersOrActions() throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    let content = AgentTileConfiguration(tool: .claude, workingDirectory: "/tmp/agent").contentValue
    let node = CanvasNode(id: freeTileID, kind: .agent, title: "Helper",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: content, shortcutDigit: 3)
    inspector.apply(subject: .tile(.init(node: node, workspaceName: nil, roomName: "Untitled Room")), statusText: "1 running", theme: .standard)
    let name = try #require(label("name", in: inspector.view))
    expectNoDifference(name.stringValue, "Helper")
    let directory = try #require(label("directory", in: inspector.view))
    expectNoDifference(directory.stringValue, "/tmp/agent")
    let caption0 = try #require(label("tile-property-0-caption", in: inspector.view))
    expectNoDifference(caption0.stringValue, "Room")
    let value0 = try #require(label("tile-property-0", in: inspector.view))
    expectNoDifference(value0.stringValue, "Untitled Room")
    let caption1 = try #require(label("tile-property-1-caption", in: inspector.view))
    expectNoDifference(caption1.stringValue, "Tool")
    let value1 = try #require(label("tile-property-1", in: inspector.view))
    expectNoDifference(value1.stringValue, "Claude")
    let caption2 = try #require(label("tile-property-2-caption", in: inspector.view))
    expectNoDifference(caption2.stringValue, "Size")
    let value2 = try #require(label("tile-property-2", in: inspector.view))
    expectNoDifference(value2.stringValue, "200 × 100")
    let caption3 = try #require(label("tile-property-3-caption", in: inspector.view))
    expectNoDifference(caption3.stringValue, "Shortcut")
    let value3 = try #require(label("tile-property-3", in: inspector.view))
    expectNoDifference(value3.stringValue, "⌘3")
    #expect(label("tile-property-4", in: inspector.view)?.superview?.isHidden == true)
    #expect(label("summary", in: inspector.view)?.isHidden == true)
    #expect(label("members", in: inspector.view)?.isHidden == true)
    let attention = try #require(label("attention", in: inspector.view))
    expectNoDifference(attention.stringValue, "1 running")
    #expect(inspector.fitButton.isHidden && inspector.foldButton.isHidden && inspector.editIdentityButton.isHidden)
    #expect(inspector.shortcutPicker.superview?.isHidden == true)
    #expect(inspector.accentPicker.superview?.isHidden == true)
    expectNoDifference(inspector.memberList.members, [])
    #expect(inspector.memberList.isHidden)
  }

  @Test func tileSubjectWithoutPathHidesDirectoryAndActivityAndKeepsCopies() throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    let node = CanvasNode(id: freeTileID, kind: .note, title: "Field notes",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: "A body.")
    inspector.apply(subject: .tile(.init(node: node, workspaceName: nil, roomName: "Untitled Room")), statusText: "", theme: .standard)
    #expect(label("directory", in: inspector.view)?.superview?.isHidden == true)
    #expect(label("attention", in: inspector.view)?.isHidden == true)
    let message = try #require(label("message", in: inspector.view))
    inspector.apply(subject: .empty, statusText: "", theme: .standard)
    expectNoDifference(message.stringValue, "Select a workspace to inspect its details.")
    inspector.apply(subject: .unsupportedSelection, statusText: "", theme: .standard)
    expectNoDifference(message.stringValue, "Select a single tile or workspace to inspect its details.")
  }

  @Test func tileAttentionAggregatesSingleProcessAsCountedStatus() {
    let terminal = InspectorSubject.tile(.init(node: CanvasNode(id: freeTileID, kind: .terminal,
      title: "Shell", frame: CanvasRect(x: 0, y: 0, width: 200, height: 100)), workspaceName: nil, roomName: "Untitled Room"))
    expectNoDifference(InspectorViewController.memberAttention(for: terminal) { _ in .waiting },
      [freeTileID: .waiting])
    expectNoDifference(InspectorViewController.attentionText(for: terminal) { _ in .waiting }, "1 waiting")
    expectNoDifference(terminal.processNodeIDs, [freeTileID])
    let note = InspectorSubject.tile(.init(node: CanvasNode(id: freeTileID, kind: .note,
      title: "Note", frame: CanvasRect(x: 0, y: 0, width: 200, height: 100)), workspaceName: nil, roomName: "Untitled Room"))
    var reads = 0
    let ignored = InspectorViewController.memberAttention(for: note) { _ in
      reads += 1
      return .waiting
    }
    #expect(ignored.isEmpty)
    expectNoDifference(reads, 0)
    expectNoDifference(InspectorViewController.attentionText(for: note) { _ in .waiting }, "")
    expectNoDifference(note.processNodeIDs, [])
    expectNoDifference(InspectorSubject.empty.processNodeIDs, [])
  }

  @Test func tileGitContextLoadsFromGitRootAndClearsWithoutOne() async throws {
    _ = NSApplication.shared
    let model = InspectorGitMetadata { path in
      expectNoDifference(path, "/tmp/repo")
      return "main · 2 changed"
    }
    let inspector = InspectorViewController(gitMetadata: model)
    inspector.loadViewIfNeeded()
    let gitContent = GitTileConfiguration(rootPath: "/tmp/repo", baseRef: "main").contentValue
    let gitNode = CanvasNode(id: freeTileID, kind: .git, title: "Repo",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: gitContent)
    inspector.apply(subject: .tile(.init(node: gitNode, workspaceName: nil, roomName: "Untitled Room")), statusText: "", theme: .standard)
    let git = try #require(label("git", in: inspector.view))
    expectNoDifference(git.stringValue, "Not loaded")
    #expect(inspector.gitTask == nil)
    let action = try #require(inspector.gitRefreshButton.action)
    _ = NSApp.sendAction(action, to: inspector, from: inspector.gitRefreshButton)
    let task = try #require(inspector.gitTask)
    await task.value
    expectNoDifference(git.stringValue, "main · 2 changed")
    let noteNode = CanvasNode(id: freeTileID, kind: .note, title: "Note",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: "A body.")
    inspector.apply(subject: .tile(.init(node: noteNode, workspaceName: nil, roomName: "Untitled Room")), statusText: "", theme: .standard)
    expectNoDifference(git.stringValue, "")
    #expect(git.superview?.isHidden == true)
    #expect(!inspector.gitRefreshButton.isEnabled)
  }

  // MARK: - Tile profile row (Inspector v2, A)

  @Test func agentTileWithProfileAndCustomTitleShowsProfileRow() {
    let content = AgentTileConfiguration(tool: .claude, workingDirectory: "/tmp/agent").contentValue
    let node = CanvasNode(id: freeTileID, kind: .agent, title: "Helper",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: content,
      shortcutDigit: 3, profile: AgentProfile(name: "Atlas"))
    let current = tileState(node: node, selection: [freeTileID], focused: freeTileID)
    guard case let .tile(tile) = current.inspectorSubject else {
      Issue.record("Expected .tile, got \(current.inspectorSubject)"); return
    }
    expectNoDifference(tile.profileName, "Atlas")
    expectNoDifference(tile.title, "Atlas · Helper")
    expectNoDifference(tile.properties, [
      .init(caption: "Room", value: "Untitled Room"),
      .init(caption: "Profile", value: "Atlas"),
      .init(caption: "Tool", value: "Claude"),
      .init(caption: "Size", value: "200 × 100"),
      .init(caption: "Shortcut", value: "⌘3"),
    ])
  }

  @Test func agentTileWithProfileAndEmptyTitleShowsNoProfileRow() {
    let content = AgentTileConfiguration(tool: .claude).contentValue
    let node = CanvasNode(id: freeTileID, kind: .agent, title: "",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: content,
      profile: AgentProfile(name: "Atlas"))
    let current = tileState(node: node, selection: [freeTileID], focused: freeTileID)
    guard case let .tile(tile) = current.inspectorSubject else {
      Issue.record("Expected .tile, got \(current.inspectorSubject)"); return
    }
    expectNoDifference(tile.profileName, "Atlas")
    // profileTitle falls back to the kind name before applying the
    // profile title, so an empty title still shows the profile name in
    // the name slot ("Atlas · Agent") — the Profile row would duplicate it.
    expectNoDifference(tile.title, "Atlas · Agent")
    expectNoDifference(tile.properties, [
      .init(caption: "Room", value: "Untitled Room"),
      .init(caption: "Tool", value: "Claude"),
      .init(caption: "Size", value: "200 × 100"),
    ])
  }

  @Test func agentTileWithProfileNameAsTitleShowsNoProfileRow() {
    let content = AgentTileConfiguration(tool: .claude).contentValue
    let node = CanvasNode(id: freeTileID, kind: .agent, title: "Atlas",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: content,
      profile: AgentProfile(name: "Atlas"))
    let current = tileState(node: node, selection: [freeTileID], focused: freeTileID)
    guard case let .tile(tile) = current.inspectorSubject else {
      Issue.record("Expected .tile, got \(current.inspectorSubject)"); return
    }
    expectNoDifference(tile.profileName, "Atlas")
    expectNoDifference(tile.title, "Atlas")
    expectNoDifference(tile.properties, [
      .init(caption: "Room", value: "Untitled Room"),
      .init(caption: "Tool", value: "Claude"),
      .init(caption: "Size", value: "200 × 100"),
    ])
  }

  @Test func agentTileWithoutProfileShowsNoProfileRow() {
    let content = AgentTileConfiguration(tool: .claude).contentValue
    let node = CanvasNode(id: freeTileID, kind: .agent, title: "Helper",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: content)
    let current = tileState(node: node, selection: [freeTileID], focused: freeTileID)
    guard case let .tile(tile) = current.inspectorSubject else {
      Issue.record("Expected .tile, got \(current.inspectorSubject)"); return
    }
    #expect(tile.profileName == nil)
    expectNoDifference(tile.properties, [
      .init(caption: "Room", value: "Untitled Room"),
      .init(caption: "Tool", value: "Claude"),
      .init(caption: "Size", value: "200 × 100"),
    ])
  }

  @Test func nonAgentTileShowsNoProfileRow() {
    let content = FilesTileConfiguration(rootPath: "/tmp/files", selectedPath: "docs/Readme.md").contentValue
    let node = CanvasNode(id: freeTileID, kind: .files, title: "Files",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: content)
    let current = tileState(node: node, selection: [freeTileID], focused: freeTileID)
    guard case let .tile(tile) = current.inspectorSubject else {
      Issue.record("Expected .tile, got \(current.inspectorSubject)"); return
    }
    #expect(tile.profileName == nil)
    expectNoDifference(tile.properties, [
      .init(caption: "Room", value: "Untitled Room"),
      .init(caption: "Selected path", value: "docs/Readme.md"),
      .init(caption: "Size", value: "200 × 100"),
    ])
  }

  @Test func agentProfileInstructionsNeverEnterSubject() {
    let marker = "Instructions that must never appear in the pane."
    let content = AgentTileConfiguration(tool: .claude).contentValue
    let node = CanvasNode(id: freeTileID, kind: .agent, title: "Helper",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: content,
      profile: AgentProfile(name: "Atlas", instructions: marker))
    let current = tileState(node: node, selection: [freeTileID], focused: freeTileID)
    guard case let .tile(tile) = current.inspectorSubject else {
      Issue.record("Expected .tile, got \(current.inspectorSubject)"); return
    }
    expectNoDifference(tile.profileName, "Atlas")
    for field in [tile.title, tile.primaryPath, tile.gitRootPath].compactMap({ $0 })
      + tile.properties.map(\.value) {
      #expect(!field.contains(marker))
    }
  }

  @Test func agentTilePoolOrderWithAttributionAndProfile() throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    let content = AgentTileConfiguration(tool: .claude, workingDirectory: "/tmp/agent").contentValue
    let node = CanvasNode(id: freeTileID, kind: .agent, title: "Helper",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: content,
      shortcutDigit: 3, profile: AgentProfile(name: "Atlas"))
    inspector.apply(subject: .tile(.init(node: node, workspaceName: nil, roomName: "Untitled Room")), statusText: "", theme: .standard)
    let caption0 = try #require(label("tile-property-0-caption", in: inspector.view))
    expectNoDifference(caption0.stringValue, "Room")
    let value0 = try #require(label("tile-property-0", in: inspector.view))
    expectNoDifference(value0.stringValue, "Untitled Room")
    let caption1 = try #require(label("tile-property-1-caption", in: inspector.view))
    expectNoDifference(caption1.stringValue, "Profile")
    let value1 = try #require(label("tile-property-1", in: inspector.view))
    expectNoDifference(value1.stringValue, "Atlas")
    let caption2 = try #require(label("tile-property-2-caption", in: inspector.view))
    expectNoDifference(caption2.stringValue, "Tool")
    let caption3 = try #require(label("tile-property-3-caption", in: inspector.view))
    expectNoDifference(caption3.stringValue, "Size")
    let value3 = try #require(label("tile-property-3", in: inspector.view))
    expectNoDifference(value3.stringValue, "200 × 100")
    let caption4 = try #require(label("tile-property-4-caption", in: inspector.view))
    expectNoDifference(caption4.stringValue, "Shortcut")
    let value4 = try #require(label("tile-property-4", in: inspector.view))
    expectNoDifference(value4.stringValue, "⌘3")
    #expect(label("tile-property-5", in: inspector.view)?.superview?.isHidden == true)
  }

  // MARK: - Tile actions (Inspector v2, B)

  @Test func tileActionRowRendersForTileSubjectsOnly() throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    let node = CanvasNode(id: freeTileID, kind: .note, title: "Field notes",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: "A body.")
    inspector.apply(subject: .tile(.init(node: node, workspaceName: nil, roomName: "Untitled Room")), statusText: "", theme: .standard)
    #expect(!inspector.tileFitButton.isHidden)
    #expect(!inspector.tileRenameButton.isHidden)
    #expect(!inspector.tileClonePicker.isHidden)
    #expect(inspector.fitButton.isHidden && inspector.foldButton.isHidden && inspector.editIdentityButton.isHidden)
    for subject in [InspectorSubject.empty, .unsupportedSelection, state().inspectorSubject] {
      inspector.apply(subject: subject, statusText: "", theme: .standard)
      #expect(inspector.tileFitButton.isHidden)
      #expect(inspector.tileRenameButton.isHidden)
      #expect(inspector.tileClonePicker.isHidden)
    }
  }

  @Test func tileFitHidesWhileMaximizingAndReturnsWhenRestored() {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    let node = CanvasNode(id: freeTileID, kind: .note, title: "Field notes",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: "A body.")
    let tile = InspectorSubject.tile(.init(node: node, workspaceName: nil, roomName: "Untitled Room"))
    inspector.isPresentingMaximize = true
    inspector.apply(subject: tile, statusText: "", theme: .standard)
    #expect(inspector.tileFitButton.isHidden)
    #expect(!inspector.tileRenameButton.isHidden && !inspector.tileClonePicker.isHidden)
    // Same subject, only the maximize flag changes: apply() must still
    // re-render, or the Fit entry would stay stale.
    inspector.isPresentingMaximize = false
    inspector.apply(subject: tile, statusText: "", theme: .standard)
    #expect(!inspector.tileFitButton.isHidden)
  }

  @Test func selfTitlingTileHidesRenameButShowsFitAndClone() throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    var renames: [CanvasNodeID] = []
    inspector.onRenameTile = { renames.append($0) }
    let node = CanvasNode(id: freeTileID, kind: .sticky, title: "Shopping",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: "Milk")
    inspector.apply(subject: .tile(.init(node: node, workspaceName: nil, roomName: "Untitled Room")), statusText: "", theme: .standard)
    #expect(!inspector.tileFitButton.isHidden)
    #expect(inspector.tileRenameButton.isHidden)
    #expect(!inspector.tileClonePicker.isHidden)
    let renameAction = try #require(inspector.tileRenameButton.action)
    _ = NSApp.sendAction(renameAction, to: inspector.tileRenameButton.target, from: inspector.tileRenameButton)
    expectNoDifference(renames, [])
  }

  @Test func tileActionCallbacksFireWithTileIDAndEdge() throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    var fits: [CanvasNodeID] = []
    var renames: [CanvasNodeID] = []
    var cloneIDs: [CanvasNodeID] = []
    var cloneEdges: [TileCloneEdge] = []
    inspector.onFitTile = { fits.append($0) }
    inspector.onRenameTile = { renames.append($0) }
    inspector.onCloneTile = { id, edge in cloneIDs.append(id); cloneEdges.append(edge) }
    let node = CanvasNode(id: freeTileID, kind: .note, title: "Field notes",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: "A body.")
    inspector.apply(subject: .tile(.init(node: node, workspaceName: nil, roomName: "Untitled Room")), statusText: "", theme: .standard)
    expectNoDifference(inspector.tileClonePicker.itemTitles, ["Clone", "Clone right", "Clone below"])
    let fitAction = try #require(inspector.tileFitButton.action)
    _ = NSApp.sendAction(fitAction, to: inspector.tileFitButton.target, from: inspector.tileFitButton)
    let renameAction = try #require(inspector.tileRenameButton.action)
    _ = NSApp.sendAction(renameAction, to: inspector.tileRenameButton.target, from: inspector.tileRenameButton)
    let cloneItems = Array(inspector.tileClonePicker.itemArray.dropFirst())
    for item in cloneItems {
      _ = NSApp.sendAction(try #require(item.action), to: item.target, from: item)
    }
    expectNoDifference(fits, [freeTileID])
    expectNoDifference(renames, [freeTileID])
    expectNoDifference(cloneIDs, [freeTileID, freeTileID])
    expectNoDifference(cloneEdges, [.right, .bottom])
    // The same invocations under a workspace subject, then an empty one,
    // must fire nothing: handlers guard on the .tile subject.
    for subject in [state().inspectorSubject, InspectorSubject.empty] {
      inspector.apply(subject: subject, statusText: "", theme: .standard)
      _ = NSApp.sendAction(fitAction, to: inspector.tileFitButton.target, from: inspector.tileFitButton)
      _ = NSApp.sendAction(renameAction, to: inspector.tileRenameButton.target, from: inspector.tileRenameButton)
      for item in cloneItems {
        _ = NSApp.sendAction(try #require(item.action), to: item.target, from: item)
      }
    }
    expectNoDifference(fits, [freeTileID])
    expectNoDifference(renames, [freeTileID])
    expectNoDifference(cloneIDs, [freeTileID, freeTileID])
    expectNoDifference(cloneEdges, [.right, .bottom])
  }

  @Test func tileActionRootsRejectStaleAndNonTileSubjects() {
    let initial = state()
    let store = Store(initialState: initial) { AppFeature() }
    let root = MosaicRootViewController(store: store)
    // state()'s subject is .workspace (expanded hub): tile actions must
    // not fire for it.
    root.fitInspectedTile(freeTileID)
    root.renameInspectedTile(freeTileID)
    root.cloneInspectedTile(freeTileID, edge: .right)
    expectNoDifference(store.withState { $0 }, initial)
    // Tile subject, wrong id: also rejected.
    let tileNode = CanvasNode(id: freeTileID, kind: .note, title: "Field notes",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: "A body.")
    let tileInitial = tileState(node: tileNode, selection: [freeTileID], focused: freeTileID)
    let tileStore = Store(initialState: tileInitial) { AppFeature() }
    let tileRoot = MosaicRootViewController(store: tileStore)
    tileRoot.fitInspectedTile(secondTileID)
    tileRoot.renameInspectedTile(secondTileID)
    tileRoot.cloneInspectedTile(secondTileID, edge: .bottom)
    expectNoDifference(tileStore.withState { $0 }, tileInitial)
    // Self-titling tile: rename rejected at the root too.
    let stickyNode = CanvasNode(id: freeTileID, kind: .sticky, title: "Shopping",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: "Milk")
    let stickyInitial = tileState(node: stickyNode, selection: [freeTileID], focused: freeTileID)
    let stickyStore = Store(initialState: stickyInitial) { AppFeature() }
    let stickyRoot = MosaicRootViewController(store: stickyStore)
    stickyRoot.renameInspectedTile(freeTileID)
    expectNoDifference(stickyStore.withState { $0 }, stickyInitial)
  }

  // MARK: - Tile polish rows (Inspector v2 polish)
  //
  // Design §5 mapping: item 1 is covered by the updated
  // memberOfUnexpandedHubYieldsTileWithWorkspaceName, item 9 by the
  // updated singleFreeNoteTileYieldsTileSubject, and item 11 by the
  // updated v1/v2 expectations throughout this file. The tests below
  // cover items 2–8 and 10; items 12–13 are render/stack tests added
  // with the pool reposition.

  @Test func memberTileWithUnresolvableWorkspaceShowsUntitledWorkspace() {
    let unknown = UUID(uuidString: "00000000-0000-4000-8000-000000000999")!
    let node = CanvasNode(id: freeTileID, kind: .note, title: "Field notes",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: "A body.",
      workspaceID: unknown)
    let current = tileState(node: node, selection: [freeTileID], focused: freeTileID)
    guard case let .tile(tile) = current.inspectorSubject else {
      Issue.record("Expected .tile, got \(current.inspectorSubject)"); return
    }
    expectNoDifference(tile.properties, [
      .init(caption: "Workspace", value: "Untitled Workspace"),
      .init(caption: "Size", value: "200 × 100"),
    ])
  }

  @Test func freeTileShowsCurrentRoomName() {
    let node = CanvasNode(id: freeTileID, kind: .note, title: "Field notes",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: "A body.")
    var current = tileState(node: node, selection: [freeTileID], focused: freeTileID)
    current.outline = [RoomOutline(id: roomID, name: "Studio", workspaces: [])]
    guard case let .tile(tile) = current.inspectorSubject else {
      Issue.record("Expected .tile, got \(current.inspectorSubject)"); return
    }
    expectNoDifference(tile.properties, [
      .init(caption: "Room", value: "Studio"),
      .init(caption: "Size", value: "200 × 100"),
    ])
  }

  @Test func tileSizeRowShowsIntegralDimensions() {
    let node = CanvasNode(id: freeTileID, kind: .note, title: "Field notes",
      frame: CanvasRect(x: 0, y: 0, width: 320, height: 240), content: "A body.")
    let current = tileState(node: node, selection: [freeTileID], focused: freeTileID)
    guard case let .tile(tile) = current.inspectorSubject else {
      Issue.record("Expected .tile, got \(current.inspectorSubject)"); return
    }
    expectNoDifference(tile.properties, [
      .init(caption: "Room", value: "Untitled Room"),
      .init(caption: "Size", value: "320 × 240"),
    ])
  }

  @Test func tileSizeRowFormatsFractionalDimensionsWithOneDecimal() {
    let node = CanvasNode(id: freeTileID, kind: .note, title: "Field notes",
      frame: CanvasRect(x: 0, y: 0, width: 320.5, height: 240.7), content: "A body.")
    let current = tileState(node: node, selection: [freeTileID], focused: freeTileID)
    guard case let .tile(tile) = current.inspectorSubject else {
      Issue.record("Expected .tile, got \(current.inspectorSubject)"); return
    }
    expectNoDifference(tile.properties, [
      .init(caption: "Room", value: "Untitled Room"),
      .init(caption: "Size", value: "320.5 × 240.7"),
    ])
  }

  @Test func stickyTileShowsColorRowAndDefaultsToYellow() {
    let blue = CanvasNode(id: freeTileID, kind: .sticky, title: "Shopping",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: "Milk",
      stickyColor: .blue)
    let blueCurrent = tileState(node: blue, selection: [freeTileID], focused: freeTileID)
    guard case let .tile(blueTile) = blueCurrent.inspectorSubject else {
      Issue.record("Expected .tile, got \(blueCurrent.inspectorSubject)"); return
    }
    expectNoDifference(blueTile.properties, [
      .init(caption: "Room", value: "Untitled Room"),
      .init(caption: "Color", value: "", swatch: StickyColor.blue.fill, swatchLabel: "Blue"),
      .init(caption: "Size", value: "200 × 100"),
    ])
    let plain = CanvasNode(id: freeTileID, kind: .sticky, title: "Shopping",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: "Milk")
    let plainCurrent = tileState(node: plain, selection: [freeTileID], focused: freeTileID)
    guard case let .tile(plainTile) = plainCurrent.inspectorSubject else {
      Issue.record("Expected .tile, got \(plainCurrent.inspectorSubject)"); return
    }
    expectNoDifference(plainTile.properties, [
      .init(caption: "Room", value: "Untitled Room"),
      .init(caption: "Color", value: "", swatch: StickyColor.standard.fill, swatchLabel: "Yellow"),
      .init(caption: "Size", value: "200 × 100"),
    ])
  }

  @Test func stickyTileColorRendersAsSwatchNotText() throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    let node = CanvasNode(id: freeTileID, kind: .sticky, title: "Shopping",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: "Milk",
      stickyColor: .blue)
    inspector.apply(subject: .tile(.init(node: node, workspaceName: nil, roomName: "Untitled Room")), statusText: "", theme: .standard)
    // Pool order for a free sticky tile: Room (0), Color (1), Size (2).
    #expect(label("tile-property-1-caption", in: inspector.view)?.stringValue == "Color")
    let value = try #require(label("tile-property-1", in: inspector.view))
    #expect(value.isHidden)
    #expect(value.stringValue.isEmpty)
    let swatch = try #require(findView(identifier: "mosaic-inspector-tile-property-1-swatch", in: inspector.view))
    #expect(!swatch.isHidden)
    #expect(swatch.accessibilityLabel() == "Blue")
    // The view fills from MosaicPalette.color(fill), which is the fill's
    // components as sRGB; rebuild the same color here so this test does
    // not need a MosaicComponents import this target lacks.
    let fill = StickyColor.blue.fill
    let expected = NSColor(srgbRed: CGFloat(fill.red), green: CGFloat(fill.green), blue: CGFloat(fill.blue), alpha: CGFloat(fill.alpha)).cgColor
    #expect(swatch.layer?.backgroundColor == expected)
  }

  @Test func nonStickyTileShowsNoColorRow() {
    let node = CanvasNode(id: freeTileID, kind: .note, title: "Field notes",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: "A body.")
    let current = tileState(node: node, selection: [freeTileID], focused: freeTileID)
    guard case let .tile(tile) = current.inspectorSubject else {
      Issue.record("Expected .tile, got \(current.inspectorSubject)"); return
    }
    #expect(!tile.properties.contains(where: { $0.caption == "Color" }))
    expectNoDifference(tile.properties, [
      .init(caption: "Room", value: "Untitled Room"),
      .init(caption: "Size", value: "200 × 100"),
    ])
  }

  @Test func agentMemberTilePoolOrderIsAttributionProfileKindSizeShortcut() {
    let content = AgentTileConfiguration(tool: .claude, workingDirectory: "/tmp/agent").contentValue
    let node = CanvasNode(id: freeTileID, kind: .agent, title: "Helper",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: content,
      workspaceID: workspaceID, shortcutDigit: 3, profile: AgentProfile(name: "Atlas"))
    let current = tileState(node: node, selection: [freeTileID], focused: freeTileID)
    guard case let .tile(tile) = current.inspectorSubject else {
      Issue.record("Expected .tile, got \(current.inspectorSubject)"); return
    }
    expectNoDifference(tile.properties, [
      .init(caption: "Workspace", value: "Project"),
      .init(caption: "Profile", value: "Atlas"),
      .init(caption: "Tool", value: "Claude"),
      .init(caption: "Size", value: "200 × 100"),
      .init(caption: "Shortcut", value: "⌘3"),
    ])
  }

  @Test func movingTileWithoutResizingKeepsSubject() {
    let node = CanvasNode(id: freeTileID, kind: .note, title: "Field notes",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: "A body.")
    var current = tileState(node: node, selection: [freeTileID], focused: freeTileID)
    guard case let .tile(before) = current.inspectorSubject else {
      Issue.record("Expected .tile, got \(current.inspectorSubject)"); return
    }
    current.canvas.nodes[0].frame = CanvasRect(x: 500, y: 400, width: 200, height: 100)
    guard case let .tile(after) = current.inspectorSubject else {
      Issue.record("Expected .tile, got \(current.inspectorSubject)"); return
    }
    expectNoDifference(after, before)
  }

  // Design §5 items 12–13: pool reposition stack order, asserted here
  // via arrangedSubviews (not left to Mac check 5 alone).

  @Test func tilePoolRowsSitImmediatelyBelowNameLabel() throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    let content = AgentTileConfiguration(tool: .claude, workingDirectory: "/tmp/agent").contentValue
    let node = CanvasNode(id: freeTileID, kind: .agent, title: "Helper",
      frame: CanvasRect(x: 0, y: 0, width: 200, height: 100), content: content, shortcutDigit: 3)
    inspector.apply(subject: .tile(.init(node: node, workspaceName: nil, roomName: "Untitled Room")), statusText: "1 running", theme: .standard)
    let name = try #require(label("name", in: inspector.view))
    let details = try #require(name.superview as? NSStackView)
    let arranged = details.arrangedSubviews
    let nameIndex = try #require(arranged.firstIndex(where: { $0 === name }))
    // All six pool rows, visible or hidden, sit directly below the name.
    for poolIndex in 0..<6 {
      let row = try #require(label("tile-property-\(poolIndex)", in: inspector.view)?.superview)
      expectNoDifference(arranged.firstIndex(where: { $0 === row }), nameIndex + 1 + poolIndex)
    }
    // Directory (and with it Git / Activity) comes after the whole pool.
    // The +8, not +7, is the summary label: it sits between the pool and
    // Directory in the stack and still occupies a slot even when hidden
    // for tile subjects.
    let directory = try #require(label("directory", in: inspector.view))
    let directoryRow = try #require(directory.superview)
    expectNoDifference(arranged.firstIndex(where: { $0 === directoryRow }), nameIndex + 8)
  }

  @Test func nonTileSubjectsHidePoolRows() throws {
    _ = NSApplication.shared
    let inspector = InspectorViewController()
    inspector.loadViewIfNeeded()
    for subject in [InspectorSubject.empty, .unsupportedSelection] {
      inspector.apply(subject: subject, statusText: "", theme: .standard)
      for poolIndex in 0..<6 {
        #expect(label("tile-property-\(poolIndex)", in: inspector.view)?.superview?.isHidden == true)
      }
    }
    inspector.apply(subject: .workspace(.init(
      value: CanvasWorkspace(id: workspaceID, name: "Project"),
      memberCount: 0, processMemberIDs: [])), statusText: "", theme: .standard)
    for poolIndex in 0..<6 {
      #expect(label("tile-property-\(poolIndex)", in: inspector.view)?.superview?.isHidden == true)
    }
  }

  private func state() -> AppFeature.State {
    AppFeature.State(
      phase: .ready,
      canvas: CanvasFeature.State(
        nodes: [CanvasNode(
          id: tileID, kind: .terminal, title: "Shell",
          frame: CanvasRect(x: 250, y: 0, width: 300, height: 200), workspaceID: workspaceID
        )],
        workspaceDomains: [CanvasWorkspace(
          id: workspaceID, name: "Project", directory: "/tmp/project", anchor: .zero, isFolded: true
        )]
      ),
      roomID: roomID,
      activeWorkspaceID: workspaceID,
      activeWorkspaceDirectory: "/tmp/project",
      expandedWorkspaceID: workspaceID
    )
  }

  @Test
  func subjectUsesSelectionNotRetainedDirectoryContext() async {
    let store = TestStore(initialState: state()) { AppFeature() }
    let selected = store.state.inspectorSubject
    guard case let .workspace(workspace) = selected else {
      Issue.record("Expected selected workspace")
      return
    }
    expectNoDifference(workspace.memberCount, 1)
    expectNoDifference(workspace.processMemberIDs, [tileID])
    await store.send(.workspaceFocusExited) {
      $0.expandedWorkspaceID = nil
    }
    expectNoDifference(store.state.inspectorSubject, .empty)
    expectNoDifference(store.state.activeWorkspaceID, workspaceID)
    await store.finish()
  }

  @Test
  func sameWorkspaceTileSelectionPreservesSubjectAndMissingWorkspaceCannotLeak() async {
    let store = TestStore(initialState: state()) { AppFeature() }
    let original = store.state.inspectorSubject
    await store.send(.canvas(.selectionChanged([tileID]))) {
      $0.canvas.selection = [self.tileID]
    }
    expectNoDifference(store.state.inspectorSubject, original)
    var missing = state()
    missing.canvas.workspaceDomains = []
    expectNoDifference(missing.inspectorSubject, .empty)
    missing = state()
    missing.pendingWorkspaceFocus = PendingWorkspaceFocus(roomID: roomID, workspaceID: workspaceID)
    expectNoDifference(missing.inspectorSubject, .empty)
    await store.finish()
  }

  @Test
  func attentionReadsExistingRuntimeAndNeverAcknowledgesWaiting() {
    let subject = state().inspectorSubject
    let attention = TileAttentionStore()
    attention.now = { Date(timeIntervalSince1970: 1_700_000_000) }
    attention.bell(for: tileID)
    let before = attention.record(for: tileID)
    expectNoDifference(
      InspectorViewController.attentionText(for: subject, status: attention.status), "1 waiting"
    )
    expectNoDifference(attention.record(for: tileID), before)
    expectNoDifference(InspectorViewController.attentionText(for: .empty, status: attention.status), "")
  }

  @Test
  func nativeInspectorChangesLayoutWithoutChangingCameraOrCanvasIdentity() throws {
    _ = NSApplication.shared
    var initial = state()
    initial.canvas.nodes[id: tileID]?.kind = .note
    let store = Store(initialState: initial.canvas) { CanvasFeature() }
    let canvasController = CanvasWorkspaceViewController(store: store, terminalSessions: TerminalSessionStore())
    let split = InspectorSplitViewController(content: canvasController)
    split.returnFocusToContent = { [weak canvasController] in canvasController?.focusCanvas() }
    let window = makeWindow(content: split)
    defer { window.orderOut(nil) }
    let canvas = try #require(findCanvas(in: canvasController.view))
    let viewport = canvas.cameraViewport
    let nodes = store.nodes
    let domains = store.workspaceDomains
    #expect(split.inspectorItem.behavior == .inspector)
    #expect(!split.isInspectorPresented)
    #expect(window.makeFirstResponder(canvas))

    split.inspector.apply(subject: initial.inspectorSubject, statusText: "1 waiting", theme: .standard)
    #expect(!split.isInspectorPresented, "Selection never opens the Inspector")
    split.setInspectorPresented(true)
    window.layoutIfNeeded()
    #expect(split.isInspectorPresented)
    #expect(window.firstResponder === canvas, "Opening does not take the canvas keyboard")
    #expect(split.inspector.view.frame.width > 0)
    expectNoDifference(canvas.cameraViewport, viewport)
    expectNoDifference(store.nodes, nodes)
    expectNoDifference(store.workspaceDomains, domains)

    split.inspector.apply(subject: .empty, statusText: "", theme: .standard)
    #expect(split.isInspectorPresented, "Clearing selection never closes the Inspector")
    let message = try #require(label("message", in: split.inspector.view))
    #expect(!message.isHidden)
    let name = try #require(label("name", in: split.inspector.view))
    #expect(name.stringValue.isEmpty && name.isHidden)
    message.selectText(nil)
    #expect(window.firstResponder is NSTextView)
    split.setInspectorPresented(false)
    window.layoutIfNeeded()
    #expect(window.firstResponder === canvas, "Closing returns focus from hidden Inspector content")
    #expect(findCanvas(in: canvasController.view) === canvas)
    expectNoDifference(canvas.cameraViewport, viewport)

    split.setInspectorPresented(true)
    window.setContentSize(NSSize(width: 940, height: 620))
    window.layoutIfNeeded()
    expectNoDifference(canvas.cameraViewport, viewport)
  }

  @Test
  func rootWindowConnectsSelectionMenuAndBlankCanvasWithoutFit() async throws {
    _ = NSApplication.shared
    _ = try await RoomStore.createRoom(
      id: roomID, workspaceID: workspaceID, name: "Inspector QA", workspaceName: "Project",
      frame: CanvasRect(x: -100, y: -100, width: 200, height: 200), workspaceAnchor: .zero
    )
    let secondID = UUID(uuidString: "00000000-0000-4000-8000-000000000904")!
    _ = try await RoomStore.createWorkspace(
      id: secondID, roomID: roomID, name: "Scratch", directoryPath: nil,
      frame: .zero, anchor: CanvasPoint(x: 500, y: 0)
    )
    _ = try await RoomStore.activateWorkspace(roomID: roomID, workspaceID: workspaceID)
    try? AppSettingsStore.setSidebarPinned(false)
    MosaicLockFlag.isLocked = false
    let store = Store(initialState: AppFeature.State()) { AppFeature() }
    let root = MosaicRootViewController(store: store)
    let window = makeWindow(content: root)
    root.configureWindowChrome(window)
    defer { window.orderOut(nil) }
    try await waitUntil { store.phase == .ready && store.roomID == roomID }
    try await waitUntil { findCanvas(in: root.view) != nil }
    let canvas = try #require(findCanvas(in: root.view))
    let split = try #require(root.children.compactMap { $0 as? InspectorSplitViewController }.first)
    let sidebarSplit = try #require(split.content as? NSSplitViewController)
    split.splitView.autosaveName = nil
    sidebarSplit.splitView.autosaveName = nil
    split.setInspectorPresented(false)
    window.layoutIfNeeded()
    let viewport = canvas.cameraViewport
    let originalWorkspaces = store.canvas.workspaceDomains
    store.send(.workspaceSelected(roomID: roomID, workspaceID: workspaceID, source: .canvas))
    try await waitUntil { split.inspector.subject == store.inspectorSubject }
    #expect(!split.isInspectorPresented)
    #expect(store.workspaceCameraRequest == nil)
    let menu = NSMenuItem(title: "", action: #selector(root.toggleMosaicInspector(_:)), keyEquivalent: "i")
    #expect(root.validateMenuItem(menu))
    expectNoDifference(menu.title, "Show Inspector")
    let toolbar = try #require(window.toolbar)
    let home = try #require(toolbar.items.first { $0.itemIdentifier == .mosaicLobby })
    let jump = try #require(toolbar.items.first { $0.itemIdentifier == .mosaicJump })
    #expect(home.target === root && jump.target === root)
    expectNoDifference(home.action, #selector(root.mosaicGoHome(_:)))
    expectNoDifference(jump.action, #selector(root.mosaicJumpPalette(_:)))
    let canvasController = try #require(sidebarSplit.splitViewItems.last?.viewController as? CanvasWorkspaceViewController)
    #expect(canvasController.navigationIsInWindowToolbar)
    toolbar.isVisible = false
    window.layoutIfNeeded()
    #expect(!canvasController.navigationIsInWindowToolbar, "Hidden toolbar restores canvas navigation")
    toolbar.isVisible = true
    window.layoutIfNeeded()
    #expect(canvasController.navigationIsInWindowToolbar)
    let rooms = try #require(toolbar.items.first { $0.itemIdentifier == .mosaicRooms })
    let roomsButton = try #require(rooms.view as? NSButton)
    let workspaceView = try #require(canvas.superview as? CanvasWorkspaceNSView)
    #expect(root.validateToolbarItem(rooms))
    expectNoDifference(roomsButton.title, store.roomName)
    #expect(NSApp.sendAction(try #require(roomsButton.action), to: roomsButton.target, from: roomsButton))
    #expect(workspaceView.isSidebarOverlayExpanded)
    window.layoutIfNeeded()
    let openerClick = try #require(NSEvent.mouseEvent(
      with: .leftMouseDown,
      location: roomsButton.convert(CGPoint(x: roomsButton.bounds.midX, y: roomsButton.bounds.midY), to: nil),
      modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
      context: nil, eventNumber: 0, clickCount: 1, pressure: 1
    ))
    #expect(!root.shouldDismissSidebarOverlay(for: openerClick))
    let outsideClick = try #require(NSEvent.mouseEvent(
      with: .leftMouseDown,
      location: canvas.convert(CGPoint(x: canvas.bounds.maxX - 20, y: 20), to: nil),
      modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
      context: nil, eventNumber: 0, clickCount: 1, pressure: 1
    ))
    #expect(root.shouldDismissSidebarOverlay(for: outsideClick))
    #expect(NSApp.sendAction(try #require(roomsButton.action), to: roomsButton.target, from: roomsButton))
    #expect(!workspaceView.isSidebarOverlayExpanded)
    expectNoDifference(canvas.cameraViewport, viewport)

    let canvasItem = try #require(toolbar.items.first { $0.itemIdentifier == .mosaicCanvas })
    let roomInfo = try #require(toolbar.items.first { $0.itemIdentifier == .mosaicRoomInfo })
    let music = try #require(toolbar.items.first { $0.itemIdentifier == .mosaicSoundtrack })
    #expect(music.target === root)
    expectNoDifference(music.action, #selector(root.mosaicNowPlaying(_:)))
    #expect(root.validateToolbarItem(music))
    #expect(root.soundtrackPopover.transport.isExpanded)
    #expect(!root.soundtrackPopover.isShown)
    #expect(roomInfo.target === root)
    expectNoDifference(roomInfo.action, #selector(root.mosaicRoomInfo(_:)))
    #expect(root.validateToolbarItem(roomInfo))
    let canvasButton = try #require(canvasItem.view as? NSButton)
    #expect(root.validateToolbarItem(canvasItem))
    expectNoDifference(canvasButton.title, "\(Int((store.canvas.viewport.zoom * 100).rounded()))%")
    expectNoDifference(canvasButton.action, #selector(root.mosaicCanvasSettings(_:)))
    #expect(canvasButton.target === root)
    #expect(root.canvasControlsPopover.controls.isExpanded)
    #expect(root.canvasControlsPopover.preferredContentSize.width > 0)
    expectNoDifference(canvas.cameraViewport, viewport)
    root.canvasControlsPopover.controls.onBackgroundStyleChange?(.dots)
    expectNoDifference(store.canvas.backgroundStyle, .dots)
    let toggle = try #require(toolbar.items.first { $0.itemIdentifier == .mosaicInspector })
    #expect(toggle.target === root)
    #expect(root.validateToolbarItem(toggle))
    #expect(NSApp.sendAction(try #require(toggle.action), to: toggle.target, from: toggle))
    window.layoutIfNeeded()
    #expect(split.isInspectorPresented)
    #expect(window.styleMask.contains(.fullSizeContentView))
    #expect(toolbar.items.contains { $0.itemIdentifier == .inspectorTrackingSeparator })
    let separator = try #require(toolbar.items.first {
      $0.itemIdentifier == .inspectorTrackingSeparator
    } as? NSTrackingSeparatorToolbarItem)
    #expect(separator.splitView === split.splitView)
    let inspectorFrame = split.inspector.view.convert(split.inspector.view.bounds, to: nil)
    #expect(inspectorFrame.maxY > window.contentLayoutRect.maxY,
      "Inspector material extends through the toolbar, not under it")
    let inspectorTitle = try #require(split.inspector.view.subviews.compactMap { $0 as? NSStackView }.first)
    #expect(inspectorTitle.convert(inspectorTitle.bounds, to: nil).maxY <= window.contentLayoutRect.maxY,
      "Inspector text stays below window controls")
    #expect(canvas.convert(canvas.bounds, to: nil).maxY <= window.contentLayoutRect.maxY,
      "Canvas controls must not be hidden beneath the toolbar")
    expectNoDifference(canvas.cameraViewport, viewport)

    // The original Sidebar remains an independent two-column split, including
    // its pin behavior and width limits, while the Inspector is open.
    let sidebarItem = try #require(sidebarSplit.splitViewItems.first)
    let wasCollapsed = sidebarItem.isCollapsed
    root.toggleSidebarPin()
    window.layoutIfNeeded()
    #expect(sidebarItem.isCollapsed != wasCollapsed)
    #expect(split.isInspectorPresented)
    if !sidebarItem.isCollapsed {
      expectNoDifference(sidebarItem.minimumThickness, 200)
      expectNoDifference(sidebarItem.maximumThickness, 360)
    }
    window.setContentSize(NSSize(width: 940, height: 650))
    window.layoutIfNeeded()
    expectNoDifference(canvas.cameraViewport, viewport)
    #expect(canvas.convert(canvas.bounds, to: nil).maxY <= window.contentLayoutRect.maxY)
    root.toggleSidebarPin()
    window.layoutIfNeeded()
    #expect(sidebarItem.isCollapsed == wasCollapsed)
    #expect(findCanvas(in: root.view) === canvas)

    store.send(.workspaceSelected(roomID: roomID, workspaceID: secondID, source: .canvas))
    try await waitUntil { label("name", in: split.inspector.view)?.stringValue == "Scratch" }
    #expect(split.isInspectorPresented)
    expectNoDifference(canvas.cameraViewport, viewport)

    let point = canvas.convert(CGPoint(x: 30, y: 40), to: nil)
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      let event = try #require(NSEvent.mouseEvent(
        with: type, location: point, modifierFlags: [], timestamp: 0,
        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
      ))
      if type == .leftMouseDown { canvas.mouseDown(with: event) }
      else { canvas.mouseUp(with: event) }
    }
    try await waitUntil { split.inspector.subject == .empty }
    #expect(split.isInspectorPresented)
    expectNoDifference(store.activeWorkspaceID, secondID)
    expectNoDifference(store.canvas.workspaceDomains, originalWorkspaces)
    expectNoDifference(canvas.cameraViewport, viewport)
    #expect(store.workspaceCameraRequest == nil)
    #expect(root.validateMenuItem(menu))
    expectNoDifference(menu.title, "Hide Inspector")
    root.toggleMosaicInspector(nil)
    #expect(!split.isInspectorPresented)
    #expect(root.validateToolbarItem(toggle))
    expectNoDifference(toggle.label, "Show Inspector")
    #expect(toolbar.items.contains { $0 === toggle }, "The opener remains after closing")
    #expect(findCanvas(in: root.view) === canvas)
    #expect(root.validateToolbarItem(jump))
    #expect(NSApp.sendAction(try #require(jump.action), to: jump.target, from: jump))
    #expect(store.isJumpPalettePresented)
    #expect(NSApp.sendAction(try #require(jump.action), to: jump.target, from: jump))
    #expect(!store.isJumpPalettePresented)
    expectNoDifference(canvas.cameraViewport, viewport)
    // The normal swift-test runner need not be the active application. Keep
    // the existing key-window guard; do not activate the user's desktop merely
    // to exercise the positive path (covered at reducer level by SidebarTests).
    expectNoDifference(root.validateToolbarItem(home), NSApp.keyWindow === window)
    if NSApp.keyWindow !== window {
      #expect(NSApp.sendAction(try #require(home.action), to: home.target, from: home))
      expectNoDifference(store.roomID, roomID)
    }
  }

  @Test
  func popoverTracksDisclosureSizeWithoutPresentingAnotherTestWindow() {
    _ = NSApplication.shared
    let host = CanvasControlsPopover()
    let initial = host.preferredContentSize
    host.controls.toggleShortcutsForTesting()
    #expect(host.preferredContentSize.height > initial.height)
    expectNoDifference(host.preferredContentSize.width, initial.width)
    host.controls.toggleShortcutsForTesting()
    expectNoDifference(host.preferredContentSize, initial)
    #expect(!host.isShown)
  }

  @Test
  func nativeAutosaveRestoresInspectorWithoutSharingVisibilityAcrossWindows() async throws {
    _ = NSApplication.shared
    let autosaveName = "Mosaic.Tests.Inspector.Restoration"
    let preferenceKey = "NSSplitView Subview Frames \(autosaveName)"
    defer { UserDefaults.standard.removeObject(forKey: preferenceKey) }
    func makeSplit(_ name: String?) -> InspectorSplitViewController {
      let content = NSViewController()
      content.view = NSView(frame: .zero)
      return InspectorSplitViewController(content: content, autosaveName: name)
    }
    let first = makeSplit(autosaveName)
    let window = makeWindow(content: first)
    defer { window.orderOut(nil) }
    first.setInspectorPresented(true)
    window.layoutIfNeeded()
    first.splitView.adjustSubviews()
    try await Task.sleep(for: .milliseconds(100))

    let other = makeSplit(nil)
    let otherWindow = makeWindow(content: other)
    defer { otherWindow.orderOut(nil) }
    #expect(!other.isInspectorPresented, "A different window starts with independent chrome")

    let restored = makeSplit(autosaveName)
    let restoredWindow = makeWindow(content: restored)
    defer { restoredWindow.orderOut(nil) }
    try await Task.sleep(for: .milliseconds(100))
    #expect(restored.isInspectorPresented, "Native split autosave restores the user's open column")
  }

  @Test
  func subjectUpdatesClearOptionalFieldsAndWrapLongText() throws {
    _ = NSApplication.shared
    let content = NSViewController()
    content.view = NSView(frame: .zero)
    let split = InspectorSplitViewController(content: content)
    let window = makeWindow(content: split)
    defer { window.orderOut(nil) }
    var first = state()
    first.canvas.workspaceDomains[0].name = "Workspace with a deliberately long name that wraps across lines"
    first.canvas.workspaceDomains[0].summary = "A read-only view of the selected workspace. No navigation or edits."
    first.canvas.workspaceDomains[0].directoryPath = "/Users/example/Developer/Projects/VeryLongDirectoryName/AnotherLongComponent/Workspace"
    split.inspector.apply(subject: first.inspectorSubject, statusText: "1 waiting", theme: .standard)
    split.setInspectorPresented(true)
    window.layoutIfNeeded()
    let name = try #require(label("name", in: split.inspector.view))
    #expect(name.frame.height > name.font!.pointSize * 2)
    #expect(name.frame.width < split.inspector.view.bounds.width)
    #expect(name.convert(name.bounds, to: split.inspector.view).maxY > split.inspector.view.bounds.midY)
    name.selectText(nil)
    let editor = try #require(window.firstResponder as? NSTextView)
    let selectedRange = editor.selectedRange()
    split.inspector.apply(subject: first.inspectorSubject, statusText: "1 running", theme: .standard)
    expectNoDifference(editor.selectedRange(), selectedRange)
    try dump(split.inspector.view, name: "inspector-long-dark", appearance: .darkAqua)
    try dump(split.inspector.view, name: "inspector-long-light", appearance: .aqua)

    first.canvas.workspaceDomains[0].name = "Scratch"
    first.canvas.workspaceDomains[0].summary = ""
    first.canvas.workspaceDomains[0].directoryPath = nil
    split.inspector.apply(subject: first.inspectorSubject, statusText: "", theme: .standard)
    let directory = try #require(label("directory", in: split.inspector.view))
    #expect(directory.stringValue.isEmpty && directory.isHidden && directory.toolTip == nil)
    #expect(directory.superview?.isHidden == true, "Absent fields also hide their captions")
    expectNoDifference(name.stringValue, "Scratch")
    split.inspector.apply(subject: .unsupportedSelection, statusText: "", theme: .standard)
    #expect(name.stringValue.isEmpty && name.isHidden)
    #expect(split.isInspectorPresented)
    try dump(split.inspector.view, name: "inspector-empty", appearance: .darkAqua)
  }

  private func makeWindow(content: NSViewController) -> NSWindow {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1120, height: 700),
      styleMask: [.titled, .resizable], backing: .buffered, defer: false
    )
    window.isReleasedWhenClosed = false
    window.contentViewController = content
    window.setContentSize(NSSize(width: 1120, height: 700))
    window.makeKeyAndOrderFront(nil)
    window.layoutIfNeeded()
    return window
  }

  private func waitUntil(_ condition: () -> Bool) async throws {
    for _ in 0..<400 {
      if condition() { return }
      try await Task.sleep(for: .milliseconds(25))
    }
    #expect(condition(), "Timed out waiting for native observation/layout")
  }

  private func findCanvas(in view: NSView) -> InfiniteCanvasNSView? {
    if let canvas = view as? InfiniteCanvasNSView { return canvas }
    return view.subviews.lazy.compactMap { findCanvas(in: $0) }.first
  }

  private func label(_ name: String, in view: NSView) -> NSTextField? {
    if let field = view as? NSTextField, field.accessibilityIdentifier() == "mosaic-inspector-\(name)" {
      return field
    }
    return view.subviews.lazy.compactMap { label(name, in: $0) }.first
  }

  private func findView(identifier: String, in view: NSView) -> NSView? {
    if view.accessibilityIdentifier() == identifier {
      return view
    }
    return view.subviews.lazy.compactMap { findView(identifier: identifier, in: $0) }.first
  }

  private func dump(_ view: NSView, name: String, appearance: NSAppearance.Name) throws {
    guard let directory = ProcessInfo.processInfo.environment["MOSAIC_INSPECTOR_SNAPSHOTS"] else { return }
    view.appearance = NSAppearance(named: appearance)
    view.layoutSubtreeIfNeeded()
    view.window?.displayIfNeeded()
    let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
    view.cacheDisplay(in: view.bounds, to: bitmap)
    let png = try #require(bitmap.representation(using: .png, properties: [:]))
    try png.write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name).png"))
  }
}
