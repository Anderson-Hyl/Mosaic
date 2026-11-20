import AppKit
import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCanvas
import MosaicComponents
import MosaicCore
import MosaicPersistence
import SwiftTerm
import Testing

@testable import MosaicFeatures

/// A terminal tile shown in its own window: runtime state in the app feature,
/// mirrored onto the loaded canvas, never persisted.
@Suite(
  .serialized,
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
@MainActor
struct TilePopOutTests {
  private let roomID = UUID()
  private let terminal = CanvasNode(
    kind: .terminal, title: "Shell", frame: CanvasRect(x: 0, y: 0, width: 480, height: 300)
  )
  private let agent = CanvasNode(
    kind: .agent, title: "Codex", frame: CanvasRect(x: 600, y: 0, width: 480, height: 300),
    content: AgentTool.codex.rawValue
  )
  private let note = CanvasNode(
    kind: .note, title: "Note", frame: CanvasRect(x: 0, y: 400, width: 200, height: 200)
  )

  private func state() -> AppFeature.State {
    var state = AppFeature.State()
    state.phase = .ready
    state.roomID = roomID
    state.canvas = CanvasFeature.State(nodes: [terminal, agent, note])
    return state
  }

  // MARK: - Reducer

  @Test func popOutMirrorsOntoTheCanvasAndClosingPutsItBack() async {
    let store = TestStore(initialState: state()) { AppFeature() }
    await store.send(.tilePopOutRequested(terminal.id)) {
      $0.poppedOutTiles[self.terminal.id] = PoppedOutTile()
      $0.canvas.poppedOutTileIDs = [self.terminal.id]
    }
    #expect(store.state.canvas.sceneSnapshot.poppedOutTileIDs == [terminal.id])
    await store.send(.tilePopOutAlwaysOnTopChanged(terminal.id, true)) {
      $0.poppedOutTiles[self.terminal.id]?.isAlwaysOnTop = true
    }
    await store.send(.tilePopInRequested(terminal.id)) {
      $0.poppedOutTiles = [:]
      $0.canvas.poppedOutTileIDs = []
    }
    // Nothing is written anywhere: the tile itself is unchanged.
    #expect(store.state.canvas.nodes[id: terminal.id] == terminal)
  }

  @Test func onlyTerminalAndAgentTilesThatAreNotTaskOwnersPopOut() async {
    var initial = state()
    initial.tasks = [
      MosaicTask(title: "T", goal: "G", sourceTileID: agent.id, sessionTileID: agent.id)
    ]
    let store = TestStore(initialState: initial) { AppFeature() }
    await store.send(.tilePopOutRequested(note.id))
    await store.send(.tilePopOutRequested(agent.id))
    await store.send(.tilePopOutRequested(CanvasNodeID(rawValue: UUID())))
    #expect(store.state.poppedOutTiles.isEmpty)
    #expect(!AppFeature.canPopOut(agent.id, state: store.state))
    #expect(AppFeature.canPopOut(terminal.id, state: store.state))
  }

  @Test func aMaximizedTileLeavesMaximizeAndAPoppedOutOneCannotMaximize() async {
    var initial = state()
    initial.canvas.maximizedNodeID = terminal.id
    let store = TestStore(initialState: initial) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.tilePopOutRequested(terminal.id))
    await store.receive(\.canvas.exitMaximized)
    #expect(store.state.canvas.maximizedNodeID == nil)
    await store.send(.canvas(.toggleMaximized(terminal.id)))
    #expect(store.state.canvas.maximizedNodeID == nil)
    await store.send(.agent(.present(.tile(terminal.id))))
    #expect(store.state.canvas.maximizedNodeID == nil)
  }

  @Test func theAgentCommandPopsOutSetsTheLevelAndReturns() async {
    let store = TestStore(initialState: state()) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.agent(.popOutTile(id: terminal.id, poppedOut: true, alwaysOnTop: true)))
    #expect(store.state.poppedOutTiles[terminal.id] == PoppedOutTile(isAlwaysOnTop: true))
    await store.send(.agent(.popOutTile(id: terminal.id, poppedOut: true, alwaysOnTop: false)))
    #expect(store.state.poppedOutTiles[terminal.id]?.isAlwaysOnTop == false)
    await store.send(.agent(.popOutTile(id: terminal.id, poppedOut: false, alwaysOnTop: nil)))
    await store.receive(\.tilePopInRequested)
    #expect(store.state.poppedOutTiles.isEmpty)
  }

  /// The window outlives the room: switching rooms keeps it, and the canvas
  /// of the room it came from draws its placeholder again when loaded.
  @Test func aRoomSwitchKeepsTheWindowAndTheMirrorFollowsTheLoadedCanvas() async {
    let store = TestStore(initialState: state()) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.tilePopOutRequested(terminal.id))
    let other = RoomSnapshot(
      roomID: UUID(), roomName: "Other", nodes: [], viewport: .default, backgroundStyle: .grid
    )
    await store.send(.roomLoaded(other))
    #expect(store.state.poppedOutTiles[terminal.id] != nil)
    #expect(store.state.canvas.poppedOutTileIDs == [terminal.id])
    #expect(store.state.canvas.nodes[id: terminal.id] == nil)
    let back = RoomSnapshot(
      roomID: roomID, roomName: "Room", nodes: [terminal, agent, note], viewport: .default,
      backgroundStyle: .grid
    )
    await store.send(.roomLoaded(back))
    #expect(store.state.canvas.poppedOutTileIDs == [terminal.id])
    #expect(store.state.canvas.sceneSnapshot.poppedOutTileIDs == [terminal.id])
  }

  /// Maximize, ⌘-digit, focus and present on a popped-out tile raise its
  /// window; none of them presents it on the canvas.
  @Test func lookingAtAPoppedOutTileRaisesItsWindow() async throws {
    // A real room: focus and ⌘-digit persist the camera.
    _ = try await RoomStore.seedDemoRoom()
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)
    let terminal = try #require(store.state.canvas.nodes.first { $0.kind == .terminal })
    let other = try #require(store.state.canvas.nodes.first { $0.id != terminal.id })
    await store.send(.canvas(.setTileShortcut(terminal.id, digit: 3)))
    await store.send(.tilePopOutRequested(terminal.id))
    #expect(store.state.popOutFocusRequest == nil)

    var seen: [Int] = []
    func raised() -> Bool {
      guard let request = store.state.popOutFocusRequest, request.tileID == terminal.id,
        !seen.contains(request.revision)
      else { return false }
      seen.append(request.revision)
      return true
    }
    await store.send(.canvas(.toggleMaximized(terminal.id)))
    #expect(raised())
    #expect(store.state.canvas.maximizedNodeID == nil)
    await store.send(.agent(.present(.tile(terminal.id))))
    #expect(raised())
    #expect(store.state.canvas.maximizedNodeID == nil)
    await store.send(.canvas(.focusTile(terminal.id, fit: true)))
    #expect(raised())
    await store.send(.canvas(.shortcutTriggered(digit: 3)))
    #expect(raised())
    await store.send(.agent(.focusTile(id: terminal.id)))
    await store.skipReceivedActions()
    #expect(raised())

    let revision = store.state.popOutFocusRequest!.revision
    await store.send(.popOutFocusRequestConsumed(revision: revision))
    #expect(store.state.popOutFocusRequest == nil)

    // A tile on the canvas is not affected.
    await store.send(.canvas(.focusTile(other.id, fit: true)))
    #expect(store.state.popOutFocusRequest == nil)
    await store.finish()
  }

  /// Another room's tile in its own window: the sidebar raises the window
  /// rather than switching rooms.
  @Test func selectingAPoppedOutTileFromAnotherRoomDoesNotSwitchRooms() async {
    let store = TestStore(initialState: state()) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.tilePopOutRequested(terminal.id))
    await store.send(.roomLoaded(RoomSnapshot(
      roomID: UUID(), roomName: "Other", nodes: [], viewport: .default, backgroundStyle: .grid
    )))
    let loadedRoom = store.state.roomID
    await store.send(.tileSelected(roomID: roomID, tileID: terminal.id))
    #expect(store.state.popOutFocusRequest?.tileID == terminal.id)
    #expect(store.state.roomID == loadedRoom)
    #expect(store.state.pendingSidebarFocusTileID == nil)
  }

  // MARK: - Menu

  @Test func theTileMenuOffersOpenInNewWindowOrReturnToCanvas() throws {
    func item(_ state: CanvasWorkspaceViewController.PopOutMenuState?) -> MosaicContextMenuItem? {
      CanvasWorkspaceViewController.tileSettingsEntries(
        kind: .terminal, currentDigit: nil, usedDigits: [], popOut: state
      ).compactMap(\.item).first { $0.id == CanvasWorkspaceViewController.popOutItemID }
    }
    #expect(try #require(item(.onCanvas)).title == "Open in New Window")
    #expect(try #require(item(.poppedOut)).title == "Return to Canvas")
    #expect(item(nil) == nil)
    let noteEntries = CanvasWorkspaceViewController.tileSettingsEntries(
      kind: .note, currentDigit: nil, usedDigits: [], popOut: .onCanvas
    )
    #expect(!noteEntries.compactMap(\.item).contains { $0.id == CanvasWorkspaceViewController.popOutItemID })
  }

  // MARK: - Windows

  private var echoingChild: TerminalSessionStore.Configuration {
    .init(executable: "/bin/cat", arguments: [], workingDirectory: NSTemporaryDirectory())
  }

  private func wait(upTo seconds: Double = 15, for condition: () -> Bool) async -> Bool {
    let deadline = Date(timeIntervalSinceNow: seconds)
    while Date() < deadline {
      if condition() { return true }
      try? await Task.sleep(for: .milliseconds(50))
    }
    return condition()
  }

  private func tile(_ id: CanvasNodeID, onTop: Bool = false) -> TerminalPopOutWindows.Tile {
    TerminalPopOutWindows.Tile(
      id: id, title: "Shell", isAlwaysOnTop: onTop, screenFrame: nil,
      canvasSize: NSSize(width: 480, height: 300)
    )
  }

  @Test func theWindowBorrowsTheSameTerminalAndGivesItBack() async throws {
    _ = NSApplication.shared
    let sessions = TerminalSessionStore(configuration: echoingChild)
    defer { sessions.closeAll() }
    let id = terminal.id
    let view = sessions.session(for: id, startingIfNeeded: nil)
    #expect(await wait { sessions.isRunning(id) })
    let windows = TerminalPopOutWindows(sessions: sessions)
    var closed: [CanvasNodeID] = []
    windows.onClosed = { closed.append($0) }

    windows.sync([tile(id)], theme: .standard)
    let window = try #require(view.window)
    #expect(windows.isOpen(id))
    #expect(window.title == "Shell")
    #expect(window.level == .normal)
    #expect(view.frame.width > 0 && view.frame.height > 0)

    windows.sync([tile(id, onTop: true)], theme: .standard)
    #expect(view.window === window, "an update keeps the same window and terminal")
    #expect(window.level == .floating)

    // Back on the canvas: the terminal is released, the process keeps running.
    windows.sync([], theme: .standard)
    #expect(view.superview == nil)
    #expect(!windows.isOpen(id))
    #expect(sessions.isRunning(id))
    #expect(closed.isEmpty, "a close that state asked for is not reported back")
  }

  @Test func closingTheWindowReportsAReturnAndKeepsTheProcess() async throws {
    _ = NSApplication.shared
    let sessions = TerminalSessionStore(configuration: echoingChild)
    defer { sessions.closeAll() }
    let id = terminal.id
    let view = sessions.session(for: id, startingIfNeeded: nil)
    #expect(await wait { sessions.isRunning(id) })
    let windows = TerminalPopOutWindows(sessions: sessions)
    var closed: [CanvasNodeID] = []
    windows.onClosed = { closed.append($0) }
    windows.sync([tile(id)], theme: .standard)
    let window = try #require(view.window)

    window.close()
    #expect(closed == [id])
    #expect(view.superview == nil)
    #expect(sessions.isRunning(id))
  }

  @Test func onlyAWindowTheUserAskedForTakesTheKeyboard() async throws {
    _ = NSApplication.shared
    let sessions = TerminalSessionStore(configuration: echoingChild)
    defer { sessions.closeAll() }
    let agentID = terminal.id
    let userID = agent.id
    let agentView = sessions.session(for: agentID, startingIfNeeded: nil)
    let userView = sessions.session(for: userID, startingIfNeeded: nil)
    #expect(await wait { sessions.isRunning(agentID) && sessions.isRunning(userID) })
    // The user is typing in another window.
    let typing = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled],
      backing: .buffered, defer: false
    )
    typing.isReleasedWhenClosed = false
    typing.makeKeyAndOrderFront(nil)
    defer { typing.close() }
    let windows = TerminalPopOutWindows(sessions: sessions)
    windows.sync([tile(agentID)], theme: .standard)
    #expect(!(agentView.window?.isKeyWindow ?? true))
    var asked = tile(userID)
    asked.activates = true
    windows.sync([tile(agentID), asked], theme: .standard)
    let agentWindow = try #require(agentView.window)
    let userWindow = try #require(userView.window)
    #expect(!agentWindow.isKeyWindow, "an agent pop-out does not take the keyboard")
    #expect(userWindow.firstResponder === userView)
    windows.sync([], theme: .standard)
  }

  @Test func lockingHidesEveryWindowAndUnlockingBringsThemBack() async throws {
    _ = NSApplication.shared
    let sessions = TerminalSessionStore(configuration: echoingChild)
    defer { sessions.closeAll() }
    let id = terminal.id
    let view = sessions.session(for: id, startingIfNeeded: nil)
    #expect(await wait { sessions.isRunning(id) })
    let windows = TerminalPopOutWindows(sessions: sessions)
    windows.sync([tile(id)], theme: .standard)
    let window = try #require(view.window)
    #expect(window.isVisible)

    windows.sync([tile(id)], theme: .standard, locked: true)
    #expect(!window.isVisible)
    #expect(windows.isOpen(id), "hidden, not closed: the terminal stays in it")
    #expect(windows.focus(id), "answered while locked, so nothing else is raised")
    #expect(!window.isVisible, "focus does not show a window while locked")

    // An agent pop-out during the lock stays hidden too.
    let other = agent.id
    let otherView = sessions.session(for: other, startingIfNeeded: nil)
    #expect(await wait { sessions.isRunning(other) })
    windows.sync([tile(id), tile(other)], theme: .standard, locked: true)
    let otherWindow = try #require(otherView.window)
    #expect(!otherWindow.isVisible)

    windows.sync([tile(id), tile(other)], theme: .standard, locked: false)
    #expect(window.isVisible)
    #expect(otherWindow.isVisible)
    windows.sync([], theme: .standard)
  }

  @Test func theWindowPaintsTheTerminalWithTheCurrentTheme() async throws {
    _ = NSApplication.shared
    let sessions = TerminalSessionStore(configuration: echoingChild)
    defer { sessions.closeAll() }
    let id = terminal.id
    let view = sessions.session(for: id, startingIfNeeded: nil)
    #expect(await wait { sessions.isRunning(id) })
    let windows = TerminalPopOutWindows(sessions: sessions)
    windows.sync([tile(id)], theme: .standard)
    let before = view.caretColor
    let tinted = MosaicTheme(tint: MosaicRGBA(red: 0.9, green: 0.1, blue: 0.1, alpha: 1))
    windows.sync([tile(id)], theme: tinted)
    #expect(view.caretColor != before, "a tint change while out repaints the terminal")
    windows.sync([], theme: .standard)
  }

  @Test func aTileWithoutARunningSessionDoesNotOpenAWindow() {
    _ = NSApplication.shared
    let sessions = TerminalSessionStore(configuration: echoingChild)
    let windows = TerminalPopOutWindows(sessions: sessions)
    var closed: [CanvasNodeID] = []
    windows.onClosed = { closed.append($0) }
    windows.sync([tile(terminal.id)], theme: .standard)
    #expect(!windows.isOpen(terminal.id))
    #expect(closed == [terminal.id])
  }

  @Test func theProcessEndingClosesTheWindow() async throws {
    _ = NSApplication.shared
    let sessions = TerminalSessionStore(configuration: echoingChild)
    defer { sessions.closeAll() }
    let id = terminal.id
    let view = sessions.session(for: id, startingIfNeeded: nil)
    #expect(await wait { sessions.isRunning(id) })
    let windows = TerminalPopOutWindows(sessions: sessions)
    var closed: [CanvasNodeID] = []
    windows.onClosed = { closed.append($0) }
    windows.sync([tile(id)], theme: .standard)
    #expect(view.window != nil)

    // ^D ends cat.
    view.send(txt: "\u{04}")
    #expect(await wait { closed == [id] })
    #expect(!windows.isOpen(id))
    #expect(view.superview == nil)
  }
}
