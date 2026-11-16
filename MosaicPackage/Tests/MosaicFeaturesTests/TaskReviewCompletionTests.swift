import Foundation
import MosaicCore
import Testing

@testable import MosaicFeatures

@MainActor
struct TaskReviewCompletionTests {
  @Test
  func repeatedOldHandoffCannotCompleteOrReopenTheNextReview() throws {
    let configuration = AgentTileConfiguration(tool: .pi, sessionID: UUID(),
      workingDirectory: "/tmp/project", sessionFile: "/tmp/project/session.jsonl")
    let owner = CanvasNode(kind: .agent, title: "Owner", frame: .zero, content: configuration.contentValue)
    let task = MosaicTask(title: "Test", goal: "Same session", sourceTileID: owner.id, sessionTileID: owner.id)
    let router = TaskReviewRouter()
    router.enable(endpoint: "/tmp/test.sock", browser: "/tmp/browser")
    let first = try router.prepare(task: task, owner: owner)
    let firstCapability = try #require(first.environment[TaskReviewRoute.capabilityEnvironment])
    let firstURL = try #require(PlannotatorReviewURL("http://127.0.0.1:54321"))
    let firstTile = CanvasNodeID()
    router.commit(id: first.id, tileID: firstTile, url: firstURL)
    let firstHandoff = TaskReviewHandoff(taskID: task.id, reviewID: first.id,
      sessionID: try #require(configuration.sessionID), sessionFile: try #require(configuration.sessionFile),
      workingDirectory: try #require(configuration.workingDirectory), receiptEntryID: "first-receipt")
    let receipt = TaskReviewReceipt(handoff: firstHandoff, decision: .changesRequested,
      path: "/tmp/project/plan.md", sha256: "hash", reviewedText: "First plan", feedback: "Add test")
    let completion = try router.complete(handoff: firstHandoff, capability: firstCapability,
      task: task, owner: owner, receipt: receipt)
    #expect(completion.taskID == task.id)
    #expect(completion.reviewID == first.id)
    #expect(completion.ownerTileID == owner.id)
    #expect(completion.reviewTileID == firstTile)
    let second = try router.prepare(task: task, owner: owner)
    let secondCapability = try #require(second.environment[TaskReviewRoute.capabilityEnvironment])
    let secondURL = try #require(PlannotatorReviewURL("http://127.0.0.1:54322"))
    let secondTile = CanvasNodeID()
    router.commit(id: second.id, tileID: secondTile, url: secondURL)
    #expect(try router.complete(handoff: firstHandoff, capability: firstCapability,
      task: task, owner: owner, receipt: receipt) == completion)
    #expect(try router.resolve(id: second.id, capability: secondCapability,
      task: task, owner: owner, url: secondURL).tileID == secondTile)
    #expect(throws: TaskReviewRouter.RouteError.completed) {
      try router.resolve(id: first.id, capability: firstCapability, task: task, owner: owner, url: firstURL)
    }
    #expect(throws: TaskReviewRouter.RouteError.invalidSource) {
      try router.complete(handoff: firstHandoff, capability: secondCapability,
        task: task, owner: owner, receipt: receipt)
    }
    var replacement = owner
    replacement.content = AgentTileConfiguration(tool: .pi, sessionID: UUID(),
      workingDirectory: configuration.workingDirectory, sessionFile: configuration.sessionFile).contentValue
    #expect(throws: TaskReviewRouter.RouteError.invalidSource) {
      try router.complete(handoff: firstHandoff, capability: firstCapability,
        task: task, owner: replacement, receipt: receipt)
    }
  }
}
