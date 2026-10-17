import Dependencies
import Foundation
import IssueReporting
import MosaicCore
import OSLog
import SQLiteData

extension DependencyValues {
  public mutating func bootstrapDatabase() throws {
    let dependencyContext = context
    var configuration = Configuration()
    configuration.prepareDatabase { db in
      #if DEBUG
        db.trace(options: .profile) {
          guard !$0.expandedDescription.hasPrefix("--") else { return }
          switch dependencyContext {
          case .live:
            logger.debug("\($0.expandedDescription)")
          case .preview:
            print($0.expandedDescription)
          case .test:
            break
          }
        }
      #endif
    }

    let database = try SQLiteData.defaultDatabase(
      path: try mosaicDatabasePath(),
      configuration: configuration
    )

    #if DEBUG
      logger.debug(
        """
        Mosaic database:
        open "\(database.path)"
        """
      )
    #endif

    var migrator = makeMosaicMigrator()
    #if DEBUG
      migrator.eraseDatabaseOnSchemaChange = true
    #endif

    try migrator.migrate(database)
    defaultDatabase = database
  }
}

/// The full migration chain, exposed as a factory so tests can run the
/// normal app-bootstrap path against a fixed database file more than once.
internal func makeMosaicMigrator() -> DatabaseMigrator {
  var migrator = DatabaseMigrator()
    // Hierarchy: Room → Workspace → Tile
    migrator.registerMigration("Create room → workspace → tile hierarchy v1") { db in
      try #sql(
        """
        CREATE TABLE "rooms" (
          "id" TEXT PRIMARY KEY NOT NULL ON CONFLICT REPLACE DEFAULT (uuid()),
          "name" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
          -- Free tiles fall back to the room's folder.
          "directoryPath" TEXT,
          "activeWorkspaceID" TEXT,
          "viewportCenterX" REAL NOT NULL ON CONFLICT REPLACE DEFAULT 0,
          "viewportCenterY" REAL NOT NULL ON CONFLICT REPLACE DEFAULT 0,
          "viewportZoom" REAL NOT NULL ON CONFLICT REPLACE DEFAULT 1,
          "backgroundStyleRaw" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT 'grid',
          "createdAt" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT CURRENT_TIMESTAMP,
          "updatedAt" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT CURRENT_TIMESTAMP
        ) STRICT
        """
      )
      .execute(db)

      try #sql(
        """
        CREATE TABLE "workspaces" (
          "id" TEXT PRIMARY KEY NOT NULL ON CONFLICT REPLACE DEFAULT (uuid()),
          "roomID" TEXT NOT NULL REFERENCES "rooms"("id") ON DELETE CASCADE,
          "name" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
          "summary" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
          "directoryPath" TEXT,
          "layoutRaw" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT 'freeform',
          "accentRaw" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT 'blue',
          "originX" REAL NOT NULL ON CONFLICT REPLACE DEFAULT 0,
          "originY" REAL NOT NULL ON CONFLICT REPLACE DEFAULT 0,
          "width" REAL NOT NULL ON CONFLICT REPLACE DEFAULT 0,
          "height" REAL NOT NULL ON CONFLICT REPLACE DEFAULT 0,
          "createdAt" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT CURRENT_TIMESTAMP,
          "updatedAt" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT CURRENT_TIMESTAMP
        ) STRICT
        """
      )
      .execute(db)

      try #sql(
        """
        CREATE TABLE "tiles" (
          "id" TEXT PRIMARY KEY NOT NULL ON CONFLICT REPLACE DEFAULT (uuid()),
          -- Tiles belong to the room's single canvas. A nullable workspace id
          -- is the explicit membership relationship; tile geometry is only
          -- placement and must not be used to derive this value.
          "roomID" TEXT NOT NULL REFERENCES "rooms"("id") ON DELETE CASCADE,
          "workspaceID" TEXT REFERENCES "workspaces"("id") ON DELETE SET NULL,
          "kindRaw" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT 'placeholder',
          "title" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
          "content" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT '',
          "originX" REAL NOT NULL ON CONFLICT REPLACE DEFAULT 0,
          "originY" REAL NOT NULL ON CONFLICT REPLACE DEFAULT 0,
          "width" REAL NOT NULL ON CONFLICT REPLACE DEFAULT 220,
          "height" REAL NOT NULL ON CONFLICT REPLACE DEFAULT 140,
          "zIndex" INTEGER NOT NULL ON CONFLICT REPLACE DEFAULT 0,
          "createdAt" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT CURRENT_TIMESTAMP,
          "updatedAt" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT CURRENT_TIMESTAMP
        ) STRICT
        """
      )
      .execute(db)

      try #sql(
        """
        CREATE INDEX "index_workspaces_on_roomID" ON "workspaces"("roomID")
        """
      )
      .execute(db)

      try #sql(
        """
        CREATE INDEX "index_tiles_on_roomID" ON "tiles"("roomID")
        """
      )
      .execute(db)

      try #sql(
        """
        CREATE INDEX "index_tiles_on_workspaceID" ON "tiles"("workspaceID")
        """
      )
      .execute(db)
    }

    // A *new* migration, not an edit to v1: appending migrates existing
    // databases in place, so DEBUG's `eraseDatabaseOnSchemaChange` does not
    // wipe local rooms for this change.
    migrator.registerMigration("Add tile camera shortcut v2") { db in
      try #sql(
        """
        ALTER TABLE "tiles" ADD COLUMN "shortcutDigit" INTEGER
        """
      )
      .execute(db)
    }

    migrator.registerMigration("Add sticky color v3") { db in
      try #sql(
        """
        ALTER TABLE "tiles" ADD COLUMN "stickyColorRaw" TEXT
        """
      )
      .execute(db)
    }

    migrator.registerMigration("Add workspace wallpaper v4") { db in
      try #sql(
        """
        ALTER TABLE "workspaces"
        ADD COLUMN "backgroundStyleRaw" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT 'blank'
        """
      )
      .execute(db)
    }

    migrator.registerMigration("Add room pin and tint v5") { db in
      try #sql(
        """
        ALTER TABLE "rooms" ADD COLUMN "pinnedAt" TEXT
        """
      )
      .execute(db)
      try #sql(
        """
        ALTER TABLE "rooms" ADD COLUMN "tintRaw" TEXT
        """
      )
      .execute(db)
    }

    migrator.registerMigration("Add room soundtrack v6") { db in
      try #sql(
        """
        ALTER TABLE "rooms" ADD COLUMN "soundtrackRaw" TEXT
        """
      )
      .execute(db)
    }

    migrator.registerMigration("Move soundtrack to app settings v7") { db in
      try #sql(
        """
        CREATE TABLE "appSettings" (
          "id" TEXT PRIMARY KEY NOT NULL ON CONFLICT REPLACE DEFAULT (uuid()),
          "soundtrackRaw" TEXT,
          "updatedAt" TEXT NOT NULL ON CONFLICT REPLACE DEFAULT CURRENT_TIMESTAMP
        ) STRICT
        """
      )
      .execute(db)
      try #sql(
        """
        INSERT INTO "appSettings" ("id", "soundtrackRaw", "updatedAt")
        VALUES ('00000000-0000-4000-8000-000000000001', NULL, CURRENT_TIMESTAMP)
        """
      )
      .execute(db)
      try #sql(
        """
        ALTER TABLE "rooms" DROP COLUMN "soundtrackRaw"
        """
      )
      .execute(db)
    }

    migrator.registerMigration("Add sidebar pin to app settings v8") { db in
      try #sql(
        """
        ALTER TABLE "appSettings" ADD COLUMN "isSidebarPinned" INTEGER NOT NULL ON CONFLICT REPLACE DEFAULT 0
        """
      )
      .execute(db)
    }

    migrator.registerMigration("Add lobby room v9") { db in
      try #sql(
        """
        ALTER TABLE "rooms" ADD COLUMN "isLobby" INTEGER NOT NULL ON CONFLICT REPLACE DEFAULT 0
        """
      )
      .execute(db)
      try #sql(
        """
        ALTER TABLE "rooms" ADD COLUMN "lastOpenedAt" TEXT
        """
      )
      .execute(db)
      try #sql(
        """
        ALTER TABLE "appSettings" ADD COLUMN "lastOpenedRoomID" TEXT
        """
      )
      .execute(db)
      try #sql(
        """
        INSERT INTO "rooms" (
          "id",
          "name",
          "isLobby",
          "viewportCenterX",
          "viewportCenterY",
          "viewportZoom",
          "backgroundStyleRaw",
          "createdAt",
          "updatedAt"
        )
        SELECT
          '00000000-0000-4000-8000-000000000002',
          'Lobby',
          1,
          0,
          0,
          1,
          'grid',
          CURRENT_TIMESTAMP,
          CURRENT_TIMESTAMP
        WHERE NOT EXISTS (SELECT 1 FROM "rooms" WHERE "isLobby" = 1)
          AND NOT EXISTS (
            SELECT 1 FROM "rooms"
            WHERE "id" = '00000000-0000-4000-8000-000000000002'
          )
        """
      )
      .execute(db)
    }

  migrator.registerMigration("Add workspace hub anchors and shortcuts v10") { db in
    try migrateWorkspaceHubV10(db: db)
  }

  migrator.registerMigration("Add workspace fold preference v11") { db in
    try migrateWorkspaceFoldV11(db: db)
  }

  migrator.registerMigration("Add agent identity catalog v12") { db in
    try #sql("ALTER TABLE \"appSettings\" ADD COLUMN \"agentProfilesRaw\" TEXT").execute(db)
  }

  migrator.registerMigration("Add tile profiles v13") { db in
    try #sql("ALTER TABLE \"tiles\" ADD COLUMN \"profileRaw\" TEXT").execute(db)
  }

  migrator.registerMigration("Persist Task loop records v14") { db in
    try #sql(
      """
      CREATE TABLE "loop_tasks" (
        "id" TEXT PRIMARY KEY NOT NULL,
        "roomID" TEXT NOT NULL,
        "position" INTEGER NOT NULL DEFAULT 0,
        "payload" TEXT NOT NULL,
        "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
      ) STRICT
      """
    )
    .execute(db)
    try #sql(
      """
      CREATE INDEX "index_loop_tasks_on_roomID" ON "loop_tasks"("roomID", "position")
      """
    )
    .execute(db)
  }

  migrator.registerMigration("Append Task loop events v15") { db in
    try #sql(
      """
      CREATE TABLE "loop_task_events" (
        "sequence" INTEGER PRIMARY KEY AUTOINCREMENT,
        "taskID" TEXT NOT NULL,
        "roomID" TEXT NOT NULL,
        "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
        "reason" TEXT NOT NULL DEFAULT 'save',
        "phase" TEXT NOT NULL DEFAULT '',
        "payload" TEXT NOT NULL
      ) STRICT
      """
    )
    .execute(db)
    try #sql(
      """
      CREATE INDEX "index_loop_task_events_on_taskID"
      ON "loop_task_events"("taskID", "sequence")
      """
    )
    .execute(db)
  }

  migrator.registerMigration("Backfill Task loop event baselines v16") { db in
    try #sql(
      """
      INSERT INTO "loop_task_events" ("taskID", "roomID", "reason", "phase", "payload")
      SELECT "id", "roomID", 'schema-migration',
        COALESCE(json_extract("payload", '$.phase'), ''), "payload"
      FROM "loop_tasks"
      WHERE NOT EXISTS (
        SELECT 1 FROM "loop_task_events"
        WHERE "loop_task_events"."taskID" = "loop_tasks"."id"
          AND "loop_task_events"."reason" = 'schema-migration'
      )
      """
    )
    .execute(db)
  }

  return migrator
}

/// The v10 operation is kept as a small internal unit so migration tests can
/// run it against an isolated, real v9 schema without opting into DEBUG's
/// erase-on-schema-change behavior.
internal func migrateWorkspaceHubV10(db: Database) throws {
  try #sql(
    """
    ALTER TABLE "workspaces" ADD COLUMN "anchorX" REAL
    """
  )
  .execute(db)
  try #sql(
    """
    ALTER TABLE "workspaces" ADD COLUMN "anchorY" REAL
    """
  )
  .execute(db)
  try #sql(
    """
    ALTER TABLE "workspaces" ADD COLUMN "shortcutDigit" INTEGER
    """
  )
  .execute(db)

  // A positive legacy region has an unambiguous hub position: its center.
  // Zero-sized rows were intentionally used for workspaces created while
  // another room was open, so leave those anchors nil for first-open
  // placement to handle atomically.
  try #sql(
    """
    UPDATE "workspaces"
    SET
      "anchorX" = "originX" + "width" / 2.0,
      "anchorY" = "originY" + "height" / 2.0
    WHERE "width" > 0 AND "height" > 0
    """
  )
  .execute(db)

  // SQLite's foreign key only checks that a workspace id exists. A tile must
  // also point at a workspace in the same room, so clean both dangling and
  // cross-room values during the migration.
  try #sql(
    """
    UPDATE "tiles"
    SET "workspaceID" = NULL
    WHERE "workspaceID" IS NOT NULL
      AND NOT EXISTS (
        SELECT 1
        FROM "workspaces"
        WHERE "workspaces"."id" = "tiles"."workspaceID"
          AND "workspaces"."roomID" = "tiles"."roomID"
      )
    """
  )
  .execute(db)

  // The column is new in v10, but keep the invariant explicit for a database
  // assembled by a fixture or an older pre-release.
  try #sql(
    """
    UPDATE "workspaces"
    SET "shortcutDigit" = NULL
    WHERE "shortcutDigit" IS NOT NULL
      AND ("shortcutDigit" < 0 OR "shortcutDigit" > 9)
    """
  )
  .execute(db)
}

/// The v11 operation is kept as a small internal unit so migration tests can
/// run it against an isolated, real v10 schema. It is strictly additive:
/// existing workspaces default to unfolded.
internal func migrateWorkspaceFoldV11(db: Database) throws {
  try #sql(
    """
    ALTER TABLE "workspaces" ADD COLUMN "isFolded" INTEGER NOT NULL DEFAULT 0
    """
  )
  .execute(db)
}

private func mosaicDatabasePath() throws -> String {
  @Dependency(\.context) var context
  switch context {
  case .live:
    // A debug build keeps its own database: this one is erased whenever the
    // schema changes, and doing that to the installed app's rooms would be
    // destroying someone's actual work.
    return try MosaicSupport.directory()
      .appendingPathComponent("Mosaic.sqlite").path
  case .preview, .test:
    return "\(NSTemporaryDirectory())Mosaic-\(UUID().uuidString).sqlite"
  }
}

private let logger = Logger(subsystem: "com.stareraadaspace.mosaic", category: "Database")
