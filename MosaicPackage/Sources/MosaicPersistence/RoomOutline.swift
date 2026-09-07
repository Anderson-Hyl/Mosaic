import Dependencies
import Foundation
import IssueReporting
import MosaicCore
import SQLiteData

/// One workspace as the sidebar sees it: a name and how many tiles it holds.
public struct WorkspaceOutline: Equatable, Identifiable, Sendable {
  public var id: UUID
  public var roomID: UUID
  public var name: String
  public var summary: String
  public var directoryPath: String?
  public var anchor: CanvasPoint?
  public var shortcutDigit: Int?
  public var isFolded: Bool
  public var tileCount: Int
  /// Title-strip color — the sidebar folder glyph uses the same swatch.
  public var accent: WorkspaceAccent

  public init(
    id: UUID,
    roomID: UUID,
    name: String,
    summary: String = "",
    directoryPath: String? = nil,
    anchor: CanvasPoint? = nil,
    shortcutDigit: Int? = nil,
    isFolded: Bool = false,
    tileCount: Int,
    accent: WorkspaceAccent = .standard
  ) {
    self.id = id
    self.roomID = roomID
    self.name = name
    self.summary = summary
    self.directoryPath = directoryPath
    self.anchor = anchor
    self.shortcutDigit = shortcutDigit
    self.isFolded = isFolded
    self.tileCount = tileCount
    self.accent = accent
  }

}

/// One tile outside every workspace, as the sidebar lists it: free tiles get a
/// row each, unlike workspace tiles, which are only counted.
public struct FreeTileOutline: Equatable, Identifiable, Sendable {
  public var id: UUID
  public var title: String
  public var kind: CanvasNodeKind

  public init(id: UUID, title: String, kind: CanvasNodeKind) {
    self.id = id
    self.title = title
    self.kind = kind
  }
}

/// One room and its workspaces. Workspace tiles are counted, never listed —
/// the tree stops at the workspace level. Free tiles have no workspace row to
/// be counted on, so they are listed instead.
public struct RoomOutline: Equatable, Identifiable, Sendable {
  public var id: UUID
  public var name: String
  /// Project folder free tiles inherit — also what Room Settings edits.
  public var directoryPath: String?
  public var pinnedAt: Date?
  public var tint: WorkspaceAccent?
  public var isLobby: Bool
  public var lastOpenedAt: Date?
  public var workspaces: [WorkspaceOutline]
  /// Tiles on this room's canvas that sit outside every workspace.
  public var freeTiles: [FreeTileOutline]

  public init(
    id: UUID,
    name: String,
    directoryPath: String? = nil,
    pinnedAt: Date? = nil,
    tint: WorkspaceAccent? = nil,
    isLobby: Bool = false,
    lastOpenedAt: Date? = nil,
    workspaces: [WorkspaceOutline],
    freeTiles: [FreeTileOutline] = []
  ) {
    self.id = id
    self.name = name
    self.directoryPath = directoryPath
    self.pinnedAt = pinnedAt
    self.tint = tint
    self.isLobby = isLobby
    self.lastOpenedAt = lastOpenedAt
    self.workspaces = workspaces
    self.freeTiles = freeTiles
  }

  public var isPinned: Bool { pinnedAt != nil }

  public var freeTileCount: Int {
    freeTiles.count
  }

  public var tileCount: Int {
    workspaces.reduce(freeTileCount) { $0 + $1.tileCount }
  }
}

/// Why `RoomStore.activateWorkspace` refused to load a canvas.
///
/// Typed so callers can distinguish a missing id from a room/workspace mismatch
/// without treating `nil` as both "failed" and "not found". Runtime reporting
/// stays at the AppFeature boundary via `withErrorReporting`.
public enum WorkspaceActivationError: Error, Equatable, Sendable {
  case missingRoom(UUID)
  case missingWorkspace(UUID)
  case workspaceNotInRoom(workspaceID: UUID, roomID: UUID, actualRoomID: UUID)
}

public enum WorkspaceRoomMoveError: Error, Equatable, Sendable {
  case invalidGeometry
  case noAvailableSpace
}

extension RoomStore {
  /// The whole Room → Workspace tree, with tile counts.
  public static func loadOutline() async throws -> [RoomOutline] {
    @Dependency(\.defaultDatabase) var database
    return try await database.read { db in
      try readOutline(db: db)
    }
  }

  /// Loads a room's canvas, optionally focusing a workspace.
  ///
  /// One room is one canvas: tiles and regions always come back in full.
  /// `workspaceID` selects the active workspace for the sidebar and for the
  /// terminal default folder. Pass `nil` to open a room with no active
  /// workspace — valid when the room has only free tiles, or when the caller
  /// is clearing focus.
  ///
  /// - Throws: `WorkspaceActivationError` when the room is missing, or when a
  ///   non-nil workspace id is missing / belongs to another room.
  public static func activateWorkspace(
    roomID: UUID,
    workspaceID: UUID?
  ) async throws -> RoomSnapshot {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.date.now) var now

    return try await database.write { db in
      guard var room = try Room.find(roomID).fetchOne(db) else {
        throw WorkspaceActivationError.missingRoom(roomID)
      }

      let workspace: Workspace?
      if let workspaceID {
        guard let found = try Workspace.find(workspaceID).fetchOne(db) else {
          throw WorkspaceActivationError.missingWorkspace(workspaceID)
        }
        guard found.roomID == roomID else {
          throw WorkspaceActivationError.workspaceNotInRoom(
            workspaceID: workspaceID,
            roomID: roomID,
            actualRoomID: found.roomID
          )
        }
        workspace = found
      } else {
        workspace = nil
      }

      room.activeWorkspaceID = workspace?.id
      try RoomStore.markOpened(room: &room, now: now, db: db)

      return try roomSnapshot(room: room, workspace: workspace, db: db)
    }
  }

  /// Adds a room. Optionally seeds a starter workspace region on the canvas.
  ///
  /// Free-tile-only rooms are valid: pass `includeStarterWorkspace: false` so
  /// the room is just a canvas + project folder, without a blank same-named
  /// area. Agents that want a ready-made region leave the default on.
  ///
  /// - Parameters:
  ///   - id, workspaceID: pass them to name what is created up front — the MCP
  ///     surface does, so a tool can report ids without a round-trip.
  ///   - frame: where the first workspace sits when one is created.
  ///     Defaults to a placed region on the origin, which is where the default
  ///     viewport looks.
  ///   - includeStarterWorkspace: when false, only the room row is written.
  public static func createRoom(
    id: UUID? = nil,
    workspaceID: UUID? = nil,
    name: String,
    workspaceName: String = "Workspace",
    directoryPath: String? = nil,
    frame: CanvasRect = Self.defaultRoomWorkspaceFrame,
    workspaceAnchor: CanvasPoint? = nil,
    workspaceShortcutDigit: Int? = nil,
    includeStarterWorkspace: Bool = true
  ) async throws -> [RoomOutline] {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.uuid) var uuid
    @Dependency(\.date.now) var now

    return try await database.write { db in
      let roomID = id ?? uuid()
      if includeStarterWorkspace {
        let workspaceID = workspaceID ?? uuid()
        guard CanvasWorkspace.isValidShortcut(workspaceShortcutDigit) else {
          throw CanvasPersistenceError.invalidWorkspaceShortcut(workspaceShortcutDigit!)
        }
        let anchor = workspaceAnchor ?? (frame.isEmpty ? nil : frame.center)
        try db.seed {
          Room(
            id: roomID,
            name: name,
            directoryPath: directoryPath,
            activeWorkspaceID: workspaceID,
            createdAt: now,
            updatedAt: now
          )
          Workspace(
            id: workspaceID,
            roomID: roomID,
            name: workspaceName,
            directoryPath: directoryPath,
            anchorX: anchor?.x,
            anchorY: anchor?.y,
            shortcutDigit: workspaceShortcutDigit,
            createdAt: now,
            updatedAt: now
          )
        }
      } else {
        try db.seed {
          Room(
            id: roomID,
            name: name,
            directoryPath: directoryPath,
            activeWorkspaceID: nil,
            createdAt: now,
            updatedAt: now
          )
        }
      }
      return try readOutline(db: db)
    }
  }

  /// A new room's first workspace: the standard region size, centered on the
  /// origin — where `CanvasViewport.default` is already looking.
  public static let defaultRoomWorkspaceFrame = CanvasRect(
    x: -320,
    y: -210,
    width: 640,
    height: 420
  )

  /// - Parameters:
  ///   - id: pass one to name the workspace up front — the MCP surface does,
  ///     so a tool can report what it created without a round-trip. Nil lets
  ///     the store choose.
  ///   - frame: where the region sits on the room's canvas. A zero frame
  ///     leaves the workspace unplaced, so it appears in the tree but is not
  ///     drawn.
  public static func createWorkspace(
    id: UUID? = nil,
    roomID: UUID,
    name: String,
    directoryPath: String? = nil,
    frame: CanvasRect = .zero,
    anchor: CanvasPoint? = nil,
    layout: WorkspaceLayout = .freeform,
    accent: WorkspaceAccent = .standard,
    shortcutDigit: Int? = nil
  ) async throws -> [RoomOutline] {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.uuid) var uuid
    @Dependency(\.date.now) var now

    return try await database.write { db in
      guard try Room.find(roomID).fetchOne(db) != nil else {
        reportIssue("Missing room \(roomID) while creating a workspace.")
        return try readOutline(db: db)
      }
      guard CanvasWorkspace.isValidShortcut(shortcutDigit) else {
        throw CanvasPersistenceError.invalidWorkspaceShortcut(shortcutDigit!)
      }
      if let shortcutDigit {
        let duplicate = try Workspace.where { columns in
          columns.roomID.eq(roomID) && columns.shortcutDigit.eq(shortcutDigit)
        }.fetchOne(db)
        if duplicate != nil {
          throw CanvasPersistenceError.duplicateWorkspaceShortcut(shortcutDigit)
        }
      }
      let workspaceID = id ?? uuid()
      let resolvedAnchor = anchor ?? (frame.isEmpty ? nil : frame.center)
      try Workspace.insert {
        Workspace(
          id: workspaceID,
            roomID: roomID,
            name: name,
            directoryPath: directoryPath,
            accentRaw: accent.rawValue,
          // Keep the requested size as a presentation hint for the legacy
          // renderer. Position remains the active anchor; no later load may
          // recover the anchor from these origin columns.
          originX: frame.isEmpty ? 0 : frame.origin.x,
          originY: frame.isEmpty ? 0 : frame.origin.y,
          width: frame.isEmpty ? 0 : frame.width,
          height: frame.isEmpty ? 0 : frame.height,
          anchorX: resolvedAnchor?.x,
          anchorY: resolvedAnchor?.y,
          shortcutDigit: shortcutDigit,
          createdAt: now,
          updatedAt: now
        )
      }
      .execute(db)
      return try readOutline(db: db)
    }
  }

  /// Just the regions of a room, for refreshing the canvas after a workspace is
  /// created or renamed without reloading every tile.
  public static func loadRegions(roomID: UUID) async throws -> [CanvasWorkspacePresentation] {
    @Dependency(\.defaultDatabase) var database
    return try await database.write { db in
      try placeUnplacedWorkspaces(roomID: roomID, db: db)
      return try workspacePresentations(roomID: roomID, db: db)
    }
  }

  /// Renaming is the one edit the sidebar needs today.
  public static func renameRoom(roomID: UUID, name: String) async throws -> [RoomOutline] {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.date.now) var now
    return try await database.write { db in
      guard var room = try Room.find(roomID).fetchOne(db) else {
        return try readOutline(db: db)
      }
      if room.isLobby {
        return try readOutline(db: db)
      }
      room.name = name
      room.updatedAt = now
      try Room.upsert { room }.execute(db)
      return try readOutline(db: db)
    }
  }

  /// - Parameter summary: pass nil to leave the description untouched.
  public static func renameWorkspace(
    workspaceID: UUID,
    name: String,
    summary: String? = nil
  ) async throws -> [RoomOutline] {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.date.now) var now
    return try await database.write { db in
      guard var workspace = try Workspace.find(workspaceID).fetchOne(db) else {
        return try readOutline(db: db)
      }
      workspace.name = name
      if let summary {
        workspace.summary = summary
      }
      workspace.updatedAt = now
      try Workspace.upsert { workspace }.execute(db)
      return try readOutline(db: db)
    }
  }

  /// Sets a workspace-local shortcut with the same range and room-uniqueness
  /// rules used by the in-memory reducer. Nil clears the assignment.
  public static func setWorkspaceShortcut(
    workspaceID: UUID,
    digit: Int?
  ) async throws -> [RoomOutline] {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.date.now) var now
    return try await database.write { db in
      guard var workspace = try Workspace.find(workspaceID).fetchOne(db) else {
        return try readOutline(db: db)
      }
      guard CanvasWorkspace.isValidShortcut(digit) else {
        throw CanvasPersistenceError.invalidWorkspaceShortcut(digit!)
      }
      if let digit {
        let duplicate = try Workspace
          .where { columns in columns.roomID.eq(workspace.roomID) }
          .fetchAll(db)
          .contains { candidate in
            candidate.id != workspaceID && candidate.shortcutDigit == digit
          }
        if duplicate {
          throw CanvasPersistenceError.duplicateWorkspaceShortcut(digit)
        }
      }
      guard workspace.shortcutDigit != digit else { return try readOutline(db: db) }
      workspace.shortcutDigit = digit
      workspace.updatedAt = now
      try Workspace.upsert { workspace }.execute(db)
      return try readOutline(db: db)
    }
  }

  /// Deletes a workspace, and optionally its explicit member tiles. The
  /// compatibility tile list is intersected with the stored member set so a
  /// stale geometry-derived caller can never delete unrelated free tiles.
  public static func deleteWorkspace(
    workspaceID: UUID,
    deletingTiles tileIDs: [UUID] = []
  ) async throws -> [RoomOutline] {
    @Dependency(\.defaultDatabase) var database
    return try await database.write { db in
      guard let workspace = try Workspace.find(workspaceID).fetchOne(db) else {
        return try readOutline(db: db)
      }
      let memberIDs = Set(
        try Tile
          .where { $0.workspaceID.eq(workspaceID) }
          .fetchAll(db)
          .filter { $0.roomID == workspace.roomID }
          .map(\.id)
      )
      try Workspace.find(workspaceID).delete().execute(db)
      for tileID in tileIDs where memberIDs.contains(tileID) {
        try Tile.find(tileID).delete().execute(db)
      }
      return try readOutline(db: db)
    }
  }

  /// Moves a workspace — and its explicit member tiles — onto another room's
  /// canvas. `tileIDs` is retained for source compatibility but is never used
  /// to derive membership.
  public static func moveWorkspace(
    workspaceID: UUID,
    toRoom destinationRoomID: UUID,
    tileIDs: [UUID]? = nil
  ) async throws -> [RoomOutline] {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.date.now) var now
    return try await database.write { db in
      guard try Room.find(destinationRoomID).fetchOne(db) != nil else {
        return try readOutline(db: db)
      }
      guard var workspace = try Workspace.find(workspaceID).fetchOne(db) else {
        return try readOutline(db: db)
      }
      guard workspace.roomID != destinationRoomID else {
        return try readOutline(db: db)
      }

      let sourceRoomID = workspace.roomID
      // Membership is read from the stored relationship only. The compatibility
      // id list cannot narrow the move: leaving an explicit member in the
      // source room would leave a cross-room workspace foreign key after the
      // workspace row moves. Every stored member travels with its workspace.
      let members = try Tile
        .where { $0.workspaceID.eq(workspaceID) }
        .fetchAll(db)
        .filter { $0.roomID == sourceRoomID }
      let tiles = members

      var occupied = try occupiedFrames(roomID: destinationRoomID, db: db)
      // The anchor is the only active position. Legacy origin columns may
      // retain the old rectangle for presentation sizing, but must never be
      // used as the source of a move or as a replacement anchor on reload.
      let compatibilityFrame = RoomStore.compatibilityFrame(for: workspace)
      let sourceFrame = compatibilityFrame.isEmpty ? defaultRoomWorkspaceFrame : compatibilityFrame
      let frames = [sourceFrame] + tiles.map(\.frame) + occupied
      guard frames.allSatisfy({
        [$0.minX, $0.minY, $0.maxX, $0.maxY].allSatisfy(\.isFinite)
          && $0.size.width >= 0 && $0.size.height >= 0
      }) else { throw WorkspaceRoomMoveError.invalidGeometry }
      let sourceBounds = tiles.reduce(sourceFrame) { $0.union($1.frame) }
      let obstacles = occupied
      let placed = cascadeFrame(size: sourceBounds.size, avoiding: &occupied)
      guard !obstacles.contains(where: { $0.intersects(placed.expanded(by: 24)) }) else {
        throw WorkspaceRoomMoveError.noAvailableSpace
      }
      let delta = CanvasPoint(
        x: placed.origin.x - sourceBounds.origin.x,
        y: placed.origin.y - sourceBounds.origin.y
      )

      if var source = try Room.find(workspace.roomID).fetchOne(db),
        source.activeWorkspaceID == workspace.id
      {
        source.activeWorkspaceID = nil
        source.updatedAt = now
        try Room.upsert { source }.execute(db)
      }

      workspace.roomID = destinationRoomID
      // The old rectangle remains untouched as a presentation adapter. The
      // active workspace identity has one durable position: its anchor.
      let sourceAnchor = workspace.anchor ?? sourceFrame.center
      workspace.anchor = CanvasPoint(x: sourceAnchor.x + delta.x, y: sourceAnchor.y + delta.y)
      let destinationWorkspaceShortcuts = Set(
        try Workspace
          .where { $0.roomID.eq(destinationRoomID) }
          .fetchAll(db)
          .filter { $0.id != workspace.id }
          .compactMap(\.shortcutDigit)
      )
      if let shortcut = workspace.shortcutDigit,
        destinationWorkspaceShortcuts.contains(shortcut)
      {
        // Workspace shortcuts share a room namespace. A cross-room move keeps
        // the assignment when available and clears it on collision, just as
        // tile shortcuts are cleared when a destination already claims one.
        workspace.shortcutDigit = nil
      }
      workspace.updatedAt = now
      try Workspace.upsert { workspace }.execute(db)

      let usedDigits = try usedShortcutDigits(roomID: destinationRoomID, db: db)
      try relocate(
        tiles: tiles,
        toRoom: destinationRoomID,
        workspaceID: workspaceID,
        delta: delta,
        usedDigits: usedDigits,
        now: now,
        db: db
      )
      return try readOutline(db: db)
    }
  }

  /// Moves free (or selected) tiles onto another room's canvas, keeping their
  /// formation. They land as free tiles; membership is explicitly cleared and
  /// the destination may have no workspace under them.
  public static func moveTiles(
    tileIDs: [UUID],
    toRoom destinationRoomID: UUID
  ) async throws -> [RoomOutline] {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.date.now) var now
    return try await database.write { db in
      guard try Room.find(destinationRoomID).fetchOne(db) != nil else {
        return try readOutline(db: db)
      }
      let tiles = try tileIDs.compactMap { try Tile.find($0).fetchOne(db) }
        .filter { $0.roomID != destinationRoomID }
      guard !tiles.isEmpty else { return try readOutline(db: db) }

      var occupied = try occupiedFrames(roomID: destinationRoomID, db: db)
      let bounds = tiles.map(\.frame).dropFirst().reduce(tiles[0].frame) { $0.union($1) }
      let placed = cascadeFrame(size: bounds.size, avoiding: &occupied)
      let delta = CanvasPoint(
        x: placed.origin.x - bounds.origin.x,
        y: placed.origin.y - bounds.origin.y
      )
      let usedDigits = try usedShortcutDigits(roomID: destinationRoomID, db: db)
      try relocate(
        tiles: tiles,
        toRoom: destinationRoomID,
        workspaceID: nil,
        delta: delta,
        usedDigits: usedDigits,
        now: now,
        db: db
      )
      return try readOutline(db: db)
    }
  }

  /// Creates a free-tile room and moves `tileIDs` onto it in one write.
  /// Sessions stay: tile ids do not change.
  public static func splitTilesToNewRoom(
    tileIDs: [UUID],
    name: String,
    directoryPath: String? = nil,
    id: UUID? = nil
  ) async throws -> (outline: [RoomOutline], roomID: UUID)? {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.uuid) var uuid
    @Dependency(\.date.now) var now
    let resolvedName = name.isEmpty ? "New Room" : name
    return try await database.write { db in
      let tiles = try tileIDs.compactMap { try Tile.find($0).fetchOne(db) }
      guard !tiles.isEmpty else { return nil }

      let roomID = id ?? uuid()
      if try Room.find(roomID).fetchOne(db) == nil {
        try db.seed {
          Room(
            id: roomID,
            name: resolvedName,
            directoryPath: directoryPath,
            activeWorkspaceID: nil,
            createdAt: now,
            updatedAt: now
          )
        }
      } else if var existing = try Room.find(roomID).fetchOne(db) {
        if existing.isLobby { return nil }
        existing.name = resolvedName
        existing.directoryPath = directoryPath
        existing.updatedAt = now
        try Room.upsert { existing }.execute(db)
      }

      let moving = tiles.filter { $0.roomID != roomID }
      guard !moving.isEmpty else { return (try readOutline(db: db), roomID) }

      var occupied = try occupiedFrames(roomID: roomID, db: db)
      let bounds = moving.map(\.frame).dropFirst().reduce(moving[0].frame) { $0.union($1) }
      let placed = cascadeFrame(size: bounds.size, avoiding: &occupied)
      let delta = CanvasPoint(
        x: placed.origin.x - bounds.origin.x,
        y: placed.origin.y - bounds.origin.y
      )
      let usedDigits = try usedShortcutDigits(roomID: roomID, db: db)
      try relocate(
        tiles: moving,
        toRoom: roomID,
        workspaceID: nil,
        delta: delta,
        usedDigits: usedDigits,
        now: now,
        db: db
      )
      return (try readOutline(db: db), roomID)
    }
  }

  /// Moves the split tiles back onto `sourceRoomID` at `frames`, then deletes
  /// the created room when nothing else lives there.
  public static func unsplitTiles(
    fromRoom createdRoomID: UUID,
    into sourceRoomID: UUID,
    frames: [UUID: CanvasRect]
  ) async throws -> [RoomOutline] {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.date.now) var now
    return try await database.write { db in
      guard createdRoomID != sourceRoomID else { return try readOutline(db: db) }
      guard try Room.find(sourceRoomID).fetchOne(db) != nil else {
        return try readOutline(db: db)
      }
      if let created = try Room.find(createdRoomID).fetchOne(db), created.isLobby {
        return try readOutline(db: db)
      }

      let tileIDs = frames.isEmpty
        ? try Tile.where { $0.roomID.eq(createdRoomID) }.fetchAll(db).map(\.id)
        : Array(frames.keys)
      let tiles = try tileIDs.compactMap { try Tile.find($0).fetchOne(db) }
      let usedDigits = try usedShortcutDigits(roomID: sourceRoomID, db: db)
      var claimed = usedDigits
      for var tile in tiles {
        tile.roomID = sourceRoomID
        tile.workspaceID = nil
        if let frame = frames[tile.id] {
          tile.frame = frame
        }
        if let digit = tile.shortcutDigit, claimed.contains(digit) {
          tile.shortcutDigit = nil
        } else if let digit = tile.shortcutDigit {
          claimed.insert(digit)
        }
        tile.updatedAt = now
        try Tile.upsert { tile }.execute(db)
      }

      let leftoverTiles = try Tile.where { $0.roomID.eq(createdRoomID) }.fetchAll(db)
      let leftoverWorkspaces = try Workspace.where { $0.roomID.eq(createdRoomID) }.fetchAll(db)
      if leftoverTiles.isEmpty, leftoverWorkspaces.isEmpty {
        try Room.find(createdRoomID).delete().execute(db)
      }
      return try readOutline(db: db)
    }
  }

  private static func occupiedFrames(roomID: UUID, db: Database) throws -> [CanvasRect] {
    let workspaces = try Workspace.where { $0.roomID.eq(roomID) }.fetchAll(db)
    let tiles = try Tile.where { $0.roomID.eq(roomID) }.fetchAll(db)
    var frames: [CanvasRect] = []
    for workspace in workspaces {
      let frame = RoomStore.compatibilityFrame(for: workspace)
      if !frame.isEmpty {
        frames.append(frame)
      }
    }
    frames.append(contentsOf: tiles.map(\.frame))
    return frames
  }

  private static func usedShortcutDigits(roomID: UUID, db: Database) throws -> Set<Int> {
    let tiles = try Tile.where { $0.roomID.eq(roomID) }.fetchAll(db)
    return Set(tiles.compactMap(\.shortcutDigit))
  }

  private static func cascadeFrame(
    size: CanvasSize,
    avoiding occupied: inout [CanvasRect]
  ) -> CanvasRect {
    var cascade = 0
    var frame = CanvasRect(
      x: defaultRoomWorkspaceFrame.origin.x,
      y: defaultRoomWorkspaceFrame.origin.y,
      width: size.width,
      height: size.height
    )
    while occupied.contains(where: { $0.intersects(frame.expanded(by: 24)) }) {
      cascade += 1
      frame = CanvasRect(
        x: defaultRoomWorkspaceFrame.origin.x + Double(cascade) * 48,
        y: defaultRoomWorkspaceFrame.origin.y + Double(cascade) * 48,
        width: size.width,
        height: size.height
      )
      if cascade > 48 { break }
    }
    occupied.append(frame)
    return frame
  }

  private static func relocate(
    tiles: [Tile],
    toRoom destinationRoomID: UUID,
    workspaceID: UUID?,
    delta: CanvasPoint,
    usedDigits: Set<Int>,
    now: Date,
    db: Database
  ) throws {
    var claimed = usedDigits
    var rooms: [UUID: Room] = [:]
    var workspaces: [UUID: Workspace] = [:]
    for var tile in tiles {
      if workspaceID == nil {
        if rooms[tile.roomID] == nil {
          rooms[tile.roomID] = try Room.find(tile.roomID).fetchOne(db)
        }
        if let id = tile.workspaceID, workspaces[id] == nil {
          workspaces[id] = try Workspace.find(id).fetchOne(db)
        }
        if let directory = TileDirectory.inherited(
          workspace: tile.workspaceID.flatMap { workspaces[$0]?.directoryPath },
          room: rooms[tile.roomID]?.directoryPath
        ) {
          tile.content = TileDirectory.pinningInherited(
            kind: tile.kind,
            content: tile.content,
            directory: directory
          )
        }
      }
      tile.roomID = destinationRoomID
      tile.workspaceID = workspaceID
      tile.frame = tile.frame.offset(by: delta)
      if let digit = tile.shortcutDigit, claimed.contains(digit) {
        tile.shortcutDigit = nil
      } else if let digit = tile.shortcutDigit {
        claimed.insert(digit)
      }
      tile.updatedAt = now
      try Tile.upsert { tile }.execute(db)
    }
  }

  /// Renames the room and rebinds its project folder — the fallback directory
  /// free tiles inherit.
  public static func updateRoom(
    roomID: UUID,
    name: String,
    directoryPath: String?
  ) async throws -> [RoomOutline] {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.date.now) var now
    return try await database.write { db in
      guard var room = try Room.find(roomID).fetchOne(db) else {
        return try readOutline(db: db)
      }
      if room.isLobby {
        return try readOutline(db: db)
      }
      room.name = name
      room.directoryPath = directoryPath
      room.updatedAt = now
      try Room.upsert { room }.execute(db)
      return try readOutline(db: db)
    }
  }

  public static func setRoomPin(
    roomID: UUID,
    tint: WorkspaceAccent?
  ) async throws -> [RoomOutline] {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.date.now) var now
    return try await database.write { db in
      guard var room = try Room.find(roomID).fetchOne(db) else {
        return try readOutline(db: db)
      }
      if room.isLobby {
        return try readOutline(db: db)
      }
      if let tint {
        if room.pinnedAt == nil {
          room.pinnedAt = now
        }
        room.tint = tint
      } else {
        room.pinnedAt = nil
        room.tint = nil
      }
      room.updatedAt = now
      try Room.upsert { room }.execute(db)
      return try readOutline(db: db)
    }
  }

  // MARK: - Private

  static func readOutline(db: Database) throws -> [RoomOutline] {
    let rooms = try Room.order(by: \.createdAt).fetchAll(db)
    let workspaces = try Workspace.order(by: \.createdAt).fetchAll(db)
    let workspaceByID = Dictionary(uniqueKeysWithValues: workspaces.map { ($0.id, $0) })
    // One pass over the tiles rather than a query per workspace. A tile with
    // no workspace is free; it is listed on its room instead of counted.
    // Creation order keeps free-tile rows stable when a click raises zIndex.
    let tiles = try Tile.order(by: \.createdAt).fetchAll(db)
    var counts: [UUID: Int] = [:]
    var freeTiles: [UUID: [FreeTileOutline]] = [:]
    for tile in tiles {
      if let workspaceID = tile.workspaceID,
        let workspace = workspaceByID[workspaceID], workspace.roomID == tile.roomID
      {
        counts[workspaceID, default: 0] += 1
      } else {
        freeTiles[tile.roomID, default: []].append(
          FreeTileOutline(id: tile.id, title: tile.title, kind: tile.kind)
        )
      }
    }

    return rooms
      .sorted(by: sidebarOrder)
      .map { room in
        RoomOutline(
          id: room.id,
          name: room.name,
          directoryPath: room.directoryPath,
          pinnedAt: room.pinnedAt,
          tint: room.pinnedAt == nil ? nil : (room.tint ?? .standard),
          isLobby: room.isLobby,
          lastOpenedAt: room.lastOpenedAt,
          workspaces: workspaces
            .filter { $0.roomID == room.id }
            .map { workspace in
              WorkspaceOutline(
                id: workspace.id,
                roomID: room.id,
                name: workspace.name,
                summary: workspace.summary,
                directoryPath: workspace.directoryPath,
                anchor: workspace.anchor,
                shortcutDigit: workspace.shortcutDigit,
                isFolded: workspace.isFolded,
                tileCount: counts[workspace.id] ?? 0,
                accent: workspace.accent
              )
            },
          freeTiles: freeTiles[room.id] ?? []
        )
      }
  }

  static func sidebarOrder(_ lhs: Room, _ rhs: Room) -> Bool {
    if lhs.isLobby != rhs.isLobby { return lhs.isLobby }
    switch (lhs.pinnedAt, rhs.pinnedAt) {
    case let (a?, b?) where a != b:
      return a < b
    case (_?, nil):
      return true
    case (nil, _?):
      return false
    default:
      if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
      return lhs.id.uuidString < rhs.id.uuidString
    }
  }
}
