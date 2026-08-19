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

/// The window-stream tile as the app sees it: a tile you create empty, point at
/// a window, and can point somewhere else later.
///
/// The picked window's id is a runtime handle and never reaches the store; what
/// the reducer owns is the durable binding, and that is what these assert.
@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
@MainActor
struct WindowStreamTileTests {
  private let binding = WindowStreamBinding(
    bundleIdentifier: "com.apple.dt.Xcode",
    applicationName: "Xcode",
    windowTitle: "Mosaic.xcodeproj"
  )

  private func readyStore() async throws -> TestStoreOf<AppFeature> {
    _ = try await RoomStore.seedDemoRoom()
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)
    return store
  }

  private func storeWithWindowTile() async throws -> (TestStoreOf<AppFeature>, CanvasNodeID) {
    let store = try await readyStore()
    await store.send(.canvas(.createTile(kind: .windowStream, at: nil)))
    let id = try #require(store.state.canvas.nodes.last?.id)
    return (store, id)
  }

  @Test
  func aNewWindowTileArrivesEmptyAndLandscape() async throws {
    let (store, id) = try await storeWithWindowTile()
    let node = try #require(store.state.canvas.nodes[id: id])

    #expect(node.kind == .windowStream)
    #expect(node.title == "Window")
    #expect(
      node.content.isEmpty,
      "the tile is created first and pointed at a window afterwards"
    )
    #expect(
      node.frame.width > node.frame.height,
      "most windows are landscape; a portrait tile would letterbox every one of them"
    )
    await store.finish()
  }

  @Test
  func thePickerOnlyOpensForAWindowTile() async throws {
    let (store, id) = try await storeWithWindowTile()
    await store.send(.windowPickerRequested(id)) {
      $0.windowPicker = WindowPickerTarget(nodeID: id, binding: nil)
    }
    await store.send(.windowPickerCancelled) {
      $0.windowPicker = nil
    }

    await store.send(.canvas(.createTile(kind: .note, at: nil)))
    let note = try #require(store.state.canvas.nodes.last?.id)
    await store.send(.windowPickerRequested(note))
    #expect(store.state.windowPicker == nil)
    await store.finish()
  }

  @Test
  func pickingAWindowStoresTheBindingOnTheTile() async throws {
    let (store, id) = try await storeWithWindowTile()
    await store.send(.windowPickerRequested(id))
    await store.send(.windowPickerSubmitted(nodeID: id, binding: binding))

    let node = try #require(store.state.canvas.nodes[id: id])
    #expect(WindowStreamBinding(content: node.content) == binding)
    #expect(store.state.windowPicker == nil)
    #expect(store.state.canvas.focusedNodeID == id, "picking a window is using the tile")
    await store.finish()
  }

  @Test
  func anUntouchedTitleTakesTheAppsName() async throws {
    let (store, id) = try await storeWithWindowTile()
    await store.send(.windowPickerSubmitted(nodeID: id, binding: binding))
    #expect(store.state.canvas.nodes[id: id]?.title == "Xcode")
    await store.finish()
  }

  @Test
  func aTitleTheUserChoseIsLeftAlone() async throws {
    let (store, id) = try await storeWithWindowTile()
    await store.send(.agent(.updateTile(id: id, title: "Build output", content: nil)))
    await store.send(.windowPickerSubmitted(nodeID: id, binding: binding))
    #expect(store.state.canvas.nodes[id: id]?.title == "Build output")
    await store.finish()
  }

  @Test
  func rebindingReplacesTheBinding() async throws {
    let (store, id) = try await storeWithWindowTile()
    await store.send(.windowPickerSubmitted(nodeID: id, binding: binding))

    let other = WindowStreamBinding(
      bundleIdentifier: "com.apple.Safari",
      applicationName: "Safari",
      windowTitle: "Docs"
    )
    await store.send(.windowPickerRequested(id)) {
      $0.windowPicker = WindowPickerTarget(nodeID: id, binding: self.binding)
    }
    await store.send(.windowPickerSubmitted(nodeID: id, binding: other))

    let node = try #require(store.state.canvas.nodes[id: id])
    #expect(WindowStreamBinding(content: node.content) == other)
    await store.finish()
  }

  @Test
  func disconnectingReturnsTheTileToThePicker() async throws {
    let (store, id) = try await storeWithWindowTile()
    await store.send(.windowPickerSubmitted(nodeID: id, binding: binding))
    await store.send(.windowStreamUnbound(id))

    let node = try #require(store.state.canvas.nodes[id: id])
    #expect(node.content.isEmpty)
    #expect(WindowStreamBinding(content: node.content) == nil)
    await store.finish()
  }

  @Test
  func undoStepsBackOverBindingAWindow() async throws {
    let (store, id) = try await storeWithWindowTile()
    await store.send(.windowPickerSubmitted(nodeID: id, binding: binding))
    #expect(store.state.canvas.nodes[id: id]?.content.isEmpty == false)

    await store.send(.undoRequested)
    #expect(
      store.state.canvas.nodes[id: id]?.content.isEmpty == true,
      "pointing a tile at a window is a tile edit, so ⌘Z has to undo it"
    )
    await store.finish()
  }

  @Test
  func theAgentCanCreateAWindowTileAndItStartsUnbound() async throws {
    let store = try await readyStore()
    let id = CanvasNodeID()
    await store.send(
      .agent(
        .createTile(id: id, kind: .windowStream, workspaceID: nil, title: "", content: "ignored")
      )
    )
    let node = try #require(store.state.canvas.nodes[id: id])
    #expect(node.kind == .windowStream)
    #expect(
      node.content.isEmpty,
      "only a note has a body; a window tile's content is its binding, which the user picks"
    )
    await store.finish()
  }
}

/// The tile-settings gear, which is where a bound tile's window actions live.
@MainActor
@Suite
struct WindowStreamMenuTests {
  private func itemIDs(_ entries: [MosaicContextMenuEntry]) -> [String] {
    entries.compactMap(\.item?.id)
  }

  @Test
  func anOrdinaryTileGetsNoWindowActions() {
    let entries = CanvasWorkspaceViewController.tileSettingsEntries(
      kind: .terminal,
      currentDigit: nil,
      usedDigits: []
    )
    #expect(!itemIDs(entries).contains(CanvasWorkspaceViewController.chooseWindowItemID))
  }

  @Test
  func anUnboundWindowTileOffersThePickerButNothingToDisconnect() {
    let entries = CanvasWorkspaceViewController.tileSettingsEntries(
      kind: .windowStream,
      currentDigit: nil,
      usedDigits: [],
      windowStream: WindowStreamMenuState(isBound: false, canFocusSource: false)
    )
    let ids = itemIDs(entries)
    #expect(ids.contains(CanvasWorkspaceViewController.chooseWindowItemID))
    #expect(!ids.contains(CanvasWorkspaceViewController.unbindWindowItemID))

    let picker = entries.compactMap(\.item)
      .first { $0.id == CanvasWorkspaceViewController.chooseWindowItemID }
    #expect(picker?.title == "Bind window…")
  }

  @Test
  func aBoundTileCanBeChangedDisconnectedAndRaised() {
    let entries = CanvasWorkspaceViewController.tileSettingsEntries(
      kind: .windowStream,
      currentDigit: 2,
      usedDigits: [2],
      windowStream: WindowStreamMenuState(isBound: true, canFocusSource: true)
    )
    let items = entries.compactMap(\.item)
    let ids = items.map(\.id)
    #expect(ids.contains(CanvasWorkspaceViewController.unbindWindowItemID))
    #expect(ids.contains(CanvasWorkspaceViewController.focusWindowSourceItemID))
    #expect(
      items.first { $0.id == CanvasWorkspaceViewController.chooseWindowItemID }?.title
        == "Change window…"
    )
    #expect(
      items.first { $0.id == CanvasWorkspaceViewController.focusWindowSourceItemID }?.isEnabled
        == true
    )
    // The camera shortcut is still there — the window rows are added above it,
    // not instead of it.
    #expect(ids.contains(CanvasWorkspaceViewController.shortcutRemoveItemID))
  }

  @Test
  func thereIsNothingToRaiseWhenTheWindowIsNotOpen() {
    let entries = CanvasWorkspaceViewController.tileSettingsEntries(
      kind: .windowStream,
      currentDigit: nil,
      usedDigits: [],
      windowStream: WindowStreamMenuState(isBound: true, canFocusSource: false)
    )
    let focus = entries.compactMap(\.item)
      .first { $0.id == CanvasWorkspaceViewController.focusWindowSourceItemID }
    #expect(focus?.isEnabled == false)
  }
}

/// The picker's card grid, which has to wrap because `NSStackView` cannot.
@MainActor
@Suite
struct WindowPickerLayoutTests {
  @Test
  func cardsWrapOntoAsManyRowsAsTheyNeed() {
    let width = WindowPickerFlowView.cardSize.width * 3 + WindowPickerFlowView.spacing * 2
    #expect(WindowPickerFlowView.rowCount(forCards: 3, width: width) == 1)
    #expect(WindowPickerFlowView.rowCount(forCards: 4, width: width) == 2)
    #expect(WindowPickerFlowView.rowCount(forCards: 7, width: width) == 3)
  }

  @Test
  func anEmptySectionTakesNoRoom() {
    #expect(WindowPickerFlowView.rowCount(forCards: 0, width: 600) == 0)
  }

  @Test
  func aNarrowSheetStillShowsOneCardPerRow() {
    #expect(
      WindowPickerFlowView.rowCount(forCards: 3, width: 40) == 3,
      "a card must never be laid out at zero width because the sheet got narrow"
    )
  }
}
