import Foundation
import MosaicCore
import Testing

@testable import MosaicCanvas

@Suite
struct SceneDiffTests {
  private func node(
    _ id: UUID,
    x: Double,
    y: Double = 0,
    width: Double = 100,
    height: Double = 80
  ) -> CanvasNode {
    CanvasNode(
      id: CanvasNodeID(rawValue: id),
      kind: .note,
      title: "n",
      frame: CanvasRect(x: x, y: y, width: width, height: height)
    )
  }

  private func workspace(
    _ id: UUID,
    x: Double,
    y: Double = 0,
    width: Double = 240,
    height: Double = 180
  ) -> CanvasWorkspaceRegion {
    CanvasWorkspaceRegion(
      id: id,
      name: "w",
      frame: CanvasRect(x: x, y: y, width: width, height: height)
    )
  }

  @Test
  func emptyWhenIdentical() {
    let a = UUID()
    let b = UUID()
    let nodes = [node(a, x: 0), node(b, x: 10)]
    let workspaces = [workspace(a, x: 0)]
    let diff = SceneDiff.diff(
      from: nodes,
      to: nodes,
      fromWorkspaces: workspaces,
      toWorkspaces: workspaces
    )
    #expect(diff.isEmpty)
    #expect(!diff.hasNodeChanges)
    #expect(!diff.hasWorkspaceGeometryChanges)
  }

  @Test
  func detectsInsertsRemovesAndMoves() {
    let kept = UUID()
    let gone = UUID()
    let added = UUID()
    let old = [node(kept, x: 0), node(gone, x: 20)]
    let new = [node(kept, x: 40), node(added, x: 80)]

    let diff = SceneDiff.diff(from: old, to: new)
    #expect(diff.insertedNodeIDs == [CanvasNodeID(rawValue: added)])
    #expect(diff.removedNodeIDs == [CanvasNodeID(rawValue: gone)])
    #expect(diff.movedNodeIDs == [CanvasNodeID(rawValue: kept)])
  }

  @Test
  func titleChangeWithoutFrameIsNotAMove() {
    let id = UUID()
    var old = node(id, x: 0)
    var new = node(id, x: 0)
    old.title = "Before"
    new.title = "After"
    let diff = SceneDiff.diff(from: [old], to: [new])
    #expect(diff.isEmpty)
  }

  @Test
  func workspacePlateGeometry() {
    let kept = UUID()
    let gone = UUID()
    let added = UUID()
    let old = [workspace(kept, x: 0), workspace(gone, x: 300)]
    let new = [workspace(kept, x: 50), workspace(added, x: 600)]

    let diff = SceneDiff.diff(
      from: [],
      to: [],
      fromWorkspaces: old,
      toWorkspaces: new
    )
    #expect(diff.insertedWorkspaceIDs == [added])
    #expect(diff.removedWorkspaceIDs == [gone])
    #expect(diff.movedWorkspaceIDs == [kept])
    #expect(diff.hasWorkspaceGeometryChanges)
    #expect(!diff.hasNodeChanges)
  }

  @Test
  func aRoomSwitchWithTilesOnBothSidesIsAFullReplace() {
    let gone = UUID()
    let added = UUID()
    let diff = SceneDiff.diff(from: [node(gone, x: 0)], to: [node(added, x: 40)])
    #expect(
      diff.isFullSceneReplace(incomingNodeIDs: [CanvasNodeID(rawValue: added)])
    )
  }

  @Test
  func emptyingTheCanvasIsAFullReplace() {
    let gone = UUID()
    let diff = SceneDiff.diff(from: [node(gone, x: 0)], to: [])
    #expect(diff.isFullSceneReplace(incomingNodeIDs: []))
  }

  @Test
  func deletingOneTileAmongOthersIsNotAFullReplace() {
    let kept = UUID()
    let gone = UUID()
    let diff = SceneDiff.diff(
      from: [node(kept, x: 0), node(gone, x: 20)],
      to: [node(kept, x: 0)]
    )
    #expect(
      !diff.isFullSceneReplace(incomingNodeIDs: [CanvasNodeID(rawValue: kept)])
    )
  }

  @Test
  func layoutUpdateMarksEveryMovedTile() {
    let a = UUID()
    let b = UUID()
    let old = [node(a, x: 0), node(b, x: 100)]
    let new = [node(a, x: 10), node(b, x: 200)]
    let diff = SceneDiff.diff(from: old, to: new)
    #expect(
      diff.movedNodeIDs
        == [CanvasNodeID(rawValue: a), CanvasNodeID(rawValue: b)]
    )
    #expect(diff.insertedNodeIDs.isEmpty)
    #expect(diff.removedNodeIDs.isEmpty)
  }

  @Test
  func explicitMembershipAndAnchorChangesAreIndependentSceneSignals() {
    let nodeID = UUID()
    let firstWorkspaceID = UUID()
    let secondWorkspaceID = UUID()
    var oldNode = node(nodeID, x: 10)
    oldNode.workspaceID = firstWorkspaceID
    var newNode = oldNode
    newNode.workspaceID = secondWorkspaceID

    var oldWorkspace = workspace(firstWorkspaceID, x: 0)
    oldWorkspace.anchor = CanvasPoint(x: 120, y: 90)
    var newWorkspace = oldWorkspace
    newWorkspace.anchor = CanvasPoint(x: 320, y: 290)

    let diff = SceneDiff.diff(
      from: [oldNode],
      to: [newNode],
      fromWorkspaces: [oldWorkspace],
      toWorkspaces: [newWorkspace]
    )
    #expect(diff.membershipChangedNodeIDs == [CanvasNodeID(rawValue: nodeID)])
    #expect(diff.movedNodeIDs.isEmpty, "membership changes do not move a tile")
    #expect(diff.movedWorkspaceIDs == [firstWorkspaceID])
    #expect(diff.hasNodeChanges)
    #expect(diff.hasWorkspaceGeometryChanges)
  }
}
