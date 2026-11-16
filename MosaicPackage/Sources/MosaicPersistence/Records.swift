import Foundation
import MosaicCore
import SQLiteData

/// Top-level canvas room. Owns viewport chrome and one or more workspaces.
@Table
public nonisolated struct Room: Hashable, Identifiable, Sendable {
  /// Seeded lobby identity. Icon and sidebar pin do not follow a rename.
  public static let lobbyID = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
  public static let lobbyName = "Lobby"

  public let id: UUID
  public var name: String = ""
  /// Project folder for the room. Tiles outside every workspace inherit it.
  public var directoryPath: String?
  public var activeWorkspaceID: UUID?
  public var viewportCenterX: Double = 0
  public var viewportCenterY: Double = 0
  public var viewportZoom: Double = 1
  public var backgroundStyleRaw: String = CanvasBackgroundStyle.grid.rawValue
  /// Nil unless pinned; also the sidebar order among pinned rooms.
  public var pinnedAt: Date?
  public var tintRaw: String?
  /// Exactly one room is the lobby. Not a B6 pin — sidebar always lists it first.
  public var isLobby: Bool = false
  /// Last time this room was opened. L1 recent-room cards; restore uses
  /// `AppSettings.lastOpenedRoomID` so equal timestamps still have a winner.
  public var lastOpenedAt: Date?
  public var createdAt: Date
  public var updatedAt: Date

  public init(
    id: UUID,
    name: String = "",
    directoryPath: String? = nil,
    activeWorkspaceID: UUID? = nil,
    viewportCenterX: Double = 0,
    viewportCenterY: Double = 0,
    viewportZoom: Double = 1,
    backgroundStyleRaw: String = CanvasBackgroundStyle.grid.rawValue,
    pinnedAt: Date? = nil,
    tintRaw: String? = nil,
    isLobby: Bool = false,
    lastOpenedAt: Date? = nil,
    createdAt: Date,
    updatedAt: Date
  ) {
    self.id = id
    self.name = name
    self.directoryPath = directoryPath
    self.activeWorkspaceID = activeWorkspaceID
    self.viewportCenterX = viewportCenterX
    self.viewportCenterY = viewportCenterY
    self.viewportZoom = viewportZoom
    self.backgroundStyleRaw = backgroundStyleRaw
    self.pinnedAt = pinnedAt
    self.tintRaw = tintRaw
    self.isLobby = isLobby
    self.lastOpenedAt = lastOpenedAt
    self.createdAt = createdAt
    self.updatedAt = updatedAt
  }

  public var viewport: CanvasViewport {
    get {
      CanvasViewport(
        center: CanvasPoint(x: viewportCenterX, y: viewportCenterY),
        zoom: viewportZoom
      )
      .clamped()
    }
    set {
      let clamped = newValue.clamped()
      viewportCenterX = clamped.center.x
      viewportCenterY = clamped.center.y
      viewportZoom = clamped.zoom
    }
  }

  public var backgroundStyle: CanvasBackgroundStyle {
    get { CanvasBackgroundStyle(rawValue: backgroundStyleRaw) ?? .grid }
    set { backgroundStyleRaw = newValue.rawValue }
  }

  public var isPinned: Bool { pinnedAt != nil }

  public var tint: WorkspaceAccent? {
    get { tintRaw.flatMap(WorkspaceAccent.init(rawValue:)) }
    set { tintRaw = newValue?.rawValue }
  }
}

@Table("appSettings")
public nonisolated struct AppSettings: Hashable, Identifiable, Sendable {
  public static let singletonID = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!

  public let id: UUID
  public var soundtrackRaw: String?
  public var isSidebarPinned: Bool
  public var lastOpenedRoomID: UUID?
  public var agentProfilesRaw: String?
  public var updatedAt: Date

  public init(
    id: UUID = AppSettings.singletonID,
    soundtrackRaw: String? = nil,
    isSidebarPinned: Bool = false,
    lastOpenedRoomID: UUID? = nil,
    agentProfilesRaw: String? = nil,
    updatedAt: Date
  ) {
    self.id = id
    self.soundtrackRaw = soundtrackRaw
    self.isSidebarPinned = isSidebarPinned
    self.lastOpenedRoomID = lastOpenedRoomID
    self.agentProfilesRaw = agentProfilesRaw
    self.updatedAt = updatedAt
  }

  public var soundtrack: RoomSoundtrack? {
    get { soundtrackRaw.flatMap(RoomSoundtrack.init(raw:)) }
    set { soundtrackRaw = newValue?.rawValue }
  }
}

/// Project-bound region inside a room. Tiles belong to a workspace.
@Table
public nonisolated struct Workspace: Hashable, Identifiable, Sendable {
  public let id: UUID
  public var roomID: Room.ID
  public var name: String = ""
  /// One-line description shown alongside the name.
  public var summary: String = ""
  public var directoryPath: String?
  public var layoutRaw: String = WorkspaceLayout.freeform.rawValue
  public var accentRaw: String = WorkspaceAccent.standard.rawValue
  public var originX: Double = 0
  public var originY: Double = 0
  public var width: Double = 0
  public var height: Double = 0
  /// Durable workspace hub position. Legacy region geometry remains below as
  /// migration evidence and a compatibility projection for the current UI.
  public var anchorX: Double?
  public var anchorY: Double?
  /// Workspace-local camera shortcut (0–9), independent from tile shortcuts.
  public var shortcutDigit: Int?
  /// Durable workspace preference: fold member tiles into hub presentation.
  public var isFolded: Bool = false
  public var backgroundStyleRaw: String = WorkspaceWallpaper.none.rawValue
  public var createdAt: Date
  public var updatedAt: Date

  public init(
    id: UUID,
    roomID: Room.ID,
    name: String = "",
    summary: String = "",
    directoryPath: String? = nil,
    layoutRaw: String = WorkspaceLayout.freeform.rawValue,
    accentRaw: String = WorkspaceAccent.standard.rawValue,
    originX: Double = 0,
    originY: Double = 0,
    width: Double = 0,
    height: Double = 0,
    anchorX: Double? = nil,
    anchorY: Double? = nil,
    shortcutDigit: Int? = nil,
    isFolded: Bool = false,
    backgroundStyleRaw: String = WorkspaceWallpaper.none.rawValue,
    createdAt: Date,
    updatedAt: Date
  ) {
    self.id = id
    self.roomID = roomID
    self.name = name
    self.summary = summary
    self.directoryPath = directoryPath
    self.layoutRaw = layoutRaw
    self.accentRaw = accentRaw
    self.originX = originX
    self.originY = originY
    self.width = width
    self.height = height
    self.anchorX = anchorX
    self.anchorY = anchorY
    self.shortcutDigit = shortcutDigit
    self.isFolded = isFolded
    self.backgroundStyleRaw = backgroundStyleRaw
    self.createdAt = createdAt
    self.updatedAt = updatedAt
  }

  /// How tiles inside this region are arranged.
  public var layout: WorkspaceLayout {
    get { WorkspaceLayout(rawValue: layoutRaw) ?? .freeform }
    set { layoutRaw = newValue.rawValue }
  }

  /// Title-strip fill color.
  public var accent: WorkspaceAccent {
    get { WorkspaceAccent(rawValue: accentRaw) ?? .standard }
    set { accentRaw = newValue.rawValue }
  }

  public var wallpaper: WorkspaceWallpaper {
    get { WorkspaceWallpaper(stored: backgroundStyleRaw) }
    set { backgroundStyleRaw = newValue.rawValue }
  }

  public var anchor: CanvasPoint? {
    get {
      guard let anchorX, let anchorY else { return nil }
      return CanvasPoint(x: anchorX, y: anchorY)
    }
    set {
      anchorX = newValue?.x
      anchorY = newValue?.y
    }
  }

  /// The clean workspace value consumed by persistence and feature state.
  public var canvasWorkspace: CanvasWorkspace {
    CanvasWorkspace(
      id: id,
      name: name,
      summary: summary,
      directory: directoryPath,
      anchor: anchor,
      accent: accent,
      shortcut: shortcutDigit,
      isFolded: isFolded
    )
  }

  /// Compatibility presentation projection of the legacy region columns.
  /// This DTO carries no membership behavior and is not used for persistence.
  public var canvasPresentation: CanvasWorkspacePresentation {
    CanvasWorkspacePresentation(
      workspace: canvasWorkspace,
      // The active anchor is authoritative. Legacy origin columns remain only
      // as migration evidence and may be stale after a cross-room move.
      frame: RoomStore.compatibilityFrame(for: self),
      layout: layout,
      wallpaper: wallpaper
    )
  }

  public var frame: CanvasRect {
    get { CanvasRect(x: originX, y: originY, width: width, height: height) }
    set {
      originX = newValue.origin.x
      originY = newValue.origin.y
      width = newValue.size.width
      height = newValue.size.height
    }
  }
}

@Table
public nonisolated struct Tile: Hashable, Identifiable, Sendable {
  public let id: UUID
  /// The canvas this tile lives on.
  public var roomID: Room.ID
  /// Explicit workspace membership. Nil means a free tile in the room; this is
  /// never recomputed from the tile's frame.
  public var workspaceID: Workspace.ID?
  public var kindRaw: String = CanvasNodeKind.placeholder.rawValue
  public var title: String = ""
  /// Plain text so tile bodies stay queryable and agent-legible.
  public var content: String = ""
  public var originX: Double = 0
  public var originY: Double = 0
  public var width: Double = 220
  public var height: Double = 140
  public var zIndex: Int = 0
  /// Room-unique ⌘-digit camera shortcut (1–9), or nil.
  public var shortcutDigit: Int?
  /// Sticky tiles only, `StickyColor` raw value; nil elsewhere.
  public var stickyColorRaw: String?
  public var profileRaw: String?
  public var taskReviewRaw: String?
  public var createdAt: Date
  public var updatedAt: Date

  public init(
    id: UUID,
    roomID: Room.ID,
    workspaceID: Workspace.ID? = nil,
    kindRaw: String = CanvasNodeKind.placeholder.rawValue,
    title: String = "",
    content: String = "",
    originX: Double = 0,
    originY: Double = 0,
    width: Double = 220,
    height: Double = 140,
    zIndex: Int = 0,
    shortcutDigit: Int? = nil,
    stickyColorRaw: String? = nil,
    profileRaw: String? = nil,
    taskReviewRaw: String? = nil,
    createdAt: Date,
    updatedAt: Date
  ) {
    self.id = id
    self.roomID = roomID
    self.workspaceID = workspaceID
    self.kindRaw = kindRaw
    self.title = title
    self.content = content
    self.originX = originX
    self.originY = originY
    self.width = width
    self.height = height
    self.zIndex = zIndex
    self.shortcutDigit = shortcutDigit
    self.stickyColorRaw = stickyColorRaw
    self.profileRaw = profileRaw
    self.taskReviewRaw = taskReviewRaw
    self.createdAt = createdAt
    self.updatedAt = updatedAt
  }

  public var kind: CanvasNodeKind {
    get { CanvasNodeKind(rawValue: kindRaw) ?? .placeholder }
    set { kindRaw = newValue.rawValue }
  }

  public var stickyColor: StickyColor? {
    get { stickyColorRaw.flatMap(StickyColor.init(rawValue:)) }
    set { stickyColorRaw = newValue?.rawValue }
  }

  public var taskReview: TaskReviewBinding? {
    get {
      taskReviewRaw.flatMap { try? JSONDecoder().decode(TaskReviewBinding.self, from: Data($0.utf8)) }
    }
    set {
      taskReviewRaw = newValue.map {
        String(decoding: try! JSONEncoder().encode($0), as: UTF8.self)
      }
    }
  }

  public var frame: CanvasRect {
    get {
      CanvasRect(x: originX, y: originY, width: width, height: height)
    }
    set {
      originX = newValue.origin.x
      originY = newValue.origin.y
      width = newValue.size.width
      height = newValue.size.height
    }
  }

  public var canvasNode: CanvasNode {
    CanvasNode(
      id: CanvasNodeID(rawValue: id),
      kind: kind,
      title: title,
      frame: frame,
      content: content,
      workspaceID: workspaceID,
      shortcutDigit: shortcutDigit,
      stickyColor: stickyColor,
      profile: profileRaw.flatMap { try? JSONDecoder().decode(AgentProfile.self, from: Data($0.utf8)) },
      taskReview: taskReview
    )
  }

  public static func from(
    node: CanvasNode,
    roomID: Room.ID,
    zIndex: Int,
    createdAt: Date,
    updatedAt: Date
  ) -> Tile {
    Tile(
      id: node.id.rawValue,
      roomID: roomID,
      workspaceID: node.workspaceID.map(Workspace.ID.init),
      kindRaw: node.kind.rawValue,
      title: node.title,
      content: node.content,
      originX: node.frame.origin.x,
      originY: node.frame.origin.y,
      width: node.frame.size.width,
      height: node.frame.size.height,
      zIndex: zIndex,
      shortcutDigit: node.shortcutDigit,
      stickyColorRaw: node.stickyColor?.rawValue,
      profileRaw: node.profile.map { String(decoding: try! JSONEncoder().encode($0), as: UTF8.self) },
      taskReviewRaw: node.taskReview.map { String(decoding: try! JSONEncoder().encode($0), as: UTF8.self) },
      createdAt: createdAt,
      updatedAt: updatedAt
    )
  }
}

/// References survive tile deletion so a missing source or owner stays explicit.
@Table("mosaicTasks")
public nonisolated struct MosaicTaskRecord: Hashable, Identifiable, Sendable {
  public let id: UUID
  public var title: String
  public var goal: String
  public var sourceTileID: UUID
  public var sessionTileID: UUID
  public var createdAt: Date

  public init(task: MosaicTask) {
    id = task.id
    title = task.title
    goal = task.goal
    sourceTileID = task.sourceTileID.rawValue
    sessionTileID = task.sessionTileID.rawValue
    createdAt = task.createdAt
  }

  public var mosaicTask: MosaicTask {
    MosaicTask(
      id: id,
      title: title,
      goal: goal,
      sourceTileID: CanvasNodeID(rawValue: sourceTileID),
      sessionTileID: CanvasNodeID(rawValue: sessionTileID),
      createdAt: createdAt
    )
  }
}
