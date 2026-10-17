import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import SQLiteData
import Testing
@testable import MosaicPersistence

@Suite(.dependencies {
  try $0.bootstrapDatabase()
})
struct LoopTaskStoreTests {
  @Test func savesUpsertsAndKeepsRoomsIsolated() throws {
    let roomA = UUID()
    let roomB = UUID()
    var first = makeTask(roomID: roomA, name: "A")
    let second = makeTask(roomID: roomB, name: "B")
    try LoopTaskStore.replace(roomID: roomA, tasks: [first])
    try LoopTaskStore.replace(roomID: roomB, tasks: [second])

    #expect(try LoopTaskStore.load(roomID: roomA).map(\.id) == [first.id])
    #expect(try LoopTaskStore.load(roomID: roomB).map(\.id) == [second.id])

    first.phase = .paused
    try LoopTaskStore.save(first)
    let loaded = try #require(try LoopTaskStore.load(roomID: roomA).first)
    #expect(loaded.id == first.id)
    #expect(loaded.phase == .paused)
    #expect(try LoopTaskStore.load(roomID: roomB).first?.id == second.id)
  }

  @Test func replaceRemovesTheRoomsOldRecordsButNotOtherRooms() throws {
    let roomA = UUID()
    let roomB = UUID()
    let old = makeTask(roomID: roomA, name: "Old")
    let kept = makeTask(roomID: roomB, name: "Kept")
    try LoopTaskStore.replace(roomID: roomA, tasks: [old])
    try LoopTaskStore.replace(roomID: roomB, tasks: [kept])

    let new = makeTask(roomID: roomA, name: "New")
    try LoopTaskStore.replace(roomID: roomA, tasks: [new])
    #expect(try LoopTaskStore.load(roomID: roomA).map(\.id) == [new.id])
    #expect(try LoopTaskStore.load(roomID: roomB).map(\.id) == [kept.id])
  }

  @Test func duplicateSavesDoNotAppendEvents() throws {
    let roomID = UUID()
    var task = makeTask(roomID: roomID, name: "Evented")
    try LoopTaskStore.replace(roomID: roomID, tasks: [task], reason: "seed")
    #expect(try LoopTaskStore.history(taskID: task.id).map(\.reason) == ["seed"])

    try LoopTaskStore.save(task)
    #expect(try LoopTaskStore.history(taskID: task.id).count == 1)

    task.phase = .paused
    try LoopTaskStore.save(task, reason: "paused")
    let history = try LoopTaskStore.history(taskID: task.id)
    #expect(history.map(\.reason) == ["seed", "paused"])
    #expect(history.map(\.phase) == [LoopPhase.planReady.rawValue, LoopPhase.paused.rawValue])
    #expect(history.last?.task.phase == .paused)
  }

  @Test func recordsSurviveAReopen() async throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("loop-store-\(UUID()).sqlite")
    defer { try? FileManager.default.removeItem(at: url) }
    let migrator = makeMosaicMigrator()
    let task = makeTask(roomID: UUID(), name: "Persisted")
    let database = try DatabaseQueue(path: url.path)
    try await withDependencies {
      $0.defaultDatabase = database
    } operation: {
      try migrator.migrate(database)
      try LoopTaskStore.replace(roomID: task.roomID, tasks: [task])
    }
    let reopened = try DatabaseQueue(path: url.path)
    try await withDependencies {
      $0.defaultDatabase = reopened
    } operation: {
      let loaded = try LoopTaskStore.load(roomID: task.roomID)
      #expect(loaded.map(\.id) == [task.id])
    }
  }

  @Test func savesPreserveTheRoomsOrder() throws {
    let roomID = UUID()
    let one = makeTask(roomID: roomID, name: "One")
    let two = makeTask(roomID: roomID, name: "Two")
    try LoopTaskStore.replace(roomID: roomID, tasks: [one, two])
    var updated = two
    updated.phase = .paused
    try LoopTaskStore.save(updated)
    #expect(try LoopTaskStore.load(roomID: roomID).map(\.id) == [one.id, two.id])
  }

  private func makeTask(roomID: UUID, name: String) -> LoopTask {
    let step = LoopPlanStep(id: UUID(), name: name, relation: .carried)
    let revision = LoopRevision(
      goal: "Goal \(name)", understanding: "Understanding", acceptance: "Acceptance",
      stepTitle: name, steps: [name], planSteps: [step]
    )
    let snapshot = LoopSnapshot.make(head: "abc1234", status: "", diff: "")
    var task = LoopTask(
      id: UUID(), roomID: roomID, sourceTileID: UUID(), directory: "/tmp/\(name)",
      revisions: [revision], snapshot: snapshot, groups: [], checks: [],
      docTileID: UUID(), codeTileID: UUID(), verificationTileID: UUID()
    )
    task.phase = .planReady
    return task
  }
}
