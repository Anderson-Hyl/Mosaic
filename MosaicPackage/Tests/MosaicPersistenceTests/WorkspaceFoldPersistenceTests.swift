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
struct WorkspaceFoldPersistenceTests {
  @Test
  func foldRoundTripsThroughCanvasPersistence() async throws {
    let room = try #require(
      (try await RoomStore.createRoom(name: "Fold room", includeStarterWorkspace: false)).first
    )
    let workspaceID = try #require(
      (try await RoomStore.createWorkspace(
        roomID: room.id,
        name: "Folded",
        anchor: CanvasPoint(x: 10, y: 20)
      )).first { $0.id == room.id }?.workspaces.first?.id
    )
    let snapshot = try await RoomStore.activateWorkspace(roomID: room.id, workspaceID: nil)
    #expect(snapshot.workspaces.first { $0.id == workspaceID }?.isFolded == false)

    var folded = try #require(snapshot.workspaces.first { $0.id == workspaceID })
    folded.isFolded = true
    try await RoomStore.persistCanvas(
      roomID: room.id,
      viewport: .default,
      backgroundStyle: .grid,
      workspaces: snapshot.workspaces.map { $0.id == workspaceID ? folded : $0 },
      workspacePresentations: snapshot.workspacePresentations,
      nodes: snapshot.nodes
    )

    let reloaded = try await RoomStore.activateWorkspace(
      roomID: room.id,
      workspaceID: workspaceID
    )
    #expect(reloaded.workspaces.first { $0.id == workspaceID }?.isFolded == true)
    #expect(reloaded.workspacePresentations.first { $0.id == workspaceID }?.isFolded == true)

    @Dependency(\.defaultDatabase) var database
    let stored = try await database.read { db in
      try Workspace.find(workspaceID).fetchOne(db)?.isFolded
    }
    #expect(stored == true)

    var unfolded = try #require(reloaded.workspaces.first { $0.id == workspaceID })
    unfolded.isFolded = false
    try await RoomStore.persistCanvas(
      roomID: room.id,
      viewport: reloaded.viewport,
      backgroundStyle: reloaded.backgroundStyle,
      workspaces: reloaded.workspaces.map { $0.id == workspaceID ? unfolded : $0 },
      workspacePresentations: reloaded.workspacePresentations,
      nodes: reloaded.nodes
    )
    let unfoldedReload = try await RoomStore.activateWorkspace(
      roomID: room.id,
      workspaceID: workspaceID
    )
    #expect(unfoldedReload.workspaces.first { $0.id == workspaceID }?.isFolded == false)
    let unfoldedStored = try await database.read { db in
      try Workspace.find(workspaceID).fetchOne(db)?.isFolded
    }
    #expect(unfoldedStored == false)
  }

  @Test
  func newWorkspaceDefaultsToUnfolded() async throws {
    let room = try #require(
      (try await RoomStore.createRoom(name: "Default fold", includeStarterWorkspace: false)).first
    )
    let workspaceID = try #require(
      (try await RoomStore.createWorkspace(
        roomID: room.id,
        name: "Fresh"
      )).first { $0.id == room.id }?.workspaces.first?.id
    )
    @Dependency(\.defaultDatabase) var database
    let stored = try await database.read { db in
      try Workspace.find(workspaceID).fetchOne(db)?.isFolded
    }
    #expect(stored == false)
  }

  @Test
  func v10FixtureMigrationAddsFoldColumnDefaultingFalse() throws {
    let path = "\(NSTemporaryDirectory())Mosaic-v10-\(UUID().uuidString).sqlite"
    defer { try? FileManager.default.removeItem(atPath: path) }
    let database = try DatabaseQueue(path: path)
    let roomA = "00000000-0000-0000-0000-000000000301"
    let workspaceA = "00000000-0000-0000-0000-000000000303"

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
          anchorX REAL, anchorY REAL, shortcutDigit INTEGER,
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
          ('\(roomA)', 'A', NULL, '\(workspaceA)', 0, 0, 1, 'grid', NULL, NULL, 0, NULL, '2023-01-01 00:00:00', '2023-01-01 00:00:00');
        INSERT INTO workspaces VALUES
          ('\(workspaceA)', '\(roomA)', 'A workspace', '', '/tmp/a', 'freeform', 'blue', 10, 20, 100, 80, 'none', 60, 60, 3, '2023-01-01 00:00:00', '2023-01-01 00:00:00');
        """
      )
    }

    var migrator = DatabaseMigrator()
    migrator.registerMigration("v11 fixture") { db in
      try migrateWorkspaceFoldV11(db: db)
    }
    try migrator.migrate(database)

    try database.read { db in
      let workspaceID = UUID(uuidString: workspaceA)!
      let migrated = try #require(try Workspace.find(workspaceID).fetchOne(db))
      #expect(migrated.isFolded == false)
      #expect(migrated.anchor == CanvasPoint(x: 60, y: 60))
      #expect(migrated.shortcutDigit == 3)
      #expect(migrated.name == "A workspace")
      #expect(migrated.originX == 10)
      #expect(migrated.originY == 20)
      #expect(migrated.width == 100)
      #expect(migrated.height == 80)
    }
  }

  /// Running the full normal migrator twice against one database file is the
  /// app-bootstrap path: the second pass must be a no-op on an already-v11
  /// database and must not disturb a stored fold value.
  @Test
  func repeatedAppBootstrapMigratorIsStable() throws {
    let path = "\(NSTemporaryDirectory())Mosaic-bootstrap-\(UUID().uuidString).sqlite"
    defer { try? FileManager.default.removeItem(atPath: path) }
    let database = try DatabaseQueue(path: path)

    var migrator = makeMosaicMigrator()
    try migrator.migrate(database)

    let roomID = UUID(401)
    let workspaceID = UUID(402)
    try database.write { db in
      try Room.insert {
        Room(id: roomID, name: "Bootstrap room", createdAt: Date(timeIntervalSince1970: 1_700_000_000), updatedAt: Date(timeIntervalSince1970: 1_700_000_000))
      }.execute(db)
      try Workspace.insert {
        Workspace(
          id: workspaceID,
          roomID: roomID,
          name: "Stable",
          anchorX: 5,
          anchorY: 6,
          isFolded: true,
          createdAt: Date(timeIntervalSince1970: 1_700_000_000),
          updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
      }.execute(db)
    }

    migrator = makeMosaicMigrator()
    try migrator.migrate(database)

    try database.read { db in
      let stored = try #require(try Workspace.find(workspaceID).fetchOne(db))
      #expect(stored.isFolded == true)
      #expect(stored.anchor == CanvasPoint(x: 5, y: 6))
      #expect(stored.name == "Stable")
      #expect(stored.roomID == roomID)
    }
  }
}
