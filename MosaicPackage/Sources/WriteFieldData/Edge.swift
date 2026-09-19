import Dependencies
import Foundation
import SQLiteData

public enum EdgeType: String, Sendable {
  case reference
  case basis
  case rebuttal
  case open
  case derived
}

public enum EdgeEndpointKind: String, Sendable {
  case card
  case block
}

/// Provisional block identity until anchors land. Format is locked by tests.
public enum BlockSourceID {
  public static func paragraph(topicID: UUID, index: Int) -> String {
    "paragraph:\(topicID.uuidString.lowercased()):\(index)"
  }

  public static func defaultType(for kind: CardKind) -> EdgeType {
    switch kind {
    case .question:
      .open
    case .annotation:
      .rebuttal
    case .clip, .answer, .snippet, .section, .discarded:
      .basis
    }
  }
}

@Table("edges")
public nonisolated struct Edge: Hashable, Identifiable, Sendable {
  public let id: UUID
  public var topicID: Topic.ID
  public var typeRaw: String
  public var sourceKind: String
  public var sourceID: String
  public var targetKind: String
  public var targetID: String
  public var note: String = ""
  public var createdAt: Date

  public init(
    id: UUID,
    topicID: Topic.ID,
    typeRaw: String,
    sourceKind: String,
    sourceID: String,
    targetKind: String,
    targetID: String,
    note: String = "",
    createdAt: Date
  ) {
    self.id = id
    self.topicID = topicID
    self.typeRaw = typeRaw
    self.sourceKind = sourceKind
    self.sourceID = sourceID
    self.targetKind = targetKind
    self.targetID = targetID
    self.note = note
    self.createdAt = createdAt
  }

  public var type: EdgeType {
    EdgeType(rawValue: typeRaw) ?? .basis
  }

  public var sourceEndpoint: EdgeEndpointKind {
    EdgeEndpointKind(rawValue: sourceKind) ?? .block
  }

  public var targetEndpoint: EdgeEndpointKind {
    EdgeEndpointKind(rawValue: targetKind) ?? .card
  }
}

extension Edge {
  /// Idempotent: same topic + type + endpoints returns the existing row.
  @discardableResult
  public static func linkParagraph(
    topicID: UUID,
    paragraphIndex: Int,
    toCard card: Card,
    type: EdgeType? = nil,
    db: Database
  ) throws -> Edge {
    let resolvedType = type ?? BlockSourceID.defaultType(for: card.kind)
    let sourceID = BlockSourceID.paragraph(topicID: topicID, index: paragraphIndex)
    let targetID = card.id.uuidString.lowercased()
    let existing = try Edge.where { columns in
      columns.topicID.eq(topicID)
        && columns.typeRaw.eq(resolvedType.rawValue)
        && columns.sourceKind.eq(EdgeEndpointKind.block.rawValue)
        && columns.sourceID.eq(sourceID)
        && columns.targetKind.eq(EdgeEndpointKind.card.rawValue)
        && columns.targetID.eq(targetID)
    }.fetchOne(db)
    if let existing {
      return existing
    }

    @Dependency(\.uuid) var uuid
    @Dependency(\.date.now) var now
    let edge = Edge(
      id: uuid(),
      topicID: topicID,
      typeRaw: resolvedType.rawValue,
      sourceKind: EdgeEndpointKind.block.rawValue,
      sourceID: sourceID,
      targetKind: EdgeEndpointKind.card.rawValue,
      targetID: targetID,
      createdAt: now
    )
    try Edge.insert { edge }.execute(db)
    return edge
  }

  public static func linksCard(_ cardID: UUID, in topicID: UUID, db: Database) throws -> Bool {
    let targetID = cardID.uuidString.lowercased()
    return try Edge.where { columns in
      columns.topicID.eq(topicID)
        && columns.targetKind.eq(EdgeEndpointKind.card.rawValue)
        && columns.targetID.eq(targetID)
    }.fetchOne(db) != nil
  }
}
