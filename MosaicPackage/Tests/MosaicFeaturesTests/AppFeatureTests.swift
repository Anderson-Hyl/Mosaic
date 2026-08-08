import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import IdentifiedCollections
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
struct AppFeatureTests {
  @Test
  func viewAppearanceLoadsRoomAndMarksReady() async {
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    }

    await store.send(.viewAppeared)

    await store.receive(\.roomLoaded) {
      $0.phase = .ready
      $0.roomID = UUID(0)
      $0.activeWorkspaceID = UUID(1)
      $0.canvas.nodes = demoNodes(startingAt: 2)
      $0.canvas.viewport = .default
      $0.canvas.backgroundStyle = .grid
    }
    await store.receive(\.outlineLoaded) {
      $0.outline = seededOutline()
    }
  }

  @Test
  func canvasChangesPersistAndReload() async throws {
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    }

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded) {
      $0.phase = .ready
      $0.roomID = UUID(0)
      $0.activeWorkspaceID = UUID(1)
      $0.canvas.nodes = demoNodes(startingAt: 2)
    }
    await store.receive(\.outlineLoaded) {
      $0.outline = seededOutline()
    }

    let noteID = CanvasNodeID(rawValue: UUID(2))
    let moved = CanvasRect(x: 10, y: 20, width: 240, height: 160)
    await store.send(
      .canvas(
        .nodesMoved([
          .init(id: noteID, frame: moved)
        ])
      )
    ) {
      $0.canvas.nodes[id: noteID]?.frame = moved
    }

    await store.send(.canvas(.backgroundStyleChanged(.dots))) {
      $0.canvas.backgroundStyle = .dots
    }

    await store.finish()

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.backgroundStyle == .dots)
    #expect(reloaded.nodes.first { $0.id == noteID }?.frame == moved)
  }

  @Test
  func createAndDeleteTilesPersist() async throws {
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    }
    // After seed: room=0, workspace=1, tiles=2...6 → next uuid is 7
    store.dependencies.uuid = .incrementing

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded) {
      $0.phase = .ready
      $0.roomID = UUID(0)
      $0.activeWorkspaceID = UUID(1)
      $0.canvas.nodes = demoNodes(startingAt: 2)
    }
    await store.receive(\.outlineLoaded) {
      $0.outline = seededOutline()
    }

    // uuid generator continues from 0 in TestStore unless we reset —
    // seed already consumed 0..6 in RoomStore; feature uses store.dependencies.uuid
    // which restarts for TestStore child? Actually AppFeature's @Dependency uuid
    // in createTile uses the test store's uuid which is incrementing from 0 again
    // unless shared. Suite sets incrementing; RoomStore used 0-6; createTile will
    // get next from the same generator only if shared across suite.
    // Dependencies suite trait shares state per test by default fresh each test.
    // So within this test, load used 0-6, create uses 7.

    let createdID = CanvasNodeID(rawValue: UUID(7))
    await store.send(.canvas(.createTile(kind: .note, at: nil))) {
      $0.canvas.nodes.append(
        CanvasNode(
          id: createdID,
          kind: .note,
          title: "Note",
          frame: CanvasRect(x: -120, y: -80, width: 240, height: 160)
        )
      )
      $0.canvas.selection = [createdID]
      $0.canvas.focusedNodeID = createdID
    }

    await store.send(.canvas(.deleteSelection)) {
      $0.canvas.nodes.remove(id: createdID)
      $0.canvas.selection = []
      $0.canvas.focusedNodeID = nil
    }

    await store.finish()

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.nodes.count == 5)
    #expect(!reloaded.nodes.contains(where: { $0.id == createdID }))
  }
}

private func demoNodes(startingAt index: Int) -> IdentifiedArrayOf<CanvasNode> {
  IdentifiedArray(
    uniqueElements: [
      CanvasNode(
        id: CanvasNodeID(rawValue: UUID(index)),
        kind: .note,
        title: "Vision notes",
        frame: CanvasRect(x: -220, y: -140, width: 240, height: 160),
        content: """
          Spatial workspace, local first.

          Click a note to edit it.
          """
      ),
      CanvasNode(
        id: CanvasNodeID(rawValue: UUID(index + 1)),
        kind: .terminal,
        title: "Repo shell",
        frame: CanvasRect(x: 80, y: -80, width: 320, height: 200)
      ),
      CanvasNode(
        id: CanvasNodeID(rawValue: UUID(index + 2)),
        kind: .agent,
        title: "Agent session",
        frame: CanvasRect(x: -40, y: 140, width: 280, height: 180)
      ),
      CanvasNode(
        id: CanvasNodeID(rawValue: UUID(index + 3)),
        kind: .web,
        title: "Docs",
        frame: CanvasRect(x: 320, y: 120, width: 260, height: 170)
      ),
      CanvasNode(
        id: CanvasNodeID(rawValue: UUID(index + 4)),
        kind: .placeholder,
        title: "Far tile",
        frame: CanvasRect(x: 980, y: -420, width: 220, height: 140)
      ),
    ]
  )
}

/// The outline right after the default seed: one room, one workspace, five tiles.
private func seededOutline() -> [RoomOutline] {
  [
    RoomOutline(
      id: UUID(0),
      name: "Main Room",
      workspaces: [
        WorkspaceOutline(
          id: UUID(1),
          roomID: UUID(0),
          name: "Default Workspace",
          tileCount: 0
        )
      ]
    )
  ]
}
