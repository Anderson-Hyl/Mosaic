import AppKit
import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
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
struct JumpPaletteFeatureTests {
  private func readyStore() async throws -> TestStoreOf<AppFeature> {
    _ = try await RoomStore.seedDemoRoom()
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)
    return store
  }

  private var first: CanvasNodeID { CanvasNodeID(rawValue: UUID(2)) }

  @Test
  func openAndDismissAreNotEdits() async throws {
    let store = try await readyStore()
    await store.send(.jumpPalette(.opened))
    #expect(store.state.isJumpPalettePresented)
    #expect(store.state.undoStack.isEmpty)
    await store.send(.jumpPalette(.dismissed))
    #expect(store.state.isJumpPalettePresented == false)
    await store.finish()
  }

  @Test
  func anotherSheetBlocksOpen() async throws {
    let store = try await readyStore()
    await store.send(.newItemTapped(at: CanvasPoint(x: 0, y: 0)))
    await store.send(.jumpPalette(.opened))
    #expect(store.state.isJumpPalettePresented == false)
    await store.finish()
  }

  @Test
  func pickFliesIntoTheTile() async throws {
    let store = try await readyStore()
    let viewSize = CanvasSize(width: 900, height: 700)
    await store.send(.canvas(.viewSizeChanged(viewSize)))
    await store.send(.jumpPalette(.opened))

    let node = try #require(store.state.canvas.nodes[id: first])
    await store.send(.jumpPalette(.pick(.tile(first, fullscreen: false))))
    #expect(store.state.isJumpPalettePresented == false)
    #expect(store.state.canvas.focusedNodeID == first)
    #expect(store.state.canvas.selection == [first])
    let expectedZoom = CanvasFeature.fitZoom(
      for: node.frame,
      in: viewSize,
      fallback: store.state.canvas.viewport.zoom
    )
    #expect(store.state.canvas.viewport.center == node.frame.center)
    #expect(store.state.canvas.viewport.zoom == expectedZoom)
    #expect(store.state.focusMRU.ids(in: store.state.roomID!) == [first])
    await store.finish()
  }

  @Test
  func pickFullscreenMaximizesTheTile() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.viewSizeChanged(CanvasSize(width: 900, height: 700))))
    await store.send(.jumpPalette(.opened))
    await store.send(.jumpPalette(.pick(.tile(first, fullscreen: true))))
    await store.receive(\.canvas.toggleMaximized)
    #expect(store.state.canvas.maximizedNodeID == first)
    #expect(store.state.canvas.focusedNodeID == first)
    await store.finish()
  }

  @Test
  func pickLeavesOverview() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.viewSizeChanged(CanvasSize(width: 400, height: 300))))
    let origin = store.state.canvas.viewport
    await store.send(.overview(.enter(viewport: origin)))
    #expect(store.state.canvas.isOverviewing)
    await store.send(.jumpPalette(.opened))
    await store.send(.jumpPalette(.pick(.tile(first, fullscreen: false))))
    #expect(store.state.overview == nil)
    #expect(store.state.canvas.isOverviewing == false)
    #expect(store.state.canvas.focusedNodeID == first)
    await store.finish()
  }

  @Test
  func pickActionOpensTheWorktreeSheet() async throws {
    let store = try await readyStore()
    await store.send(.jumpPalette(.opened))
    await store.send(.jumpPalette(.pick(.action(.worktree))))
    await store.receive(\.worktreeRequested)
    #expect(store.state.worktreeSheet != nil)
    #expect(store.state.isJumpPalettePresented == false)
    await store.finish()
  }

  /// ⌘K "New workspace…" sends the same action the canvas context menu does:
  /// open the editor with no marquee frame, and create nothing yet.
  @Test
  func pickNewWorkspaceSendsTheContextMenuAction() async throws {
    let store = try await readyStore()
    let roomID = try #require(store.state.roomID)
    let workspacesBefore = store.state.canvas.workspaces
    await store.send(.jumpPalette(.opened))
    await store.send(.jumpPalette(.pick(.action(.newWorkspace))))
    await store.receive(\.createWorkspaceTapped)
    #expect(store.state.isJumpPalettePresented == false)
    #expect(store.state.workspaceEditor?.roomID == roomID)
    #expect(store.state.workspaceEditor?.frame == nil)
    #expect(store.state.canvas.workspaces == workspacesBefore)
    await store.finish()
  }

  @Test
  func pickNewWorkspaceDoesNothingWhileFullscreen() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.viewSizeChanged(CanvasSize(width: 900, height: 700))))
    await store.send(.jumpPalette(.opened))
    await store.send(.jumpPalette(.pick(.tile(first, fullscreen: true))))
    await store.receive(\.canvas.toggleMaximized)
    #expect(store.state.canvas.isPresentingMaximize)

    await store.send(.jumpPalette(.opened))
    await store.send(.jumpPalette(.pick(.action(.newWorkspace))))
    #expect(store.state.workspaceEditor == nil)
    #expect(store.state.isJumpPalettePresented == false)
    await store.finish()
  }

  @Test
  func maximizedPaletteOmitsNewWorkspace() {
    let roomID = UUID()
    let open = JumpPaletteAssembly.items(
      nodes: [],
      loadedRoomID: roomID,
      outline: [],
      attention: TileAttentionStore(),
      elsewhere: [],
      isPresentingMaximize: false
    )
    let fullscreen = JumpPaletteAssembly.items(
      nodes: [],
      loadedRoomID: roomID,
      outline: [],
      attention: TileAttentionStore(),
      elsewhere: [],
      isPresentingMaximize: true
    )
    #expect(open.map(\.destination).contains(.action(.newWorkspace)))
    #expect(open.map(\.destination).contains(.action(.worktree)))
    #expect(!fullscreen.map(\.destination).contains(.action(.newWorkspace)))
    #expect(fullscreen.map(\.destination).contains(.action(.worktree)))
  }

  @Test
  func pickRoomSwitchesTheCanvas() async throws {
    let store = try await readyStore()
    await store.send(.createRoomTapped)
    await store.send(
      .roomEditorSubmitted(RoomDraft(name: "Side Quest", source: .folder(path: "/tmp")))
    )
    await store.receive(\.outlineLoaded)
    let other = store.state.outline.last?.id
    let current = store.state.roomID
    #expect(other != nil && other != current)

    await store.send(.jumpPalette(.opened))
    await store.send(.jumpPalette(.pick(.room(other!))))
    await store.receive(\.workspaceSelected)
    await store.receive(\.workspaceActivated)
    #expect(store.state.roomID == other)
    #expect(store.state.roomName == "Side Quest")
    #expect(store.state.isJumpPalettePresented == false)
    await store.finish()
  }

  @Test
  func workspacePickUsesCanonicalHarnessFocus() async throws {
    let store = try await readyStore()
    let roomID = try #require(store.state.roomID)
    let workspaceID = try #require(store.state.canvas.workspaceDomains.first?.id)
    let expected = try #require(
      WorkspaceHarnessGeometry.resolve(
        workspaces: store.state.canvas.workspaceDomains,
        nodes: Array(store.state.canvas.nodes)
      ).workspaceBounds[workspaceID]
    )

    await store.send(.jumpPalette(.opened))
    await store.send(.jumpPalette(.pick(.workspace(workspaceID))))
    await store.receive(\.workspaceSelected)
    #expect(store.state.roomID == roomID)
    #expect(store.state.activeWorkspaceID == workspaceID)
    #expect(store.state.expandedWorkspaceID == workspaceID)
    #expect(store.state.workspaceCameraRequest?.target == .fitWorkspace(expected))
    #expect(!store.state.isJumpPalettePresented)
    await store.finish()
  }
}

@MainActor
struct JumpPaletteViewTests {
  @Test
  func typingFiltersRowsAndKeepsTheFirstHighlighted() {
    _ = NSApplication.shared
    let agent = CanvasNodeID()
    let items = JumpPaletteCatalog.items(
      loadedTiles: [
        JumpPaletteSourceTile(id: agent, title: "Agent · rebase", kind: .agent),
        JumpPaletteSourceTile(id: CanvasNodeID(), title: "Scratch", kind: .note),
      ]
    )
    var picked: JumpPalettePick?
    let sheet = JumpPaletteViewController(
      theme: .standard,
      onPick: { picked = $0 },
      onCancel: {}
    )
    sheet.loadView()
    sheet.viewDidLoad()
    sheet.apply(items: items)
    sheet.layoutForTesting()

    #expect(sheet.visibleIDsForTesting().count == items.count)
    #expect(sheet.highlightedIDForTesting() == items.first?.id)

    sheet.applySearchForTesting("scratch")
    #expect(sheet.visibleIDsForTesting().count == 1)
    #expect(sheet.showsEmptyForTesting() == false)

    sheet.applySearchForTesting("zzzz")
    #expect(sheet.visibleIDsForTesting().isEmpty)
    #expect(sheet.showsEmptyForTesting())

    sheet.applySearchForTesting("agent")
    sheet.confirmForTesting()
    #expect(picked == .tile(agent, fullscreen: false))

    picked = nil
    sheet.confirmForTesting(fullscreen: true)
    #expect(picked == .tile(agent, fullscreen: true))
  }

  @Test
  func mouseTakesOverTheKeyboardHighlight() {
    _ = NSApplication.shared
    let first = CanvasNodeID()
    let second = CanvasNodeID()
    let items = JumpPaletteCatalog.items(
      loadedTiles: [
        JumpPaletteSourceTile(id: first, title: "Alpha", kind: .note),
        JumpPaletteSourceTile(id: second, title: "Beta", kind: .note),
      ]
    )
    var picked: JumpPalettePick?
    let sheet = JumpPaletteViewController(
      theme: .standard,
      onPick: { picked = $0 },
      onCancel: {}
    )
    sheet.loadView()
    sheet.viewDidLoad()
    sheet.apply(items: items)
    sheet.layoutForTesting()

    let firstID = items[0].id
    let secondID = items[1].id
    #expect(sheet.highlightedIDForTesting() == firstID)

    sheet.moveHighlightForTesting(delta: 1)
    #expect(sheet.highlightedIDForTesting() == secondID)

    sheet.hoverForTesting(firstID)
    #expect(sheet.highlightedIDForTesting() == firstID)
    sheet.confirmForTesting()
    #expect(picked == .tile(first, fullscreen: false))

    picked = nil
    sheet.hoverForTesting(firstID)
    sheet.moveHighlightForTesting(delta: 1)
    #expect(sheet.highlightedIDForTesting() == secondID)
    sheet.confirmForTesting()
    #expect(picked == .tile(second, fullscreen: false))

    picked = nil
    sheet.moveHighlightForTesting(delta: 1)
    sheet.pickForTesting(firstID)
    #expect(picked == .tile(first, fullscreen: false))
  }

  @Test
  func clickingALowerRoomRowSwitchesRooms() throws {
    _ = NSApplication.shared
    let here = CanvasNodeID()
    let roomID = UUID()
    let items = JumpPaletteCatalog.items(
      loadedTiles: [
        JumpPaletteSourceTile(id: here, title: "Here", kind: .note)
      ],
      rooms: [JumpPaletteSourceRoom(id: roomID, name: "Side Quest")]
    )
    var picked: JumpPalettePick?
    let sheet = JumpPaletteViewController(
      theme: .standard,
      onPick: { picked = $0 },
      onCancel: {}
    )
    sheet.loadView()
    sheet.viewDidLoad()
    sheet.apply(items: items)
    sheet.layoutForTesting()

    let roomItem = try #require(items.first { item in
      if case .room(roomID) = item.destination { return true }
      return false
    })
    #expect(sheet.visibleIDsForTesting().first != roomItem.id)
    #expect(sheet.hitTestVisibleRowForTesting(roomItem.id))
    sheet.clickVisibleRowForTesting(roomItem.id)
    #expect(picked == .room(roomID))
  }

  @Test
  func commandReturnParsesAsMaximize() {
    _ = NSApplication.shared
    #expect(
      MosaicRootViewController.jumpPaletteCommit(
        from: keyEvent(characters: "\r", modifiers: [], keyCode: 36)
      ) == .jump
    )
    #expect(
      MosaicRootViewController.jumpPaletteCommit(
        from: keyEvent(characters: "\r", modifiers: .command, keyCode: 36)
      ) == .maximize
    )
    #expect(
      MosaicRootViewController.jumpPaletteCommit(
        from: keyEvent(characters: "\r", modifiers: .option, keyCode: 36)
      ) == nil
    )
    #expect(
      MosaicRootViewController.jumpPaletteCommit(
        from: keyEvent(characters: "k", modifiers: .command, keyCode: 40)
      ) == nil
    )
  }
}

extension JumpPaletteViewController {
  fileprivate func layoutForTesting() {
    view.setFrameSize(NSSize(width: 900, height: 700))
    view.layoutSubtreeIfNeeded()
  }
}

private func keyEvent(
  characters: String,
  modifiers: NSEvent.ModifierFlags,
  keyCode: UInt16
) -> NSEvent {
  NSEvent.keyEvent(
    with: .keyDown,
    location: .zero,
    modifierFlags: modifiers,
    timestamp: ProcessInfo.processInfo.systemUptime,
    windowNumber: 0,
    context: nil,
    characters: characters,
    charactersIgnoringModifiers: characters,
    isARepeat: false,
    keyCode: keyCode
  )!
}
