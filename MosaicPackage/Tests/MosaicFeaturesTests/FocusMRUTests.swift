import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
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
struct FocusMRUTests {
  private func readyStore() async throws -> TestStoreOf<AppFeature> {
    _ = try await RoomStore.seedDemoRoom()
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)
    return store
  }

  private var roomID: UUID { UUID(0) }
  private var first: CanvasNodeID { CanvasNodeID(rawValue: UUID(2)) }
  private var second: CanvasNodeID { CanvasNodeID(rawValue: UUID(3)) }
  private var third: CanvasNodeID { CanvasNodeID(rawValue: UUID(4)) }

  @Test
  func aClickRecordsTheTileAndASecondClickDedupsTheTop() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.focusNode(first)))
    #expect(store.state.focusMRU.ids(in: roomID) == [first])
    await store.send(.canvas(.focusNode(first)))
    #expect(store.state.focusMRU.ids(in: roomID) == [first])
    await store.send(.canvas(.focusNode(second)))
    #expect(store.state.focusMRU.ids(in: roomID) == [second, first])
    await store.finish()
  }

  @Test
  func aMarqueeSelectionDoesNotRecord() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.focusNode(first)))
    await store.send(.canvas(.selectionChanged([second])))
    #expect(
      store.state.focusMRU.ids(in: roomID) == [first],
      "box-select / shift-select is not a whitelist event"
    )
    await store.finish()
  }

  @Test
  func aDigitChordRecordsTheTileItJumpsTo() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.setTileShortcut(second, digit: 2)))
    await store.send(.canvas(.shortcutTriggered(digit: 2)))
    #expect(store.state.focusMRU.ids(in: roomID) == [second])
    await store.finish()
  }

  @Test
  func bounceSwapsTheTopTwoAndFocusesThePreviousTile() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.focusNode(first)))
    await store.send(.canvas(.focusNode(second)))
    await store.send(.mru(.bounce))
    #expect(store.state.focusMRU.ids(in: roomID) == [first, second])
    #expect(store.state.canvas.focusedNodeID == first)
    #expect(store.state.canvas.selection == [first])
    #expect(store.state.undoStack.isEmpty, "bounce is not an edit")
    await store.finish()
  }

  @Test
  func bounceDoesNothingWithFewerThanTwoTiles() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.focusNode(first)))
    let before = store.state
    await store.send(.mru(.bounce))
    #expect(store.state.focusMRU == before.focusMRU)
    #expect(store.state.canvas.focusedNodeID == before.canvas.focusedNodeID)
    await store.finish()
  }

  @Test
  func walkStartsOnThePreviousTileAndCancelRestoresTheViewport() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.focusNode(first)))
    await store.send(.canvas(.focusNode(second)))
    let origin = store.state.canvas.viewport
    await store.send(.mru(.walkStart(viewport: origin)))
    #expect(store.state.focusWalk?.highlightedID == first)
    #expect(store.state.focusWalk?.index == 1)
    #expect(store.state.canvas.focusedNodeID == second, "preview does not steal focus")

    await store.send(.mru(.walkStep))
    #expect(store.state.focusWalk?.highlightedID == second)

    await store.send(.mru(.walkCancel))
    #expect(store.state.focusWalk == nil)
    #expect(store.state.canvas.viewport == origin)
    #expect(store.state.canvas.focusedNodeID == second)
    #expect(store.state.focusMRU.ids(in: roomID) == [second, first], "cancel does not rewrite the stack")
    await store.finish()
  }

  @Test
  func walkCommitMovesTheHighlightToTheFrontAndFocusesIt() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.focusNode(first)))
    await store.send(.canvas(.focusNode(second)))
    await store.send(.canvas(.focusNode(third)))
    await store.send(.mru(.walkStart(viewport: store.state.canvas.viewport)))
    #expect(store.state.focusWalk?.highlightedID == second)
    await store.send(.mru(.walkCommit))
    #expect(store.state.focusWalk == nil)
    #expect(store.state.canvas.focusedNodeID == second)
    #expect(store.state.focusMRU.ids(in: roomID) == [second, third, first])
    #expect(store.state.undoStack.isEmpty)
    await store.finish()
  }

  @Test
  func deletingATilePrunesTheStack() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.focusNode(first)))
    await store.send(.canvas(.focusNode(second)))
    await store.send(.canvas(.closeNode(first)))
    #expect(store.state.focusMRU.ids(in: roomID) == [second])
    await store.finish()
  }

  @Test
  func presentingATileRecordsIt() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.toggleMaximized(first)))
    #expect(store.state.focusMRU.ids(in: roomID) == [first])
    await store.finish()
  }

  @Test
  func foldedHiddenMembersAreSkippedWithoutReorderingTheStoredStack() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)
    await store.send(.workspaceHarnessModeChanged(true))
    await store.send(.canvas(.focusNode(first)))
    await store.send(.canvas(.focusNode(second)))
    await store.send(.canvas(.focusNode(third)))
    #expect(store.state.focusMRU.ids(in: roomID) == [third, second, first])

    await store.send(.workspaceFoldToggleRequested(workspaceID: workspaceID))
    await store.send(.workspaceMemberRevealEnsured(workspaceID: workspaceID, nodeID: first))
    await store.send(.workspaceMemberRevealEnsured(workspaceID: workspaceID, nodeID: third))
    await store.send(.mru(.bounce))

    #expect(store.state.canvas.focusedNodeID == first)
    #expect(
      store.state.focusMRU.ids(in: roomID) == [first, second, third],
      "the hidden second entry stays in place while eligible entries swap"
    )
    await store.finish()
  }
}
