import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import MosaicPersistence
import Testing

@testable import MosaicFeatures

/// The sticky kind: a note body on a fixed pastel fill, with five colors.
@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
@MainActor
struct StickyTileTests {
  private func readyStore() async throws -> TestStoreOf<AppFeature> {
    _ = try await RoomStore.seedDemoRoom()
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    } withDependencies: {
      // Typing debounces its save on the clock; an immediate one keeps
      // `finish()` from waiting out the interval.
      $0.continuousClock = ImmediateClock()
    }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)
    return store
  }

  private func createSticky(in store: TestStoreOf<AppFeature>) async throws -> CanvasNodeID {
    await store.send(.canvas(.createTile(kind: .sticky, at: CanvasPoint(x: 2_000, y: 2_000))))
    return try #require(store.state.canvas.selection.first)
  }

  @Test
  func aFreshStickyIsYellowAndTitledSticky() async throws {
    let store = try await readyStore()
    let nodeID = try await createSticky(in: store)
    let node = try #require(store.state.canvas.nodes[id: nodeID])
    #expect(node.stickyColor == .yellow)
    #expect(node.title == "Sticky")
    await store.finish()
  }

  @Test
  func aStickyTitlesItselfFromItsFirstLine() async throws {
    let store = try await readyStore()
    let nodeID = try await createSticky(in: store)

    await store.send(.canvas(.nodeContentChanged(nodeID, "Ship the demo\nby Friday")))
    #expect(store.state.canvas.nodes[id: nodeID]?.title == "Ship the demo")

    await store.send(.canvas(.nodeContentChanged(nodeID, "")))
    #expect(store.state.canvas.nodes[id: nodeID]?.title == "Sticky")
    await store.finish()
  }

  @Test
  func recoloringPersistsAndUndoes() async throws {
    let store = try await readyStore()
    let nodeID = try await createSticky(in: store)

    await store.send(.canvas(.stickyColorChanged(nodeID, .green)))
    #expect(store.state.canvas.nodes[id: nodeID]?.stickyColor == .green)
    await store.finish()

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(
      reloaded.nodes.first { $0.id == nodeID }?.stickyColor == .green,
      "the color survives a reload"
    )

    await store.send(.undoRequested)
    #expect(store.state.canvas.nodes[id: nodeID]?.stickyColor == .yellow)

    await store.send(.redoRequested)
    #expect(store.state.canvas.nodes[id: nodeID]?.stickyColor == .green)
    await store.finish()
  }

  @Test
  func recoloringANonStickyIsRejected() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.createTile(kind: .note, at: CanvasPoint(x: 3_000, y: 3_000))))
    let noteID = try #require(store.state.canvas.selection.first)

    await store.send(.canvas(.stickyColorChanged(noteID, .pink)))
    #expect(store.state.canvas.nodes[id: noteID]?.stickyColor == nil)
    await store.finish()
  }

  @Test
  func agentsCanWriteAStickyBodyAndTheTitleFollows() async throws {
    let store = try await readyStore()
    let nodeID = try await createSticky(in: store)

    await store.send(.agent(.updateTile(id: nodeID, title: nil, content: "Retro notes\n- one")))
    #expect(store.state.canvas.nodes[id: nodeID]?.content == "Retro notes\n- one")
    #expect(store.state.canvas.nodes[id: nodeID]?.title == "Retro notes")
    await store.finish()
  }

  @Test
  func theCreateMenuOffersASticky() {
    let ids = CanvasWorkspaceViewController.createMenuEntries(
      region: nil,
      isPresentingMaximize: false
    ).compactMap(\.item?.id)
    #expect(ids.contains(CanvasNodeKind.sticky.rawValue))
  }

  @Test
  func everyStickyColorReadsAgainstItsFill() {
    for color in StickyColor.allCases {
      let fill = color.fill
      // Relative luminance, sRGB. The shared ink must clear ~4.5:1 everywhere.
      func channel(_ value: Double) -> Double {
        value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
      }
      let fillLuminance =
        0.2126 * channel(fill.red) + 0.7152 * channel(fill.green) + 0.0722 * channel(fill.blue)
      let ink = StickyColor.ink
      let inkLuminance =
        0.2126 * channel(ink.red) + 0.7152 * channel(ink.green) + 0.0722 * channel(ink.blue)
      let ratio = (max(fillLuminance, inkLuminance) + 0.05) / (min(fillLuminance, inkLuminance) + 0.05)
      #expect(ratio >= 4.5, "\(color) fill vs ink ratio \(ratio)")
    }
  }
}
