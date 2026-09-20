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
      title: "一次写作",
      body: "中间一张白纸。",
      createdAt: now,
      updatedAt: now
    )
    let card = Card(
      id: UUID(-2),
      topicID: topic.id,
      kindRaw: CardKind.clip.rawValue,
      title: "一则摘录",
      body: "停在正文旁边。",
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
  func updatePlacementRoundTripsRelativeOffset() throws {
    @Dependency(\.defaultDatabase) var database
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let topic = Topic(id: UUID(-1), createdAt: now, updatedAt: now)
    let card = Card(
      id: UUID(-2),
      topicID: topic.id,
      kindRaw: CardKind.clip.rawValue,
      stateRaw: CardState.ready.rawValue,
      createdAt: now,
      updatedAt: now
    )
    try database.write { db in
      try Topic.insert { topic }.execute(db)
      try Card.insert { card }.execute(db)
      try Card.updatePlacement(id: card.id, x: 12, y: -36, db: db)
    }
    let loaded = try database.read { db in
      try Card.find(card.id).fetchOne(db)
    }
    #expect(loaded?.x == 12)
    #expect(loaded?.y == -36)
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
