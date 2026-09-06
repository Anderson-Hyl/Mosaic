import AppKit
import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicComponents
import MosaicCore
import MosaicPersistence
import Testing

@testable import MosaicFeatures

/// Campus-style camera shortcuts: a tile carries a room-unique ⌘-digit. On the
/// canvas the chord jumps the camera to the tile; while a fullscreen
/// presentation is up it maximizes the tile instead — the camera it would move
/// is not on screen.
@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
@MainActor
struct TileShortcutTests {
  private func readyStore() async throws -> TestStoreOf<AppFeature> {
    _ = try await RoomStore.seedDemoRoom()
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)
    return store
  }

  @Test
  func assigningADigitIsRoomUnique() async throws {
    let store = try await readyStore()
    let first = try #require(store.state.canvas.nodes.first?.id)
    let second = try #require(store.state.canvas.nodes.dropFirst().first?.id)

    await store.send(.canvas(.setTileShortcut(first, digit: 3)))
    #expect(store.state.canvas.nodes[id: first]?.shortcutDigit == 3)

    // The same digit moves; it never points at two tiles.
    await store.send(.canvas(.setTileShortcut(second, digit: 3)))
    #expect(store.state.canvas.nodes[id: second]?.shortcutDigit == 3)
    #expect(store.state.canvas.nodes[id: first]?.shortcutDigit == nil)

    await store.send(.canvas(.setTileShortcut(second, digit: nil)))
    #expect(store.state.canvas.nodes[id: second]?.shortcutDigit == nil)
    await store.finish()
  }

  @Test
  func chordJumpsTheCameraOnTheCanvas() async throws {
    let store = try await readyStore()
    let node = try #require(store.state.canvas.nodes.first)

    await store.send(.canvas(.setTileShortcut(node.id, digit: 2)))
    await store.send(.canvas(.shortcutTriggered(digit: 2)))

    #expect(store.state.canvas.viewport.center == node.frame.center)
    #expect(store.state.canvas.selection == [node.id])
    #expect(store.state.canvas.focusedNodeID == node.id)
    #expect(
      store.state.canvas.maximizedNodeID == nil,
      "on the canvas the chord moves the camera, it does not maximize"
    )
    await store.finish()
  }

  @Test
  func chordMaximizesTheTileWhileFullscreen() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)
    let node = try #require(store.state.canvas.nodes.first)
    let viewportBefore = store.state.canvas.viewport

    await store.send(.canvas(.setTileShortcut(node.id, digit: 4)))
    await store.send(.canvas(.toggleRegionMaximized(workspaceID)))
    try #require(store.state.canvas.isPresentingMaximize)

    await store.send(.canvas(.shortcutTriggered(digit: 4)))

    #expect(store.state.canvas.maximizedNodeID == node.id)
    #expect(store.state.canvas.focusedNodeID == node.id)
    #expect(
      store.state.canvas.viewport == viewportBefore,
      "fullscreen leaves the canvas camera alone"
    )
    await store.finish()
  }

  @Test
  func aChordNobodyHoldsDoesNothing() async throws {
    let store = try await readyStore()
    let before = store.state.canvas

    await store.send(.canvas(.shortcutTriggered(digit: 9)))
    #expect(store.state.canvas == before)
    await store.finish()
  }

  /// The assignment is durable tile data, and undo steps back over it like
  /// any other edit.
  @Test
  func assignmentPersistsAndUndoes() async throws {
    let store = try await readyStore()
    let nodeID = try #require(store.state.canvas.nodes.first?.id)

    await store.send(.canvas(.setTileShortcut(nodeID, digit: 5)))
    await store.finish()

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(
      reloaded.nodes.first { $0.id == nodeID }?.shortcutDigit == 5,
      "the chord survives a reload"
    )

    await store.send(.undoRequested)
    #expect(store.state.canvas.nodes[id: nodeID]?.shortcutDigit == nil)
    await store.finish()
  }

  // MARK: - Settings menu content

  @Test
  func settingsMenuOffersTheNextFreeDigit() throws {
    let entries = CanvasWorkspaceViewController.tileSettingsEntries(
      kind: .terminal,
      currentDigit: nil,
      usedDigits: [1, 2, 4]
    )
    let item = try #require(
      entries.compactMap(\.item).first {
        $0.id.hasPrefix(CanvasWorkspaceViewController.shortcutAssignPrefix)
      }
    )
    #expect(item.title == "Add ⌘3", "the lowest free digit is offered")
    #expect(item.id == "mosaic.shortcut.add.3")
  }

  @Test
  func settingsMenuOffersRemovalWhenAssigned() throws {
    let entries = CanvasWorkspaceViewController.tileSettingsEntries(
      kind: .terminal,
      currentDigit: 7,
      usedDigits: []
    )
    let item = try #require(
      entries.compactMap(\.item).first {
        $0.id == CanvasWorkspaceViewController.shortcutRemoveItemID
      }
    )
    #expect(item.title == "Remove ⌘7")
    #expect(item.isDestructive, "removal reads in the danger color")
  }

  @Test
  func settingsMenuDisablesWhenAllDigitsAreTaken() throws {
    let entries = CanvasWorkspaceViewController.tileSettingsEntries(
      kind: .terminal,
      currentDigit: nil,
      usedDigits: Set(1...9)
    )
    let item = try #require(
      entries.compactMap(\.item).first { $0.id == "mosaic.shortcut.full" }
    )
    #expect(item.isEnabled == false)
  }

  @Test
  func settingsMenuOffersCloneDirections() {
    let ids = CanvasWorkspaceViewController.tileSettingsEntries(
      kind: .terminal,
      currentDigit: nil,
      usedDigits: []
    ).compactMap(\.item?.id)
    #expect(ids.contains(CanvasWorkspaceViewController.cloneRightItemID))
    #expect(ids.contains(CanvasWorkspaceViewController.cloneBottomItemID))
  }

  // MARK: - Key parsing

  private func keyEvent(
    characters: String,
    modifiers: NSEvent.ModifierFlags,
    keyCode: UInt16 = 0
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

  @Test
  func maximizeChromeCountsAsAShortcutWindow() {
    _ = NSApplication.shared
    let host = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 200, height: 200),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    host.isReleasedWhenClosed = false
    defer { host.orderOut(nil) }

    let chrome = NSView(frame: .zero)
    let maximize = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    maximize.isReleasedWhenClosed = false
    maximize.contentView = chrome
    defer { maximize.orderOut(nil) }

    let stranger = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 100, height: 100),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    stranger.isReleasedWhenClosed = false
    defer { stranger.orderOut(nil) }

    #expect(
      MosaicRootViewController.isCanvasShortcutKeyWindow(
        host, hostWindow: host, maximizeChrome: nil
      )
    )
    #expect(
      MosaicRootViewController.isCanvasShortcutKeyWindow(
        maximize, hostWindow: host, maximizeChrome: chrome
      ),
      "fullscreen chrome is ours even though it is not a CanvasWorkspaceNSView"
    )
    #expect(
      !MosaicRootViewController.isCanvasShortcutKeyWindow(
        maximize, hostWindow: host, maximizeChrome: nil
      ),
      "without the chrome pointer the maximize window is a stranger"
    )
    #expect(
      !MosaicRootViewController.isCanvasShortcutKeyWindow(
        stranger, hostWindow: host, maximizeChrome: chrome
      )
    )
  }

  @Test
  func onlyPlainCommandDigitsParseAsShortcuts() {
    _ = NSApplication.shared
    #expect(
      MosaicRootViewController.cameraShortcutDigit(
        from: keyEvent(characters: "3", modifiers: .command)
      ) == 3
    )
    #expect(
      MosaicRootViewController.cameraShortcutDigit(
        from: keyEvent(characters: "3", modifiers: [.command, .shift])
      ) == nil,
      "extra modifiers are somebody else's chord"
    )
    #expect(
      MosaicRootViewController.cameraShortcutDigit(
        from: keyEvent(characters: "3", modifiers: [])
      ) == nil,
      "a bare digit is typing, not a shortcut"
    )
    #expect(
      MosaicRootViewController.cameraShortcutDigit(
        from: keyEvent(characters: "0", modifiers: .command)
      ) == nil,
      "only 1 through 9"
    )
  }

  @Test
  func workspaceChordsRequireExactCommandShiftAndRemainDisjoint() {
    _ = NSApplication.shared
    for digit in CanvasWorkspace.shortcutDigits {
      #expect(
        MosaicRootViewController.workspaceShortcutDigit(
          from: keyEvent(characters: String(digit), modifiers: [.command, .shift])
        ) == digit
      )
    }
    #expect(
      MosaicRootViewController.workspaceShortcutDigit(
        from: keyEvent(characters: "0", modifiers: .command)
      ) == nil
    )
    #expect(
      MosaicRootViewController.cameraShortcutDigit(
        from: keyEvent(characters: "3", modifiers: [.command, .shift])
      ) == nil
    )
    #expect(
      MosaicRootViewController.workspaceShortcutDigit(
        from: keyEvent(characters: "3", modifiers: [.command, .shift, .option])
      ) == nil
    )
    #expect(
      MosaicRootViewController.isWorkspaceFoldShortcut(
        keyEvent(characters: "h", modifiers: [.command, .shift])
      )
    )
    #expect(
      !MosaicRootViewController.isWorkspaceFoldShortcut(
        keyEvent(characters: "h", modifiers: .command)
      )
    )
  }

  @Test func workspaceShortcutAcceptsShiftedDigitEvents() {
    _ = NSApplication.shared
    let keys: [(UInt16, String, Int)] = [
      (29, ")", 0), (18, "!", 1), (19, "@", 2), (20, "#", 3), (21, "$", 4),
      (23, "%", 5), (22, "^", 6), (26, "&", 7), (28, "*", 8), (25, "(", 9),
    ]
    for (keyCode, characters, digit) in keys {
      expectNoDifference(MosaicRootViewController.workspaceShortcutDigit(from:
        keyEvent(characters: characters, modifiers: [.command, .shift], keyCode: keyCode)), digit)
    }
  }

  @Test
  func canvasChromeChordsParseZoomAndMaximize() {
    _ = NSApplication.shared
    expectNoDifference(MosaicRootViewController.canvasChromeChord(
      from: keyEvent(characters: "l", modifiers: [.command, .option])), .arrangeWorkspaceRadially)
    expectNoDifference(MosaicRootViewController.canvasChromeChord(
      from: keyEvent(characters: "l", modifiers: [.command, .control])), nil)
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "=", modifiers: .command)
      ) == .zoomIn
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "+", modifiers: .command)
      ) == .zoomIn
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "-", modifiers: .command)
      ) == .zoomOut
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "m", modifiers: [.command, .shift])
      ) == .toggleMaximize
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "m", modifiers: .command)
      ) == nil,
      "plain ⌘M is system Minimize"
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "=", modifiers: [])
      ) == nil
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "0", modifiers: .command)
      ) == .fit
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "0", modifiers: [.command, .shift])
      ) == nil,
      "⌘0 is fit; extra modifiers are somebody else's chord"
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "n", modifiers: .command)
      ) == .newItem
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "u", modifiers: .command)
      ) == .openSoundtrack
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "u", modifiers: [.command, .shift])
      ) == nil,
      "plain ⌘U opens the soundtrack picker"
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "`", modifiers: .option)
      ) == .jumpNextWaiting
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "`", modifiers: [.option, .shift])
      ) == nil
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "\t", modifiers: .option)
      ) == .switchFocus
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "\t", modifiers: [.option, .shift])
      ) == nil,
      "extra modifiers are somebody else's chord"
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "\t", modifiers: [])
      ) == nil,
      "a bare Tab is typing, not a bounce"
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "o", modifiers: .option)
      ) == .toggleOverview
    )
    #expect(
      MosaicRootViewController.shouldLockOverview(
        held: MosaicRootViewController.focusSwitchHoldDelay / 2
      )
    )
    #expect(
      !MosaicRootViewController.shouldLockOverview(
        held: MosaicRootViewController.focusSwitchHoldDelay + 0.05
      )
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "h", modifiers: .option)
      ) == .goHome
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "h", modifiers: .command)
      ) == nil,
      "⌘H is Hide; lobby is ⌥H because ⌘0 is Fit"
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "o", modifiers: [.option, .shift])
      ) == nil
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "k", modifiers: .command)
      ) == .jumpPalette
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "K", modifiers: .command)
      ) == .jumpPalette
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "k", modifiers: [.command, .shift])
      ) == nil,
      "plain ⌘K opens the jump palette"
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "w", modifiers: .command)
      ) == .closeTile
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "W", modifiers: .command)
      ) == .closeTile
    )
    #expect(
      MosaicRootViewController.canvasChromeChord(
        from: keyEvent(characters: "w", modifiers: [.command, .shift])
      ) == nil,
      "plain ⌘W closes a tile, not the window"
    )
  }

  @Test
  func settingsMenuOffersFitTileOnTheCanvas() {
    let ids = CanvasWorkspaceViewController.tileSettingsEntries(
      kind: .terminal,
      currentDigit: nil,
      usedDigits: []
    ).compactMap(\.item?.id)
    #expect(ids.contains(CanvasWorkspaceViewController.fitTileItemID))
  }

  @Test
  func settingsMenuHidesFitTileWhileFullscreen() {
    let ids = CanvasWorkspaceViewController.tileSettingsEntries(
      kind: .terminal,
      currentDigit: nil,
      usedDigits: [],
      isPresentingMaximize: true
    ).compactMap(\.item?.id)
    #expect(ids.contains(CanvasWorkspaceViewController.fitTileItemID) == false)
  }

  @Test
  func waitingJumpPrefersTheLoadedRoomThenElsewhere() {
    let local = CanvasNodeID()
    let remote = CanvasNodeID()
    let room = UUID()
    let elsewhere = [
      RoomStore.TileJumpRecord(
        id: remote.rawValue,
        roomID: room,
        roomName: "Studio",
        title: "Agent",
        kind: .agent
      )
    ]
    #expect(
      MosaicRootViewController.waitingJump(
        id: local,
        loaded: [local],
        elsewhere: elsewhere
      ) == .local(local)
    )
    #expect(
      MosaicRootViewController.waitingJump(
        id: remote,
        loaded: [local],
        elsewhere: elsewhere
      ) == .elsewhere(roomID: room, tileID: remote)
    )
    #expect(
      MosaicRootViewController.waitingJump(
        id: CanvasNodeID(),
        loaded: [local],
        elsewhere: elsewhere
      ) == nil
    )
  }

  @Test
  func waitingTitlesNameOtherRooms() {
    let local = CanvasNodeID()
    let remote = CanvasNodeID()
    let titles = MosaicRootViewController.waitingTitles(
      waiting: [local, remote],
      loaded: [
        CanvasNode(id: local, kind: .terminal, title: "Build", frame: .zero)
      ],
      elsewhere: [
        RoomStore.TileJumpRecord(
          id: remote.rawValue,
          roomID: UUID(),
          roomName: "Studio",
          title: "Agent",
          kind: .agent
        )
      ]
    )
    #expect(titles == ["Build", "Agent — Studio"])
  }
}
