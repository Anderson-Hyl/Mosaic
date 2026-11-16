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
      $0.roomID = Room.lobbyID
      $0.roomName = Room.lobbyName
      $0.isLobby = true
      $0.activeWorkspaceID = nil
      $0.canvas.viewport = .default
      $0.canvas.backgroundStyle = .grid
    }
    await store.receive(\.soundtrackLoaded)
    await store.receive(\.tasksLoaded)
    await store.receive(\.outlineLoaded) {
      $0.outline = [
        RoomOutline(
          id: Room.lobbyID,
          name: Room.lobbyName,
          isLobby: true,
          lastOpenedAt: Date(timeIntervalSince1970: 1_700_000_000),
          workspaces: []
        )
      ]
    }
  }

  @Test
  func canvasChangesPersistAndReload() async throws {
    _ = try await RoomStore.seedDemoRoom()
    let store = TestStore(initialState: AppFeature.State()) {
      AppFeature()
    }

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded) {
      $0.phase = .ready
      $0.roomID = UUID(0)
      $0.roomName = "Main Room"
      $0.activeWorkspaceID = UUID(1)
      $0.canvas.nodes = demoNodes(startingAt: 2)
      $0.canvas.workspaces = seededRegions()
      $0.activeWorkspaceDirectory = seededDirectory
      $0.roomDirectory = seededDirectory
    }
    await store.receive(\.soundtrackLoaded)
    await store.receive(\.tasksLoaded)
    await store.receive(\.outlineLoaded) {
      $0.outline = seededOutline(includingLobby: true)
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
      // The edit lands in the undo history first, as the state to step back to.
      $0.undoStack = [
        CanvasMemento(nodes: demoNodes(startingAt: 2), workspaces: seededRegions())
      ]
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
    store.dependencies.uuid = .incrementing

    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded) {
      $0.phase = .ready
      $0.roomID = Room.lobbyID
      $0.roomName = Room.lobbyName
      $0.isLobby = true
      $0.activeWorkspaceID = nil
      $0.canvas.viewport = .default
      $0.canvas.backgroundStyle = .grid
    }
    await store.receive(\.soundtrackLoaded)
    await store.receive(\.tasksLoaded)
    await store.receive(\.outlineLoaded) {
      $0.outline = [
        RoomOutline(
          id: Room.lobbyID,
          name: Room.lobbyName,
          isLobby: true,
          lastOpenedAt: Date(timeIntervalSince1970: 1_700_000_000),
          workspaces: []
        )
      ]
    }

    let createdID = CanvasNodeID(rawValue: UUID(0))
    let createdNode = CanvasNode(
      id: createdID,
      kind: .note,
      title: "Note",
      frame: CanvasRect(x: -120, y: -80, width: 240, height: 160)
    )
    await store.send(.canvas(.createTile(kind: .note, at: nil))) {
      $0.undoStack = [
        CanvasMemento(nodes: [], workspaces: [])
      ]
      $0.canvas.nodes.append(createdNode)
      $0.canvas.selection = [createdID]
      $0.canvas.focusedNodeID = createdID
    }

    await store.send(.canvas(.deleteSelection)) {
      $0.undoStack.append(
        CanvasMemento(nodes: [createdNode], workspaces: [])
      )
      $0.undoToast = UndoToast(message: "Deleted “Note”")
      $0.canvas.nodes.remove(id: createdID)
      $0.canvas.selection = []
      $0.canvas.focusedNodeID = nil
    }

    await store.finish()

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.nodes.isEmpty)
    #expect(!reloaded.nodes.contains(where: { $0.id == createdID }))
  }
}

private func demoNodes(startingAt index: Int) -> IdentifiedArrayOf<CanvasNode> {
  let region = CanvasRect(x: 40, y: -200, width: 660, height: 380)
  let slots = WorkspaceLayout.halves.slots(in: region)
  return IdentifiedArray(
    uniqueElements: [
      CanvasNode(
        id: CanvasNodeID(rawValue: UUID(index)),
        kind: .note,
        title: "Readme",
        frame: slots[0],
        content: """
          This note sits inside the Project workspace.

          Drag it out and it becomes free; drag a tile in and it snaps to a slot.
          """,
        workspaceID: UUID(1)
      ),
      CanvasNode(
        id: CanvasNodeID(rawValue: UUID(index + 1)),
        kind: .terminal,
        title: "Repo shell",
        frame: slots[1],
        workspaceID: UUID(1)
      ),
      CanvasNode(
        id: CanvasNodeID(rawValue: UUID(index + 2)),
        kind: .note,
        title: "Scratch",
        frame: CanvasRect(x: -360, y: -160, width: 260, height: 180),
        content: "A free tile: it belongs to the room, not to any workspace."
      ),
      CanvasNode(
        id: CanvasNodeID(rawValue: UUID(index + 3)),
        kind: .placeholder,
        title: "Far tile",
        frame: CanvasRect(x: -360, y: 80, width: 220, height: 140)
      ),
    ]
  )
}

/// The outline right after the default seed: one room, one workspace with two
/// tiles, and two free tiles listed on the room.
private func seededOutline(includingLobby: Bool = false) -> [RoomOutline] {
  let main = RoomOutline(
    id: UUID(0),
    name: "Main Room",
    directoryPath: seededDirectory,
    lastOpenedAt: Date(timeIntervalSince1970: 1_700_000_000),
    workspaces: [
      WorkspaceOutline(
        id: UUID(1),
        roomID: UUID(0),
        name: "Project",
        directoryPath: FileManager.default.homeDirectoryForCurrentUser.path,
        anchor: CanvasPoint(x: 370, y: -10),
        tileCount: 2
      )
    ],
    freeTiles: [
      FreeTileOutline(id: UUID(4), title: "Scratch", kind: .note),
      FreeTileOutline(id: UUID(5), title: "Far tile", kind: .placeholder),
    ]
  )
  if includingLobby {
    return [
      RoomOutline(id: Room.lobbyID, name: Room.lobbyName, isLobby: true, workspaces: []),
      main,
    ]
  }
  return [main]
}

private let seededDirectory = FileManager.default.homeDirectoryForCurrentUser.path

/// The one region the seed places on the canvas.
private func seededRegions() -> [CanvasWorkspacePresentation] {
  [
    CanvasWorkspacePresentation(
      id: UUID(1),
      name: "Project",
      directoryPath: seededDirectory,
      anchor: CanvasPoint(x: 370, y: -10),
      frame: CanvasRect(x: 40, y: -200, width: 660, height: 380),
      layout: .halves
    )
  ]
}
