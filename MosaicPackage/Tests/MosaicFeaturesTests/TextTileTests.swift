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
struct TextTileTests {
  private func readyStore() async throws -> TestStoreOf<AppFeature> {
    _ = try await RoomStore.seedDemoRoom()
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    } withDependencies: {
      $0.continuousClock = ImmediateClock()
    }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)
    return store
  }

  @Test
  func aFreshTextTileUsesAFixedEditWidthAndIsNamedText() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.createTile(kind: .text, at: CanvasPoint(x: 2_000, y: 2_000))))
    let nodeID = try #require(store.state.canvas.selection.first)
    let node = try #require(store.state.canvas.nodes[id: nodeID])
    #expect(node.title == "Text")
    #expect(node.kind.isSelfTitling)
    #expect(node.kind.hasEditableBody)
    #expect(node.kind.occupiesLayoutSlot == false)
    #expect(node.frame.size == TextTileMetrics.defaultSize)
    await store.finish()
  }

  @Test
  func typingKeepsWidthAndGrowsHeight() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.createTile(kind: .text, at: CanvasPoint(x: 2_000, y: 2_000))))
    let nodeID = try #require(store.state.canvas.selection.first)
    let created = try #require(store.state.canvas.nodes[id: nodeID]?.frame)

    await store.send(.canvas(.nodeContentChanged(nodeID, "sds")))
    #expect(store.state.canvas.nodes[id: nodeID]?.title == "sds")
    #expect(store.state.canvas.nodes[id: nodeID]?.frame.width == created.width)

    let wrapped = String(repeating: "word ", count: 24)
    await store.send(.canvas(.nodeContentChanged(nodeID, wrapped)))
    let grown = try #require(store.state.canvas.nodes[id: nodeID]?.frame)
    #expect(grown.width == created.width)
    #expect(grown.height > created.height)
    await store.finish()
  }

  @Test
  func aUserChosenWidthIsKeptWhenHeightFits() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.createTile(kind: .text, at: CanvasPoint(x: 2_000, y: 2_000))))
    let nodeID = try #require(store.state.canvas.selection.first)
    let wide = CanvasRect(x: 2_000, y: 2_000, width: 280, height: 38)
    await store.send(
      .canvas(.nodesMoved([CanvasNodeFrameUpdate(id: nodeID, frame: wide)]))
    )

    await store.send(.canvas(.nodeContentChanged(nodeID, "Hello\nthere\nfriend")))
    let frame = try #require(store.state.canvas.nodes[id: nodeID]?.frame)
    #expect(frame.width == 280)
    #expect(frame.height > 38)
    await store.finish()
  }

  @Test
  func aTextTileDoesNotTakeALayoutSlot() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)
    let region = try #require(store.state.canvas.workspaces.first { $0.id == workspaceID })
    let before = store.state.canvas.nodes.filter {
      region.contains($0.frame) && $0.kind.occupiesLayoutSlot
    }.map(\.frame)

    await store.send(.canvas(.createTile(kind: .text, at: region.frame.center)))
    let nodeID = try #require(store.state.canvas.selection.first)
    let text = try #require(store.state.canvas.nodes[id: nodeID])
    #expect(region.contains(text.frame))
    #expect(
      WorkspaceLayout.halves.slots(in: region.frame).contains(text.frame) == false,
      "a label keeps its own size inside a laid-out workspace"
    )
    let after = store.state.canvas.nodes.filter {
      region.contains($0.frame) && $0.kind.occupiesLayoutSlot
    }.map(\.frame)
    #expect(after == before)
    await store.finish()
  }

  @Test
  func pickingFillIgnoresTextTilesWhenCountingSlots() async throws {
    let store = try await readyStore()
    let workspaceID = try #require(store.state.activeWorkspaceID)
    let region = try #require(store.state.canvas.workspaces.first { $0.id == workspaceID })
    let extras = store.state.canvas.nodes.filter { region.contains($0.frame) }
    for node in extras.dropFirst() {
      await store.send(
        .canvas(
          .nodesMoved([
            CanvasNodeFrameUpdate(
              id: node.id,
              frame: node.frame.offset(by: CanvasPoint(x: 2_000, y: 0))
            )
          ])
        )
      )
    }
    await store.send(.canvas(.createTile(kind: .text, at: region.frame.center)))
    await store.send(.canvas(.regionLayoutChanged(id: workspaceID, layout: .fill)))
    #expect(
      store.state.canvas.workspaces.first { $0.id == workspaceID }?.layout == .fill,
      "one panel tile plus a label still fills"
    )
    await store.finish()
  }

  @Test
  func theCreateMenuOffersText() {
    let ids = CanvasWorkspaceViewController.createMenuEntries(
      region: nil,
      isPresentingMaximize: false
    ).compactMap(\.item?.id)
    #expect(ids.contains(CanvasNodeKind.text.rawValue))
  }

  @Test
  func agentsCanWriteATextBody() async throws {
    let store = try await readyStore()
    await store.send(.canvas(.createTile(kind: .text, at: CanvasPoint(x: 2_000, y: 2_000))))
    let nodeID = try #require(store.state.canvas.selection.first)

    await store.send(.agent(.updateTile(id: nodeID, title: nil, content: "Ship it")))
    #expect(store.state.canvas.nodes[id: nodeID]?.content == "Ship it")
    #expect(store.state.canvas.nodes[id: nodeID]?.title == "Ship it")
    await store.finish()
  }
}
