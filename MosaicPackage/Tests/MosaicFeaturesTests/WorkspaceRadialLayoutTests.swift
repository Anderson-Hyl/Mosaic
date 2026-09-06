import CustomDump
import Dependencies
import Foundation
import MosaicCore
import Testing
@testable import MosaicFeatures

struct WorkspaceRadialLayoutTests {
  @Test(arguments: WorkspaceArrangement.allCases)
  func arrangementPreservesSizesAndSeparatesMembers(arrangement: WorkspaceArrangement) throws {
    let workspace = CanvasWorkspace(id: id, name: "Workspace", anchor: .zero)
    let nodes = (0..<4).map { index in
      CanvasNode(id: .init(rawValue: UUID(index)), kind: .note, title: "Member",
        frame: CanvasRect(x: 900, y: 900, width: Double(200 + index * 30), height: Double(140 + index * 20)), workspaceID: id)
    }
    let updates = try #require(WorkspaceRadialLayout.frames(workspaceID: id, nodes: nodes,
      workspaces: [workspace], arrangement: arrangement))
    expectNoDifference(updates.count, nodes.count)
    for (index, update) in updates.enumerated() {
      expectNoDifference(update.frame.size, nodes[index].frame.size)
      for other in updates.dropFirst(index + 1) { #expect(!update.frame.expanded(by: 24).intersects(other.frame)) }
      switch arrangement {
      case .left: #expect(update.frame.maxX <= -80)
      case .right: #expect(update.frame.minX >= 80)
      case .top: #expect(update.frame.maxY <= -80)
      case .bottom: #expect(update.frame.minY >= 80)
      case .radial: break
      }
    }
    var arranged = nodes
    for (index, update) in updates.enumerated() { arranged[index].frame = update.frame }
    expectNoDifference(WorkspaceRadialLayout.frames(workspaceID: id, nodes: arranged,
      workspaces: [workspace], arrangement: arrangement), [])
  }

  @MainActor @Test func arrangementMenuContainsAllDirectionsWithIcons() {
    let items = CanvasWorkspaceViewController.workspaceArrangementEntries.compactMap(\.item)
    expectNoDifference(items.map(\.id), WorkspaceArrangement.allCases.map(\.rawValue))
    #expect(items.allSatisfy { $0.systemImage != nil && !$0.title.isEmpty })
  }

  @MainActor @Test func harnessMenuReplacesRectangularLayoutsWithRadialAction() {
    let region = CanvasWorkspacePresentation(id: id, name: "Workspace",
      frame: CanvasRect(x: 0, y: 0, width: 600, height: 400))
    let items = CanvasWorkspaceViewController.createMenuEntries(region: region,
      isPresentingMaximize: false, rendererMode: .harness).compactMap(\.item)
    #expect(items.contains { $0.id == CanvasWorkspaceViewController.radialArrangementItemID })
    #expect(!items.contains { $0.id == CanvasWorkspaceViewController.layoutMenuID })
    #expect(!items.flatMap(\.submenu).compactMap(\.item).contains {
      $0.id.hasPrefix(CanvasWorkspaceViewController.layoutPrefix)
    })
    let legacy = CanvasWorkspaceViewController.createMenuEntries(region: region,
      isPresentingMaximize: false, rendererMode: .legacyRegions).compactMap(\.item)
    #expect(legacy.contains { $0.id == CanvasWorkspaceViewController.layoutMenuID })
  }

  private let id = UUID(uuidString: "00000000-0000-4000-8000-000000000911")!

  @Test(arguments: [1, 2, 8, 32])
  func radialLayoutPreservesSizesAndAvoidsMembersAndHub(count: Int) throws {
    let workspace = CanvasWorkspace(id: id, name: "Workspace", anchor: CanvasPoint(x: 90, y: -50))
    let nodes = (0..<count).map { index in
      CanvasNode(id: CanvasNodeID(rawValue: UUID(index)), kind: .note, title: "\(index)",
        frame: CanvasRect(x: 300, y: Double(index) * 400, width: 200 + Double(index % 3) * 100, height: 300),
        workspaceID: id)
    }
    let updates = try #require(WorkspaceRadialLayout.frames(workspaceID: id, nodes: nodes, workspaces: [workspace]))
    expectNoDifference(updates.map(\.id), nodes.map(\.id))
    let hub = CanvasRect(x: 50, y: -90, width: 80, height: 80)
    for (index, update) in updates.enumerated() {
      expectNoDifference(update.frame.size, nodes[index].frame.size)
      #expect(!update.frame.intersects(hub))
      for other in updates.dropFirst(index + 1) { #expect(!update.frame.expanded(by: 24).intersects(other.frame)) }
    }
    var arranged = nodes
    for (index, update) in updates.enumerated() { arranged[index].frame = update.frame }
    expectNoDifference(WorkspaceRadialLayout.frames(workspaceID: id, nodes: arranged, workspaces: [workspace]), [])
    var folded = workspace
    folded.isFolded = true
    expectNoDifference(WorkspaceRadialLayout.frames(workspaceID: id, nodes: nodes, workspaces: [folded]), updates)
  }

  @Test func occupiedDestinationExpandsRadiusAndNeverMovesFreeTiles() throws {
    let workspace = CanvasWorkspace(id: id, name: "Workspace", anchor: .zero)
    let member = CanvasNode(id: CanvasNodeID(rawValue: UUID(0)), kind: .note, title: "Member", frame: CanvasRect(x: 900, y: 900, width: 200, height: 200), workspaceID: id)
    let initial = try #require(WorkspaceRadialLayout.frames(workspaceID: id, nodes: [member], workspaces: [workspace])?.first)
    let obstacle = CanvasNode(id: CanvasNodeID(rawValue: UUID(1)), kind: .note, title: "Free", frame: initial.frame)
    let updates = try #require(WorkspaceRadialLayout.frames(workspaceID: id, nodes: [member, obstacle], workspaces: [workspace]))
    expectNoDifference(updates.map(\.id), [member.id])
    #expect(!updates[0].frame.expanded(by: 24).intersects(obstacle.frame))
    var blocked = obstacle
    blocked.frame = CanvasRect(x: -100_000, y: -100_000, width: 200_000, height: 200_000)
    expectNoDifference(WorkspaceRadialLayout.frames(workspaceID: id, nodes: [member, blocked], workspaces: [workspace]), nil)
    expectNoDifference(WorkspaceRadialLayout.frames(workspaceID: id, nodes: [member], workspaces: [workspace, workspace]), nil)
  }
}
