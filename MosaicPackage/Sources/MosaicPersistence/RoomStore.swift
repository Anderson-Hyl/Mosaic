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
  /// Every durable workspace in this room. This is the only workspace
  /// collection consumed by persistence and feature state.
  public var workspaces: [CanvasWorkspace]
  /// Legacy rectangle/layout state for the current canvas renderer. It is a
  /// compatibility DTO, not workspace identity or membership truth.
  public var workspacePresentations: [CanvasWorkspacePresentation]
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
    workspaces: [CanvasWorkspace] = [],
    workspacePresentations: [CanvasWorkspacePresentation] = [],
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
    self.workspacePresentations = workspacePresentations
    self.nodes = nodes
    self.viewport = viewport
    self.backgroundStyle = backgroundStyle
    self.isLobby = isLobby
  }
}

/// Validation failures for the atomic canvas write. The write is rejected
/// before any room, workspace, or tile row is changed.
public enum CanvasPersistenceError: Error, Equatable, Sendable {
  case missingRoom(UUID)
  case workspaceNotInRoom(workspaceID: UUID, roomID: UUID, actualRoomID: UUID?)
  case missingWorkspace(UUID)
  case invalidWorkspaceShortcut(Int)
  case duplicateWorkspaceShortcut(Int)
  case invalidTileMembership(nodeID: CanvasNodeID, workspaceID: UUID)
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
#if DEBUG
      if workspaceHarnessSeedsEnabled {
        let seeded = try seedWorkspaceHarnessRooms(db: db, uuid: uuid, now: now)
        if let first = seeded.first { return first }
      }
#endif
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
  /// A token lets effect-driven callers discard superseded snapshots inside
  /// the serialized write. Direct, awaited saves can omit it.
  public static func persistCanvas(
    roomID: UUID,
    workspaceID: UUID? = nil,
    viewport: CanvasViewport,
    backgroundStyle: CanvasBackgroundStyle,
    workspaces: [CanvasWorkspace] = [],
    workspacePresentations: [CanvasWorkspacePresentation] = [],
    nodes: [CanvasNode],
    pruneMissingWorkspaces: Bool = false,
    saveToken: CanvasSaveToken? = nil
  ) async throws {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.date.now) var now

    let clamped = viewport.clamped()
    try await database.write { db in
      guard saveToken?.isCurrent(for: roomID) != false else { return }
      let nodes = nodes.filter { saveToken?.isCompletedTaskReview($0) != true }
      guard let existingRoom = try Room.find(roomID).fetchOne(db) else {
        throw CanvasPersistenceError.missingRoom(roomID)
      }

      // Validate the complete graph before touching the room row. SQLite's
      // foreign key checks existence only; the room check here is what keeps
      // a tile from pointing at a workspace in a different room.
      var workspaceByID: [UUID: Workspace] = [:]
      var claimedWorkspaceShortcuts = Set<Int>()
      let suppliedWorkspaceIDs = Set(workspaces.map(\.id))
      for workspaceValue in workspaces {
        guard CanvasWorkspace.isValidShortcut(workspaceValue.shortcutDigit) else {
          throw CanvasPersistenceError.invalidWorkspaceShortcut(workspaceValue.shortcutDigit!)
        }
        if let shortcut = workspaceValue.shortcutDigit,
          !claimedWorkspaceShortcuts.insert(shortcut).inserted
        {
          throw CanvasPersistenceError.duplicateWorkspaceShortcut(shortcut)
        }
        if let shortcut = workspaceValue.shortcutDigit,
          let duplicate = try Workspace.where { columns in
            columns.roomID.eq(roomID)
              && columns.shortcutDigit.eq(shortcut)
              && columns.id.neq(workspaceValue.id)
          }.fetchOne(db),
          !suppliedWorkspaceIDs.contains(duplicate.id)
        {
          throw CanvasPersistenceError.duplicateWorkspaceShortcut(shortcut)
        }

        if let stored = try Workspace.find(workspaceValue.id).fetchOne(db) {
          guard stored.roomID == roomID else {
            throw CanvasPersistenceError.workspaceNotInRoom(
              workspaceID: workspaceValue.id,
              roomID: roomID,
              actualRoomID: stored.roomID
            )
          }
          workspaceByID[workspaceValue.id] = stored
        }
      }
      for node in nodes {
        guard let workspaceID = node.workspaceID else { continue }
        // A legacy caller may omit the workspace projection while still
        // passing a node that carries its explicit id. It is safe to resolve
        // that id from the database; this does not infer membership from a
        // frame. Full snapshots include the workspace in `workspaces`.
        guard suppliedWorkspaceIDs.contains(workspaceID) || workspaces.isEmpty else {
          let stored = try Workspace.find(workspaceID).fetchOne(db)
          throw CanvasPersistenceError.workspaceNotInRoom(
            workspaceID: workspaceID,
            roomID: roomID,
            actualRoomID: stored?.roomID
          )
        }
        // A full canvas snapshot may contain a workspace row that was just
        // created (or restored by undo) and has not reached SQLite yet. The
        // supplied workspace projection is already scoped to `roomID`, so it
        // is a valid same-room target; only resolve from SQLite when the
        // projection did not supply the id.
        if workspaceByID[workspaceID] == nil, !suppliedWorkspaceIDs.contains(workspaceID) {
          guard let stored = try Workspace.find(workspaceID).fetchOne(db) else {
            throw CanvasPersistenceError.missingWorkspace(workspaceID)
          }
          guard stored.roomID == roomID else {
            throw CanvasPersistenceError.workspaceNotInRoom(
              workspaceID: workspaceID,
              roomID: roomID,
              actualRoomID: stored.roomID
            )
          }
          workspaceByID[workspaceID] = stored
        }
      }

      var room = existingRoom
      room.viewport = clamped
      room.backgroundStyle = backgroundStyle
      room.updatedAt = now
      try Room.upsert { room }.execute(db)

      // Only active workspace facts are written here. Legacy region geometry,
      // layout, and wallpaper columns are migration evidence; they must not
      // become a second source of truth after the v10 cutover.
      for workspaceValue in workspaces {
        let anchor = workspaceValue.anchor
        if var workspace = try Workspace.find(workspaceValue.id).fetchOne(db) {
          workspace.name = workspaceValue.name
          workspace.summary = workspaceValue.summary
          workspace.directoryPath = workspaceValue.directoryPath
          workspace.accent = workspaceValue.accent
          workspace.anchor = anchor
          workspace.shortcutDigit = workspaceValue.shortcutDigit
          workspace.isFolded = workspaceValue.isFolded
          workspace.updatedAt = now
          try Workspace.upsert { workspace }.execute(db)
        } else {
          try Workspace.insert {
            Workspace(
              id: workspaceValue.id,
              roomID: roomID,
              name: workspaceValue.name,
              summary: workspaceValue.summary,
              directoryPath: workspaceValue.directoryPath,
              accentRaw: workspaceValue.accent.rawValue,
              anchorX: anchor?.x,
              anchorY: anchor?.y,
              shortcutDigit: workspaceValue.shortcutDigit,
              isFolded: workspaceValue.isFolded,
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

      let taskOwnerIDs = Set(try MosaicTaskRecord.fetchAll(db).map(\.sessionTileID))
      for (index, suppliedNode) in nodes.enumerated() {
        var node = suppliedNode
        if taskOwnerIDs.contains(node.id.rawValue) {
          var configuration = existingByID[node.id.rawValue]?.canvasNode.agentConfiguration
            ?? node.agentConfiguration
          if configuration != nil {
            configuration?.requiresExplicitResume = true
            if node.profile != nil { configuration?.profile = nil }
            node.kind = .agent
            node.content = configuration!.contentValue
          }
        }
        // Membership is an explicit model field. Moving a tile's frame never
        // changes it, and a tile outside its legacy region stays a member.
        if var tile = existingByID[node.id.rawValue] {
          tile.kind = node.kind
          tile.title = node.title
          tile.content = node.content
          tile.frame = node.frame
          tile.workspaceID = node.workspaceID.map(Workspace.ID.init)
          tile.zIndex = index
          tile.shortcutDigit = node.shortcutDigit
          tile.stickyColor = node.stickyColor
          tile.taskReview = node.taskReview
          tile.profileRaw = try node.profile.map { String(decoding: try JSONEncoder().encode($0), as: UTF8.self) }
          tile.updatedAt = now
          try Tile.upsert { tile }.execute(db)
        } else {
          let tile = Tile.from(
            node: node,
            roomID: roomID,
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

      if pruneMissingWorkspaces {
        let existingWorkspaces = try Workspace
          .where { $0.roomID.eq(roomID) }
          .fetchAll(db)
        for workspace in existingWorkspaces where !suppliedWorkspaceIDs.contains(workspace.id) {
          try Workspace.find(workspace.id).delete().execute(db)
        }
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
      try room.activeWorkspaceID.flatMap { id in
        guard let found = try Workspace.find(id).fetchOne(db), found.roomID == room.id else {
          return nil
        }
        return found
      }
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
    let workspaceRecords = try Workspace
      .where { $0.roomID.eq(room.id) }
      .fetchAll(db)
      .sorted {
        if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
        return $0.id.uuidString < $1.id.uuidString
      }
    let validWorkspaceIDs = Set(workspaceRecords.map(\.id))
    let nodes = tiles.map { tile -> CanvasNode in
      var node = tile.canvasNode
      // v10 removes invalid relationships in migration. Keep the read path
      // defensive as well: a malformed import can never leak a dangling or
      // cross-room id into the runtime model.
      if let workspaceID = node.workspaceID, !validWorkspaceIDs.contains(workspaceID) {
        node.workspaceID = nil
      }
      return node
    }
    return RoomSnapshot(
      roomID: room.id,
      workspaceID: workspace?.id,
      roomName: room.name,
      workspaceName: workspace?.name ?? "",
      workspaceDirectory: workspace?.directoryPath,
      roomDirectory: room.directoryPath,
      workspaces: workspaceRecords.map(\.canvasWorkspace),
      workspacePresentations: workspaceRecords.map(\.canvasPresentation),
      nodes: nodes,
      viewport: room.viewport,
      backgroundStyle: room.backgroundStyle,
      isLobby: room.isLobby
    )
  }

  /// Assigns a durable hub anchor to every unplaced workspace in the room.
  ///
  /// Agent/MCP can create a workspace in a room that is not loaded; those rows
  /// stay with a nil anchor until this runs (on open). The write is part of the
  /// room snapshot transaction, so the next open observes the same position.
  static func placeUnplacedWorkspaces(roomID: UUID, db: Database) throws {
    @Dependency(\.date.now) var now
    let workspaces = try Workspace
      .where { $0.roomID.eq(roomID) }
      .order(by: \.createdAt)
      .fetchAll(db)
      .sorted {
        if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
        return $0.id.uuidString < $1.id.uuidString
      }
    var occupied: [CanvasRect] = workspaces.compactMap { workspace in
      guard workspace.anchor != nil else { return nil }
      return compatibilityFrame(for: workspace)
    }
    let template = defaultRoomWorkspaceFrame
    var cascade = 0
    for var workspace in workspaces where workspace.anchor == nil {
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
      workspace.anchorX = frame.center.x
      workspace.anchorY = frame.center.y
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

  /// Projects the active workspace anchor into the rectangle consumed by the
  /// current canvas renderer. The anchor is authoritative: legacy origin
  /// columns are intentionally ignored once an anchor exists. The old width
  /// and height remain useful as presentation sizing until the renderer is
  /// replaced by the S3 hub item.
  static func compatibilityFrame(for workspace: Workspace) -> CanvasRect {
    let size = workspace.width > 0 && workspace.height > 0
      ? CanvasSize(width: workspace.width, height: workspace.height)
      : defaultRoomWorkspaceFrame.size
    guard let anchor = workspace.anchor else {
      return workspace.width > 0 && workspace.height > 0
        ? workspace.frame
        : .zero
    }
    return CanvasRect(
      x: anchor.x - size.width / 2,
      y: anchor.y - size.height / 2,
      width: size.width,
      height: size.height
    )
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

#if DEBUG
  /// Creates the deterministic DEBUG-only harness fixtures and returns the
  /// 3×12 room first, so a launch seed opens it while the 4×20 room remains in
  /// the sidebar. Ordinary rooms and their rows are never touched.
  public static func seedWorkspaceHarnessRooms() async throws -> [RoomSnapshot] {
    @Dependency(\.defaultDatabase) var database
    @Dependency(\.uuid) var uuid
    @Dependency(\.date.now) var now
    return try await database.write { db in
      try ensureLobby(db: db, uuid: uuid, now: now)
      return try seedWorkspaceHarnessRooms(db: db, uuid: uuid, now: now)
    }
  }

  private static var workspaceHarnessSeedsEnabled: Bool {
    let arguments = ProcessInfo.processInfo.arguments
    guard let flag = arguments.firstIndex(of: "-MosaicDebugWorkspaceSeeds") else {
      return false
    }
    let next = arguments.index(after: flag)
    guard next < arguments.endIndex else { return false }
    return arguments[next].caseInsensitiveCompare("YES") == .orderedSame
  }

  private static let workspaceHarness3RoomID = UUID(
    uuidString: "F0000000-0000-4000-8000-000000000031"
  )!
  private static let workspaceHarness4RoomID = UUID(
    uuidString: "F0000000-0000-4000-8000-000000000032"
  )!

  private static func harnessUUID(_ value: Int) -> UUID {
    UUID(uuidString: String(format: "F0000000-0000-4000-8000-%012d", value))!
  }

  private static func seedWorkspaceHarnessRooms(
    db: Database,
    uuid: UUIDGenerator,
    now: Date
  ) throws -> [RoomSnapshot] {
    // `uuid` is intentionally accepted for parity with the other seed
    // boundaries. Fixed fixture ids are used below so repeated calls replace
    // only these two rooms and produce byte-for-byte canvas geometry.
    _ = uuid
    let definitions: [(roomID: UUID, name: String, workspaceCount: Int, tilesPerWorkspace: Int)] = [
      (workspaceHarness3RoomID, "DEBUG · Harness 3×12", 3, 4),
      (workspaceHarness4RoomID, "DEBUG · Harness 4×20", 4, 5),
    ]
    var snapshots: [RoomSnapshot] = []
    for definition in definitions {
      try removeWorkspaceHarnessFixture(
        roomID: definition.roomID,
        db: db
      )

      let workspaceIDs = (0..<definition.workspaceCount).map { index in
        harnessUUID((definition.roomID == workspaceHarness3RoomID ? 31 : 32) * 100 + index + 1)
      }
      let room = Room(
        id: definition.roomID,
        name: definition.name,
        activeWorkspaceID: workspaceIDs.first,
        viewportCenterX: 0,
        viewportCenterY: 0,
        viewportZoom: 0.82,
        backgroundStyleRaw: CanvasBackgroundStyle.grid.rawValue,
        createdAt: now,
        updatedAt: now
      )
      try Room.insert { room }.execute(db)

      let anchors = harnessAnchors(count: definition.workspaceCount)
      var workspaces: [Workspace] = []
      for (index, workspaceID) in workspaceIDs.enumerated() {
        let workspace = Workspace(
          id: workspaceID,
          roomID: definition.roomID,
          name: "Workspace \(index + 1)",
          summary: "Read-only workspace harness",
          accentRaw: WorkspaceAccent.allCases[index % WorkspaceAccent.allCases.count].rawValue,
          anchorX: anchors[index].x,
          anchorY: anchors[index].y,
          createdAt: now,
          updatedAt: now
        )
        try Workspace.insert { workspace }.execute(db)
        workspaces.append(workspace)
      }

      var nodes: [CanvasNode] = []
      for (workspaceIndex, workspace) in workspaces.enumerated() {
        let tileFrames = harnessTileFrames(
          anchor: workspace.anchor ?? .zero,
          count: definition.tilesPerWorkspace
        )
        for tileIndex in 0..<definition.tilesPerWorkspace {
          let kind: CanvasNodeKind = definition.tilesPerWorkspace == 4
            ? [.terminal, .agent, .git, .files][tileIndex]
            : [.terminal, .agent, .git, .files, .note][tileIndex]
          let node = CanvasNode(
            id: CanvasNodeID(rawValue: harnessUUID(
              (definition.roomID == workspaceHarness3RoomID ? 31_000_000 : 32_000_000)
                + workspaceIndex * 100
                + tileIndex
                + 1
            )),
            kind: kind,
            // Keep the fixture's identity readable at the 4×20 snapshot's
            // preview tier; the kind is already visible in the tile body.
            title: "W\(workspaceIndex + 1) · T\(tileIndex + 1)",
            frame: tileFrames[tileIndex],
            content: kind == .note ? "Harness seed tile" : "",
            workspaceID: workspace.id
          )
          let tile = Tile.from(
            node: node,
            roomID: definition.roomID,
            zIndex: nodes.count,
            createdAt: now,
            updatedAt: now
          )
          try Tile.insert { tile }.execute(db)
          nodes.append(node)
        }
      }

      var activeRoom = room
      // Keep the 3×12 fixture as the launch target. The 4×20 room is a
      // sidebar comparison room and must not become the persisted last-opened
      // room merely because it is inserted second.
      if definition.roomID == workspaceHarness3RoomID {
        try markOpened(room: &activeRoom, now: now, db: db)
      }
      guard let activeWorkspace = workspaces.first else { continue }
      snapshots.append(
        try roomSnapshot(
          room: activeRoom,
          workspace: activeWorkspace,
          db: db
        )
      )
    }
    return snapshots
  }

  private static func removeWorkspaceHarnessFixture(
    roomID: UUID,
    db: Database
  ) throws {
    let tiles = try Tile.where { $0.roomID.eq(roomID) }.fetchAll(db)
    for tile in tiles {
      try Tile.find(tile.id).delete().execute(db)
    }
    let workspaces = try Workspace.where { $0.roomID.eq(roomID) }.fetchAll(db)
    for workspace in workspaces {
      try Workspace.find(workspace.id).delete().execute(db)
    }
    if try Room.find(roomID).fetchOne(db) != nil {
      try Room.find(roomID).delete().execute(db)
    }
  }

  private static func harnessAnchors(count: Int) -> [CanvasPoint] {
    switch count {
    case 3:
      return [
        CanvasPoint(x: -700, y: 0),
        CanvasPoint(x: 0, y: 0),
        CanvasPoint(x: 700, y: 0),
      ]
    default:
      return [
        CanvasPoint(x: -600, y: -420),
        CanvasPoint(x: 600, y: -420),
        CanvasPoint(x: -600, y: 420),
        CanvasPoint(x: 600, y: 420),
      ]
    }
  }

  private static func harnessTileFrames(
    anchor: CanvasPoint,
    count: Int
  ) -> [CanvasRect] {
    let offsets: [CanvasPoint] = count == 4
      ? [
        CanvasPoint(x: 280, y: -240),
        CanvasPoint(x: 280, y: -80),
        CanvasPoint(x: 280, y: 80),
        CanvasPoint(x: 280, y: 240),
      ]
      : [
        CanvasPoint(x: 280, y: -240),
        CanvasPoint(x: 280, y: -100),
        CanvasPoint(x: 280, y: 40),
        CanvasPoint(x: 500, y: -170),
        CanvasPoint(x: 500, y: -30),
      ]
    return offsets.map { offset in
      CanvasRect(
        x: anchor.x + offset.x,
        y: anchor.y + offset.y,
        width: count == 4 ? 180 : 170,
        height: count == 4 ? 140 : 120
      )
    }
  }
#endif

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
    // Seeded with an active anchor and the initial legacy presentation
    // projection. Subsequent canvas saves never infer membership or anchors
    // from this rectangle; it only keeps the demo's first presentation intact.
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let demoFrame = CanvasRect(x: 40, y: -200, width: 660, height: 380)
    let workspace = Workspace(
      id: workspaceID,
      roomID: roomID,
      name: "Project",
      directoryPath: home,
      layoutRaw: WorkspaceLayout.halves.rawValue,
      originX: demoFrame.origin.x,
      originY: demoFrame.origin.y,
      width: demoFrame.width,
      height: demoFrame.height,
      anchorX: 370,
      anchorY: -10,
      createdAt: now,
      updatedAt: now
    )

    let demoNodes = demoCanvasNodes(uuid: uuid, workspaceID: workspaceID)
    let seededPresentation = CanvasWorkspacePresentation(
      workspace: workspace.canvasWorkspace,
      frame: demoFrame,
      layout: .halves,
      wallpaper: workspace.wallpaper
    )
    let tiles = demoNodes.enumerated().map { index, node in
      Tile.from(
        node: node,
        roomID: roomID,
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
      workspaces: [workspace.canvasWorkspace],
      workspacePresentations: [seededPresentation],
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
    public var profile: AgentProfile?

    public init(
      id: UUID,
      roomID: UUID,
      roomName: String,
      title: String,
      kind: CanvasNodeKind,
      shortcutDigit: Int? = nil,
      profile: AgentProfile? = nil
    ) {
      self.id = id
      self.roomID = roomID
      self.roomName = roomName
      self.title = title
      self.kind = kind
      self.shortcutDigit = shortcutDigit
      self.profile = profile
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
          shortcutDigit: tile.shortcutDigit,
          profile: tile.canvasNode.effectiveProfile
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

  /// Workspaces of a room, as compatibility presentation DTOs. Membership is
  /// read from each tile's explicit workspace id, never from these frames.
  static func workspacePresentations(
    roomID: UUID,
    db: Database
  ) throws -> [CanvasWorkspacePresentation] {
    try Workspace
      .where { $0.roomID.eq(roomID) }
      .order(by: \.createdAt)
      .fetchAll(db)
      .sorted {
        if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
        return $0.id.uuidString < $1.id.uuidString
      }
      .compactMap { workspace in
        guard let anchor = workspace.anchor else { return nil }
        let frame = compatibilityFrame(for: workspace)
        return CanvasWorkspacePresentation(
          workspace: CanvasWorkspace(
            id: workspace.id,
            name: workspace.name,
            summary: workspace.summary,
            directory: workspace.directoryPath,
            anchor: anchor,
            accent: workspace.accent,
            shortcut: workspace.shortcutDigit,
            isFolded: workspace.isFolded
          ),
          frame: frame,
          layout: workspace.layout,
          wallpaper: workspace.wallpaper
        )
      }
  }

  /// Seed layout: two tiles snapped into the region's halves, two free tiles
  /// outside it, so both kinds of membership are visible on first launch.
  private static func demoCanvasNodes(
    uuid: UUIDGenerator,
    workspaceID: UUID? = nil
  ) -> [CanvasNode] {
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
          """,
        workspaceID: workspaceID
      ),
      CanvasNode(
        id: CanvasNodeID(rawValue: uuid()),
        kind: .terminal,
        title: "Repo shell",
        frame: slots.count > 1 ? slots[1] : CanvasRect(x: 380, y: -160, width: 300, height: 300),
        workspaceID: workspaceID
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
