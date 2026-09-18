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
struct CardPersistenceTests {
  @Test
  func insertingACardRoundTrips() throws {
    @Dependency(\.defaultDatabase) var database
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let topic = Topic(
      id: UUID(-1),
      title: S1Demo.title,
      body: S1Demo.body,
      createdAt: now,
      updatedAt: now
    )
    let card = Card(
      id: UUID(-2),
      topicID: topic.id,
      kindRaw: CardKind.clip.rawValue,
      title: S1Demo.clipTitle,
      body: S1Demo.clipBody,
      stateRaw: CardState.ready.rawValue,
      createdAt: now,
      updatedAt: now
    )
    try database.write { db in
      try Topic.insert { topic }.execute(db)
      try Card.insert { card }.execute(db)
    }
    let loaded = try database.read { db in
      try Card.find(UUID(-2)).fetchOne(db)
    }
    #expect(loaded == card)
  }

  @Test
  func ensureS1SceneSeedsManuscriptAndTwoCardsOnce() throws {
    @Dependency(\.defaultDatabase) var database
    let first = try database.write { db in
      try Topic.ensureS1Scene(db: db)
    }
    let second = try database.write { db in
      try Topic.ensureS1Scene(db: db)
    }
    #expect(first.id == second.id)
    #expect(first.title == S1Demo.title)
    #expect(first.body == S1Demo.body)
    let cards = try database.read { db in
      try Card.where { $0.topicID.eq(first.id) }.fetchAll(db)
    }
    #expect(cards.count == 2)
    #expect(Set(cards.map(\.kind)) == [.clip, .question])
    #expect(cards.allSatisfy { $0.x == nil && $0.y == nil })
  }

  @Test
  func updatePlacementRoundTripsRelativeOffset() throws {
    @Dependency(\.defaultDatabase) var database
    let topic = try database.write { db in
      try Topic.ensureS1Scene(db: db)
    }
    let clip = try database.read { db in
      try Card.where { $0.topicID.eq(topic.id) }.fetchAll(db)
    }
    .first { $0.kind == .clip }
    let id = try #require(clip?.id)
    try database.write { db in
      try Card.updatePlacement(id: id, x: 12, y: -36, db: db)
    }
    let loaded = try database.read { db in
      try Card.find(id).fetchOne(db)
    }
    #expect(loaded?.x == 12)
    #expect(loaded?.y == -36)
  }

  @Test
  func ensureS1SceneDoesNotWipePlacement() throws {
    @Dependency(\.defaultDatabase) var database
    let topic = try database.write { db in
      try Topic.ensureS1Scene(db: db)
    }
    let clip = try database.read { db in
      try Card.where { $0.topicID.eq(topic.id) }.fetchAll(db)
    }
    .first { $0.kind == .clip }
    let id = try #require(clip?.id)
    try database.write { db in
      try Card.updatePlacement(id: id, x: 8, y: 24, db: db)
      _ = try Topic.ensureS1Scene(db: db)
    }
    let loaded = try database.read { db in
      try Card.find(id).fetchOne(db)
    }
    #expect(loaded?.x == 8)
    #expect(loaded?.y == 24)
    #expect(loaded?.title == S1Demo.clipTitle)
  }

  @Test
  func ensureS1SceneDoesNotOverwriteTypedBody() throws {
    @Dependency(\.defaultDatabase) var database
    let topic = try database.write { db in
      try Topic.ensureS1Scene(db: db)
    }
    try database.write { db in
      try Topic.updateBody(id: topic.id, body: "手写的一段。", db: db)
      _ = try Topic.ensureS1Scene(db: db)
    }
    let loaded = try database.read { db in
      try Topic.find(topic.id).fetchOne(db)
    }
    #expect(loaded?.body == "手写的一段。")
    #expect(loaded?.title == S1Demo.title)
  }

  @Test
  func manuscriptSplitsNonEmptyLines() {
    let paragraphs = Manuscript.paragraphs(in: S1Demo.body)
    #expect(paragraphs.count >= 4)
    #expect(paragraphs.contains { $0.contains(S1Demo.currentParagraphNeedle) })
  }

  @Test
  func paragraphIsOnPaperUsesVerticalOverlap() {
    #expect(
      SurroundPlacement.paragraphIsOnPaper(
        paragraphMinY: 100,
        paragraphMaxY: 140,
        paperMinY: 0,
        paperMaxY: 200
      )
    )
    #expect(
      !SurroundPlacement.paragraphIsOnPaper(
        paragraphMinY: 240,
        paragraphMaxY: 280,
        paperMinY: 0,
        paperMaxY: 200
      )
    )
  }
}
