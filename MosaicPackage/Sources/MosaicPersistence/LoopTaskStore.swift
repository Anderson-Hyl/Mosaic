import Dependencies
import Foundation
import GRDB
import MosaicCore
import SQLiteData

/// SQLite-backed Task loop records. The latest row is the recovery source;
/// `loop_task_events` is the append-only audit trail. The JSON archive is read
/// once as a legacy migration source.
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

  /// Updates one record without rewriting the other rooms. A failed write
  /// throws and the caller must not publish the new state.
  public static func save(_ task: LoopTask, reason: String = "save") throws {
    let payload = try encode(task)
    @Dependency(\.defaultDatabase) var database
    try database.write { db in
      try migrateLegacyArchiveIfNeeded(db)
      let existingPayload = try String.fetchOne(
        db, sql: "SELECT payload FROM loop_tasks WHERE id = ?",
        arguments: [task.id.uuidString]
      )
      // Transitions that do not change the record are not events.
      guard existingPayload != payload else { return }
      let existingPosition = try Int.fetchOne(
        db, sql: "SELECT position FROM loop_tasks WHERE id = ?",
        arguments: [task.id.uuidString]
      )
      let position: Int
      if let existingPosition {
        position = existingPosition
      } else {
        position = try Int.fetchOne(
          db,
          sql: "SELECT COALESCE(MAX(position), -1) + 1 FROM loop_tasks WHERE roomID = ?",
          arguments: [task.roomID.uuidString]
        ) ?? 0
      }
      try upsert(task, payload: payload, position: position, db: db)
      try appendEvent(task, payload: payload, reason: reason, db: db)
    }
  }

  /// Replaces a room's records in one transaction. Used by room persistence
  /// and the deterministic demo fixture, where the whole room is the unit.
  public static func replace(
    roomID: UUID, tasks: [LoopTask], reason: String = "replace"
  ) throws {
    var encoded: [(task: LoopTask, payload: String)] = []
    for task in tasks { encoded.append((task, try encode(task))) }
    @Dependency(\.defaultDatabase) var database
    try database.write { db in
      try migrateLegacyArchiveIfNeeded(db)
      try db.execute(
        sql: "DELETE FROM loop_tasks WHERE roomID = ?",
        arguments: [roomID.uuidString]
      )
      for (position, item) in encoded.enumerated() {
        try upsert(item.task, payload: item.payload, position: position, db: db)
        try appendEvent(item.task, payload: item.payload, reason: reason, db: db)
      }
    }
  }

  /// Append-only history for audit and debugging. This is not a replay source:
  /// recovery always reads the latest `loop_tasks` row.
  public static func history(taskID: UUID) throws -> [LoopTaskEvent] {
    @Dependency(\.defaultDatabase) var database
    return try database.write { db in
      try migrateLegacyArchiveIfNeeded(db)
      let rows = try Row.fetchAll(
        db,
        sql: """
          SELECT sequence, taskID, roomID, createdAt, reason, phase, payload
          FROM loop_task_events
          WHERE taskID = ?
          ORDER BY sequence
          """,
        arguments: [taskID.uuidString]
      )
      return try rows.map { row in
        guard let payload = row["payload"] as String?,
          let taskID = (row["taskID"] as String?).flatMap(UUID.init(uuidString:)),
          let roomID = (row["roomID"] as String?).flatMap(UUID.init(uuidString:))
        else { throw LoopTaskStoreError.corruptRecord }
        return LoopTaskEvent(
          sequence: row["sequence"] as Int64? ?? 0,
          taskID: taskID,
          roomID: roomID,
          createdAt: row["createdAt"] as String? ?? "",
          reason: row["reason"] as String? ?? "save",
          phase: row["phase"] as String? ?? "",
          task: try JSONDecoder().decode(LoopTask.self, from: Data(payload.utf8))
        )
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

  private static func encode(_ task: LoopTask) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    return String(decoding: try encoder.encode(task), as: UTF8.self)
  }

  private static func upsert(
    _ task: LoopTask, payload: String, position: Int, db: Database
  ) throws {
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

  private static func appendEvent(
    _ task: LoopTask, payload: String, reason: String, db: Database
  ) throws {
    try db.execute(
      sql: """
        INSERT INTO loop_task_events (taskID, roomID, reason, phase, payload)
        VALUES (?, ?, ?, ?, ?)
        """,
      arguments: [
        task.id.uuidString, task.roomID.uuidString, reason, task.phase.rawValue, payload,
      ]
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
      let payload = try encode(task)
      try upsert(task, payload: payload, position: position, db: db)
      try appendEvent(task, payload: payload, reason: "legacy-migration", db: db)
    }
  }
}

public struct LoopTaskEvent: Equatable, Sendable {
  public var sequence: Int64
  public var taskID: UUID
  public var roomID: UUID
  public var createdAt: String
  public var reason: String
  public var phase: String
  public var task: LoopTask

  public init(
    sequence: Int64, taskID: UUID, roomID: UUID, createdAt: String,
    reason: String, phase: String, task: LoopTask
  ) {
    self.sequence = sequence
    self.taskID = taskID
    self.roomID = roomID
    self.createdAt = createdAt
    self.reason = reason
    self.phase = phase
    self.task = task
  }
}

public enum LoopTaskStoreError: Error, Equatable, Sendable {
  case corruptRecord
}
