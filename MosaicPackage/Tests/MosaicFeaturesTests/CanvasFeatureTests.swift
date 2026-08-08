import ComposableArchitecture
import Foundation
import MosaicCanvas
import MosaicCore
import Testing

@testable import MosaicFeatures

@MainActor
@Test
func viewportSettledUpdatesState() async {
  let store = TestStore(initialState: CanvasFeature.State(nodes: [], viewport: .default)) {
    CanvasFeature()
  }

  let viewport = CanvasViewport(center: CanvasPoint(x: 40, y: -20), zoom: 1.5)
  await store.send(.viewportSettled(viewport)) {
    $0.viewport = viewport
  }
}

@MainActor
@Test
func selectionChangedUpdatesSelection() async {
  let node = CanvasNode(
    title: "Note",
    frame: CanvasRect(x: 0, y: 0, width: 100, height: 80)
  )
  let store = TestStore(
    initialState: CanvasFeature.State(nodes: [node], selection: [])
  ) {
    CanvasFeature()
  }

  await store.send(.selectionChanged([node.id])) {
    $0.selection = [node.id]
  }
}

@MainActor
@Test
func nodesMovedUpdatesFrames() async {
  let node = CanvasNode(
    title: "Note",
    frame: CanvasRect(x: 0, y: 0, width: 100, height: 80)
  )
  let store = TestStore(
    initialState: CanvasFeature.State(nodes: [node])
  ) {
    CanvasFeature()
  }

  let moved = CanvasRect(x: 30, y: 45, width: 100, height: 80)
  await store.send(
    .nodesMoved([CanvasNodeFrameUpdate(id: node.id, frame: moved)])
  ) {
    $0.nodes[id: node.id]?.frame = moved
  }
}

@MainActor
@Test
func backgroundStyleChangedUpdatesState() async {
  let store = TestStore(
    initialState: CanvasFeature.State(nodes: [], backgroundStyle: .grid)
  ) {
    CanvasFeature()
  }

  await store.send(.backgroundStyleChanged(.dots)) {
    $0.backgroundStyle = .dots
  }

  await store.send(.backgroundStyleChanged(.blank)) {
    $0.backgroundStyle = .blank
  }
}

@MainActor
@Test
func createTileAppendsCenteredNoteAndSelectsIt() async {
  let store = TestStore(
    initialState: CanvasFeature.State(
      nodes: [],
      viewport: CanvasViewport(center: CanvasPoint(x: 100, y: 50), zoom: 1)
    )
  ) {
    CanvasFeature()
  } withDependencies: {
    $0.uuid = .incrementing
  }

  let id = CanvasNodeID(rawValue: UUID(0))
  await store.send(.createTile(kind: .note, at: nil)) {
    $0.nodes = [
      CanvasNode(
        id: id,
        kind: .note,
        title: "Note",
        frame: CanvasRect(x: -20, y: -30, width: 240, height: 160)
      )
    ]
    $0.selection = [id]
    $0.focusedNodeID = id
  }
}

@MainActor
@Test
func createTileAtWorldPointCentersOnPoint() async {
  let store = TestStore(
    initialState: CanvasFeature.State(nodes: [])
  ) {
    CanvasFeature()
  } withDependencies: {
    $0.uuid = .incrementing
  }

  let id = CanvasNodeID(rawValue: UUID(0))
  let point = CanvasPoint(x: 400, y: 200)
  await store.send(.createTile(kind: .terminal, at: point)) {
    $0.nodes = [
      CanvasNode(
        id: id,
        kind: .terminal,
        title: "Terminal",
        frame: CanvasRect(x: 240, y: 100, width: 320, height: 200)
      )
    ]
    $0.selection = [id]
    $0.focusedNodeID = id
  }
}

@MainActor
@Test
func deleteSelectionRemovesSelectedNodes() async {
  let keep = CanvasNode(
    id: CanvasNodeID(rawValue: UUID()),
    title: "Keep",
    frame: CanvasRect(x: 0, y: 0, width: 100, height: 80)
  )
  let drop = CanvasNode(
    id: CanvasNodeID(rawValue: UUID()),
    title: "Drop",
    frame: CanvasRect(x: 40, y: 40, width: 100, height: 80)
  )
  let store = TestStore(
    initialState: CanvasFeature.State(
      nodes: [keep, drop],
      selection: [drop.id],
      focusedNodeID: drop.id
    )
  ) {
    CanvasFeature()
  }

  await store.send(.deleteSelection) {
    $0.nodes = [keep]
    $0.selection = []
    $0.focusedNodeID = nil
  }
}
