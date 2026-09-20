import Dependencies
import Foundation
import IssueReporting
import SQLiteData

@Table("topics")
public nonisolated struct Topic: Hashable, Identifiable, Sendable {
  public let id: UUID
  public var title: String = ""
  public var body: String = ""
  public var createdAt: Date
  public var updatedAt: Date

  public init(
    id: UUID,
    title: String = "",
    body: String = "",
    createdAt: Date,
    updatedAt: Date
  ) {
    self.id = id
    self.title = title
    self.body = body
    self.createdAt = createdAt
    self.updatedAt = updatedAt
  }
}

extension Topic {
  public static func ensureOpen(db: Database) throws -> Topic {
    if let existing = try Topic.order(by: \.createdAt).fetchOne(db) {
      return existing
    }
    @Dependency(\.uuid) var uuid
    @Dependency(\.date.now) var now
    let topic = Topic(
      id: uuid(),
      title: "",
      body: "",
      createdAt: now,
      updatedAt: now
    )
    try Topic.insert { topic }.execute(db)
    return topic
  }

  public static func ensureOpen() async {
    @Dependency(\.defaultDatabase) var database
    await withErrorReporting {
      try await database.write { db in
        _ = try ensureOpen(db: db)
      }
    }
  }

  public static func updateBody(id: UUID, body: String, db: Database) throws {
    @Dependency(\.date.now) var now
    try Topic.find(id).update {
      $0.body = body
      $0.updatedAt = now
    }
    .execute(db)
  }
}
