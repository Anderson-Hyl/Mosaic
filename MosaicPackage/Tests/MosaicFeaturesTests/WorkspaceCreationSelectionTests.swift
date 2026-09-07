import CustomDump
import Foundation
import MosaicCore
import Testing
@testable import MosaicFeatures

struct WorkspaceCreationSelectionTests {
  @Test func quickCreationDefaultsUseCommonDirectoryAndAvailableSuffix() {
    let node = CanvasNode(kind: .note, title: "Note", frame: .zero)
    let a = UUID(uuidString: "00000000-0000-4000-8000-000000000711")!
    let b = UUID(uuidString: "00000000-0000-4000-8000-000000000712")!
    let workspaces = [CanvasWorkspace(id: a, name: "Project"), CanvasWorkspace(id: b, name: "Project 2")]
    let common = WorkspaceQuickCreation.defaults(nodes: [node], workspaces: workspaces, roomDirectory: "/tmp/Project")
    expectNoDifference(common.name, "Project 3")
    expectNoDifference(common.directory, "/tmp/Project")
    let fallback = WorkspaceQuickCreation.defaults(nodes: [node], workspaces: workspaces, roomDirectory: nil)
    expectNoDifference(fallback.name, "New Workspace")
    #expect(fallback.directory == nil)
    let pinned = CanvasNode(kind: .files, title: "Files", frame: .zero,
      content: FilesTileConfiguration(rootPath: "/tmp/Other").contentValue)
    let mixed = WorkspaceQuickCreation.defaults(nodes: [node, pinned], workspaces: workspaces, roomDirectory: "/tmp/Project")
    expectNoDifference(mixed.name, "New Workspace")
    expectNoDifference(mixed.directory, "/tmp/Project")
  }

  @Test func classifiesEmptyFreeExistingMixedAndInvalidSelection() {
    let a = UUID(uuidString: "00000000-0000-4000-8000-000000000701")!
    let b = UUID(uuidString: "00000000-0000-4000-8000-000000000702")!
    let free = CanvasNode(kind: .note, title: "Free", frame: .zero)
    let member = CanvasNode(kind: .note, title: "A", frame: .zero, workspaceID: a)
    let sibling = CanvasNode(kind: .note, title: "Also A", frame: .zero, workspaceID: a)
    let other = CanvasNode(kind: .note, title: "B", frame: .zero, workspaceID: b)
    let nodes = [free, member, sibling, other]
    func resolve(_ ids: Set<CanvasNodeID>) -> WorkspaceCreationSelection {
      .resolve(selection: ids, nodes: nodes, workspaceIDs: [a, b])
    }
    expectNoDifference(resolve([]), .empty)
    expectNoDifference(resolve([free.id]), .free)
    expectNoDifference(resolve([member.id, sibling.id]), .existing(a))
    expectNoDifference(resolve([free.id, member.id]), .mixed)
    expectNoDifference(resolve([member.id, other.id]), .mixed)
    let missing = CanvasNodeID(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000799")!)
    expectNoDifference(resolve([free.id, missing]), .invalid)
    expectNoDifference(WorkspaceCreationSelection.resolve(selection: [member.id], nodes: nodes,
      workspaceIDs: [b]), .invalid)
  }
}
