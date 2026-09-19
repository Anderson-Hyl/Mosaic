import Dependencies
import Foundation
import OSLog
import SQLiteData

@DatabaseFunction
nonisolated func uuid() -> UUID {
  @Dependency(\.uuid) var uuid
  return uuid()
}

extension DependencyValues {
  public mutating func bootstrapDatabase() throws {
    let dependencyContext = context
    var configuration = Configuration()
    configuration.prepareDatabase { db in
      db.add(function: $uuid)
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
      path: try writeFieldDatabasePath(),
      configuration: configuration
    )

    #if DEBUG
      logger.debug(
        """
        WriteField database:
        open "\(database.path)"
        """
      )
    #endif

    var migrator = makeWriteFieldMigrator()
    #if DEBUG
      migrator.eraseDatabaseOnSchemaChange = true
    #endif

    try migrator.migrate(database)
    defaultDatabase = database
  }
}

func makeWriteFieldMigrator() -> DatabaseMigrator {
  var migrator = DatabaseMigrator()
  migrator.registerMigration("Create topics v1") { db in
    try #sql(
      """
      CREATE TABLE "topics" (
        "id" TEXT PRIMARY KEY NOT NULL ON CONFLICT REPLACE DEFAULT (uuid()),
        "title" TEXT NOT NULL DEFAULT '',
        "body" TEXT NOT NULL DEFAULT '',
        "createdAt" TEXT NOT NULL,
        "updatedAt" TEXT NOT NULL
      ) STRICT
      """
    )
    .execute(db)
  }
  migrator.registerMigration("Create cards v2") { db in
    try #sql(
      """
      CREATE TABLE "cards" (
        "id" TEXT PRIMARY KEY NOT NULL ON CONFLICT REPLACE DEFAULT (uuid()),
        "topicID" TEXT NOT NULL REFERENCES "topics"("id") ON DELETE CASCADE,
        "kindRaw" TEXT NOT NULL,
        "title" TEXT NOT NULL DEFAULT '',
        "body" TEXT NOT NULL DEFAULT '',
        "stateRaw" TEXT NOT NULL,
        "provenance" TEXT NOT NULL DEFAULT '{}',
        "parentCardID" TEXT REFERENCES "cards"("id") ON DELETE CASCADE,
        "anchorID" TEXT,
        "x" REAL,
        "y" REAL,
        "createdAt" TEXT NOT NULL,
        "updatedAt" TEXT NOT NULL
      ) STRICT
      """
    )
    .execute(db)
  }
  migrator.registerMigration("Create edges v3") { db in
    try #sql(
      """
      CREATE TABLE "edges" (
        "id" TEXT PRIMARY KEY NOT NULL ON CONFLICT REPLACE DEFAULT (uuid()),
        "topicID" TEXT NOT NULL REFERENCES "topics"("id") ON DELETE CASCADE,
        "typeRaw" TEXT NOT NULL,
        "sourceKind" TEXT NOT NULL,
        "sourceID" TEXT NOT NULL,
        "targetKind" TEXT NOT NULL,
        "targetID" TEXT NOT NULL,
        "note" TEXT NOT NULL DEFAULT '',
        "createdAt" TEXT NOT NULL
      ) STRICT
      """
    )
    .execute(db)
    try #sql(
      """
      CREATE INDEX "edges_by_target" ON "edges"("topicID", "targetKind", "targetID")
      """
    )
    .execute(db)
    try #sql(
      """
      CREATE INDEX "edges_by_source" ON "edges"("topicID", "sourceKind", "sourceID")
      """
    )
    .execute(db)
  }
  return migrator
}

private func writeFieldDatabasePath() throws -> String {
  @Dependency(\.context) var context
  switch context {
  case .live:
    let support = try FileManager.default.url(
      for: .applicationSupportDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: true
    )
    return support.appendingPathComponent("write-field.sqlite").path
  case .preview, .test:
    return "\(NSTemporaryDirectory())write-field-\(UUID().uuidString).sqlite"
  }
}

private let logger = Logger(
  subsystem: "com.stareraadaspace.writefield",
  category: "Database"
)
