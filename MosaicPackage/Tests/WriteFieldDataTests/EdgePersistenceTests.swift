import Dependencies
import DependenciesTestSupport
import Foundation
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
    let topic = try database.write { db in
      try Topic.ensureS1Scene(db: db)
    }
    let question = try database.read { db in
      try Card.where { $0.topicID.eq(topic.id) }.fetchAll(db)
    }
    .first { $0.kind == .question }
    let card = try #require(question)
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
    let topic = try database.write { db in
      try Topic.ensureS1Scene(db: db)
    }
    let clip = try database.read { db in
      try Card.where { $0.topicID.eq(topic.id) }.fetchAll(db)
    }
    .first { $0.kind == .clip }
    let card = try #require(clip)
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
    let topic = try database.write { db in
      try Topic.ensureS1Scene(db: db)
    }
    let clip = try database.read { db in
      try Card.where { $0.topicID.eq(topic.id) }.fetchAll(db)
    }
    .first { $0.kind == .clip }
    let card = try #require(clip)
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
