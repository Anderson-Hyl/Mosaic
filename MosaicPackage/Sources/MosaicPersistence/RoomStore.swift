import Dependencies
import Foundation
import IssueReporting
import MosaicCore
import SQLiteData

/// Durable room layout: Room → (optional) Workspace → Tile.
///
/// A room is one canvas. Workspaces are optional regions on that canvas; a
/// room may hold only free tiles with no workspace at all.
public struct RoomSnapshot: Equatable, Sendable {
  public var roomID: UUID
  /// The focused workspace, if any. Nil when the room has none, or none is
  /// active — free tiles still load on the canvas either way.
  public var workspaceID: UUID?
  public var roomName: String
  public var workspaceName: String
  /// Project folder of the focused workspace, if any.
  public var workspaceDirectory: String?
  /// Project folder of the room. Free tiles inherit this.
  public var roomDirectory: String?
  /// Every workspace region drawn on this room's canvas.
  public var workspaces: [CanvasWorkspaceRegion]
  /// Every tile on this room's canvas, regardless of which region it sits in.
  public var nodes: [CanvasNode]
  public var viewport: CanvasViewport
  public var backgroundStyle: CanvasBackgroundStyle
  public var isLobby: Bool

  public init(
    roomID: UUID,
    workspaceID: UUID? = nil,
    roomName: String,
    workspaceName: String = "",
    workspaceDirectory: String? = nil,
    roomDirectory: String? = nil,
    workspaces: [CanvasWorkspaceRegion] = [],
    nodes: [CanvasNode],
    viewport: CanvasViewport,
    backgroundStyle: CanvasBackgroundStyle,
    isLobby: Bool = false
  ) {
    self.roomID = roomID
    self.workspaceID = workspaceID
    self.roomName = roomName
    self.workspaceName = workspaceName
    self.workspaceDirectory = workspaceDirectory
    self.roomDirectory = roomDirectory
    self.workspaces = workspaces
    self.nodes = nodes
    self.viewport = viewport
    self.backgroundStyle = backgroundStyle
    self.isLobby = isLobby
  }
}

/// Coarse-grained persistence for the active room / workspace canvas.
public enum RoomStore {
  /// Loads the last-opened room, or the lobby on a first launch.
  ///
  /// The lobby is created by migration and re-seeded here if it is missing.
  /// Existing databases with no last-opened pointer keep the oldest ordinary
  /// room (upgrade), not a sudden jump to the new lobby.
  public static func loadOrCreateActiveRoom() async throws -> RoomSnapshot {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.uuid) var uuid
    @Dependency(\.date.now) var now

    return try await database.write { db in
      try ensureLobby(db: db, uuid: uuid, now: now)
      if let existing = try fetchActiveRoom(db: db, now: now) {
        return existing
      }
      return try seedLobby(db: db, uuid: uuid, now: now)
    }
  }

  /// Persists viewport, background style, and tile geometry for the room's
  /// canvas.
  ///
  /// Selection and focus are intentionally omitted — they are runtime-only.
  /// `workspaceID` is accepted for call-site continuity but unused: one room
  /// is one canvas, and the save covers all of it.
  public static func persistCanvas(
    roomID: UUID,
    workspaceID: UUID? = nil,
    viewport: CanvasViewport,
    backgroundStyle: CanvasBackgroundStyle,
    workspaces: [CanvasWorkspaceRegion] = [],
    nodes: [CanvasNode]
  ) async throws {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.date.now) var now

    let clamped = viewport.clamped()
    try await database.write { db in
      if var room = try Room.find(roomID).fetchOne(db) {
        room.viewport = clamped
        room.backgroundStyle = backgroundStyle
        room.updatedAt = now
        try Room.upsert { room }.execute(db)
      } else {
        reportIssue("Missing room \(roomID) while persisting canvas.")
        return
      }

      // Region geometry is authored on the canvas, so persist it back. A
      // region with no row is *re-created* — that is what makes undoing a
      // workspace deletion durable, not just visual.
      for region in workspaces {
        if var workspace = try Workspace.find(region.id).fetchOne(db) {
          workspace.name = region.name
          workspace.summary = region.summary
          workspace.directoryPath = region.directoryPath
          workspace.layout = region.layout
          workspace.accent = region.accent
          workspace.wallpaper = region.wallpaper
          workspace.originX = region.frame.origin.x
          workspace.originY = region.frame.origin.y
          workspace.width = region.frame.size.width
          workspace.height = region.frame.size.height
          workspace.updatedAt = now
          try Workspace.upsert { workspace }.execute(db)
        } else {
          try Workspace.insert {
            Workspace(
              id: region.id,
              roomID: roomID,
              name: region.name,
              summary: region.summary,
              directoryPath: region.directoryPath,
              layoutRaw: region.layout.rawValue,
              accentRaw: region.accent.rawValue,
              originX: region.frame.origin.x,
              originY: region.frame.origin.y,
              width: region.frame.size.width,
              height: region.frame.size.height,
              backgroundStyleRaw: region.wallpaper.rawValue,
              createdAt: now,
              updatedAt: now
            )
          }
          .execute(db)
        }
      }

      let existingTiles = try Tile
        .where { $0.roomID.eq(roomID) }
        .order(by: \.zIndex)
        .fetchAll(db)
      let existingByID = Dictionary(uniqueKeysWithValues: existingTiles.map { ($0.id, $0) })
      let nodeIDs = Set(nodes.map(\.id.rawValue))

      for (index, node) in nodes.enumerated() {
        // Membership follows the tile's position, so it is recomputed on save.
        let owner = workspaces.region(containing: node.frame)?.id
        if var tile = existingByID[node.id.rawValue] {
          tile.kind = node.kind
          tile.title = node.title
          tile.content = node.content
          tile.frame = node.frame
          tile.workspaceID = owner
          tile.zIndex = index
          tile.shortcutDigit = node.shortcutDigit
          tile.stickyColor = node.stickyColor
          tile.updatedAt = now
          try Tile.upsert { tile }.execute(db)
        } else {
          let tile = Tile.from(
            node: node,
            roomID: roomID,
            workspaceID: owner,
            zIndex: index,
            createdAt: now,
            updatedAt: now
          )
          try Tile.insert { tile }.execute(db)
        }
      }

      for tile in existingTiles where !nodeIDs.contains(tile.id) {
        try Tile.find(tile.id).delete().execute(db)
      }
    }
  }

  /// Removes a room and everything it owns (workspaces and tiles cascade).
  /// When the last room goes, a fresh default is seeded so the app always has
  /// a canvas to show.
  ///
  /// - Returns: the updated outline and a snapshot for a remaining room (a
  ///   sibling, or the newly seeded default) so the UI can leave a deleted
  ///   active room.
  public static func deleteRoom(roomID: UUID) async throws -> (
    outline: [RoomOutline],
    fallback: RoomSnapshot
  ) {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.uuid) var uuid
    @Dependency(\.date.now) var now

    return try await database.write { db in
      if let room = try Room.find(roomID).fetchOne(db), room.isLobby {
        try ensureLobby(db: db, uuid: uuid, now: now)
        let outline = try readOutline(db: db)
        guard let fallback = try fetchActiveRoom(db: db, now: now) else {
          reportIssue("Lobby refused delete but no room loaded.")
          struct NoRoomAfterDelete: Error {}
          throw NoRoomAfterDelete()
        }
        return (outline, fallback)
      }

      try Room.find(roomID).delete().execute(db)

      var outline = try readOutline(db: db)
      if outline.isEmpty {
        _ = try seedLobby(db: db, uuid: uuid, now: now)
        outline = try readOutline(db: db)
      }

      guard let fallback = try fetchActiveRoom(db: db, now: now) else {
        reportIssue("No room left after deleteRoom.")
        struct NoRoomAfterDelete: Error {}
        throw NoRoomAfterDelete()
      }
      return (outline, fallback)
    }
  }

  // MARK: - Private

  private static func fetchActiveRoom(
    db: Database,
    now: Date
  ) throws -> RoomSnapshot? {
    let rooms = try Room.fetchAll(db)
    guard !rooms.isEmpty else { return nil }

    let lastOpenedID = try AppSettings.find(AppSettings.singletonID).fetchOne(db)?
      .lastOpenedRoomID
    var room: Room
    if let lastOpenedID, let stamped = rooms.first(where: { $0.id == lastOpenedID }) {
      room = stamped
    } else if let legacy = rooms.filter({ !$0.isLobby }).min(by: Self.createdOrder) {
      room = legacy
    } else if let lobby = rooms.first(where: \.isLobby) {
      room = lobby
    } else if let first = rooms.min(by: Self.createdOrder) {
      room = first
    } else {
      return nil
    }

    // The recorded choice can dangle after deleting the active workspace.
    // Fall back to any remaining workspace; if the room has none, load it
    // with no active workspace — free tiles still make a valid canvas. Do
    // *not* invent a bare workspace: a room of free tiles is intentional.
    // An empty *database* (no rooms) still seeds a lobby elsewhere.
    let workspace =
      try room.activeWorkspaceID.flatMap { try Workspace.find($0).fetchOne(db) }
      ?? Workspace
        .where { $0.roomID.eq(room.id) }
        .order(by: \.createdAt)
        .fetchOne(db)
    if room.activeWorkspaceID != workspace?.id {
      room.activeWorkspaceID = workspace?.id
    }
    try markOpened(room: &room, now: now, db: db)

    return try roomSnapshot(room: room, workspace: workspace, db: db)
  }

  private static func createdOrder(_ lhs: Room, _ rhs: Room) -> Bool {
    if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
    return lhs.id.uuidString < rhs.id.uuidString
  }

  static func markOpened(room: inout Room, now: Date, db: Database) throws {
    room.lastOpenedAt = now
    room.updatedAt = now
    try Room.upsert { room }.execute(db)

    var settings =
      try AppSettings.find(AppSettings.singletonID).fetchOne(db)
      ?? AppSettings(updatedAt: now)
    settings.lastOpenedRoomID = room.id
    settings.updatedAt = now
    try AppSettings.upsert { settings }.execute(db)
  }

  /// One room's canvas snapshot: every tile and every region, with an optional
  /// focused workspace for sidebar / terminal-directory defaults.
  static func roomSnapshot(
    room: Room,
    workspace: Workspace?,
    db: Database
  ) throws -> RoomSnapshot {
    // Workspaces created while this room was off-screen land with a zero frame
    // (outline only). Opening the room is the moment they get geometry — or
    // they stay forever in the sidebar at 0 tiles and cannot be focused.
    try placeUnplacedWorkspaces(roomID: room.id, db: db)
    let tiles = try Tile
      .where { $0.roomID.eq(room.id) }
      .order(by: \.zIndex)
      .fetchAll(db)
    let regions = try workspaceRegions(roomID: room.id, db: db)
    return RoomSnapshot(
      roomID: room.id,
      workspaceID: workspace?.id,
      roomName: room.name,
      workspaceName: workspace?.name ?? "",
      workspaceDirectory: workspace?.directoryPath,
      roomDirectory: room.directoryPath,
      workspaces: regions,
      nodes: tiles.map(\.canvasNode),
      viewport: room.viewport,
      backgroundStyle: room.backgroundStyle,
      isLobby: room.isLobby
    )
  }

  /// Assigns a drawable frame to every zero-geometry workspace in the room.
  ///
  /// Agent/MCP can create a workspace in a room that is not loaded; those rows
  /// stay in the outline with width/height 0 until this runs (on open).
  static func placeUnplacedWorkspaces(roomID: UUID, db: Database) throws {
    @Dependency(\.date.now) var now
    let workspaces = try Workspace
      .where { $0.roomID.eq(roomID) }
      .order(by: \.createdAt)
      .fetchAll(db)
    var occupied: [CanvasRect] = workspaces.compactMap { workspace in
      guard workspace.width > 0, workspace.height > 0 else { return nil }
      return CanvasRect(
        x: workspace.originX,
        y: workspace.originY,
        width: workspace.width,
        height: workspace.height
      )
    }
    let template = defaultRoomWorkspaceFrame
    var cascade = 0
    for var workspace in workspaces where workspace.width <= 0 || workspace.height <= 0 {
      var frame = template.offset(
        by: CanvasPoint(x: Double(cascade) * 48, y: Double(cascade) * 48)
      )
      while occupied.contains(where: { $0.intersects(frame.expanded(by: 24)) }) {
        cascade += 1
        frame = template.offset(
          by: CanvasPoint(x: Double(cascade) * 48, y: Double(cascade) * 48)
        )
        if cascade > 48 { break }
      }
      workspace.originX = frame.origin.x
      workspace.originY = frame.origin.y
      workspace.width = frame.width
      workspace.height = frame.height
      workspace.updatedAt = now
      try Workspace.upsert { workspace }.execute(db)
      occupied.append(frame)
      cascade += 1
    }
  }

  static func ensureLobby(
    db: Database,
    uuid: UUIDGenerator,
    now: Date
  ) throws {
    if var lobby = try Room.where { $0.isLobby.eq(true) }.fetchOne(db) {
      if lobby.name != Room.lobbyName || lobby.directoryPath != nil {
        lobby.name = Room.lobbyName
        lobby.directoryPath = nil
        try Room.upsert { lobby }.execute(db)
      }
      return
    }
    _ = try seedLobby(db: db, uuid: uuid, now: now)
  }

  private static func seedLobby(
    db: Database,
    uuid: UUIDGenerator,
    now: Date
  ) throws -> RoomSnapshot {
    let id: UUID
    if try Room.find(Room.lobbyID).fetchOne(db) == nil {
      id = Room.lobbyID
    } else {
      id = uuid()
    }
    let room = Room(
      id: id,
      name: Room.lobbyName,
      isLobby: true,
      createdAt: now,
      updatedAt: now
    )
    try Room.insert { room }.execute(db)
    return try roomSnapshot(room: room, workspace: nil, db: db)
  }

  /// A populated working room for tests. Production first launch is the lobby.
  public static func seedDemoRoom() async throws -> RoomSnapshot {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.uuid) var uuid
    @Dependency(\.date.now) var now
    return try await database.write { db in
      try seedDemoRoom(db: db, uuid: uuid, now: now)
    }
  }

  private static func seedDemoRoom(
    db: Database,
    uuid: UUIDGenerator,
    now: Date
  ) throws -> RoomSnapshot {
    let roomID = uuid()
    let workspaceID = uuid()

    let room = Room(
      id: roomID,
      name: "Main Room",
      directoryPath: FileManager.default.homeDirectoryForCurrentUser.path,
      activeWorkspaceID: workspaceID,
      viewportCenterX: 0,
      viewportCenterY: 0,
      viewportZoom: 1,
      backgroundStyleRaw: CanvasBackgroundStyle.grid.rawValue,
      createdAt: now,
      updatedAt: now
    )
    // Seeded as a *placed* region with a layout, so a fresh install shows what
    // a workspace actually is rather than an empty row in the sidebar.
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let workspace = Workspace(
      id: workspaceID,
      roomID: roomID,
      name: "Project",
      directoryPath: home,
      layoutRaw: WorkspaceLayout.halves.rawValue,
      originX: 40,
      originY: -200,
      width: 660,
      height: 380,
      createdAt: now,
      updatedAt: now
    )

    let demoNodes = demoCanvasNodes(uuid: uuid)
    let seededRegion = CanvasWorkspaceRegion(
      id: workspace.id,
      name: workspace.name,
      summary: workspace.summary,
      directoryPath: workspace.directoryPath,
      frame: workspace.frame,
      layout: workspace.layout,
      accent: workspace.accent,
      wallpaper: workspace.wallpaper
    )
    let tiles = demoNodes.enumerated().map { index, node in
      Tile.from(
        node: node,
        roomID: roomID,
        // Membership is geometric here too, so the seed is self-consistent.
        workspaceID: [seededRegion].region(containing: node.frame)?.id,
        zIndex: index,
        createdAt: now,
        updatedAt: now
      )
    }

    try db.seed {
      room
      workspace
      for tile in tiles {
        tile
      }
    }

    return RoomSnapshot(
      roomID: roomID,
      workspaceID: workspaceID,
      roomName: room.name,
      workspaceName: workspace.name,
      workspaceDirectory: workspace.directoryPath,
      roomDirectory: room.directoryPath,
      workspaces: [seededRegion],
      nodes: demoNodes,
      viewport: room.viewport,
      backgroundStyle: room.backgroundStyle,
      isLobby: false
    )
  }

  public struct TileJumpRecord: Equatable, Sendable {
    public var id: UUID
    public var roomID: UUID
    public var roomName: String
    public var title: String
    public var kind: CanvasNodeKind
    public var shortcutDigit: Int?

    public init(
      id: UUID,
      roomID: UUID,
      roomName: String,
      title: String,
      kind: CanvasNodeKind,
      shortcutDigit: Int? = nil
    ) {
      self.id = id
      self.roomID = roomID
      self.roomName = roomName
      self.title = title
      self.kind = kind
      self.shortcutDigit = shortcutDigit
    }
  }

  public static func tiles(ids: [UUID]) async throws -> [TileJumpRecord] {
    guard !ids.isEmpty else { return [] }
    @Dependency(\.defaultDatabase) var database
    let wanted = Set(ids)
    return try await database.read { db in
      let tiles = try Tile.fetchAll(db).filter { wanted.contains($0.id) }
      let rooms = Dictionary(uniqueKeysWithValues: try Room.fetchAll(db).map { ($0.id, $0.name) })
      return tiles.compactMap { tile in
        guard let roomName = rooms[tile.roomID] else { return nil }
        return TileJumpRecord(
          id: tile.id,
          roomID: tile.roomID,
          roomName: roomName,
          title: tile.title,
          kind: tile.kind,
          shortcutDigit: tile.shortcutDigit
        )
      }
    }
  }

  public static func tileIDs(roomID: UUID) async throws -> [CanvasNodeID] {
    @Dependency(\.defaultDatabase) var database
    return try await database.read { db in
      try Tile
        .where { $0.roomID.eq(roomID) }
        .fetchAll(db)
        .map { CanvasNodeID(rawValue: $0.id) }
    }
  }

  public static func tileIDs(
    kind: CanvasNodeKind,
    roomID: UUID? = nil
  ) async throws -> [CanvasNodeID] {
    @Dependency(\.defaultDatabase) var database
    return try await database.read { db in
      let tiles: [Tile]
      if let roomID {
        tiles = try Tile
          .where { $0.kindRaw.eq(kind.rawValue) && $0.roomID.eq(roomID) }
          .fetchAll(db)
      } else {
        tiles = try Tile
          .where { $0.kindRaw.eq(kind.rawValue) }
          .fetchAll(db)
      }
      return tiles.map { CanvasNodeID(rawValue: $0.id) }
    }
  }

  /// Workspaces of a room, as canvas regions.
  ///
  /// A workspace with no geometry yet (width or height of zero) is not drawn —
  /// it exists in the tree but has never been placed on the canvas.
  static func workspaceRegions(roomID: UUID, db: Database) throws -> [CanvasWorkspaceRegion] {
    try Workspace
      .where { $0.roomID.eq(roomID) }
      .order(by: \.createdAt)
      .fetchAll(db)
      .filter { $0.width > 0 && $0.height > 0 }
      .map { workspace in
        CanvasWorkspaceRegion(
          id: workspace.id,
          name: workspace.name,
          summary: workspace.summary,
          directoryPath: workspace.directoryPath,
          frame: CanvasRect(
            x: workspace.originX,
            y: workspace.originY,
            width: workspace.width,
            height: workspace.height
          ),
          layout: workspace.layout,
          accent: workspace.accent,
          wallpaper: workspace.wallpaper
        )
      }
  }

  /// Seed layout: two tiles snapped into the region's halves, two free tiles
  /// outside it, so both kinds of membership are visible on first launch.
  private static func demoCanvasNodes(uuid: UUIDGenerator) -> [CanvasNode] {
    let region = CanvasRect(x: 40, y: -200, width: 660, height: 380)
    let slots = WorkspaceLayout.halves.slots(in: region)

    return [
      CanvasNode(
        id: CanvasNodeID(rawValue: uuid()),
        kind: .note,
        title: "Readme",
        frame: slots.first ?? CanvasRect(x: 60, y: -160, width: 300, height: 300),
        content: """
          This note sits inside the Project workspace.

          Drag it out and it becomes free; drag a tile in and it snaps to a slot.
          """
      ),
      CanvasNode(
        id: CanvasNodeID(rawValue: uuid()),
        kind: .terminal,
        title: "Repo shell",
        frame: slots.count > 1 ? slots[1] : CanvasRect(x: 380, y: -160, width: 300, height: 300)
      ),
      CanvasNode(
        id: CanvasNodeID(rawValue: uuid()),
        kind: .note,
        title: "Scratch",
        frame: CanvasRect(x: -360, y: -160, width: 260, height: 180),
        content: "A free tile: it belongs to the room, not to any workspace."
      ),
      CanvasNode(
        id: CanvasNodeID(rawValue: uuid()),
        kind: .placeholder,
        title: "Far tile",
        frame: CanvasRect(x: -360, y: 80, width: 220, height: 140)
      ),
    ]
  }
}
