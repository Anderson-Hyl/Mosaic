import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCanvas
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
struct BoundSurfaceTests {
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

  @Test
  func bindSurfaceRequestedPresentsAWebSheetAndAWindowPicker() async throws {
    let store = try await readyStore()
    let point = CanvasPoint(x: 120, y: 80)

    await store.send(.bindSurfaceRequested(kind: .web, at: point)) {
      $0.webAddressSheet = WebAddressTarget(nodeID: nil, placement: point, address: nil)
    }
    let count = store.state.canvas.nodes.count
    await store.send(.webAddressSheetCancelled) {
      $0.webAddressSheet = nil
    }
    #expect(store.state.canvas.nodes.count == count)

    await store.send(.bindSurfaceRequested(kind: .windowStream, at: point)) {
      $0.windowPicker = WindowPickerTarget(nodeID: nil, placement: point, binding: nil)
    }
    await store.send(.windowPickerCancelled) {
      $0.windowPicker = nil
    }
    #expect(store.state.canvas.nodes.count == count)
    await store.finish()
  }

  @Test
  func bindSurfaceRequestedIgnoresOtherKinds() async throws {
    let store = try await readyStore()
    await store.send(.bindSurfaceRequested(kind: .note, at: CanvasPoint(x: 0, y: 0)))
    #expect(store.state.webAddressSheet == nil)
    #expect(store.state.windowPicker == nil)
    await store.finish()
  }

  @Test
  func creatingABoundPageWritesTheHomepageAndHostTitle() async throws {
    let store = try await readyStore()
    let address = try #require(WebAddress("example.com/docs"))
    let id = CanvasNodeID()
    let at = CanvasPoint(x: 400, y: 300)
    let expectedFrame = CanvasFeature.placementFrame(
      size: defaultSize(for: .web),
      center: at,
      nodes: store.state.canvas.nodes,
      workspaces: store.state.canvas.workspaces
    )

    await store.send(
      .createBoundSurface(
        id: id,
        surface: .web(address),
        at: at,
        workspaceID: nil,
        title: ""
      )
    )

    let node = try #require(store.state.canvas.nodes[id: id])
    #expect(node.kind == .web)
    #expect(node.content == address.contentValue)
    #expect(node.title == address.displayName)
    #expect(store.state.canvas.focusedNodeID == id)
    #expect(node.frame == expectedFrame)
    await store.finish()
  }

  @Test
  func creatingABoundWindowWritesTheBindingAndAppTitle() async throws {
    let store = try await readyStore()
    let id = CanvasNodeID()

    await store.send(
      .createBoundSurface(
        id: id,
        surface: .window(binding),
        at: CanvasPoint(x: 200, y: 200),
        workspaceID: nil,
        title: ""
      )
    )

    let node = try #require(store.state.canvas.nodes[id: id])
    #expect(node.kind == .windowStream)
    #expect(WindowStreamBinding(content: node.content) == binding)
    #expect(node.title == "Xcode")
    await store.finish()
  }

  @Test
  func aCallerTitleWinsOverTheHostName() async throws {
    let store = try await readyStore()
    let address = try #require(WebAddress("https://example.com"))
    let id = CanvasNodeID()
    await store.send(
      .createBoundSurface(
        id: id,
        surface: .web(address),
        at: nil,
        workspaceID: nil,
        title: "Docs"
      )
    )
    #expect(store.state.canvas.nodes[id: id]?.title == "Docs")
    await store.finish()
  }

  @Test
  func withoutAClickTheFrameMatchesAgentCreateTile() async throws {
    let store = try await readyStore()
    let address = try #require(WebAddress("https://example.com"))
    let id = CanvasNodeID()
    let expected = AppFeature.agentPlacementFrame(
      size: defaultSize(for: .web),
      workspaceID: nil,
      in: store.state.canvas
    )
    await store.send(
      .createBoundSurface(
        id: id,
        surface: .web(address),
        at: nil,
        workspaceID: nil,
        title: ""
      )
    )
    #expect(store.state.canvas.nodes[id: id]?.frame == expected)
    await store.finish()
  }

  @Test
  func createBoundSurfaceClearsSheetsEvenWhenItNoops() async throws {
    let store = TestStore(
      initialState: AppFeature.State(
        windowPicker: WindowPickerTarget(placement: CanvasPoint(x: 1, y: 1)),
        webAddressSheet: WebAddressTarget(placement: CanvasPoint(x: 2, y: 2))
      )
    ) {
      AppFeature()
    }
    store.exhaustivity = .off
    let address = WebAddress("https://example.com")!

    await store.send(
      .createBoundSurface(
        id: CanvasNodeID(),
        surface: .web(address),
        at: nil,
        workspaceID: nil,
        title: ""
      )
    )
    #expect(store.state.windowPicker == nil)
    #expect(store.state.webAddressSheet == nil)
    #expect(store.state.canvas.nodes.isEmpty)
    await store.finish()
  }

  @Test
  func aDuplicateIdIsANoop() async throws {
    let store = try await readyStore()
    let address = try #require(WebAddress("https://example.com"))
    let id = CanvasNodeID()
    let existing = store.state.canvas.nodes.count
    await store.send(
      .createBoundSurface(
        id: id,
        surface: .web(address),
        at: CanvasPoint(x: 10, y: 10),
        workspaceID: nil,
        title: ""
      )
    )
    await store.send(
      .createBoundSurface(
        id: id,
        surface: .web(try #require(WebAddress("https://other.example"))),
        at: CanvasPoint(x: 80, y: 80),
        workspaceID: nil,
        title: "Other"
      )
    )
    #expect(store.state.canvas.nodes.count == existing + 1)
    #expect(store.state.canvas.nodes[id: id]?.title == "example.com")
    await store.finish()
  }

  @Test
  func undoRemovesTheWholeOneShotTile() async throws {
    let store = try await readyStore()
    let address = try #require(WebAddress("https://example.com"))
    let id = CanvasNodeID()
    await store.send(
      .createBoundSurface(
        id: id,
        surface: .web(address),
        at: CanvasPoint(x: 40, y: 40),
        workspaceID: nil,
        title: ""
      )
    )
    await store.send(.undoRequested)
    #expect(store.state.canvas.nodes[id: id] == nil)
    await store.finish()
  }

  @Test
  func droppingAPageWritesTheHomepageAndHostTitle() async throws {
    let store = try await readyStore()
    let address = try #require(WebAddress("https://example.com/docs"))
    let at = CanvasPoint(x: 400, y: 300)
    let expectedFrame = CanvasFeature.placementFrame(
      size: defaultSize(for: .web),
      center: at,
      nodes: store.state.canvas.nodes,
      workspaces: store.state.canvas.workspaces
    )
    let before = store.state.canvas.nodes.count

    await store.send(.pagesDropped(addresses: [address], at: at))

    let node = try #require(store.state.canvas.nodes.last)
    #expect(store.state.canvas.nodes.count == before + 1)
    #expect(node.kind == .web)
    #expect(node.content == address.contentValue)
    #expect(node.title == "example.com")
    #expect(node.frame == expectedFrame)
    #expect(store.state.canvas.focusedNodeID == node.id)
    await store.finish()
  }

  @Test
  func droppingSeveralPagesCascadesAndUndoesAsOne() async throws {
    let store = try await readyStore()
    let first = try #require(WebAddress("https://example.com/one"))
    let second = try #require(WebAddress("https://example.com/two"))
    let at = CanvasPoint(x: 2_500, y: 2_500)
    let before = store.state.canvas.nodes.count
    let firstFrame = CanvasFeature.placementFrame(
      size: defaultSize(for: .web),
      center: at,
      nodes: store.state.canvas.nodes,
      workspaces: store.state.canvas.workspaces
    )
    let secondFrame = CanvasFeature.placementFrame(
      size: defaultSize(for: .web),
      center: CanvasPoint(
        x: at.x + CanvasFeature.multiDropCascade,
        y: at.y + CanvasFeature.multiDropCascade
      ),
      nodes: store.state.canvas.nodes,
      workspaces: store.state.canvas.workspaces,
      alsoOccupied: [firstFrame]
    )

    await store.send(.pagesDropped(addresses: [first, second], at: at))

    let added = Array(store.state.canvas.nodes.suffix(2))
    #expect(store.state.canvas.nodes.count == before + 2)
    #expect(added.map(\.content) == [first.contentValue, second.contentValue])
    #expect(added[0].frame == firstFrame)
    #expect(added[1].frame == secondFrame)
    #expect(store.state.canvas.selection.count == 2)

    await store.send(.undoRequested)
    #expect(store.state.canvas.nodes.count == before)
    #expect(store.state.canvas.nodes.last?.content != second.contentValue)
    await store.finish()
  }

  @Test
  func droppingPagesDoesNothingWithoutARoom() async throws {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off
    let address = try #require(WebAddress("https://example.com"))
    await store.send(.pagesDropped(addresses: [address], at: .zero))
    #expect(store.state.canvas.nodes.isEmpty)
    await store.finish()
  }

  @Test
  func theCreateMenuKeepsWebAndWindowIdsAndAsksWhatToBind() {
    let items = CanvasWorkspaceViewController.createMenuEntries(
      region: nil,
      isPresentingMaximize: false
    ).compactMap(\.item)
    let web = items.first { $0.id == CanvasNodeKind.web.rawValue }
    let window = items.first { $0.id == CanvasNodeKind.windowStream.rawValue }
    #expect(web?.title == "Web…")
    #expect(window?.title == "Window…")
  }
}

@Suite
@MainActor
struct CanvasUndoSessionCloseTests {
  @Test
  func onlyWebAndWindowIdsThatLeftTheSnapshotAreClosed() {
    let frame = CanvasRect(x: 0, y: 0, width: 320, height: 240)
    let kept = CanvasNode(kind: .web, title: "Keep", frame: frame)
    let gone = CanvasNode(kind: .windowStream, title: "Gone", frame: frame)
    let note = CanvasNode(kind: .note, title: "Note", frame: frame)
    let removed = CanvasUndoSessionClose.removedSurfaceIDs(
      before: [kept, gone, note],
      after: [kept, note]
    )
    #expect(removed == [gone.id])
  }

  @Test
  func splitTilesAreNotTreatedAsDeletes() {
    let frame = CanvasRect(x: 0, y: 0, width: 320, height: 240)
    let gone = CanvasNode(kind: .web, title: "Moved", frame: frame)
    let removed = CanvasUndoSessionClose.removedSurfaceIDs(
      before: [gone],
      after: [],
      ignoring: [gone.id]
    )
    #expect(removed.isEmpty)
  }

  @Test
  func aRoomSwitchLooksLikeEverySurfaceLeft() {
    let frame = CanvasRect(x: 0, y: 0, width: 320, height: 240)
    let roomA = CanvasNode(kind: .web, title: "A", frame: frame)
    let roomB = CanvasNode(kind: .web, title: "B", frame: frame)
    let removed = CanvasUndoSessionClose.removedSurfaceIDs(
      before: [roomA],
      after: [roomB]
    )
    #expect(
      removed == [roomA.id],
      "roomLoaded replaces the node set; this helper must not run there"
    )
  }

  @Test
  func closeRemovedDropsTheWebSessionThatLeft() {
    let id = CanvasNodeID()
    let node = CanvasNode(
      id: id,
      kind: .web,
      title: "Docs",
      frame: CanvasRect(x: 0, y: 0, width: 320, height: 240)
    )
    let web = WebSessionStore()
    let windows = WindowStreamSessionStore()
    let address = WebAddress("https://example.com")!
    _ = web.open(id, address: address)
    #expect(web.hasLoadedPage(for: id))

    CanvasUndoSessionClose.closeRemoved(
      before: [node],
      after: [],
      windowStreams: windows,
      webSessions: web
    )
    #expect(web.hasLoadedPage(for: id) == false)
  }
}
