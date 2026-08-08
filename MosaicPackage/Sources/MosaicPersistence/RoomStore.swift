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

  public init(
    roomID: UUID,
    workspaceID: UUID,
    roomName: String,
    workspaceName: String,
    workspaceDirectory: String? = nil,
    roomDirectory: String? = nil,
    workspaces: [CanvasWorkspaceRegion] = [],
    nodes: [CanvasNode],
    viewport: CanvasViewport,
    backgroundStyle: CanvasBackgroundStyle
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

      // Region geometry is authored on the canvas, so persist it back.
      for region in workspaces {
        guard var workspace = try Workspace.find(region.id).fetchOne(db) else { continue }
        workspace.name = region.name
        workspace.directoryPath = region.directoryPath
        workspace.layout = region.layout
        workspace.originX = region.frame.origin.x
        workspace.originY = region.frame.origin.y
        workspace.width = region.frame.size.width
        workspace.height = region.frame.size.height
        workspace.updatedAt = now
        try Workspace.upsert { workspace }.execute(db)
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

    // One room, one canvas: every tile, regardless of region.
    let tiles = try Tile
      .where { $0.roomID.eq(room.id) }
      .order(by: \.zIndex)
      .fetchAll(db)
    let regions = try workspaceRegions(roomID: room.id, db: db)

    return RoomSnapshot(
      roomID: room.id,
      workspaceID: workspace.id,
      roomName: room.name,
      workspaceName: workspace.name,
      workspaceDirectory: workspace.directoryPath,
      roomDirectory: room.directoryPath,
      workspaces: regions,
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
      directoryPath: workspace.directoryPath,
      frame: workspace.frame,
      layout: workspace.layout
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
      // The seeded region, so a first launch matches what a reload would give.
      workspaces: [seededRegion],
      nodes: demoNodes,
      viewport: room.viewport,
      backgroundStyle: room.backgroundStyle
    )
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
          directoryPath: workspace.directoryPath,
          frame: CanvasRect(
            x: workspace.originX,
            y: workspace.originY,
            width: workspace.width,
            height: workspace.height
          ),
          layout: workspace.layout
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
