import AppKit
import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import IdentifiedCollections
import MosaicCanvas
import MosaicComponents
import MosaicCore
import MosaicPersistence
import Testing

@testable import MosaicFeatures

@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
@MainActor
struct SidebarTests {
  private func demoStore() async throws -> TestStoreOf<AppFeature> {
    _ = try await RoomStore.seedDemoRoom()
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)
    return store
  }

  @Test
  func launchLoadsTheOutlineAlongsideTheCanvas() async {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    #expect(store.state.outline.count == 1)
    #expect(store.state.outline.first?.id == Room.lobbyID)
    #expect(store.state.outline.first?.isLobby == true)
    #expect(store.state.outline.first?.workspaces.isEmpty == true)
    #expect(store.state.roomName == Room.lobbyName)
  }

  /// The tree stops at workspaces; tiles only contribute a number.
  @Test
  func outlineRowsAreRoomsAndWorkspacesOnly() {
    let roomID = UUID(10)
    let workspaceID = UUID(11)
    let rows = SidebarViewController.outlineItems(for: [
      RoomOutline(
        id: roomID,
        name: "Main Room",
        workspaces: [
          WorkspaceOutline(id: workspaceID, roomID: roomID, name: "Default", tileCount: 7)
        ]
      )
    ])

    #expect(rows.count == 1)
    let room = try! #require(rows.first)
    #expect(room.title == "Main Room")
    #expect(room.kind == .group, "a room is a header, not a destination")
    #expect(room.badge == nil)

    let workspace = try! #require(room.children.first)
    #expect(workspace.title == "Default")
    #expect(workspace.kind == .leaf)
    #expect(workspace.badge == 7, "tile count rides on the workspace row")
    #expect(workspace.children.isEmpty, "tiles are never listed")
    #expect(
      workspace.tint == WorkspaceAccent.standard.rgba,
      "the folder glyph uses the workspace accent"
    )
  }

  @Test
  func aWorkspaceRowUsesItsAccentOnTheFolderGlyph() {
    let roomID = UUID(40)
    let rows = SidebarViewController.outlineItems(for: [
      RoomOutline(
        id: roomID,
        name: "Main Room",
        workspaces: [
          WorkspaceOutline(
            id: UUID(41),
            roomID: roomID,
            name: "Orange",
            tileCount: 1,
            accent: .orange
          )
        ]
      )
    ])
    let workspace = try! #require(rows.first?.children.first)
    #expect(workspace.systemImage == "folder")
    #expect(workspace.tint == WorkspaceAccent.orange.rgba)
  }

  /// Tiles outside every workspace get one row each after the workspaces, so
  /// the sidebar shows exactly what the canvas holds.
  @Test
  func freeTilesGetOneRowEach() {
    let roomID = UUID(30)
    let rows = SidebarViewController.outlineItems(for: [
      RoomOutline(
        id: roomID,
        name: "Main Room",
        workspaces: [
          WorkspaceOutline(id: UUID(31), roomID: roomID, name: "Project", tileCount: 2)
        ],
        freeTiles: [
          FreeTileOutline(id: UUID(32), title: "Scratch", kind: .note),
          FreeTileOutline(id: UUID(33), title: "", kind: .terminal),
        ]
      )
    ])

    let children = rows.first?.children ?? []
    #expect(children.count == 3, "the workspace, then one row per free tile")

    let scratch = children[1]
    #expect(scratch.title == "Scratch")
    #expect(scratch.systemImage == "note.text", "the row carries its kind's glyph")
    #expect(scratch.kind == .leaf, "a free tile row navigates — clicking it points the camera")
    #expect(scratch.badge == nil, "a single tile has nothing to count")

    let unnamed = children[2]
    #expect(unnamed.title == "Untitled Tile")
    #expect(unnamed.systemImage == "terminal")

    // An empty room shows no free-tile rows.
    let none = SidebarViewController.outlineItems(for: [
      RoomOutline(id: roomID, name: "Main Room", workspaces: [])
    ])
    #expect(none.first?.children.isEmpty == true)
  }

  /// The live counts split the same way: geometric members on their
  /// workspace, the rest on the room's free row.
  @Test
  func liveCountsIncludeFreeTiles() async throws {
    let store = try await demoStore()

    // The seed: two tiles inside the region, two free.
    let live = try #require(store.state.outlineWithLiveCounts.first { $0.id == store.state.roomID })
    #expect(live.workspaces.first?.tileCount == 2)
    #expect(
      live.freeTiles.map(\.title) == ["Scratch", "Far tile"],
      "the live outline lists the free tiles themselves, in stable creation order"
    )
  }

  /// Raising a free tile (canvas draw order) must not reshuffle sidebar rows.
  @Test
  func raisingAFreeTileDoesNotReorderSidebarRows() async throws {
    let store = try await demoStore()

    let before = try #require(
      store.state.outlineWithLiveCounts.first { $0.id == store.state.roomID }
    ).freeTiles.map(\.id)
    #expect(before.count == 2)

    let firstFree = try #require(before.first)
    let rest = store.state.canvas.nodes.map(\.id).filter { $0.rawValue != firstFree }
    await store.send(.canvas(.nodesReordered(rest + [CanvasNodeID(rawValue: firstFree)])))

    let after = try #require(
      store.state.outlineWithLiveCounts.first { $0.id == store.state.roomID }
    ).freeTiles.map(\.id)
    #expect(after == before, "sidebar free-tile order is independent of z-order")
  }

  @Test
  func selectedItemIDPrefersAFreeTileOverTheActiveWorkspace() {
    let roomID = UUID(50)
    let workspaceID = UUID(51)
    let tileID = UUID(52)
    #expect(
      SidebarViewController.selectedItemID(
        roomID: roomID,
        activeWorkspaceID: workspaceID,
        freeTileID: tileID
      ) == SidebarID.tile(roomID: roomID, tileID: tileID)
    )
    #expect(
      SidebarViewController.selectedItemID(
        roomID: roomID,
        activeWorkspaceID: workspaceID,
        freeTileID: nil
      ) == SidebarID.workspace(roomID: roomID, workspaceID: workspaceID)
    )
    #expect(
      SidebarViewController.selectedItemID(
        roomID: roomID,
        activeWorkspaceID: nil,
        freeTileID: nil
      ) == SidebarID.room(roomID: roomID),
      "free-tile-only rooms highlight the room header"
    )
  }

  @Test
  func freeTileHighlightIgnoresTilesInsideAWorkspace() {
    let freeID = CanvasNodeID(rawValue: UUID(60))
    let insideID = CanvasNodeID(rawValue: UUID(61))
    let region = CanvasWorkspacePresentation(
      id: UUID(62),
      name: "Area",
      frame: CanvasRect(x: 0, y: 0, width: 400, height: 300)
    )
    let nodes: IdentifiedArrayOf<CanvasNode> = [
      CanvasNode(
        id: freeID,
        kind: .note,
        title: "Free",
        frame: CanvasRect(x: 500, y: 0, width: 120, height: 80)
      ),
      CanvasNode(
        id: insideID,
        kind: .note,
        title: "Inside",
        frame: CanvasRect(x: 40, y: 40, width: 120, height: 80),
        workspaceID: region.id
      ),
    ]

    #expect(
      SidebarViewController.freeTileHighlightID(
        nodes: nodes,
        workspaces: [region],
        focusedNodeID: freeID,
        selection: [freeID]
      ) == freeID.rawValue
    )
    #expect(
      SidebarViewController.freeTileHighlightID(
        nodes: nodes,
        workspaces: [region],
        focusedNodeID: insideID,
        selection: [insideID]
      ) == nil,
      "workspace members are not listed as free tiles"
    )
  }

  @Test
  func roomSettingsRenameAndRebindPersist() async throws {
    _ = try await RoomStore.seedDemoRoom()
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    let roomID = try #require(store.state.roomID)
    await store.send(.roomSettingsTapped(roomID: roomID))
    #expect(store.state.roomSettings?.roomID == roomID)

    await store.send(
      .roomSettingsSubmitted(name: "Ship Room", directoryPath: "/tmp")
    )
    await store.receive(\.outlineLoaded)
    await store.finish()

    #expect(store.state.roomSettings == nil)
    #expect(store.state.roomName == "Ship Room")
    #expect(store.state.roomDirectory == "/tmp")

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.roomName == "Ship Room")
    #expect(reloaded.roomDirectory == "/tmp")
  }

  @Test
  func lobbySettingsRefuseNameAndDirectory() async throws {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    let lobbyID = try #require(store.state.roomID)
    await store.send(.roomSettingsTapped(roomID: lobbyID))
    #expect(store.state.roomSettings?.isLobby == true)

    await store.send(
      .roomSettingsSubmitted(name: "Kitchen", directoryPath: "/tmp")
    )
    await store.finish()

    #expect(store.state.roomSettings == nil)
    #expect(store.state.roomName == Room.lobbyName)
    #expect(store.state.roomDirectory == nil)
    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.roomName == Room.lobbyName)
    #expect(reloaded.roomDirectory == nil)
  }

  @Test
  func lobbySettingsSheetHidesNameAndDirectory() {
    let sheet = RoomSettingsViewController(
      theme: .standard,
      name: "Lobby",
      directoryPath: "/tmp",
      isLobby: true,
      onSubmit: { _, _ in },
      onCancel: {}
    )
    _ = sheet.view
    #expect(sheet.showsNameAndDirectoryForTesting == false)
  }

  @Test
  func soundtrackSetPersistsAcrossRooms() async throws {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    let firstRoom = try #require(store.state.roomID)
    let soundtrack = RoomSoundtrack(
      id: "song.11",
      title: "Montezuma",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/song/montezuma/11")!
    )
    await store.send(.soundtrackPickerTapped)
    #expect(store.state.isSoundtrackPickerPresented)
    await store.send(.soundtrackSet(soundtrack))
    await store.send(.soundtrackPickerDismissed)
    await store.finish()

    #expect(store.state.soundtrack == soundtrack)
    #expect(store.state.isSoundtrackPickerPresented == false)
    #expect(try await AppSettingsStore.loadSoundtrack() == soundtrack)

    let outline = try await RoomStore.createRoom(name: "Second", directoryPath: "/tmp")
    let second = try #require(outline.last { $0.id != firstRoom })
    await store.send(
      .workspaceSelected(
        roomID: second.id,
        workspaceID: second.workspaces.first?.id,
        source: .sidebar
      )
    )
    await store.receive(\.workspaceActivated)
    #expect(store.state.roomID == second.id)
    #expect(store.state.soundtrack == soundtrack)
    #expect(try await AppSettingsStore.loadSoundtrack() == soundtrack)

    await store.send(.soundtrackSet(nil))
    await store.finish()
    #expect(store.state.soundtrack == nil)
    #expect(try await AppSettingsStore.loadSoundtrack() == nil)
  }

  @Test
  func pinningARoomPersistsAndSortsTheOutline() async throws {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    await store.send(
      .roomEditorSubmitted(RoomDraft(name: "Daily", source: .folder(path: "/tmp/daily")))
    )
    await store.receive(\.outlineLoaded)
    let daily = try #require(store.state.outline.first { $0.name == "Daily" })

    await store.send(.roomPinChanged(roomID: daily.id, tint: .teal))
    await store.receive(\.outlineLoaded)
    await store.finish()

    #expect(store.state.outline.first?.isLobby == true)
    #expect(store.state.outline.dropFirst().first?.id == daily.id)
    #expect(store.state.outline.dropFirst().first?.tint == .teal)
    #expect(store.state.outline.dropFirst().first?.isPinned == true)

    let outline = try await RoomStore.loadOutline()
    #expect(outline.first?.isLobby == true)
    #expect(outline.dropFirst().first?.id == daily.id)
    #expect(outline.dropFirst().first?.tint == .teal)
  }

  @Test
  func emptyNamesFallBackToPlaceholders() {
    let roomID = UUID(20)
    let rows = SidebarViewController.outlineItems(for: [
      RoomOutline(
        id: roomID,
        name: "",
        workspaces: [WorkspaceOutline(id: UUID(21), roomID: roomID, name: "", tileCount: 0)]
      )
    ])
    #expect(rows.first?.title == "Untitled Room")
    #expect(rows.first?.children.first?.title == "Untitled Workspace")
    #expect(rows.first?.systemImage == "square.grid.2x2")
    #expect(rows.first?.tint == nil)
  }

  @Test
  func aPinnedRoomUsesATintedPin() {
    let roomID = UUID(22)
    let rows = SidebarViewController.outlineItems(for: [
      RoomOutline(
        id: roomID,
        name: "Daily",
        pinnedAt: Date(timeIntervalSince1970: 1),
        tint: .orange,
        workspaces: []
      )
    ])
    #expect(rows.first?.systemImage == "pin.fill")
    #expect(rows.first?.tint == WorkspaceAccent.orange.rgba)
  }

  @Test
  func lobbyRowUsesAHouseAndOmitsClose() {
    let roomID = Room.lobbyID
    let rows = SidebarViewController.outlineItems(for: [
      RoomOutline(id: roomID, name: "Lobby", isLobby: true, workspaces: [])
    ])
    #expect(rows.first?.systemImage == "house.fill")
    #expect(rows.first?.tint == nil)

    let items = SidebarViewController.contextMenuEntries(
      for: SidebarID.room(roomID: roomID),
      isLobby: true
    ).compactMap(\.item)
    let ids = items.map(\.id)
    #expect(ids.contains("room-settings"))
    #expect(!ids.contains("delete-room"))
    #expect(!ids.contains("pin-room"))
    #expect(!ids.contains("unpin-room"))
  }

  @Test
  func roomContextMenuOffersSettingsAndDelete() throws {
    let roomID = UUID(40)
    let roomRow = SidebarID.room(roomID: roomID)
    let items = SidebarViewController.contextMenuEntries(for: roomRow).compactMap(\.item)
    let ids = items.map(\.id)
    #expect(ids.contains("new-room"))
    #expect(ids.contains("new-workspace"))
    #expect(ids.contains("room-settings"))
    #expect(ids.contains("delete-room"))
    #expect(ids.contains("pin-room"))
    #expect(!ids.contains("unpin-room"))
    #expect(items.first(where: { $0.id == "delete-room" })?.isDestructive == true)
    let pin = try #require(items.first(where: { $0.id == "pin-room" }))
    #expect(pin.submenu.compactMap(\.item?.id) == WorkspaceAccent.allCases.map {
      SidebarViewController.pinTintPrefix + $0.rawValue
    })
  }

  @Test
  func pinnedRoomContextMenuOffersUnpinAndColor() throws {
    let items = SidebarViewController.contextMenuEntries(
      for: SidebarID.room(roomID: UUID(45)),
      roomTint: .pink
    ).compactMap(\.item)
    let ids = items.map(\.id)
    #expect(ids.contains("unpin-room"))
    #expect(ids.contains("room-color"))
    #expect(!ids.contains("pin-room"))
    let color = try #require(items.first(where: { $0.id == "room-color" }))
    #expect(
      color.submenu.compactMap(\.item).first { $0.id.hasSuffix("pink") }?.isChecked == true
    )
  }

  @Test
  func workspaceContextMenuDeletesTheWorkspaceNotTheRoom() {
    let ids = SidebarViewController.contextMenuEntries(
      for: SidebarID.workspace(roomID: UUID(41), workspaceID: UUID(42))
    ).compactMap(\.item?.id)
    #expect(ids.contains("new-workspace"))
    #expect(ids.contains("delete-workspace"))
    #expect(!ids.contains("room-settings"))
    #expect(!ids.contains("delete-room"))
    #expect(!ids.contains("delete-tile"))
  }

  @Test
  func freeTileContextMenuOffersDelete() {
    let items = SidebarViewController.contextMenuEntries(
      for: SidebarID.tile(roomID: UUID(43), tileID: UUID(44))
    ).compactMap(\.item)
    let ids = items.map(\.id)
    #expect(ids.contains("delete-tile"))
    #expect(items.first(where: { $0.id == "delete-tile" })?.isDestructive == true)
    #expect(!ids.contains("delete-room"))
    #expect(!ids.contains("delete-workspace"))
  }

  @Test
  func freeTileContextMenuOffersWorkspaceConnect() {
    let workspace = UUID(46)
    let ids = SidebarViewController.contextMenuEntries(
      for: SidebarID.tile(roomID: UUID(43), tileID: UUID(44)),
      workspaceMembership: nil,
      workspaceDestinations: [(workspace, "Project")]
    ).compactMap(\.item?.id)
    #expect(ids.contains(WorkspaceMembershipMenu.connectPrefix + workspace.uuidString))
    #expect(!ids.contains(WorkspaceMembershipMenu.disconnectID))
  }

  @Test
  func memberTileContextMenuOffersMoveAndDisconnect() {
    let current = UUID(47)
    let other = UUID(48)
    let ids = SidebarViewController.contextMenuEntries(
      for: SidebarID.tile(roomID: UUID(43), tileID: UUID(44)),
      workspaceMembership: current,
      workspaceDestinations: [(current, "A"), (other, "B")]
    ).compactMap(\.item?.id)
    #expect(ids.contains(WorkspaceMembershipMenu.movePrefix + other.uuidString))
    #expect(ids.contains(WorkspaceMembershipMenu.disconnectID))
  }

  @Test
  func sidebarPinPersistsInAppSettings() throws {
    #expect(try AppSettingsStore.loadSidebarPinned() == false)
    try AppSettingsStore.setSidebarPinned(true)
    #expect(try AppSettingsStore.loadSidebarPinned() == true)
    try AppSettingsStore.setSidebarPinned(false)
    #expect(try AppSettingsStore.loadSidebarPinned() == false)
  }

  @Test
  func emptyOutlineHasNoRows() {
    #expect(SidebarViewController.outlineItems(for: []).isEmpty)
  }

  @Test
  func overlayCollapsesForAWorkspaceOrTileButNotARoom() {
    let roomID = UUID(70)
    let workspaceID = UUID(71)
    let tileID = UUID(72)
    #expect(
      SidebarViewController.collapsesOverlay(
        afterSelecting: SidebarID.workspace(roomID: roomID, workspaceID: workspaceID)
      )
    )
    #expect(
      SidebarViewController.collapsesOverlay(
        afterSelecting: SidebarID.tile(roomID: roomID, tileID: tileID)
      )
    )
    #expect(
      !SidebarViewController.collapsesOverlay(
        afterSelecting: SidebarID.room(roomID: roomID)
      )
    )
  }

  @Test
  func overlayHeightCoversRoomAndTileRows() {
    let outlineHeight: CGFloat = 4 * 28 + 3 * 2
    let card = SidebarViewController.overlayHeight(outlineHeight: outlineHeight)
    #expect(card == 12 + 13 + 8 + outlineHeight + 8 + 1 + 8 + 28 + 8)
    #expect(card > outlineHeight, "the card must include the header, not hug the first row")
  }

  @Test
  func overlayRoomAndTileRowsStayHittable() throws {
    _ = NSApplication.shared
    let roomID = UUID(60)
    let workspaceID = UUID(61)
    let tileID = UUID(62)
    let state = AppFeature.State(
      outline: [
        RoomOutline(
          id: roomID,
          name: "Lab",
          workspaces: [
            WorkspaceOutline(id: workspaceID, roomID: roomID, name: "Desk", tileCount: 0)
          ],
          freeTiles: [FreeTileOutline(id: tileID, title: "Git", kind: .git)]
        )
      ]
    )
    let store = Store(initialState: state) { AppFeature() }
    let sidebar = SidebarViewController(store: store)
    sidebar.loadViewIfNeeded()
    sidebar.chromePresentation = .overlay

    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let workspace = CanvasWorkspaceNSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    window.contentView = workspace
    workspace.attachSidebarOverlay(sidebar.view, animated: false)
    window.makeKeyAndOrderFront(nil)
    window.layoutIfNeeded()
    sidebar.view.layoutSubtreeIfNeeded()
    defer { window.orderOut(nil) }

    #expect(sidebar.overlayHeightForTesting > 100)
    #expect(
      abs(sidebar.view.bounds.height - sidebar.overlayHeightForTesting) < 2,
      "overlay bounds must match the content height so rows stay hittable"
    )

    let list = try #require(
      sidebar.view.subviews
        .flatMap(\.subviews)
        .compactMap { $0 as? MosaicOutlineView }
        .first
        .flatMap { outline in
          outline.subviews
            .compactMap { $0 as? NSScrollView }
            .first?.documentView as? NSOutlineView
        }
    )
    #expect(list.numberOfRows >= 3, "room, workspace, free tile")

    let feedback = try #require(
      sidebar.view.subviews.flatMap(\.subviews)
        .compactMap { $0 as? MosaicButton }
        .first { $0.title == "Send Feedback…" }
    )
    let feedbackCenter = feedback.convert(
      NSPoint(x: feedback.bounds.midX, y: feedback.bounds.midY), to: sidebar.view
    )
    #expect(sidebar.view.bounds.contains(feedbackCenter))
    let feedbackHit = workspace.hitTest(sidebar.view.convert(feedbackCenter, to: workspace))
    #expect(feedbackHit === feedback || feedbackHit?.isDescendant(of: feedback) == true)
    var feedbackRequests = 0
    sidebar.onSendFeedback = { feedbackRequests += 1 }
    feedback.onActivate?()
    #expect(feedbackRequests == 1)


    for row in 0..<list.numberOfRows {
      let rect = list.rect(ofRow: row)
      let inSidebar = list.convert(NSPoint(x: rect.midX, y: rect.midY), to: sidebar.view)
      #expect(
        sidebar.view.bounds.contains(inSidebar),
        "row \(row) must sit inside the overlay bounds so it can receive clicks"
      )
      let inWorkspace = list.convert(NSPoint(x: rect.midX, y: rect.midY), to: workspace)
      let hit = workspace.hitTest(inWorkspace)
      #expect(hit !== workspace.canvasView, "row \(row) must not fall through to the canvas")
      #expect(hit != nil)
    }
  }

  @Test
  func closeRoomConfirmationCopyNamesWhatIsRemoved() {
    #expect(
      RoomCloseViewController.detail(workspaceCount: 2, tileCount: 5)
        .contains("2 workspaces")
    )
    #expect(
      RoomCloseViewController.detail(workspaceCount: 1, tileCount: 1)
        .contains("1 tile")
    )
  }

  @Test
  func selectingAFreeTileInAnotherRoomKeepsTheTileHighlight() async throws {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    await store.send(
      .roomEditorSubmitted(RoomDraft(name: "Other", source: .folder(path: "/tmp/other")))
    )
    await store.receive(\.outlineLoaded)
    let other = try #require(store.state.outline.first { $0.name == "Other" })

    let tileID = CanvasNodeID()
    try await RoomStore.persistCanvas(
      roomID: other.id,
      viewport: .default,
      backgroundStyle: .grid,
      nodes: [
        CanvasNode(
          id: tileID,
          kind: .git,
          title: "Git",
          frame: CanvasRect(x: 40, y: 40, width: 320, height: 280)
        )
      ]
    )

    await store.send(.tileSelected(roomID: other.id, tileID: tileID))
    await store.receive(\.workspaceActivated)

    #expect(store.state.roomID == other.id)
    #expect(store.state.canvas.focusedNodeID == tileID)
    #expect(store.state.canvas.selection == [tileID])
    #expect(store.state.pendingSidebarFocusTileID == nil)
    #expect(
      SidebarViewController.selectedItemID(
        roomID: store.state.roomID,
        activeWorkspaceID: store.state.activeWorkspaceID,
        freeTileID: SidebarViewController.freeTileHighlightID(
          nodes: store.state.canvas.nodes,
          workspaces: store.state.canvas.workspaces,
          focusedNodeID: store.state.canvas.focusedNodeID,
          selection: store.state.canvas.selection
        )
      ) == SidebarID.tile(roomID: other.id, tileID: tileID.rawValue),
      "the sidebar must stay on the tile, not fall back to the room header"
    )
    await store.finish()
  }

  /// Free-tile rooms have no workspace id. Selecting another one used to match
  /// `nil == nil` and skip the room switch entirely.
  @Test
  func selectingAFreeTileOnlyRoomSwitchesTheCanvas() async throws {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    let first = try #require(store.state.roomID)
    await store.send(
      .roomEditorSubmitted(RoomDraft(name: "Blank A", source: .folder(path: "/tmp/a")))
    )
    await store.receive(\.outlineLoaded)
    await store.send(
      .roomEditorSubmitted(RoomDraft(name: "Blank B", source: .folder(path: "/tmp/b")))
    )
    await store.receive(\.outlineLoaded)

    let roomA = try #require(store.state.outline.first { $0.name == "Blank A" })
    let roomB = try #require(store.state.outline.first { $0.name == "Blank B" })
    #expect(roomA.workspaces.isEmpty)
    #expect(roomB.workspaces.isEmpty)

    await store.send(
      .workspaceSelected(roomID: roomA.id, workspaceID: nil, source: .sidebar)
    )
    await store.receive(\.workspaceActivated)
    #expect(store.state.roomID == roomA.id)
    #expect(store.state.activeWorkspaceID == nil)
    #expect(store.state.roomDirectory == "/tmp/a")
    #expect(store.state.roomID != first)

    await store.send(
      .workspaceSelected(roomID: roomB.id, workspaceID: nil, source: .sidebar)
    )
    await store.receive(\.workspaceActivated)
    #expect(store.state.roomID == roomB.id)
    #expect(store.state.activeWorkspaceID == nil)
    #expect(store.state.roomDirectory == "/tmp/b")
  }

  @Test
  func closeRoomRemovesItFromTheOutline() async throws {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    await store.send(
      .roomEditorSubmitted(RoomDraft(name: "Other", source: .folder(path: nil)))
    )
    await store.receive(\.outlineLoaded)
    #expect(store.state.outline.count == 2)
    let otherID = try #require(store.state.outline.first { $0.name == "Other" }?.id)

    await store.send(.closeRoomTapped(roomID: otherID))
    #expect(store.state.roomClose?.roomID == otherID)

    await store.send(.roomCloseConfirmed)
    await store.receive(\.outlineLoaded)
    await store.finish()

    #expect(store.state.outline.count == 1)
    #expect(store.state.outline.first?.isLobby == true)
    #expect(store.state.roomClose == nil)
  }

  @Test
  func closeLobbyDoesNotPresentASheet() async throws {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    let lobbyID = try #require(store.state.roomID)
    await store.send(.closeRoomTapped(roomID: lobbyID))
    #expect(store.state.roomClose == nil)
    await store.finish()
  }

  @Test
  func goHomeOpensTheLobby() async throws {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    await store.send(
      .roomEditorSubmitted(RoomDraft(name: "Studio", source: .folder(path: nil)))
    )
    await store.receive(\.outlineLoaded)
    let studio = try #require(store.state.outline.first { $0.name == "Studio" })
    await store.send(
      .workspaceSelected(roomID: studio.id, workspaceID: nil, source: .sidebar)
    )
    await store.receive(\.workspaceActivated)
    #expect(store.state.roomName == "Studio")
    #expect(store.state.isLobby == false)

    await store.send(.goHomeTapped)
    await store.receive(\.workspaceActivated)
    #expect(store.state.roomID == Room.lobbyID)
    #expect(store.state.isLobby)
    await store.finish()
  }

  /// One room, one canvas: selecting a workspace moves the camera onto its
  /// region, it does not swap what is on the canvas.
  @Test
  func selectingAWorkspaceSwapsTheCanvas() async throws {
    _ = try await RoomStore.seedDemoRoom()
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    let roomID = try #require(store.state.roomID)
    let seededWorkspaceID = try #require(store.state.activeWorkspaceID)
    #expect(store.state.canvas.nodes.count == 4)

    // A second, empty workspace to switch into.
    let outline = try await RoomStore.createWorkspace(roomID: roomID, name: "Empty")
    let empty = try #require(outline.first { $0.id == roomID }?.workspaces.last)
    #expect(empty.id != seededWorkspaceID)
    await store.send(.outlineLoaded(outline))
    let presentation = CanvasWorkspacePresentation(
      id: empty.id,
      name: empty.name,
      directoryPath: empty.directoryPath,
      anchor: empty.anchor ?? CanvasPoint(x: 800, y: 0)
    )
    await store.send(.canvas(.regionsLoaded(store.state.canvas.workspaces + [presentation])))

    await store.send(.workspaceSelected(roomID: roomID, workspaceID: empty.id, source: .sidebar))

    #expect(store.state.activeWorkspaceID == empty.id)
    #expect(
      store.state.canvas.nodes.count == 4,
      "the canvas keeps every tile in the room; only the camera moves"
    )
  }

  /// Moving a tile then focusing another workspace must not lose the move.
  /// Within a room this relies on the ordinary canvas save, since focusing does
  /// not reload anything.
  @Test
  func switchingAwayPersistsTheOutgoingWorkspace() async throws {
    let store = try await demoStore()

    let roomID = try #require(store.state.roomID)
    let originalWorkspaceID = try #require(store.state.activeWorkspaceID)
    let noteID = try #require(store.state.canvas.nodes.first?.id)

    // Move a tile, then leave without any other save being triggered.
    let moved = CanvasRect(x: 500, y: 600, width: 240, height: 160)
    await store.send(.canvas(.nodesMoved([.init(id: noteID, frame: moved)])))

    let outline = try await RoomStore.createWorkspace(roomID: roomID, name: "Empty")
    let empty = try #require(outline.first { $0.id == roomID }?.workspaces.last)
    await store.send(.workspaceSelected(roomID: roomID, workspaceID: empty.id, source: .sidebar))
    await store.finish()

    let back = try await RoomStore.activateWorkspace(
      roomID: roomID,
      workspaceID: originalWorkspaceID
    )
    let restored = try #require(back.nodes.first { $0.id == noteID })
    #expect(restored.frame == moved, "the move survived leaving the workspace")
  }

  /// Crossing to a different *room* flushes the outgoing canvas first — and
  /// that flush must survive the incoming room's own first save. It once
  /// shared the ordinary save's cancel ID and could be cancelled mid-write,
  /// which silently dropped the outgoing room's last edits.
  @Test
  func switchingRoomsPersistsTheOutgoingRoom() async throws {
    let store = try await demoStore()

    let roomID = try #require(store.state.roomID)
    let workspaceID = try #require(store.state.activeWorkspaceID)
    let noteID = try #require(store.state.canvas.nodes.first?.id)

    // The outgoing room's last edit, then straight into another room.
    let moved = CanvasRect(x: 750, y: 850, width: 240, height: 160)
    await store.send(.canvas(.nodesMoved([.init(id: noteID, frame: moved)])))

    let outline = try await RoomStore.createRoom(name: "Second", directoryPath: "/tmp")
    let second = try #require(outline.last { $0.id != roomID })
    let secondWorkspace = try #require(second.workspaces.first)
    await store.send(
      .workspaceSelected(roomID: second.id, workspaceID: secondWorkspace.id, source: .sidebar)
    )
    await store.receive(\.workspaceActivated)
    // The incoming room's first save — the one that used to cancel the flush.
    await store.send(.canvas(.backgroundStyleChanged(.dots)))
    await store.finish()

    let back = try await RoomStore.activateWorkspace(roomID: roomID, workspaceID: workspaceID)
    let restored = try #require(back.nodes.first { $0.id == noteID })
    #expect(restored.frame == moved, "the outgoing room's edit survived the switch")
  }

  @Test
  func reselectingTheCurrentWorkspaceIsANoOp() async throws {
    let store = try await demoStore()

    let roomID = try #require(store.state.roomID)
    let workspaceID = try #require(store.state.activeWorkspaceID)
    let nodesBefore = store.state.canvas.nodes

    await store.send(.workspaceSelected(roomID: roomID, workspaceID: workspaceID, source: .sidebar))
    #expect(
      store.state.canvas.nodes == nodesBefore,
      "reselecting must not reload and lose in-flight canvas state"
    )
  }

  /// A canvas click activates in place: the region is already under the
  /// cursor, so the camera must hold still. Only sidebar navigation moves it.
  @Test
  func canvasSelectionActivatesWithoutMovingTheCamera() async throws {
    let store = try await demoStore()

    let roomID = try #require(store.state.roomID)
    let seeded = try #require(store.state.activeWorkspaceID)

    // A second, placed workspace to click on the canvas.
    let outline = try await RoomStore.createWorkspace(
      roomID: roomID,
      name: "Other",
      frame: CanvasRect(x: 2_000, y: 2_000, width: 640, height: 420)
    )
    let other = try #require(outline.first { $0.id == roomID }?.workspaces.last)
    #expect(other.id != seeded)
    let regions = try await RoomStore.loadRegions(roomID: roomID)
    await store.send(.canvas(.regionsChanged(regions)))

    let viewportBefore = store.state.canvas.viewport
    await store.send(
      .workspaceSelected(roomID: roomID, workspaceID: other.id, source: .canvas)
    )
    await store.finish()

    #expect(store.state.activeWorkspaceID == other.id)
    #expect(
      store.state.canvas.viewport == viewportBefore,
      "activating from the canvas must not move the camera"
    )
  }

  /// Clicking open canvas releases the active workspace.
  @Test
  func deselectingClearsTheActiveWorkspace() async throws {
    let store = try await demoStore()
    try #require(store.state.activeWorkspaceID != nil)

    await store.send(.workspaceDeselected)

    #expect(store.state.activeWorkspaceID == nil)
    #expect(store.state.activeWorkspaceDirectory == nil)
  }

  /// "New room" opens a sheet now; the room appears once it is submitted.
  @Test
  func creatingARoomShowsUpInTheSidebar() async {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)
    #expect(store.state.outline.count == 1)

    await store.send(.createRoomTapped)
    #expect(store.state.isRoomEditorPresented)
    #expect(store.state.outline.count == 1, "the sheet alone creates nothing")

    await store.send(
      .roomEditorSubmitted(RoomDraft(name: "Side Quest", source: .folder(path: "/tmp")))
    )
    await store.receive(\.outlineLoaded)

    #expect(store.state.isRoomEditorPresented == false)
    #expect(store.state.outline.count == 2)
    #expect(
      store.state.outline.last?.workspaces.isEmpty == true,
      "user-created rooms start free-tile-only — no blank same-named workspace"
    )
    #expect(
      store.state.outline.last?.directoryPath == "/tmp",
      "the room binds the chosen folder for free tiles"
    )
  }

  @Test
  func cancellingTheRoomSheetCreatesNothing() async {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)

    await store.send(.createRoomTapped)
    await store.send(.roomEditorCancelled)

    #expect(store.state.isRoomEditorPresented == false)
    #expect(store.state.outline.count == 1)
  }

  /// Folder drafts expose their path; worktree drafts expose the *repository*
  /// path as input — the feature layer resolves the sibling worktree path
  /// when create runs.
  @Test
  func roomDraftReportsItsDirectoryForBothSources() {
    let folder = RoomDraft(name: "A", source: .folder(path: "/tmp/a"))
    #expect(folder.directoryPath == "/tmp/a")

    let worktree = RoomDraft(
      name: "B",
      source: .gitWorktree(
        repositoryPath: "/tmp/repo",
        baseBranch: "main",
        worktreeName: "feature"
      )
    )
    #expect(worktree.directoryPath == "/tmp/repo")
  }

  /// The badge tracks drags without waiting for a database round-trip, and it
  /// counts by geometry: a tile is in a region when it sits inside it.
  @Test
  func badgeForTheActiveWorkspaceTracksLiveTileCount() async throws {
    let store = try await demoStore()

    let activeID = try #require(store.state.activeWorkspaceID)
    let before =
      store.state.outlineWithLiveCounts.first { $0.id == store.state.roomID }?
      .workspaces.first?.tileCount ?? 0

    // Place a region over the origin, then drop a tile into it.
    let region = CanvasWorkspacePresentation(
      id: activeID,
      name: "Region",
      frame: CanvasRect(x: -400, y: -400, width: 800, height: 800)
    )
    store.exhaustivity = .off
    await store.send(.canvas(.regionsChanged([region])))
    await store.send(
      .canvas(
        .createTile(
          kind: .note,
          at: CanvasPoint(x: 0, y: 0),
          workspaceID: activeID
        )
      )
    )

    let live = store.state.outlineWithLiveCounts
      .first { $0.id == store.state.roomID }?
      .workspaces.first { $0.id == activeID }?.tileCount
    #expect(
      (live ?? 0) > before,
      "a tile dropped inside the region is counted there straight away"
    )
  }
}

/// The row id has to survive the round trip, or a click resolves to nothing.
@Test
func aFreeTileRowIdentifiesItsRoomAndTile() {
  let roomID = UUID(40)
  let tileID = UUID(41)
  let id = SidebarID.tile(roomID: roomID, tileID: tileID)
  let parsed = SidebarID.tile(from: id)
  #expect(parsed?.roomID == roomID)
  #expect(parsed?.tileID == tileID)

  #expect(
    SidebarID.tile(from: SidebarID.workspace(roomID: roomID, workspaceID: tileID)) == nil,
    "a workspace row must not read as a tile row"
  )
  #expect(SidebarID.tile(from: SidebarID.room(roomID: roomID)) == nil)
}
