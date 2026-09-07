import Foundation
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicFeatures

@Suite
struct WorkspaceMembershipMenuTests {
  @Test
  func freeBatchOffersConnectAndOmitsDisconnect() {
    let workspace = UUID(1)
    let entries = WorkspaceMembershipMenu.entries(
      selectedMemberships: [nil, nil],
      workspaces: [(workspace, "Project")]
    )
    let ids = entries.compactMap(\.item?.id)
    #expect(ids == [WorkspaceMembershipMenu.connectPrefix + workspace.uuidString])
  }

  @Test
  func memberBatchOffersMoveToOthersAndDisconnect() {
    let current = UUID(2)
    let other = UUID(3)
    let entries = WorkspaceMembershipMenu.entries(
      selectedMemberships: [current],
      workspaces: [(current, "A"), (other, "B")]
    )
    let ids = entries.compactMap(\.item?.id)
    #expect(ids.contains(WorkspaceMembershipMenu.movePrefix + other.uuidString))
    #expect(!ids.contains(WorkspaceMembershipMenu.movePrefix + current.uuidString))
    #expect(ids.contains(WorkspaceMembershipMenu.disconnectID))
  }

  @Test
  func mixedBatchOffersConnectAcrossRoomAndDisconnect() {
    let current = UUID(4)
    let other = UUID(5)
    let entries = WorkspaceMembershipMenu.entries(
      selectedMemberships: [nil, current],
      workspaces: [(current, "A"), (other, "B")]
    )
    let ids = entries.compactMap(\.item?.id)
    let hasConnect =
      ids.contains(WorkspaceMembershipMenu.connectMenuID)
      || ids.contains { $0.hasPrefix(WorkspaceMembershipMenu.connectPrefix) }
    #expect(hasConnect)
    #expect(ids.contains(WorkspaceMembershipMenu.disconnectID))
    #expect(!ids.contains { $0.hasPrefix(WorkspaceMembershipMenu.movePrefix) })
  }

  @Test
  func omitsConnectWhenRoomHasNoWorkspaceTargets() {
    let entries = WorkspaceMembershipMenu.entries(
      selectedMemberships: [nil],
      workspaces: []
    )
    #expect(entries.isEmpty)
  }

  @Test
  func portMenuOrdersRestartSendDisconnectAndMove() throws {
    let current = UUID(6)
    let other = UUID(7)
    let entries = WorkspaceMembershipMenu.portEntries(
      workspaces: [(current, "A"), (other, "B")],
      currentWorkspaceID: current,
      kind: .terminal,
      workspaceDirectory: "/tmp/project",
      isTerminalRunning: true
    )
    let items = entries.compactMap(\.item)
    #expect(items.map(\.id) == [
      WorkspaceMembershipMenu.restartHereID,
      WorkspaceMembershipMenu.sendCdID,
      WorkspaceMembershipMenu.disconnectID,
      WorkspaceMembershipMenu.movePrefix + other.uuidString,
    ])
    #expect(items[0].isEnabled)
    #expect(items[1].isEnabled)
    #expect(items[1].accessibilityHelp == WorkspaceMembershipMenu.sendCdHelp)
  }

  @Test
  func portMenuDisablesShellActionsForAgentsAndMissingDirectory() {
    let current = UUID(8)
    let agentEntries = WorkspaceMembershipMenu.portEntries(
      workspaces: [(current, "A")],
      currentWorkspaceID: current,
      kind: .agent,
      workspaceDirectory: "/tmp/project",
      isTerminalRunning: true
    ).compactMap(\.item)
    #expect(agentEntries.first { $0.id == WorkspaceMembershipMenu.restartHereID }?.isEnabled == false)
    #expect(agentEntries.first { $0.id == WorkspaceMembershipMenu.sendCdID }?.isEnabled == false)

    let noteEntries = WorkspaceMembershipMenu.portEntries(
      workspaces: [(current, "A")],
      currentWorkspaceID: current,
      kind: .note,
      workspaceDirectory: "/tmp/project",
      isTerminalRunning: false
    ).compactMap(\.item)
    #expect(noteEntries.first { $0.id == WorkspaceMembershipMenu.restartHereID }?.isEnabled == false)
    #expect(noteEntries.first { $0.id == WorkspaceMembershipMenu.sendCdID }?.isEnabled == false)

    let emptyDir = WorkspaceMembershipMenu.portEntries(
      workspaces: [(current, "A")],
      currentWorkspaceID: current,
      kind: .terminal,
      workspaceDirectory: nil,
      isTerminalRunning: true
    ).compactMap(\.item)
    #expect(emptyDir.first { $0.id == WorkspaceMembershipMenu.restartHereID }?.isEnabled == false)
    #expect(emptyDir.first { $0.id == WorkspaceMembershipMenu.sendCdID }?.isEnabled == false)
  }

  @Test
  func membershipTargetParsesConnectMoveAndDisconnect() {
    let id = UUID(9)
    #expect(WorkspaceMembershipMenu.membershipTarget(from: WorkspaceMembershipMenu.disconnectID) == .some(nil))
    #expect(
      WorkspaceMembershipMenu.membershipTarget(
        from: WorkspaceMembershipMenu.connectPrefix + id.uuidString
      ) == .some(.some(id))
    )
    #expect(
      WorkspaceMembershipMenu.membershipTarget(
        from: WorkspaceMembershipMenu.movePrefix + id.uuidString
      ) == .some(.some(id))
    )
    #expect(WorkspaceMembershipMenu.membershipTarget(from: "mosaic.move-room.\(id.uuidString)") == nil)
  }

  @Test
  func cdCommandUsesPOSIXSingleQuotes() throws {
    let command = try #require(WorkspaceMembershipMenu.cdCommand(for: "/tmp/a b's"))
    #expect(command == "cd '/tmp/a b'\\''s'")
  }
}
