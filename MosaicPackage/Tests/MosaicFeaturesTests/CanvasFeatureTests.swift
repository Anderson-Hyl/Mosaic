import ComposableArchitecture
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
