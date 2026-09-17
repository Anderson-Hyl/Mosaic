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
struct TopicPersistenceTests {
  @Test
  func insertingATopicRoundTrips() throws {
    @Dependency(\.defaultDatabase) var database
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let topic = Topic(
      id: UUID(-1),
      title: "一次写作",
      body: "中间一张白纸。",
      createdAt: now,
      updatedAt: now
    )
    try database.write { db in
      try Topic.insert { topic }.execute(db)
    }
    let loaded = try database.read { db in
      try Topic.find(UUID(-1)).fetchOne(db)
    }
    #expect(loaded == topic)
  }

  @Test
  func ensureOpenInsertsOnce() throws {
    @Dependency(\.defaultDatabase) var database
    let first = try database.write { db in
      try Topic.ensureOpen(db: db)
    }
    let second = try database.write { db in
      try Topic.ensureOpen(db: db)
    }
    #expect(first.id == UUID(0))
    #expect(first.id == second.id)
    #expect(first.title.isEmpty)
    #expect(first.body.isEmpty)
    let count = try database.read { db in
      try Topic.fetchCount(db)
    }
    #expect(count == 1)
  }
}
