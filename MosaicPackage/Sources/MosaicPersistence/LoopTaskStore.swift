import Dependencies
import Foundation
import GRDB
import MosaicCore
import SQLiteData

/// SQLite-backed Task loop records. The JSON archive is read once as a legacy
/// migration source; after that every save is an upsert in one transaction.
public enum LoopTaskStore {
  public static func loadAll() throws -> [LoopTask] {
    @Dependency(\.defaultDatabase) var database
    return try database.write { db in
      try migrateLegacyArchiveIfNeeded(db)
      return try fetch(db, roomID: nil)
    }
  }

  public static func load(roomID: UUID) throws -> [LoopTask] {
    @Dependency(\.defaultDatabase) var database
    return try database.write { db in
      try migrateLegacyArchiveIfNeeded(db)
      return try fetch(db, roomID: roomID)
    }
  }

  /// Updates one record without rewriting the other rooms. This is the route
  /// used after every loop transition; a failed write throws and the caller
  /// does not publish the new state.
  public static func save(_ task: LoopTask) throws {
    @Dependency(\.defaultDatabase) var database
    try database.write { db in
      try migrateLegacyArchiveIfNeeded(db)
      let existing = try Int.fetchOne(
        db, sql: "SELECT position FROM loop_tasks WHERE id = ?",
        arguments: [task.id.uuidString]
      )
      let position: Int
      if let existing {
        position = existing
      } else {
        position = try Int.fetchOne(
          db,
          sql: "SELECT COALESCE(MAX(position), -1) + 1 FROM loop_tasks WHERE roomID = ?",
          arguments: [task.roomID.uuidString]
        ) ?? 0
      }
      try upsert(task, position: position, db: db)
    }
  }

  /// Replaces a room's records in one transaction. Used by room persistence
  /// and the deterministic demo fixture, where the whole room is the unit.
  public static func replace(roomID: UUID, tasks: [LoopTask]) throws {
    @Dependency(\.defaultDatabase) var database
    try database.write { db in
      try migrateLegacyArchiveIfNeeded(db)
      try db.execute(
        sql: "DELETE FROM loop_tasks WHERE roomID = ?",
        arguments: [roomID.uuidString]
      )
      for (position, task) in tasks.enumerated() {
        try upsert(task, position: position, db: db)
      }
    }
  }

  private static func fetch(_ db: Database, roomID: UUID?) throws -> [LoopTask] {
    let rows: [Row]
    if let roomID {
      rows = try Row.fetchAll(
        db,
        sql: """
          SELECT payload FROM loop_tasks
          WHERE roomID = ?
          ORDER BY position, updatedAt, id
          """,
        arguments: [roomID.uuidString]
      )
    } else {
      rows = try Row.fetchAll(
        db,
        sql: """
          SELECT payload FROM loop_tasks
          ORDER BY roomID, position, updatedAt, id
          """
      )
    }
    return try rows.map { row in
      guard let payload = row["payload"] as String? else {
        throw LoopTaskStoreError.corruptRecord
      }
      return try JSONDecoder().decode(LoopTask.self, from: Data(payload.utf8))
    }
  }

  private static func upsert(_ task: LoopTask, position: Int, db: Database) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    let payload = String(decoding: try encoder.encode(task), as: UTF8.self)
    try db.execute(
      sql: """
        INSERT INTO loop_tasks (id, roomID, position, payload)
        VALUES (?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
          roomID = excluded.roomID,
          position = excluded.position,
          payload = excluded.payload,
          updatedAt = CURRENT_TIMESTAMP
        """,
      arguments: [task.id.uuidString, task.roomID.uuidString, position, payload]
    )
  }

  private static func migrateLegacyArchiveIfNeeded(_ db: Database) throws {
    @Dependency(\.context) var context
    guard context == .live else { return }
    let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM loop_tasks") ?? 0
    guard count == 0 else { return }
    let legacy = (try? LoopTaskArchive.loadAll()) ?? []
    guard !legacy.isEmpty else { return }
    for (position, task) in legacy.enumerated() {
      try upsert(task, position: position, db: db)
    }
  }
}

public enum LoopTaskStoreError: Error, Equatable, Sendable {
  case corruptRecord
}
