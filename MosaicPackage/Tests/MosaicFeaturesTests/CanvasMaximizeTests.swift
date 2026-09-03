import ComposableArchitecture
import Foundation
import MosaicCore
import Testing

@testable import MosaicFeatures

/// Fullscreen is runtime presentation state: these actions only ever set and
/// clear ids, and none of them touch geometry or trigger a save — that is the
/// invariant the canvas relies on to restore for free.
@MainActor
struct CanvasMaximizeTests {
  private func placedRegion(name: String = "API") -> CanvasWorkspacePresentation {
    CanvasWorkspacePresentation(
      id: UUID(),
      name: name,
      frame: CanvasRect(x: 0, y: 0, width: 400, height: 300)
    )
  }

  @Test func toggleRegionMaximizedTogglesThePresentation() async {
    let region = placedRegion()
    let store = TestStore(initialState: CanvasFeature.State(workspaces: [region])) {
      CanvasFeature()
    }

    await store.send(.toggleRegionMaximized(region.id)) {
      $0.maximizedRegionID = region.id
    }
    await store.send(.toggleRegionMaximized(region.id)) {
      $0.maximizedRegionID = nil
    }
  }

  @Test func maximizingATileInsideAFullscreenWorkspaceNestsAndUnwindsByLevel() async {
    let region = placedRegion()
    let node = CanvasNode(
      kind: .terminal,
      title: "Shell",
      frame: CanvasRect(x: 20, y: 60, width: 200, height: 150)
    )
    let store = TestStore(
      initialState: CanvasFeature.State(nodes: [node], workspaces: [region])
    ) {
      CanvasFeature()
    }

    await store.send(.toggleRegionMaximized(region.id)) {
      $0.maximizedRegionID = region.id
    }
    await store.send(.toggleMaximized(node.id)) {
      $0.maximizedNodeID = node.id
      $0.focusedNodeID = node.id
      $0.selection = [node.id]
    }
    // The tile's restore backs out one level: to the fullscreen workspace.
    await store.send(.toggleMaximized(node.id)) {
      $0.maximizedNodeID = nil
    }
    // Esc or the canvas preview: all the way back.
    await store.send(.exitMaximized) {
      $0.maximizedRegionID = nil
    }
  }

  @Test func unplacingTheFullscreenRegionEndsThePresentation() async {
    var region = placedRegion()
    let store = TestStore(initialState: CanvasFeature.State(workspaces: [region])) {
      CanvasFeature()
    }

    await store.send(.toggleRegionMaximized(region.id)) {
      $0.maximizedRegionID = region.id
    }

    region.frame = .zero
    let unplaced = region
    await store.send(.regionsChanged([unplaced])) {
      $0.workspaces = [unplaced]
      $0.maximizedRegionID = nil
    }
  }

  /// Working inside the fullscreen workspace — focusing one tile, then another
  /// — must not end the presentation; that is the whole point of the mode.
  @Test func focusingTilesStaysFullscreen() async {
    let region = placedRegion()
    let node = CanvasNode(
      kind: .note,
      title: "Note",
      frame: CanvasRect(x: 20, y: 60, width: 200, height: 150)
    )
    let store = TestStore(
      initialState: CanvasFeature.State(nodes: [node], workspaces: [region])
    ) {
      CanvasFeature()
    }

    await store.send(.toggleRegionMaximized(region.id)) {
      $0.maximizedRegionID = region.id
    }
    await store.send(.focusNode(node.id)) {
      $0.focusedNodeID = node.id
      $0.selection = [node.id]
    }
    await store.send(.focusNode(nil)) {
      $0.focusedNodeID = nil
    }
  }
}
