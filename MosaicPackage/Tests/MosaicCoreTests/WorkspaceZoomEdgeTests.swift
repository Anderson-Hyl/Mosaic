import Foundation
import CustomDump
import Testing
@testable import MosaicCore

struct WorkspaceZoomEdgeTests {
  private let id = UUID(uuidString: "00000000-0000-4000-8000-000000000961")!

  @Test(arguments: [0.1, 0.2, 0.27])
  func entryUsesScreenDistanceAndExitDoesNotHideOffscreenMembers(zoom: Double) {
    var policy = WorkspaceZoomAggregation()
    policy.update(zoom: zoom)
    let visible = CanvasRect(x: 0, y: 0, width: 800 / zoom, height: 600 / zoom)
    var previous: Set<UUID> = []
    // Enter at 40pt, retain through edge jitter, exit immediately offscreen,
    // then require the full entry buffer again rather than toggling at zero.
    for (distance, expected) in [(39.0, false), (40, true), (1, true),
      (-1, false), (1, false), (39, false), (40, true)] {
      let workspace = CanvasWorkspace(id: id, name: "Edge",
        anchor: CanvasPoint(x: distance / zoom, y: 300 / zoom))
      previous = policy.workspaceIDs(workspaces: [workspace], nodes: [], visibleWorld: visible,
        protectedNodeIDs: [], zoom: zoom, previouslyAggregatedIDs: previous)
      expectNoDifference(previous, expected ? [id] : [])
    }
  }

  @Test func retentionCannotOverrideProtectionRemovalOrZoomExit() {
    var policy = WorkspaceZoomAggregation()
    policy.update(zoom: 0.2)
    let workspace = CanvasWorkspace(id: id, name: "Edge", anchor: .zero)
    let node = CanvasNode(id: CanvasNodeID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000962")!),
      kind: .note, title: "Protected", frame: .zero, workspaceID: id)
    let visible = CanvasRect(x: -500, y: -500, width: 1000, height: 1000)
    expectNoDifference(policy.workspaceIDs(workspaces: [workspace], nodes: [node], visibleWorld: visible,
      protectedNodeIDs: [node.id], zoom: 0.2, previouslyAggregatedIDs: [id]), [])
    expectNoDifference(policy.workspaceIDs(workspaces: [], nodes: [], visibleWorld: visible,
      protectedNodeIDs: [], zoom: 0.2, previouslyAggregatedIDs: [id]), [])
    policy.update(zoom: 0.4)
    expectNoDifference(policy.workspaceIDs(workspaces: [workspace], nodes: [], visibleWorld: visible,
      protectedNodeIDs: [], zoom: 0.4, previouslyAggregatedIDs: [id]), [])
  }
}
