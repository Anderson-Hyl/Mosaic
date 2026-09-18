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

  public static func ensureS1Scene(db: Database) throws -> Topic {
    var topic = try ensureOpen(db: db)
    @Dependency(\.uuid) var uuid
    @Dependency(\.date.now) var now
    let seedTitle = topic.title.isEmpty
    let seedBody = topic.body.isEmpty
    if seedTitle || seedBody {
      try Topic.find(topic.id).update {
        if seedTitle { $0.title = S1Demo.title }
        if seedBody { $0.body = S1Demo.body }
        $0.updatedAt = now
      }
      .execute(db)
      if seedTitle { topic.title = S1Demo.title }
      if seedBody { topic.body = S1Demo.body }
      topic.updatedAt = now
    }
    let existing = try Card.where { $0.topicID.eq(topic.id) }.fetchAll(db)
    if existing.isEmpty {
      try Card.insert {
        Card(
          id: uuid(),
          topicID: topic.id,
          kindRaw: CardKind.clip.rawValue,
          title: S1Demo.clipTitle,
          body: S1Demo.clipBody,
          stateRaw: CardState.ready.rawValue,
          createdAt: now,
          updatedAt: now
        )
        Card(
          id: uuid(),
          topicID: topic.id,
          kindRaw: CardKind.question.rawValue,
          title: S1Demo.questionTitle,
          body: S1Demo.questionBody,
          stateRaw: CardState.ready.rawValue,
          createdAt: now,
          updatedAt: now
        )
      }
      .execute(db)
    } else {
      for card in existing {
        switch card.kind {
        case .clip:
          try Card.find(card.id).update {
            $0.title = S1Demo.clipTitle
            $0.body = S1Demo.clipBody
            $0.updatedAt = now
          }
          .execute(db)
        case .question:
          try Card.find(card.id).update {
            $0.title = S1Demo.questionTitle
            $0.body = S1Demo.questionBody
            $0.updatedAt = now
          }
          .execute(db)
        default:
          break
        }
      }
    }
    return topic
  }

  public static func ensureS1Scene() async {
    @Dependency(\.defaultDatabase) var database
    await withErrorReporting {
      try await database.write { db in
        _ = try ensureS1Scene(db: db)
      }
    }
  }
}
