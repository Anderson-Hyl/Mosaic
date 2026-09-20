import Dependencies
import DependenciesTestSupport
import Foundation
import SQLiteData
import Testing
import WriteFieldData

@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
struct EdgePersistenceTests {
  private func insertCard(kind: CardKind, db: Database) throws -> (Topic, Card) {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let topic = Topic(id: UUID(-1), createdAt: now, updatedAt: now)
    let card = Card(
      id: UUID(-2),
      topicID: topic.id,
      kindRaw: kind.rawValue,
      stateRaw: CardState.ready.rawValue,
      createdAt: now,
      updatedAt: now
    )
    try Topic.insert { topic }.execute(db)
    try Card.insert { card }.execute(db)
    return (topic, card)
  }

  @Test
  func paragraphSourceIDIsStable() {
    let topic = UUID(uuidString: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!
    #expect(
      BlockSourceID.paragraph(topicID: topic, index: 2)
        == "paragraph:aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee:2"
    )
  }

  @Test
  func linkParagraphInsertsTypedEdge() throws {
    @Dependency(\.defaultDatabase) var database
    let (topic, card) = try database.write { db in
      try insertCard(kind: .question, db: db)
    }
    let edge = try database.write { db in
      try Edge.linkParagraph(topicID: topic.id, paragraphIndex: 2, toCard: card, db: db)
    }
    #expect(edge.type == .open)
    #expect(edge.sourceEndpoint == .block)
    #expect(edge.targetEndpoint == .card)
    #expect(edge.sourceID == BlockSourceID.paragraph(topicID: topic.id, index: 2))
    #expect(edge.targetID == card.id.uuidString.lowercased())
  }

  @Test
  func linkParagraphIsIdempotent() throws {
    @Dependency(\.defaultDatabase) var database
    let (topic, card) = try database.write { db in
      try insertCard(kind: .clip, db: db)
    }
    let first = try database.write { db in
      try Edge.linkParagraph(topicID: topic.id, paragraphIndex: 1, toCard: card, db: db)
    }
    let second = try database.write { db in
      try Edge.linkParagraph(topicID: topic.id, paragraphIndex: 1, toCard: card, db: db)
    }
    #expect(first.id == second.id)
    let count = try database.read { db in
      try Edge.where { $0.topicID.eq(topic.id) }.fetchAll(db).count
    }
    #expect(count == 1)
    #expect(first.type == .basis)
  }

  @Test
  func linksCardReportsTarget() throws {
    @Dependency(\.defaultDatabase) var database
    let (topic, card) = try database.write { db in
      try insertCard(kind: .clip, db: db)
    }
    #expect(
      try database.read { db in
        try !Edge.linksCard(card.id, in: topic.id, db: db)
      }
    )
    try database.write { db in
      _ = try Edge.linkParagraph(topicID: topic.id, paragraphIndex: 0, toCard: card, db: db)
    }
    #expect(
      try database.read { db in
        try Edge.linksCard(card.id, in: topic.id, db: db)
      }
    )
  }
}
