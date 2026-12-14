import Foundation

public struct LobbyQuickStartAction: Equatable, Identifiable, Sendable {
  public var id: String
  public var title: String
  public var systemImage: String

  public init(id: String, title: String, systemImage: String) {
    self.id = id
    self.title = title
    self.systemImage = systemImage
  }
}

public struct LobbyQuickStartHint: Equatable, Sendable {
  public var label: String
  public var result: String
  public var systemImage: String

  public init(label: String, result: String, systemImage: String) {
    self.label = label
    self.result = result
    self.systemImage = systemImage
  }
}

public struct LobbyQuickStartShortcut: Equatable, Sendable {
  public var keys: String
  public var meaning: String

  public init(keys: String, meaning: String) {
    self.keys = keys
    self.meaning = meaning
  }
}

public struct LobbyQuickStartRoom: Equatable, Identifiable, Sendable {
  public var id: UUID
  public var name: String
  public var lastOpenedAt: Date?
  public var tileCount: Int
  public var hasFolder: Bool
  public var tint: WorkspaceAccent?

  public init(
    id: UUID,
    name: String,
    lastOpenedAt: Date? = nil,
    tileCount: Int,
    hasFolder: Bool = false,
    tint: WorkspaceAccent? = nil
  ) {
    self.id = id
    self.name = name
    self.lastOpenedAt = lastOpenedAt
    self.tileCount = tileCount
    self.hasFolder = hasFolder
    self.tint = tint
  }
}

public enum LobbyQuickStart {
  public static let agentActionID = "mosaic.agent"
  public static let worktreeActionID = "mosaic.worktree"
  /// Same id as the canvas context menu's New workspace… row.
  public static let newWorkspaceActionID = "mosaic.new-workspace"
  public static let recentLimit = 4

  public static let headline = "Drop something to start"
  public static let subtitle = "Folder → workspace · URL → web tile · Paste → note"
  public static let recentHeading = "Recent rooms"

  public static let hints: [LobbyQuickStartHint] = [
    LobbyQuickStartHint(label: "Folder", result: "workspace", systemImage: "folder"),
    LobbyQuickStartHint(label: "URL", result: "web tile", systemImage: "globe"),
    LobbyQuickStartHint(label: "Paste", result: "note", systemImage: "note.text"),
  ]

  public static let shortcuts: [LobbyQuickStartShortcut] = [
    LobbyQuickStartShortcut(keys: "⌘N", meaning: "create"),
    LobbyQuickStartShortcut(keys: "⌘K", meaning: "jump anywhere"),
  ]

  public static let actions: [LobbyQuickStartAction] = [
    LobbyQuickStartAction(
      id: CanvasNodeKind.terminal.rawValue,
      title: "Terminal",
      systemImage: "terminal"
    ),
    LobbyQuickStartAction(
      id: agentActionID,
      title: "Agent",
      systemImage: "cpu"
    ),
    LobbyQuickStartAction(
      id: CanvasNodeKind.note.rawValue,
      title: "Note",
      systemImage: "note.text"
    ),
    LobbyQuickStartAction(
      id: CanvasNodeKind.web.rawValue,
      title: "Web",
      systemImage: "globe"
    ),
    LobbyQuickStartAction(
      id: worktreeActionID,
      title: "Worktree…",
      systemImage: "plus.rectangle.on.folder"
    ),
    LobbyQuickStartAction(
      id: newWorkspaceActionID,
      title: "New workspace…",
      systemImage: "folder.badge.plus"
    ),
  ]

  public static func shouldShow(
    isLobby: Bool,
    nodeCount: Int,
    workspaceCount: Int,
    isPresentingMaximize: Bool = false,
    isOverviewing: Bool = false
  ) -> Bool {
    isLobby
      && nodeCount == 0
      && workspaceCount == 0
      && !isPresentingMaximize
      && !isOverviewing
  }

  public static func recentRooms(
    _ rooms: [LobbyQuickStartRoom],
    limit: Int = recentLimit
  ) -> [LobbyQuickStartRoom] {
    Array(
      rooms.sorted(by: recencyOrder).prefix(max(0, limit))
    )
  }

  public static func recency(since: Date?, now: Date, calendar: Calendar = .current) -> String? {
    guard let since else { return nil }
    let start = calendar.startOfDay(for: since)
    let end = calendar.startOfDay(for: now)
    let days = calendar.dateComponents([.day], from: start, to: end).day ?? 0
    if days <= 0 { return "today" }
    if days == 1 { return "yesterday" }
    if days < 7 { return "\(days) days ago" }
    if days < 14 { return "last week" }
    let weeks = days / 7
    if days < 45 { return "\(weeks) weeks ago" }
    return "earlier"
  }

  public static func roomMeta(
    tileCount: Int,
    hasFolder: Bool,
    lastOpenedAt: Date?,
    now: Date,
    calendar: Calendar = .current
  ) -> String {
    let recency = recency(since: lastOpenedAt, now: now, calendar: calendar)
    let count: String?
    if tileCount == 1 {
      count = "1 tile"
    } else if tileCount > 1 {
      count = "\(tileCount) tiles"
    } else if hasFolder {
      count = "folder"
    } else {
      count = nil
    }
    return [recency, count].compactMap { $0 }.joined(separator: " · ")
  }

  private static func recencyOrder(_ lhs: LobbyQuickStartRoom, _ rhs: LobbyQuickStartRoom) -> Bool {
    switch (lhs.lastOpenedAt, rhs.lastOpenedAt) {
    case let (a?, b?) where a != b:
      return a > b
    case (_?, nil):
      return true
    case (nil, _?):
      return false
    default:
      if lhs.name != rhs.name {
        return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
      }
      return lhs.id.uuidString < rhs.id.uuidString
    }
  }
}
