import Foundation
import Testing

@testable import MosaicCore

@Suite("Workspace membership data truth")
struct WorkspaceMembershipTests {
  @Test
  func canvasNodeDefaultsToFreeAndCopiesItsExplicitMembership() {
    let id = UUID(uuidString: "00000000-0000-0000-0000-000000000101")!
    let workspaceID = UUID(uuidString: "00000000-0000-0000-0000-000000000102")!
    let frame = CanvasRect(x: 700, y: -50, width: 220, height: 140)
    let free = CanvasNode(id: CanvasNodeID(rawValue: id), title: "Free", frame: frame)
    #expect(free.workspaceID == nil)

    var member = free
    member.workspaceID = workspaceID
    let copy = member
    #expect(copy.workspaceID == workspaceID)
    #expect(copy.frame == frame)
    #expect(copy.id == member.id)
  }

  @Test
  func workspaceShortcutNamespaceIsIndependentAndBounded() {
    #expect(CanvasWorkspace.isValidShortcut(nil))
    #expect(CanvasWorkspace.isValidShortcut(0))
    #expect(CanvasWorkspace.isValidShortcut(9))
    #expect(!CanvasWorkspace.isValidShortcut(-1))
    #expect(!CanvasWorkspace.isValidShortcut(10))
    #expect(CanvasNode.shortcutDigits == 1...9)
    #expect(CanvasWorkspace.shortcutDigits == 0...9)
  }

  @Test
  func directoryInheritanceUsesExplicitWorkspaceAndIgnoresGeometry() {
    let workspaceID = UUID(uuidString: "00000000-0000-0000-0000-000000000103")!
    let workspaces = [
      CanvasWorkspace(
        id: workspaceID,
        name: "Docs",
        directory: "/tmp/docs",
        anchor: .zero
      )
    ]
    let outside = CanvasNode(
      title: "Outside its old rectangle",
      frame: CanvasRect(x: 20_000, y: 20_000, width: 220, height: 140),
      workspaceID: workspaceID
    )
    #expect(
      TileDirectory.inherited(node: outside, workspaces: workspaces, room: "/tmp/room")
        == "/tmp/docs"
    )

    let free = CanvasNode(
      title: "Free",
      frame: CanvasRect(x: -20_000, y: -20_000, width: 220, height: 140)
    )
    #expect(
      TileDirectory.inherited(node: free, workspaces: workspaces, room: "/tmp/room")
        == "/tmp/room"
    )
  }
}
