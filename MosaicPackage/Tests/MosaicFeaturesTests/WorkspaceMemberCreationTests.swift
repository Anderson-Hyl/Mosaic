import CustomDump
import Foundation
import MosaicCore
import Testing
@testable import MosaicFeatures

struct WorkspaceMemberCreationTests {
  private let id = UUID(uuidString: "00000000-0000-4000-8000-000000000801")!

  @Test(arguments: [CanvasNodeKind.note, .terminal, .files, .git, .agent])
  func defaultPlacementAvoidsAllMembersAndHubs(kind: CanvasNodeKind) throws {
    let workspace = CanvasWorkspace(id: id, name: "Project", anchor: .zero, isFolded: true)
    let blocker = CanvasNode(id: CanvasNodeID(rawValue: id), kind: .note, title: "Hidden",
      frame: CanvasRect(x: 80, y: -250, width: 600, height: 500), workspaceID: id)
    let other = CanvasWorkspace(id: UUID(uuidString: "00000000-0000-4000-8000-000000000802")!,
      name: "Other", anchor: CanvasPoint(x: -200, y: 0))
    let free = CanvasNode(id: CanvasNodeID(rawValue: other.id), kind: .note, title: "Free",
      frame: CanvasRect(x: -800, y: -500, width: 600, height: 1000))
    let frame = try #require(WorkspaceMemberCreation.frame(kind: kind, workspace: workspace,
      workspaces: [workspace, other], nodes: [blocker, free]))
    expectNoDifference(frame.size, defaultSize(for: kind))
    #expect(!frame.expanded(by: 20).intersects(blocker.frame))
    #expect(!frame.expanded(by: 20).intersects(free.frame))
    for anchor in [workspace, other].compactMap(\.anchor) {
      #expect(!frame.expanded(by: 20).intersects(CanvasRect(x: anchor.x - 40, y: anchor.y - 40, width: 80, height: 80)))
    }
    expectNoDifference(WorkspaceMemberCreation.frame(kind: kind, workspace: workspace,
      workspaces: [workspace, other], nodes: [blocker, free]), frame)
  }

  @Test func malformedOrUnplacedGeometryDoesNotProduceATile() {
    var workspace = CanvasWorkspace(id: id, name: "Project", anchor: nil)
    #expect(WorkspaceMemberCreation.frame(kind: .note, workspace: workspace, workspaces: [workspace], nodes: []) == nil)
    workspace.anchor = CanvasPoint(x: .infinity, y: 0)
    #expect(WorkspaceMemberCreation.frame(kind: .note, workspace: workspace, workspaces: [workspace], nodes: []) == nil)
  }
}
