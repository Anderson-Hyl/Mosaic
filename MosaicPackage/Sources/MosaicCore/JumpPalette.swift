import Foundation

public enum JumpPaletteActionID: String, Equatable, Sendable, CaseIterable {
  case worktree
  case newWorkspace

  public var title: String {
    switch self {
    case .worktree: "New Worktree…"
    case .newWorkspace: "New workspace…"
    }
  }

  public var systemImage: String {
    switch self {
    case .worktree: "plus.rectangle.on.folder"
    case .newWorkspace: "folder.badge.plus"
    }
  }
}

public enum JumpPaletteDestination: Equatable, Sendable {
  case tile(CanvasNodeID)
  case workspace(UUID)
  case elsewhere(roomID: UUID, tileID: CanvasNodeID)
  case room(UUID)
  case action(JumpPaletteActionID)
}

public enum JumpPaletteSection: Int, Equatable, Sendable, Comparable {
  case loadedTile
  case workspace
  case waitingElsewhere
  case room
  case action

  public static func < (lhs: Self, rhs: Self) -> Bool {
    lhs.rawValue < rhs.rawValue
  }
}

public enum JumpPaletteShortcut: Equatable, Sendable {
  case commandDigit(Int)
  case commandShiftDigit(Int)

  public var label: String {
    switch self {
    case let .commandDigit(digit): "⌘\(digit)"
    case let .commandShiftDigit(digit): "⌘⇧\(digit)"
    }
  }
}

public struct JumpPaletteItem: Equatable, Identifiable, Sendable {
  public var id: String
  public var section: JumpPaletteSection
  public var title: String
  public var subtitle: String?
  public var systemImage: String
  public var status: TileAttentionStatus?
  public var shortcutDigit: Int?
  public var shortcut: JumpPaletteShortcut?
  public var destination: JumpPaletteDestination
  public var profile: AgentProfile?

  public init(
    id: String,
    section: JumpPaletteSection,
    title: String,
    subtitle: String? = nil,
    systemImage: String,
    status: TileAttentionStatus? = nil,
    shortcutDigit: Int? = nil,
    shortcut: JumpPaletteShortcut? = nil,
    destination: JumpPaletteDestination,
    profile: AgentProfile? = nil
  ) {
    self.id = id
    self.section = section
    self.title = title
    self.subtitle = subtitle
    self.systemImage = systemImage
    self.status = status
    self.shortcutDigit = shortcutDigit
    self.shortcut = shortcut ?? shortcutDigit.map(JumpPaletteShortcut.commandDigit)
    self.destination = destination
    self.profile = profile
  }
}

public struct JumpPaletteSourceWorkspace: Equatable, Sendable {
  public var id: UUID
  public var name: String
  public var subtitle: String?
  public var memberCount: Int
  public var shortcutDigit: Int?

  public init(
    id: UUID,
    name: String,
    subtitle: String? = nil,
    memberCount: Int = 0,
    shortcutDigit: Int? = nil
  ) {
    self.id = id
    self.name = name
    self.subtitle = subtitle
    self.memberCount = memberCount
    self.shortcutDigit = shortcutDigit
  }
}

public struct JumpPaletteSourceTile: Equatable, Sendable {
  public var id: CanvasNodeID
  public var title: String
  public var kind: CanvasNodeKind
  public var roomID: UUID?
  public var roomName: String?
  public var shortcutDigit: Int?
  public var status: TileAttentionStatus
  public var subtitle: String?
  public var waitingAt: Date?
  public var profile: AgentProfile?

  public init(
    id: CanvasNodeID,
    title: String,
    kind: CanvasNodeKind,
    roomID: UUID? = nil,
    roomName: String? = nil,
    shortcutDigit: Int? = nil,
    status: TileAttentionStatus = .quiet,
    subtitle: String? = nil,
    waitingAt: Date? = nil,
    profile: AgentProfile? = nil
  ) {
    self.id = id
    self.title = title
    self.kind = kind
    self.roomID = roomID
    self.roomName = roomName
    self.shortcutDigit = shortcutDigit
    self.status = status
    self.subtitle = subtitle
    self.waitingAt = waitingAt
    self.profile = profile
  }

  public var displayTitle: String {
    let label = title.isEmpty ? kind.rawValue.capitalized : title
    return profile?.title(for: label) ?? label
  }
}

public struct JumpPaletteSourceRoom: Equatable, Sendable {
  public var id: UUID
  public var name: String
  public var isLobby: Bool

  public init(id: UUID, name: String, isLobby: Bool = false) {
    self.id = id
    self.name = name
    self.isLobby = isLobby
  }
}

public enum JumpPaletteCatalog: Sendable {
  public static func items(
    loadedTiles: [JumpPaletteSourceTile],
    loadedWorkspaces: [JumpPaletteSourceWorkspace] = [],
    elsewhereWaiting: [JumpPaletteSourceTile] = [],
    rooms: [JumpPaletteSourceRoom] = [],
    includeActions: Bool = true,
    includeNewWorkspace: Bool = true
  ) -> [JumpPaletteItem] {
    loaded(loadedTiles)
      + workspaces(loadedWorkspaces)
      + elsewhere(elsewhereWaiting)
      + roomItems(rooms)
      + (includeActions ? actions(includeNewWorkspace: includeNewWorkspace) : [])
  }

  private static func workspaces(
    _ workspaces: [JumpPaletteSourceWorkspace]
  ) -> [JumpPaletteItem] {
    workspaces
      .sorted {
        let comparison = $0.name.localizedStandardCompare($1.name)
        if comparison != .orderedSame { return comparison == .orderedAscending }
        return $0.id.uuidString < $1.id.uuidString
      }
      .map { workspace in
        let tileWord = workspace.memberCount == 1 ? "tile" : "tiles"
        let memberLine = "\(workspace.memberCount) \(tileWord)"
        let subtitle: String?
        if let base = workspace.subtitle, !base.isEmpty {
          subtitle = "\(base) · \(memberLine)"
        } else {
          subtitle = memberLine
        }
        return JumpPaletteItem(
          id: "workspace:\(workspace.id.uuidString)",
          section: .workspace,
          title: workspace.name.isEmpty ? "Untitled Workspace" : workspace.name,
          subtitle: subtitle,
          systemImage: "folder",
          shortcutDigit: workspace.shortcutDigit,
          shortcut: workspace.shortcutDigit.map(JumpPaletteShortcut.commandShiftDigit),
          destination: .workspace(workspace.id)
        )
      }
  }

  public static func filter(_ items: [JumpPaletteItem], query: String) -> [JumpPaletteItem] {
    let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !needle.isEmpty else { return items }
    return items.filter { matches($0, query: needle) }
  }

  public static func matches(_ item: JumpPaletteItem, query: String) -> Bool {
    let fields = [item.title, item.subtitle].compactMap { $0 }
    return fields.contains { $0.localizedStandardContains(query) }
  }

  private static func loaded(_ tiles: [JumpPaletteSourceTile]) -> [JumpPaletteItem] {
    tiles
      .sorted(by: Self.loadedOrder)
      .map { tile in
        JumpPaletteItem(
          id: "tile:\(tile.id.rawValue.uuidString)",
          section: .loadedTile,
          title: tile.displayTitle,
          subtitle: tile.subtitle,
          systemImage: tile.kind.systemImage,
          status: tile.status,
          shortcutDigit: tile.shortcutDigit,
          destination: .tile(tile.id),
          profile: tile.profile
        )
      }
  }

  private static func elsewhere(_ tiles: [JumpPaletteSourceTile]) -> [JumpPaletteItem] {
    tiles
      .sorted(by: Self.waitingOrder)
      .map { tile in
        let title: String
        if let roomName = tile.roomName, !roomName.isEmpty {
          title = "\(tile.displayTitle) — \(roomName)"
        } else {
          title = tile.displayTitle
        }
        return JumpPaletteItem(
          id: "waiting:\(tile.id.rawValue.uuidString)",
          section: .waitingElsewhere,
          title: title,
          subtitle: tile.subtitle,
          systemImage: tile.kind.systemImage,
          status: tile.status,
          shortcutDigit: tile.shortcutDigit,
          destination: .elsewhere(
            roomID: tile.roomID ?? UUID(),
            tileID: tile.id
          ),
          profile: tile.profile
        )
      }
  }

  private static func roomItems(_ rooms: [JumpPaletteSourceRoom]) -> [JumpPaletteItem] {
    rooms.map { room in
      let name = room.name.isEmpty ? "Room" : room.name
      return JumpPaletteItem(
        id: "room:\(room.id.uuidString)",
        section: .room,
        title: name,
        subtitle: "room",
        systemImage: room.isLobby ? "house.fill" : "square.grid.2x2",
        destination: .room(room.id)
      )
    }
  }

  private static func actions(includeNewWorkspace: Bool) -> [JumpPaletteItem] {
    JumpPaletteActionID.allCases.compactMap { action in
      // The canvas create menu withholds New workspace while a tile is
      // fullscreen — a new region needs the open canvas to land on.
      if action == .newWorkspace, !includeNewWorkspace { return nil }
      return JumpPaletteItem(
        id: "action:\(action.rawValue)",
        section: .action,
        title: action.title,
        subtitle: "action",
        systemImage: action.systemImage,
        destination: .action(action)
      )
    }
  }

  private static func loadedOrder(_ lhs: JumpPaletteSourceTile, _ rhs: JumpPaletteSourceTile) -> Bool {
    switch (lhs.waitingAt, rhs.waitingAt) {
    case let (left?, right?):
      if left != right { return left < right }
    case (_?, nil):
      return true
    case (nil, _?):
      return false
    case (nil, nil):
      break
    }
    return lhs.displayTitle.localizedStandardCompare(rhs.displayTitle) == .orderedAscending
  }

  private static func waitingOrder(_ lhs: JumpPaletteSourceTile, _ rhs: JumpPaletteSourceTile) -> Bool {
    let left = lhs.waitingAt ?? .distantPast
    let right = rhs.waitingAt ?? .distantPast
    if left != right { return left < right }
    return lhs.displayTitle.localizedStandardCompare(rhs.displayTitle) == .orderedAscending
  }
}
