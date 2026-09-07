import ComposableArchitecture
import Foundation
import MosaicCore
import Testing

@testable import MosaicFeatures

@MainActor
struct CanvasMaximizeTests {
  @Test func toggleMaximizedTogglesThePresentation() async {
    let node = CanvasNode(
      kind: .terminal,
      title: "Shell",
      frame: CanvasRect(x: 20, y: 60, width: 200, height: 150)
    )
    let store = TestStore(initialState: CanvasFeature.State(nodes: [node])) {
      CanvasFeature()
    }

    await store.send(.toggleMaximized(node.id)) {
      $0.maximizedNodeID = node.id
      $0.focusedNodeID = node.id
      $0.selection = [node.id]
    }
    await store.send(.toggleMaximized(node.id)) {
      $0.maximizedNodeID = nil
    }
  }

  @Test func exitMaximizedClearsTilePresentation() async {
    let node = CanvasNode(
      kind: .note,
      title: "Note",
      frame: CanvasRect(x: 20, y: 60, width: 200, height: 150)
    )
    let store = TestStore(initialState: CanvasFeature.State(nodes: [node])) {
      CanvasFeature()
    }

    await store.send(.toggleMaximized(node.id)) {
      $0.maximizedNodeID = node.id
      $0.focusedNodeID = node.id
      $0.selection = [node.id]
    }
    await store.send(.exitMaximized) {
      $0.maximizedNodeID = nil
    }
  }

  @Test func focusingAnotherTileEndsMaximize() async {
    let first = CanvasNode(
      kind: .note,
      title: "One",
      frame: CanvasRect(x: 20, y: 60, width: 200, height: 150)
    )
    let second = CanvasNode(
      kind: .note,
      title: "Two",
      frame: CanvasRect(x: 240, y: 60, width: 200, height: 150)
    )
    let store = TestStore(initialState: CanvasFeature.State(nodes: [first, second])) {
      CanvasFeature()
    }

    await store.send(.toggleMaximized(first.id)) {
      $0.maximizedNodeID = first.id
      $0.focusedNodeID = first.id
      $0.selection = [first.id]
    }
    await store.send(.focusNode(second.id)) {
      $0.focusedNodeID = second.id
      $0.selection = [second.id]
      $0.maximizedNodeID = nil
    }
  }
}
