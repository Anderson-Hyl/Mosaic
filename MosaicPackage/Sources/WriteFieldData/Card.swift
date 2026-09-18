import Dependencies
import Foundation
import SQLiteData

public enum CardKind: String, Sendable {
  case clip
  case question
  case answer
  case snippet
  case section
  case annotation
  case discarded
}

public enum CardState: String, Sendable {
  case draft
  case ready
  case used
  case discarded
}

@Table("cards")
public nonisolated struct Card: Hashable, Identifiable, Sendable {
  public let id: UUID
  public var topicID: Topic.ID
  public var kindRaw: String
  public var title: String = ""
  public var body: String = ""
  public var stateRaw: String
  public var provenance: String = "{}"
  public var parentCardID: UUID?
  public var anchorID: UUID?
  public var x: Double?
  public var y: Double?
  public var createdAt: Date
  public var updatedAt: Date

  public init(
    id: UUID,
    topicID: Topic.ID,
    kindRaw: String,
    title: String = "",
    body: String = "",
    stateRaw: String,
    provenance: String = "{}",
    parentCardID: UUID? = nil,
    anchorID: UUID? = nil,
    x: Double? = nil,
    y: Double? = nil,
    createdAt: Date,
    updatedAt: Date
  ) {
    self.id = id
    self.topicID = topicID
    self.kindRaw = kindRaw
    self.title = title
    self.body = body
    self.stateRaw = stateRaw
    self.provenance = provenance
    self.parentCardID = parentCardID
    self.anchorID = anchorID
    self.x = x
    self.y = y
    self.createdAt = createdAt
    self.updatedAt = updatedAt
  }

  public var kind: CardKind {
    CardKind(rawValue: kindRaw) ?? .snippet
  }

  public var state: CardState {
    CardState(rawValue: stateRaw) ?? .draft
  }
}

extension Card {
  public static func updatePlacement(
    id: UUID,
    x: Double,
    y: Double,
    db: Database
  ) throws {
    @Dependency(\.date.now) var now
    try Card.find(id).update {
      $0.x = #bind(x)
      $0.y = #bind(y)
      $0.updatedAt = now
    }
    .execute(db)
  }
}
