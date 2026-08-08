import Dependencies
import Foundation
import IssueReporting
import MosaicCore
import SQLiteData

/// Durable room layout: Room → Workspace → Tile.
public struct RoomSnapshot: Equatable, Sendable {
  public var roomID: UUID
  public var workspaceID: UUID
  public var roomName: String
  public var workspaceName: String
  /// Project folder for this workspace. Terminal tiles start their shell here.
  public var workspaceDirectory: String?
  public var nodes: [CanvasNode]
  public var viewport: CanvasViewport
  public var backgroundStyle: CanvasBackgroundStyle

  public init(
    roomID: UUID,
    workspaceID: UUID,
    roomName: String,
    workspaceName: String,
    workspaceDirectory: String? = nil,
    nodes: [CanvasNode],
    viewport: CanvasViewport,
    backgroundStyle: CanvasBackgroundStyle
  ) {
    self.roomID = roomID
    self.workspaceID = workspaceID
    self.roomName = roomName
    self.workspaceName = workspaceName
    self.workspaceDirectory = workspaceDirectory
    self.nodes = nodes
    self.viewport = viewport
    self.backgroundStyle = backgroundStyle
  }
}

/// Coarse-grained persistence for the active room / workspace canvas.
public enum RoomStore {
  /// Loads the active room, seeding a default demo layout when the database is empty.
  public static func loadOrCreateActiveRoom() async throws -> RoomSnapshot {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.uuid) var uuid
    @Dependency(\.date.now) var now

    return try await database.write { db in
      if let existing = try fetchActiveRoom(db: db) {
        return existing
      }
      return try seedDefaultRoom(db: db, uuid: uuid, now: now)
    }
  }

  /// Persists viewport, background style, and tile geometry for the active workspace.
  ///
  /// Selection and focus are intentionally omitted — they are runtime-only.
  public static func persistCanvas(
    roomID: UUID,
    workspaceID: UUID,
    viewport: CanvasViewport,
    backgroundStyle: CanvasBackgroundStyle,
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

      let existingTiles = try Tile
        .where { $0.workspaceID.eq(workspaceID) }
        .order(by: \.zIndex)
        .fetchAll(db)
      let existingByID = Dictionary(uniqueKeysWithValues: existingTiles.map { ($0.id, $0) })
      let nodeIDs = Set(nodes.map(\.id.rawValue))

      for (index, node) in nodes.enumerated() {
        if var tile = existingByID[node.id.rawValue] {
          tile.kind = node.kind
          tile.title = node.title
          tile.content = node.content
          tile.frame = node.frame
          tile.zIndex = index
          tile.updatedAt = now
          try Tile.upsert { tile }.execute(db)
        } else {
          let tile = Tile.from(
            node: node,
            workspaceID: workspaceID,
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

  // MARK: - Private

  private static func fetchActiveRoom(db: Database) throws -> RoomSnapshot? {
    let room = try Room.order(by: \.createdAt).fetchOne(db)
    guard let room else { return nil }

    let workspace: Workspace?
    if let activeWorkspaceID = room.activeWorkspaceID {
      workspace = try Workspace.find(activeWorkspaceID).fetchOne(db)
    } else {
      workspace = try Workspace
        .where { $0.roomID.eq(room.id) }
        .order(by: \.createdAt)
        .fetchOne(db)
    }
    guard let workspace else { return nil }

    let tiles = try Tile
      .where { $0.workspaceID.eq(workspace.id) }
      .order(by: \.zIndex)
      .fetchAll(db)

    return RoomSnapshot(
      roomID: room.id,
      workspaceID: workspace.id,
      roomName: room.name,
      workspaceName: workspace.name,
      workspaceDirectory: workspace.directoryPath,
      nodes: tiles.map(\.canvasNode),
      viewport: room.viewport,
      backgroundStyle: room.backgroundStyle
    )
  }

  private static func seedDefaultRoom(
    db: Database,
    uuid: UUIDGenerator,
    now: Date
  ) throws -> RoomSnapshot {
    let roomID = uuid()
    let workspaceID = uuid()

    let room = Room(
      id: roomID,
      name: "Main Room",
      activeWorkspaceID: workspaceID,
      viewportCenterX: 0,
      viewportCenterY: 0,
      viewportZoom: 1,
      backgroundStyleRaw: CanvasBackgroundStyle.grid.rawValue,
      createdAt: now,
      updatedAt: now
    )
    let workspace = Workspace(
      id: workspaceID,
      roomID: roomID,
      name: "Default Workspace",
      directoryPath: nil,
      originX: 0,
      originY: 0,
      width: 0,
      height: 0,
      createdAt: now,
      updatedAt: now
    )

    let demoNodes = demoCanvasNodes(uuid: uuid)
    let tiles = demoNodes.enumerated().map { index, node in
      Tile.from(
        node: node,
        workspaceID: workspaceID,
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
      nodes: demoNodes,
      viewport: room.viewport,
      backgroundStyle: room.backgroundStyle
    )
  }

  private static func demoCanvasNodes(uuid: UUIDGenerator) -> [CanvasNode] {
    [
      CanvasNode(
        id: CanvasNodeID(rawValue: uuid()),
        kind: .note,
        title: "Vision notes",
        frame: CanvasRect(x: -220, y: -140, width: 240, height: 160),
        content: """
          Spatial workspace, local first.

          Click a note to edit it.
          """
      ),
      CanvasNode(
        id: CanvasNodeID(rawValue: uuid()),
        kind: .terminal,
        title: "Repo shell",
        frame: CanvasRect(x: 80, y: -80, width: 320, height: 200)
      ),
      CanvasNode(
        id: CanvasNodeID(rawValue: uuid()),
        kind: .agent,
        title: "Agent session",
        frame: CanvasRect(x: -40, y: 140, width: 280, height: 180)
      ),
      CanvasNode(
        id: CanvasNodeID(rawValue: uuid()),
        kind: .web,
        title: "Docs",
        frame: CanvasRect(x: 320, y: 120, width: 260, height: 170)
      ),
      CanvasNode(
        id: CanvasNodeID(rawValue: uuid()),
        kind: .placeholder,
        title: "Far tile",
        frame: CanvasRect(x: 980, y: -420, width: 220, height: 140)
      ),
    ]
  }
}
