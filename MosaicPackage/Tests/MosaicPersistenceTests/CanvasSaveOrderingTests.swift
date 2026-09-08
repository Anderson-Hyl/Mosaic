import CustomDump
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import Testing

@testable import MosaicPersistence

@Suite(.dependencies {
  $0.uuid = .incrementing
  $0.date = .constant(Date(timeIntervalSince1970: 0))
  try $0.bootstrapDatabase()
})
struct CanvasSaveOrderingTests {
  @Test
  func delayedSnapshotCannotResurrectDeletedWorkspace() async throws {
    let original = try await RoomStore.seedDemoRoom()
    let sequence = CanvasSaveSequence()
    let oldSave = sequence.next(roomID: original.roomID)
    let deletionSave = sequence.next(roomID: original.roomID)
    var freeNodes = original.nodes
    for index in freeNodes.indices { freeNodes[index].workspaceID = nil }

    // The newer edit reaches SQLite first. The older effect starts afterwards.
    try await persist(original, workspaces: [], nodes: freeNodes, token: deletionSave)
    try await persist(original, workspaces: original.workspaces, nodes: original.nodes, token: oldSave)

    let reopened = try await RoomStore.activateWorkspace(roomID: original.roomID, workspaceID: nil)
    expectNoDifference(reopened.workspaces, [])
    expectNoDifference(reopened.nodes, freeNodes)

    // Undo is a new edit, not an obsolete snapshot: it can restore the workspace.
    try await persist(
      original, workspaces: original.workspaces, nodes: original.nodes,
      token: sequence.next(roomID: original.roomID)
    )
    let undone = try await RoomStore.activateWorkspace(roomID: original.roomID, workspaceID: nil)
    expectNoDifference(undone.workspaces, original.workspaces)
    expectNoDifference(undone.nodes, original.nodes)
  }

  @Test
  func anotherRoomsSaveDoesNotCancelTheOutgoingRoomsFlush() async throws {
    let first = try await RoomStore.seedDemoRoom()
    @Dependency(\.uuid) var uuid
    let otherID = uuid()
    _ = try await RoomStore.createRoom(id: otherID, name: "Other", includeStarterWorkspace: false)
    let second = try await RoomStore.activateWorkspace(roomID: otherID, workspaceID: nil)
    let sequence = CanvasSaveSequence()
    let firstSave = sequence.next(roomID: first.roomID)
    let secondSave = sequence.next(roomID: second.roomID)
    var nodes = first.nodes
    nodes[0].title = "Saved before leaving"

    try await persist(second, workspaces: [], nodes: [], token: secondSave)
    try await persist(first, workspaces: first.workspaces, nodes: nodes, token: firstSave)
    let reopened = try await RoomStore.activateWorkspace(roomID: first.roomID, workspaceID: nil)
    expectNoDifference(reopened.nodes, nodes)
  }

  @Test
  func terminationInvalidatesEvenEffectsThatHaveNotStarted() async throws {
    let original = try await RoomStore.seedDemoRoom()
    let sequence = CanvasSaveSequence()
    let pending = sequence.next(roomID: original.roomID)
    sequence.invalidateAll()
    var finalNodes = original.nodes
    finalNodes[0].title = "Final saved edit"

    try await persist(original, workspaces: original.workspaces, nodes: finalNodes, token: nil)
    try await persist(original, workspaces: original.workspaces, nodes: original.nodes, token: pending)
    let reopened = try await RoomStore.activateWorkspace(roomID: original.roomID, workspaceID: nil)
    expectNoDifference(reopened.nodes, finalNodes)
  }

  private func persist(
    _ room: RoomSnapshot,
    workspaces: [CanvasWorkspace],
    nodes: [CanvasNode],
    token: CanvasSaveToken?
  ) async throws {
    try await RoomStore.persistCanvas(
      roomID: room.roomID, viewport: room.viewport, backgroundStyle: room.backgroundStyle,
      workspaces: workspaces, nodes: nodes, pruneMissingWorkspaces: true, saveToken: token
    )
  }
}
