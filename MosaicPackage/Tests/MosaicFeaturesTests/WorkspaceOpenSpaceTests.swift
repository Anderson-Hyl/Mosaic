import ComposableArchitecture
import CustomDump
import Foundation
import MosaicCore
import MosaicCanvas
import Testing
@testable import MosaicFeatures

@MainActor
struct WorkspaceOpenSpaceTests {
  private let id = UUID(uuidString: "00000000-0000-4000-8000-000000000821")!
  private let otherID = UUID(uuidString: "00000000-0000-4000-8000-000000000822")!

  @Test func entryPointsResolveHarnessWithoutChangingLegacyOrTileTargets() {
    expectNoDifference(CanvasWorkspaceViewController.openSpaceTarget(.region(id), rendererMode: .harness), .workspace(id))
    expectNoDifference(CanvasWorkspaceViewController.openSpaceTarget(.region(id), rendererMode: .legacyRegions), .region(id))
    let nodes = OpenSpaceTarget.nodes([CanvasNodeID(rawValue: id)])
    expectNoDifference(CanvasWorkspaceViewController.openSpaceTarget(nodes, rendererMode: .harness), nodes)
  }

  @Test(arguments: [false, true])
  func wholeGroupBoundsIncludeDistantAndHiddenMembers(isFolded: Bool) throws {
    let workspace = CanvasWorkspacePresentation(workspace: CanvasWorkspace(id: id, name: "Group",
      anchor: .zero, isFolded: isFolded), frame: CanvasRect(x: -10, y: -10, width: 20, height: 20))
    let other = CanvasWorkspacePresentation(workspace: CanvasWorkspace(id: otherID, name: "Other",
      anchor: CanvasPoint(x: 3000, y: 0)), frame: CanvasRect(x: -10000, y: -10000, width: 20000, height: 20000))
    let member = CanvasNode(id: CanvasNodeID(rawValue: id), title: "Distant",
      frame: CanvasRect(x: 1000, y: 100, width: 160, height: 100), workspaceID: id)
    let free = CanvasNode(id: CanvasNodeID(rawValue: otherID), title: "Free",
      frame: CanvasRect(x: 1050, y: 100, width: 160, height: 100))
    let geometry = try #require(WorkspaceOpenSpace(id: id, nodes: [member, free], workspaces: [workspace, other]))
    #expect(!geometry.isClear)
    expectNoDifference(geometry.bounds.union(member.frame), geometry.bounds)
    let move = try #require(geometry.relocation())
    let delta = CanvasPoint(x: move.newBounds.minX - move.oldBounds.minX, y: move.newBounds.minY - move.oldBounds.minY)
    expectNoDifference(move.nodeUpdates, [.init(id: member.id, frame: member.frame.offset(by: delta))])
    expectNoDifference(move.regionAnchor, delta)
    expectNoDifference(move.regionFrame, workspace.frame.offset(by: delta))
    #expect(move.regionAnchor != move.newBounds.center)
    #expect(!move.newBounds.expanded(by: 20).intersects(free.frame))
  }

  @Test func emptyWorkspaceMovesItsAnchorWithoutInventingACompatibilityRectangle() throws {
    let workspace = CanvasWorkspacePresentation(workspace: CanvasWorkspace(id: id, name: "Empty", anchor: .zero), frame: .zero)
    let other = CanvasWorkspacePresentation(workspace: CanvasWorkspace(id: otherID, name: "Other", anchor: .zero), frame: .zero)
    let geometry = try #require(WorkspaceOpenSpace(id: id, nodes: [], workspaces: [workspace, other]))
    let move = try #require(geometry.relocation())
    #expect(move.nodeUpdates.isEmpty)
    expectNoDifference(move.regionFrame, .zero)
    #expect(move.regionAnchor != .zero)
    #expect(!move.newBounds.expanded(by: 20).intersects(geometry.obstacles[0]))
  }

  @Test func clearAndInvalidSubjectsDoNotMove() throws {
    let workspace = CanvasWorkspacePresentation(workspace: CanvasWorkspace(id: id, name: "Empty", anchor: .zero), frame: .zero)
    let clear = try #require(WorkspaceOpenSpace(id: id, nodes: [], workspaces: [workspace]))
    #expect(clear.isClear)
    #expect(clear.relocation() == nil)
    #expect(WorkspaceOpenSpace(id: otherID, nodes: [], workspaces: [workspace]) == nil)
    #expect(WorkspaceOpenSpace(id: id, nodes: [], workspaces: [workspace, workspace]) == nil)
    var malformed = workspace
    malformed.anchor = CanvasPoint(x: .infinity, y: 0)
    #expect(WorkspaceOpenSpace(id: id, nodes: [], workspaces: [malformed]) == nil)
  }

  @Test func reducerTranslatesAnchorAndAllMembersWithoutResizing() async throws {
    let workspace = CanvasWorkspacePresentation(workspace: CanvasWorkspace(id: id, name: "Group",
      anchor: .zero, isFolded: true), frame: CanvasRect(x: -10, y: -10, width: 20, height: 20))
    let member = CanvasNode(id: CanvasNodeID(rawValue: id), title: "Distant",
      frame: CanvasRect(x: 1000, y: 100, width: 160, height: 100), workspaceID: id)
    let free = CanvasNode(id: CanvasNodeID(rawValue: otherID), title: "Free", frame: member.frame)
    let store = TestStore(initialState: CanvasFeature.State(nodes: [member, free], workspaces: [workspace])) { CanvasFeature() }
    let move = try #require(CanvasFeature.openSpaceRelocation(nodes: store.state.nodes,
      workspaces: store.state.workspaces, target: .workspace(id)))
    await store.send(.moveToOpenSpace(.workspace(id))) {
      $0.nodes[id: member.id]?.frame = move.nodeUpdates[0].frame
      $0.workspaces[0].frame = move.regionFrame!
      $0.workspaces[0].anchor = move.regionAnchor
    }
    await store.finish()
  }
}
