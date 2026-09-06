import CustomDump
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import SQLiteData
import Testing

@testable import MosaicPersistence

@Suite(.dependencies {
  $0.uuid = .incrementing
  $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
  try $0.bootstrapDatabase()
})
struct WorkspaceRoomMoveTests {
  @Test(arguments: [false, true])
  func distantMembersAvoidDestinationAndKeepTheirHubOffset(folded: Bool) async throws {
    let source = try await RoomStore.seedDemoRoom()
    let workspaceID = try #require(source.workspaceID)
    let originalWorkspace = try #require(source.workspaces.first { $0.id == workspaceID })
    let originalAnchor = try #require(originalWorkspace.anchor)
    var nodes = source.nodes
    let index = try #require(nodes.firstIndex { $0.workspaceID == workspaceID })
    nodes[index].frame = CanvasRect(x: 5_000, y: 100, width: 300, height: 200)
    try await RoomStore.persistCanvas(
      roomID: source.roomID, viewport: .default, backgroundStyle: .grid,
      workspaces: source.workspaces, nodes: nodes
    )
    @Dependency(\.defaultDatabase) var database
    try await database.write { db in
      var workspace = try #require(try Workspace.find(workspaceID).fetchOne(db))
      workspace.isFolded = folded
      try Workspace.upsert { workspace }.execute(db)
    }
    let destination = try #require(
      (try await RoomStore.createRoom(name: "Destination", includeStarterWorkspace: false))
        .first { $0.name == "Destination" }
    )
    let oldFrame = try #require(source.workspacePresentations.first { $0.id == workspaceID }).frame
    let oldDelta = CanvasPoint(
      x: RoomStore.defaultRoomWorkspaceFrame.minX - oldFrame.minX,
      y: RoomStore.defaultRoomWorkspaceFrame.minY - oldFrame.minY
    )
    let blocker = CanvasNode(
      id: CanvasNodeID(rawValue: UUID(-1)), kind: .note, title: "Keep me",
      frame: nodes[index].frame.offset(by: oldDelta)
    )
    try await RoomStore.persistCanvas(
      roomID: destination.id, viewport: .default, backgroundStyle: .grid,
      workspaces: [], nodes: [blocker]
    )
    _ = try await RoomStore.moveWorkspace(workspaceID: workspaceID, toRoom: destination.id)
    let moved = try await RoomStore.activateWorkspace(roomID: destination.id, workspaceID: workspaceID)
    let workspace = try #require(moved.workspaces.first { $0.id == workspaceID })
    let anchor = try #require(workspace.anchor)
    let delta = CanvasPoint(x: anchor.x - originalAnchor.x, y: anchor.y - originalAnchor.y)
    expectNoDifference(workspace.isFolded, folded)
    expectNoDifference(moved.nodes.first { $0.id == blocker.id }, blocker)
    for member in nodes where member.workspaceID == workspaceID {
      var expected = member
      expected.frame = member.frame.offset(by: delta)
      let actual = try #require(moved.nodes.first { $0.id == member.id })
      expectNoDifference(actual, expected)
      #expect(!actual.frame.expanded(by: 24).intersects(blocker.frame))
    }
  }

  @Test
  func exhaustedPlacementDoesNotPartiallyMoveWorkspace() async throws {
    let source = try await RoomStore.seedDemoRoom()
    let workspaceID = try #require(source.workspaceID)
    let destination = try #require(
      (try await RoomStore.createRoom(name: "Blocked", includeStarterWorkspace: false))
        .first { $0.name == "Blocked" }
    )
    try await RoomStore.persistCanvas(
      roomID: destination.id, viewport: .default, backgroundStyle: .grid,
      workspaces: [], nodes: [CanvasNode(
        id: CanvasNodeID(rawValue: UUID(-1)), kind: .note, title: "Large obstacle",
        frame: CanvasRect(x: -100_000, y: -100_000, width: 200_000, height: 200_000)
      )]
    )
    let before = try await RoomStore.loadOutline()
    await #expect(throws: WorkspaceRoomMoveError.noAvailableSpace) {
      _ = try await RoomStore.moveWorkspace(workspaceID: workspaceID, toRoom: destination.id)
    }
    let after = try await RoomStore.loadOutline()
    expectNoDifference(after, before)
    let remaining = try await RoomStore.activateWorkspace(roomID: source.roomID, workspaceID: workspaceID)
    expectNoDifference(remaining.nodes, source.nodes)
    expectNoDifference(remaining.workspaces, source.workspaces)
  }
}
