import Foundation
import MosaicCore
import Testing

struct LobbyQuickStartTests {
  private let mosaic = UUID(uuidString: "00000000-0000-0000-0000-0000000000A1")!
  private let review = UUID(uuidString: "00000000-0000-0000-0000-0000000000A2")!
  private let rain = UUID(uuidString: "00000000-0000-0000-0000-0000000000A3")!

  @Test
  func actionsUseTheCreateMenuIDs() {
    #expect(LobbyQuickStart.actions.map(\.id) == [
      CanvasNodeKind.terminal.rawValue,
      LobbyQuickStart.agentActionID,
      CanvasNodeKind.note.rawValue,
      CanvasNodeKind.web.rawValue,
      LobbyQuickStart.worktreeActionID,
      LobbyQuickStart.newWorkspaceActionID,
    ])
    #expect(LobbyQuickStart.worktreeActionID == "mosaic.worktree")
    #expect(LobbyQuickStart.newWorkspaceActionID == "mosaic.new-workspace")
    let workspace = LobbyQuickStart.actions.last
    #expect(workspace?.title == "New workspace…")
    #expect(workspace?.systemImage == "folder.badge.plus")
    #expect(LobbyQuickStart.headline == "Drop something to start")
    #expect(LobbyQuickStart.subtitle == "Folder → workspace · URL → web tile · Paste → note")
    #expect(
      LobbyQuickStart.hints.map { "\($0.label) → \($0.result)" }.joined(separator: " · ")
        == LobbyQuickStart.subtitle
    )
    #expect(LobbyQuickStart.hints.map(\.systemImage) == ["folder", "globe", "note.text"])
    #expect(
      LobbyQuickStart.shortcuts.map { "\($0.keys) \($0.meaning)" }
        == ["⌘N create", "⌘K jump anywhere"]
    )
  }

  @Test
  func emptyLobbyShowsAndTheFirstNodeDismisses() {
    #expect(
      LobbyQuickStart.shouldShow(isLobby: true, nodeCount: 0, workspaceCount: 0)
    )
    #expect(
      !LobbyQuickStart.shouldShow(isLobby: true, nodeCount: 1, workspaceCount: 0)
    )
    #expect(
      !LobbyQuickStart.shouldShow(isLobby: true, nodeCount: 0, workspaceCount: 1)
    )
    #expect(
      !LobbyQuickStart.shouldShow(isLobby: false, nodeCount: 0, workspaceCount: 0)
    )
    #expect(
      !LobbyQuickStart.shouldShow(
        isLobby: true,
        nodeCount: 0,
        workspaceCount: 0,
        isPresentingMaximize: true
      )
    )
    #expect(
      !LobbyQuickStart.shouldShow(
        isLobby: true,
        nodeCount: 0,
        workspaceCount: 0,
        isOverviewing: true
      )
    )
  }

  @Test
  func recentRoomsExcludeNothingHereAndSortByLastOpened() {
    let older = Date(timeIntervalSince1970: 100)
    let newer = Date(timeIntervalSince1970: 200)
    let rooms = LobbyQuickStart.recentRooms(
      [
        LobbyQuickStartRoom(id: rain, name: "Rain Check", lastOpenedAt: older, tileCount: 0),
        LobbyQuickStartRoom(id: mosaic, name: "Mosaic", lastOpenedAt: newer, tileCount: 6),
        LobbyQuickStartRoom(id: review, name: "pr/8", lastOpenedAt: nil, tileCount: 2),
      ]
    )
    #expect(rooms.map(\.id) == [mosaic, rain, review])
  }

  @Test
  func recentRoomsCap() {
    let rooms = (0..<6).map { index in
      LobbyQuickStartRoom(
        id: UUID(uuidString: "00000000-0000-0000-0000-0000000000B\(index)")!,
        name: "Room \(index)",
        lastOpenedAt: Date(timeIntervalSince1970: Double(100 - index)),
        tileCount: index
      )
    }
    #expect(LobbyQuickStart.recentRooms(rooms).count == LobbyQuickStart.recentLimit)
    #expect(LobbyQuickStart.recentRooms(rooms, limit: 2).map(\.name) == ["Room 0", "Room 1"])
  }

  @Test
  func recencyCopy() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    #expect(LobbyQuickStart.recency(since: nil, now: now, calendar: calendar) == nil)
    #expect(LobbyQuickStart.recency(since: now, now: now, calendar: calendar) == "today")
    #expect(
      LobbyQuickStart.recency(
        since: now.addingTimeInterval(-86_400),
        now: now,
        calendar: calendar
      ) == "yesterday"
    )
    #expect(
      LobbyQuickStart.recency(
        since: now.addingTimeInterval(-3 * 86_400),
        now: now,
        calendar: calendar
      ) == "3 days ago"
    )
    #expect(
      LobbyQuickStart.roomMeta(
        tileCount: 6,
        hasFolder: false,
        lastOpenedAt: now,
        now: now,
        calendar: calendar
      ) == "today · 6 tiles"
    )
    #expect(
      LobbyQuickStart.roomMeta(
        tileCount: 0,
        hasFolder: true,
        lastOpenedAt: now.addingTimeInterval(-86_400),
        now: now,
        calendar: calendar
      ) == "yesterday · folder"
    )
  }
}
