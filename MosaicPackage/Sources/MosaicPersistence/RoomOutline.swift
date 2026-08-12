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
  public var directoryPath: String?
  public var tileCount: Int

  public init(
    id: UUID,
    roomID: UUID,
    name: String,
    directoryPath: String? = nil,
    tileCount: Int
  ) {
    self.id = id
    self.roomID = roomID
    self.name = name
    self.directoryPath = directoryPath
    self.tileCount = tileCount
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
  public var workspaces: [WorkspaceOutline]
  /// Tiles on this room's canvas that sit outside every workspace.
  public var freeTiles: [FreeTileOutline]

  public init(
    id: UUID,
    name: String,
    directoryPath: String? = nil,
    workspaces: [WorkspaceOutline],
    freeTiles: [FreeTileOutline] = []
  ) {
    self.id = id
    self.name = name
    self.directoryPath = directoryPath
    self.workspaces = workspaces
    self.freeTiles = freeTiles
  }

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
      room.updatedAt = now
      try Room.upsert { room }.execute(db)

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
    includeStarterWorkspace: Bool = true
  ) async throws -> [RoomOutline] {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.uuid) var uuid
    @Dependency(\.date.now) var now

    return try await database.write { db in
      let roomID = id ?? uuid()
      if includeStarterWorkspace {
        let workspaceID = workspaceID ?? uuid()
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
            originX: frame.origin.x,
            originY: frame.origin.y,
            width: frame.width,
            height: frame.height,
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
    layout: WorkspaceLayout = .freeform
  ) async throws -> [RoomOutline] {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.uuid) var uuid
    @Dependency(\.date.now) var now

    return try await database.write { db in
      guard try Room.find(roomID).fetchOne(db) != nil else {
        reportIssue("Missing room \(roomID) while creating a workspace.")
        return try readOutline(db: db)
      }
      try Workspace.insert {
        Workspace(
          id: id ?? uuid(),
          roomID: roomID,
          name: name,
          directoryPath: directoryPath,
          layoutRaw: layout.rawValue,
          originX: frame.origin.x,
          originY: frame.origin.y,
          width: frame.size.width,
          height: frame.size.height,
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
  public static func loadRegions(roomID: UUID) async throws -> [CanvasWorkspaceRegion] {
    @Dependency(\.defaultDatabase) var database
    return try await database.read { db in
      try workspaceRegions(roomID: roomID, db: db)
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

  /// Deletes a workspace, and optionally the tiles that were inside it. The
  /// tile list is decided by the caller from live canvas geometry — membership
  /// is geometric, and the database's cached `workspaceID` may lag a drag.
  public static func deleteWorkspace(
    workspaceID: UUID,
    deletingTiles tileIDs: [UUID] = []
  ) async throws -> [RoomOutline] {
    @Dependency(\.defaultDatabase) var database
    return try await database.write { db in
      try Workspace.find(workspaceID).delete().execute(db)
      for tileID in tileIDs {
        try Tile.find(tileID).delete().execute(db)
      }
      return try readOutline(db: db)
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
      room.name = name
      room.directoryPath = directoryPath
      room.updatedAt = now
      try Room.upsert { room }.execute(db)
      return try readOutline(db: db)
    }
  }

  // MARK: - Private

  static func readOutline(db: Database) throws -> [RoomOutline] {
    let rooms = try Room.order(by: \.createdAt).fetchAll(db)
    let workspaces = try Workspace.order(by: \.createdAt).fetchAll(db)
    // One pass over the tiles rather than a query per workspace. A tile with
    // no workspace is free; it is listed on its room instead of counted.
    // Creation order keeps free-tile rows stable when a click raises zIndex.
    let tiles = try Tile.order(by: \.createdAt).fetchAll(db)
    var counts: [UUID: Int] = [:]
    var freeTiles: [UUID: [FreeTileOutline]] = [:]
    for tile in tiles {
      if let workspaceID = tile.workspaceID {
        counts[workspaceID, default: 0] += 1
      } else {
        freeTiles[tile.roomID, default: []].append(
          FreeTileOutline(id: tile.id, title: tile.title, kind: tile.kind)
        )
      }
    }

    return rooms.map { room in
      RoomOutline(
        id: room.id,
        name: room.name,
        directoryPath: room.directoryPath,
        workspaces: workspaces
          .filter { $0.roomID == room.id }
          .map { workspace in
            WorkspaceOutline(
              id: workspace.id,
              roomID: room.id,
              name: workspace.name,
              directoryPath: workspace.directoryPath,
              tileCount: counts[workspace.id] ?? 0
            )
          },
        freeTiles: freeTiles[room.id] ?? []
      )
    }
  }
}
