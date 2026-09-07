#if DEBUG
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import Testing

@testable import MosaicPersistence

@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
struct WorkspaceHarnessSeedTests {
  @Test
  func seedCreatesDeterministicThreeAndFourWorkspaceRooms() async throws {
    let first = try await RoomStore.seedWorkspaceHarnessRooms()
    #expect(first.count == 2)
    #expect(first[0].workspaces.count == 3)
    #expect(first[0].nodes.count == 12)
    #expect(first[1].workspaces.count == 4)
    #expect(first[1].nodes.count == 20)
    #expect(first.allSatisfy { $0.workspaces.allSatisfy { $0.anchor != nil } })
    #expect(first.allSatisfy { snapshot in
      snapshot.nodes.allSatisfy { node in
        guard let workspaceID = node.workspaceID else { return false }
        return snapshot.workspaces.contains { $0.id == workspaceID }
      }
    })
    #expect(first.allSatisfy { snapshot in
      let scene = WorkspaceHarnessGeometry.resolve(
        workspaces: snapshot.workspaces,
        nodes: snapshot.nodes
      )
      return scene.hubs.allSatisfy { hub in
        guard let layout = scene.expandedLayouts[hub.id] else { return false }
        let members = snapshot.nodes.filter { $0.workspaceID == hub.id }
        return layout.frontEdge == .right
          && members.allSatisfy { $0.frame.minX > layout.frame.maxX }
          && members.allSatisfy { !$0.frame.intersects(layout.frame) }
      }
    })

    let second = try await RoomStore.seedWorkspaceHarnessRooms()
    #expect(second == first)

    let outline = try await RoomStore.loadOutline()
    #expect(outline.contains { $0.name == "DEBUG · Harness 3×12" })
    #expect(outline.contains { $0.name == "DEBUG · Harness 4×20" })
    #expect(outline.filter(\.isLobby).count == 1)
  }
}
#endif
