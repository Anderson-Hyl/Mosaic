import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import SQLiteData
import Testing

@testable import MosaicPersistence

@Suite(.dependencies {
  $0.uuid = .incrementing
  $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
  try $0.bootstrapDatabase()
})
struct TaskReviewCompletionPersistenceTests {
  @Test func completionDeletesOnlyItsExactTaskReviewAndLeavesTheOwnerAndNewerReview() async throws {
    let room = try await RoomStore.loadOrCreateActiveRoom()
    let owner = CanvasNode(kind: .agent, title: "Session", frame: CanvasRect(x: 0, y: 0, width: 480, height: 360),
      content: AgentTileConfiguration(tool: .pi, sessionID: UUID(), workingDirectory: "/tmp/project").contentValue)
    let task = MosaicTask(title: "Route", goal: "Discuss", sourceTileID: owner.id, sessionTileID: owner.id)
    let old = CanvasNode(kind: .web, title: "Old review", frame: CanvasRect(x: 508, y: 0, width: 880, height: 620),
      taskReview: TaskReviewBinding(taskID: task.id))
    let newer = CanvasNode(kind: .web, title: "New review", frame: CanvasRect(x: 508, y: 648, width: 880, height: 620),
      taskReview: TaskReviewBinding(taskID: task.id))
    try await RoomStore.persistCanvas(roomID: room.roomID, viewport: .default, backgroundStyle: .grid,
      nodes: [owner, old, newer])
    try await TaskStore.create(task)
    let handoff = TaskReviewHandoff(taskID: task.id, reviewID: UUID(), sessionID: UUID(),
      sessionFile: "/tmp/exact.jsonl", workingDirectory: "/tmp/project", receiptEntryID: "entry")
    let completion = TaskReviewCompletion(ownerTileID: owner.id, reviewTileID: old.id,
      receipt: TaskReviewReceipt(handoff: handoff, decision: .approved, path: "/tmp/project/PLAN.md",
        sha256: "test", reviewedText: "Plan", feedback: ""))
    #expect(try await TaskStore.sessionOwner(taskID: task.id)?.id == owner.id)
    #expect(try await TaskStore.removeCompletedReview(completion))
    #expect(try await !TaskStore.removeCompletedReview(completion))
    let saved = try await RoomStore.loadOrCreateActiveRoom()
    #expect(saved.nodes.contains { $0.id == owner.id })
    #expect(!saved.nodes.contains { $0.id == old.id })
    #expect(saved.nodes.contains { $0.id == newer.id })
  }

  @Test func queuedCanvasSaveKeepsUnrelatedEditsWithoutRestoringACompletedReview() async throws {
    let room = try await RoomStore.loadOrCreateActiveRoom()
    let owner = CanvasNode(kind: .agent, title: "Session", frame: CanvasRect(x: 0, y: 0, width: 480, height: 360),
      content: AgentTileConfiguration(tool: .pi, sessionID: UUID(), workingDirectory: "/tmp/project").contentValue)
    let task = MosaicTask(title: "Route", goal: "Discuss", sourceTileID: owner.id, sessionTileID: owner.id)
    let review = CanvasNode(kind: .web, title: "Review", frame: CanvasRect(x: 508, y: 0, width: 880, height: 620),
      taskReview: TaskReviewBinding(taskID: task.id))
    let note = CanvasNode(kind: .note, title: "Notes", frame: CanvasRect(x: -400, y: 0, width: 320, height: 240), content: "before")
    try await RoomStore.persistCanvas(roomID: room.roomID, viewport: .default, backgroundStyle: .grid, nodes: [owner, review, note])
    try await TaskStore.create(task)
    let sequence = CanvasSaveSequence()
    let outgoingToken = sequence.next(roomID: room.roomID)
    var edited = note
    edited.content = "keep this late edit"
    edited.frame.origin.x -= 200
    let handoff = TaskReviewHandoff(taskID: task.id, reviewID: UUID(), sessionID: UUID(), sessionFile: "/tmp/exact.jsonl",
      workingDirectory: "/tmp/project", receiptEntryID: "entry")
    let completion = TaskReviewCompletion(ownerTileID: owner.id, reviewTileID: review.id,
      receipt: TaskReviewReceipt(handoff: handoff, decision: .approved, path: "/tmp/project/PLAN.md",
        sha256: "test", reviewedText: "Plan", feedback: ""))
    sequence.completeTaskReview(review.id, taskID: task.id)
    try await TaskStore.removeCompletedReview(completion)
    try await RoomStore.persistCanvas(roomID: room.roomID, viewport: .default, backgroundStyle: .grid,
      nodes: [owner, review, edited], saveToken: outgoingToken)
    let saved = try await RoomStore.loadOrCreateActiveRoom()
    #expect(saved.nodes.first { $0.id == note.id } == edited)
    #expect(!saved.nodes.contains { $0.id == review.id })
    #expect(saved.nodes.contains { $0.id == owner.id })
  }
}
