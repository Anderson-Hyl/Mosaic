import Foundation
import MosaicCore
import SQLiteData
import Testing

@testable import MosaicPersistence

@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
struct WorkspaceMembershipPersistenceTests {
  @Test
  func tileRecordRoundTripsExplicitMembershipWithoutGeometryInference() async throws {
    let roomID = UUID(301)
    let workspaceID = UUID(302)
    let node = CanvasNode(
      id: CanvasNodeID(rawValue: UUID(303)),
      kind: .note,
      title: "Far member",
      frame: CanvasRect(x: 9_000, y: -9_000, width: 271, height: 149),
      content: "kept",
      workspaceID: workspaceID,
      shortcutDigit: 7,
      stickyColor: nil
    )
    let tile = Tile.from(
      node: node,
      roomID: roomID,
      zIndex: 4,
      createdAt: Date(timeIntervalSince1970: 1_700_000_000),
      updatedAt: Date(timeIntervalSince1970: 1_700_000_001)
    )

    #expect(tile.workspaceID == workspaceID)
    #expect(tile.canvasNode.workspaceID == workspaceID)
    #expect(tile.canvasNode.frame == node.frame)
  }

  @Test
  func firstOpenPlacesNilAnchorOnceAndKeepsItStable() async throws {
    let room = try #require(
      (try await RoomStore.createRoom(
        name: "Anchor room",
        includeStarterWorkspace: false
      )).first
    )
    let outline = try await RoomStore.createWorkspace(
      roomID: room.id,
      name: "Unplaced",
      frame: .zero
    )
    let workspaceID = try #require(outline.first { $0.id == room.id }?.workspaces.first?.id)

    @Dependency(\.defaultDatabase) var database
    let before: (Double?, Double?) = try await database.read { db in
      let storedWorkspace = try Workspace.find(workspaceID).fetchOne(db)
      let workspace = try #require(storedWorkspace)
      return (workspace.anchorX, workspace.anchorY)
    }
    #expect(before.0 == nil)
    #expect(before.1 == nil)

    let first = try await RoomStore.activateWorkspace(
      roomID: room.id,
      workspaceID: workspaceID
    )
    let firstAnchor = try #require(first.workspaces.first { $0.id == workspaceID }?.anchor)
    let second = try await RoomStore.activateWorkspace(
      roomID: room.id,
      workspaceID: workspaceID
    )
    let secondAnchor = try #require(second.workspaces.first { $0.id == workspaceID }?.anchor)
    #expect(firstAnchor == secondAnchor)

    let stored: CanvasPoint? = try await database.read { db in
      try Workspace.find(workspaceID).fetchOne(db)?.anchor
    }
    #expect(stored == firstAnchor)
  }

  /// A migrated workspace keeps its active anchor while its old origin
  /// remains stale presentation data. Two cross-room moves must derive both
  /// compatibility frames and member deltas from that anchor, and a reload
  /// must not reintroduce the stale origin.
  @Test
  func migratedWorkspaceMovesTwiceFromAnchorAndReloadsStably() async throws {
    let source = try #require(
      (try await RoomStore.createRoom(name: "Source", includeStarterWorkspace: false)).first
    )
    let middle = try #require(
      (try await RoomStore.createRoom(name: "Middle", includeStarterWorkspace: false)).first
    )
    let destination = try #require(
      (try await RoomStore.createRoom(name: "Destination", includeStarterWorkspace: false)).first
    )
    let size = CanvasSize(width: 300, height: 200)
    let anchor = CanvasPoint(x: 160, y: 120)
    let workspaceID = try #require(
      (try await RoomStore.createWorkspace(
        roomID: source.id,
        name: "Migrated",
        frame: CanvasRect(x: 10, y: 20, width: size.width, height: size.height),
        anchor: anchor
      )).first { $0.id == source.id }?.workspaces.first?.id
    )
    let nodeID = CanvasNodeID(rawValue: UUID(306))
    let originalNode = CanvasNode(
      id: nodeID,
      kind: .note,
      title: "Member",
      frame: CanvasRect(x: 50, y: 70, width: 100, height: 80),
      workspaceID: workspaceID
    )
    let sourceSnapshot = try await RoomStore.activateWorkspace(roomID: source.id, workspaceID: nil)
    try await RoomStore.persistCanvas(
      roomID: source.id,
      viewport: .default,
      backgroundStyle: .grid,
      workspaces: sourceSnapshot.workspaces,
      workspacePresentations: sourceSnapshot.workspacePresentations,
      nodes: [originalNode]
    )

    // Simulate the v9 row surviving with a stale origin after the v10 anchor
    // migration. Active anchor and legacy size are the only move inputs.
    @Dependency(\.defaultDatabase) var database
    try await database.write { db in
      guard var workspace = try Workspace.find(workspaceID).fetchOne(db) else { return }
      workspace.originX = 9_000
      workspace.originY = -9_000
      try Workspace.upsert { workspace }.execute(db)
    }

    _ = try await RoomStore.moveWorkspace(
      workspaceID: workspaceID,
      toRoom: middle.id
    )
    let first = try await RoomStore.activateWorkspace(
      roomID: middle.id,
      workspaceID: workspaceID
    )
    let firstWorkspace = try #require(first.workspaces.first { $0.id == workspaceID })
    let firstPresentation = try #require(first.workspacePresentations.first { $0.id == workspaceID })
    let firstNode = try #require(first.nodes.first { $0.id == nodeID })
    #expect(firstPresentation.frame.center == firstWorkspace.anchor)
    #expect(firstNode.workspaceID == workspaceID)
    #expect(firstNode.frame == originalNode.frame.offset(by: CanvasPoint(
      x: firstPresentation.frame.origin.x - (anchor.x - size.width / 2),
      y: firstPresentation.frame.origin.y - (anchor.y - size.height / 2)
    )))

    _ = try await RoomStore.moveWorkspace(
      workspaceID: workspaceID,
      toRoom: destination.id
    )
    let second = try await RoomStore.activateWorkspace(
      roomID: destination.id,
      workspaceID: workspaceID
    )
    let secondWorkspace = try #require(second.workspaces.first { $0.id == workspaceID })
    let secondPresentation = try #require(second.workspacePresentations.first { $0.id == workspaceID })
    let secondNode = try #require(second.nodes.first { $0.id == nodeID })
    #expect(secondPresentation.frame.center == secondWorkspace.anchor)
    #expect(secondNode.workspaceID == workspaceID)
    #expect(secondNode.frame == firstNode.frame)

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.roomID == destination.id)
    #expect(reloaded.workspacePresentations.first { $0.id == workspaceID }?.frame == secondPresentation.frame)
    #expect(reloaded.nodes.first { $0.id == nodeID }?.frame == secondNode.frame)
  }

  @Test
  func workspaceShortcutsAreRoomUniqueAndInvalidWritesHaveNoEffect() async throws {
    let room = try #require(
      (try await RoomStore.createRoom(name: "Shortcut room", includeStarterWorkspace: false))
        .first { $0.name == "Shortcut room" }
    )
    let first = try #require(
      (try await RoomStore.createWorkspace(
        roomID: room.id, name: "First", shortcutDigit: 0
      )).first { $0.id == room.id }?.workspaces.first { $0.name == "First" }
    )
    let second = try #require(
      (try await RoomStore.createWorkspace(roomID: room.id, name: "Second")).first {
        $0.id == room.id
      }?.workspaces.first { $0.name == "Second" }
    )

    let before = try await RoomStore.loadOutline()
    await #expect(
      throws: CanvasPersistenceError.duplicateWorkspaceShortcut(0)
    ) {
      try await RoomStore.setWorkspaceShortcut(workspaceID: second.id, digit: 0)
    }
    await #expect(
      throws: CanvasPersistenceError.invalidWorkspaceShortcut(10)
    ) {
      try await RoomStore.setWorkspaceShortcut(workspaceID: second.id, digit: 10)
    }
    let afterInvalid = try await RoomStore.loadOutline()
    #expect(afterInvalid == before)

    _ = try await RoomStore.setWorkspaceShortcut(workspaceID: second.id, digit: 9)
    let afterValid = try await RoomStore.loadOutline()
    let roomOutline = try #require(afterValid.first { $0.id == room.id })
    #expect(roomOutline.workspaces.first { $0.id == first.id }?.shortcutDigit == 0)
    #expect(roomOutline.workspaces.first { $0.id == second.id }?.shortcutDigit == 9)
  }

  @Test
  func persistKeepsExplicitMemberOutsideLegacyProjectionAndAllTileFields() async throws {
    let room = try #require(
      (try await RoomStore.createRoom(
        name: "Round trip",
        directoryPath: "/tmp/room",
        includeStarterWorkspace: false
      )).first
    )
    let workspaceID = try #require(
      (try await RoomStore.createWorkspace(
        roomID: room.id,
        name: "Docs",
        directoryPath: "/tmp/docs",
        anchor: CanvasPoint(x: 0, y: 0)
      )).first { $0.id == room.id }?.workspaces.first?.id
    )
    let node = CanvasNode(
      id: CanvasNodeID(rawValue: UUID(304)),
      kind: .sticky,
      title: "Member",
      frame: CanvasRect(x: 20_000, y: 20_000, width: 333, height: 222),
      content: "body",
      workspaceID: workspaceID,
      shortcutDigit: 9,
      stickyColor: .yellow
    )
    let snapshot = try await RoomStore.activateWorkspace(roomID: room.id, workspaceID: nil)
    try await RoomStore.persistCanvas(
      roomID: room.id,
      viewport: .default,
      backgroundStyle: .dots,
      workspaces: snapshot.workspaces,
      workspacePresentations: snapshot.workspacePresentations,
      nodes: [node]
    )

    let reloaded = try await RoomStore.activateWorkspace(
      roomID: room.id,
      workspaceID: workspaceID
    )
    let roundTrip = try #require(reloaded.nodes.first)
    #expect(roundTrip == node)
    #expect(roundTrip.workspaceID == workspaceID)
  }

  @Test
  func persistenceRejectsCrossRoomMembershipBeforeChangingAnything() async throws {
    let firstOutlines = try await RoomStore.createRoom(
      name: "First",
      includeStarterWorkspace: false
    )
    let first = try #require(firstOutlines.first { $0.name == "First" })
    let secondOutlines = try await RoomStore.createRoom(
      name: "Second",
      includeStarterWorkspace: true
    )
    let second = try #require(secondOutlines.first { $0.name == "Second" })
    let foreignWorkspaceID = try #require(second.workspaces.first?.id)
    let nodeID = CanvasNodeID(rawValue: UUID(305))
    let node = CanvasNode(
      id: nodeID,
      kind: .note,
      title: "Free",
      frame: .zero
    )
    try await RoomStore.persistCanvas(
      roomID: first.id,
      viewport: .default,
      backgroundStyle: .grid,
      nodes: [node]
    )

    let foreignWorkspace = CanvasWorkspace(
      id: foreignWorkspaceID,
      name: "Foreign",
      anchor: .zero
    )
    var invalid = node
    invalid.workspaceID = foreignWorkspaceID
    await #expect(
      throws: CanvasPersistenceError.workspaceNotInRoom(
        workspaceID: foreignWorkspaceID,
        roomID: first.id,
        actualRoomID: second.id
      )
    ) {
      try await RoomStore.persistCanvas(
        roomID: first.id,
        viewport: .default,
        backgroundStyle: .grid,
        workspaces: [foreignWorkspace],
        nodes: [invalid]
      )
    }

    let unchanged = try await RoomStore.activateWorkspace(
      roomID: first.id,
      workspaceID: nil
    )
    let stored = try #require(unchanged.nodes.first { $0.id == nodeID })
    #expect(stored == node)
  }

  @Test
  func v9FixtureMigrationCentersAnchorsAndClearsIllegalMembership() throws {
    let path = "\(NSTemporaryDirectory())Mosaic-v9-\(UUID().uuidString).sqlite"
    defer { try? FileManager.default.removeItem(atPath: path) }
    let database = try DatabaseQueue(path: path)
    let roomA = "00000000-0000-0000-0000-000000000201"
    let roomB = "00000000-0000-0000-0000-000000000202"
    let workspaceA = "00000000-0000-0000-0000-000000000203"
    let workspaceB = "00000000-0000-0000-0000-000000000204"
    let dangling = "00000000-0000-0000-0000-000000000299"

    try database.write { db in
      try db.execute(
        sql: """
        CREATE TABLE rooms (
          id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL, directoryPath TEXT,
          activeWorkspaceID TEXT, viewportCenterX REAL NOT NULL, viewportCenterY REAL NOT NULL,
          viewportZoom REAL NOT NULL, backgroundStyleRaw TEXT NOT NULL, pinnedAt TEXT,
          tintRaw TEXT, isLobby INTEGER NOT NULL, lastOpenedAt TEXT,
          createdAt TEXT NOT NULL, updatedAt TEXT NOT NULL
        ) STRICT;
        CREATE TABLE workspaces (
          id TEXT PRIMARY KEY NOT NULL, roomID TEXT NOT NULL, name TEXT NOT NULL,
          summary TEXT NOT NULL, directoryPath TEXT, layoutRaw TEXT NOT NULL,
          accentRaw TEXT NOT NULL, originX REAL NOT NULL, originY REAL NOT NULL,
          width REAL NOT NULL, height REAL NOT NULL, backgroundStyleRaw TEXT NOT NULL,
          createdAt TEXT NOT NULL, updatedAt TEXT NOT NULL
        ) STRICT;
        CREATE TABLE tiles (
          id TEXT PRIMARY KEY NOT NULL, roomID TEXT NOT NULL, workspaceID TEXT,
          kindRaw TEXT NOT NULL, title TEXT NOT NULL, content TEXT NOT NULL,
          originX REAL NOT NULL, originY REAL NOT NULL, width REAL NOT NULL,
          height REAL NOT NULL, zIndex INTEGER NOT NULL, shortcutDigit INTEGER,
          stickyColorRaw TEXT, createdAt TEXT NOT NULL, updatedAt TEXT NOT NULL
        ) STRICT;
        INSERT INTO rooms VALUES
          ('\(roomA)', 'A', NULL, NULL, 12, 34, 1.5, 'dots', NULL, NULL, 0, NULL, '2023-01-01 00:00:00', '2023-01-01 00:00:00'),
          ('\(roomB)', 'B', NULL, NULL, 0, 0, 1, 'grid', NULL, NULL, 0, NULL, '2023-01-01 00:00:00', '2023-01-01 00:00:00');
        INSERT INTO workspaces VALUES
          ('\(workspaceA)', '\(roomA)', 'A workspace', '', '/tmp/a', 'halves', 'blue', 10, 20, 100, 80, 'none', '2023-01-01 00:00:00', '2023-01-01 00:00:00'),
          ('\(workspaceB)', '\(roomB)', 'B workspace', '', '/tmp/b', 'freeform', 'blue', 1, 2, 30, 40, 'none', '2023-01-01 00:00:00', '2023-01-01 00:00:00'),
          ('00000000-0000-0000-0000-000000000205', '\(roomA)', 'Unplaced', '', NULL, 'freeform', 'blue', 0, 0, 0, 0, 'none', '2023-01-01 00:00:00', '2023-01-01 00:00:00');
        INSERT INTO tiles VALUES
          ('00000000-0000-0000-0000-000000000206', '\(roomA)', '\(workspaceA)', 'note', 'valid', 'body', 5000, 5000, 271, 149, 17, 7, NULL, '2023-01-01 00:00:00', '2023-01-01 00:00:00'),
          ('00000000-0000-0000-0000-000000000207', '\(roomA)', '\(dangling)', 'note', 'dangling', 'd', 1, 2, 3, 4, 18, 8, NULL, '2023-01-01 00:00:00', '2023-01-01 00:00:00'),
          ('00000000-0000-0000-0000-000000000208', '\(roomA)', '\(workspaceB)', 'note', 'cross', 'c', 5, 6, 7, 8, 19, 9, NULL, '2023-01-01 00:00:00', '2023-01-01 00:00:00');
        """
      )
    }

    var migrator = DatabaseMigrator()
    migrator.registerMigration("v10 fixture") { db in
      try migrateWorkspaceHubV10(db: db)
    }
    migrator.registerMigration("v11 fixture") { db in
      try migrateWorkspaceFoldV11(db: db)
    }
    // A real v9 database reaching today's `Tile` model also gains the columns
    // added after v9. The migration under test touches none of them, but the
    // fixture has to carry every column the model reads or the fetch fails.
    migrator.registerMigration("v13 fixture") { db in
      try #sql("ALTER TABLE \"tiles\" ADD COLUMN \"profileRaw\" TEXT").execute(db)
    }
    migrator.registerMigration("v14 fixture") { db in
      try #sql("ALTER TABLE \"tiles\" ADD COLUMN \"taskReviewRaw\" TEXT").execute(db)
    }
    try migrator.migrate(database)

    try database.read { db in
      let workspaceAID = UUID(uuidString: workspaceA)!
      let workspaceBID = UUID(uuidString: workspaceB)!
      let unplacedID = UUID(uuidString: "00000000-0000-0000-0000-000000000205")!
      let validID = UUID(uuidString: "00000000-0000-0000-0000-000000000206")!
      let danglingID = UUID(uuidString: "00000000-0000-0000-0000-000000000207")!
      let crossRoomID = UUID(uuidString: "00000000-0000-0000-0000-000000000208")!
      let storedWorkspace = try Workspace.find(workspaceAID).fetchOne(db)
      let migratedWorkspace = try #require(storedWorkspace)
      let storedUnplacedWorkspace = try Workspace.find(unplacedID).fetchOne(db)
      let unplacedWorkspace = try #require(storedUnplacedWorkspace)
      let storedValidTile = try Tile.find(validID).fetchOne(db)
      let validTile = try #require(storedValidTile)
      let storedDanglingTile = try Tile.find(danglingID).fetchOne(db)
      let danglingTile = try #require(storedDanglingTile)
      let storedCrossRoomTile = try Tile.find(crossRoomID).fetchOne(db)
      let crossRoomTile = try #require(storedCrossRoomTile)

      #expect(migratedWorkspace.anchorX == 60)
      #expect(migratedWorkspace.anchorY == 60)
      #expect(unplacedWorkspace.anchor == nil)
      #expect(validTile.workspaceID == workspaceAID)
      #expect(validTile.id == validID)
      #expect(validTile.roomID == UUID(uuidString: roomA)!)
      #expect(validTile.kind == .note)
      #expect(validTile.title == "valid")
      #expect(validTile.content == "body")
      #expect(validTile.frame == CanvasRect(x: 5_000, y: 5_000, width: 271, height: 149))
      #expect(validTile.zIndex == 17)
      #expect(validTile.shortcutDigit == 7)
      #expect(validTile.stickyColor == nil)
      #expect(danglingTile.workspaceID == nil)
      #expect(crossRoomTile.workspaceID == nil)
      #expect(migratedWorkspace.id == workspaceAID)
      #expect(migratedWorkspace.roomID == UUID(uuidString: roomA)!)
      #expect(migratedWorkspace.name == "A workspace")
      #expect(migratedWorkspace.directoryPath == "/tmp/a")
      #expect(migratedWorkspace.layout == .halves)
      #expect(migratedWorkspace.accent == .blue)
      #expect(migratedWorkspace.wallpaper == .none)
      #expect(migratedWorkspace.originX == 10)
      #expect(migratedWorkspace.originY == 20)
      #expect(migratedWorkspace.width == 100)
      #expect(migratedWorkspace.height == 80)
      #expect(workspaceBID != workspaceAID)
    }
  }
}
