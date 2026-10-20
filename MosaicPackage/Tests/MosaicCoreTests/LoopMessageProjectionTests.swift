import Foundation
import MosaicCore
import Testing

struct LoopMessageProjectionTests {
  private func task() -> LoopTask {
    let id = UUID()
    let snapshot = LoopSnapshot.make(head: "abc1234", status: " M retry.py", diff: "initial")
    var task = LoopTask(
      id: id, roomID: UUID(), sourceTileID: UUID(), directory: "/tmp/loop-messages",
      revisions: [LoopRevision(goal: "Retry within 24 hours", understanding: "Keep the boundary strict",
        acceptance: "Boundary tests pass", stepTitle: "Implement retry",
        steps: ["Implement retry", "Add regression coverage"],
        planSteps: [.init(id: id, name: "Implement retry", relation: .carried),
          .init(id: UUID(), name: "Add regression coverage", relation: .carried)])],
      snapshot: snapshot, groups: [], checks: [], docTileID: UUID(),
      codeTileID: UUID(), verificationTileID: UUID()
    )
    task.phase = .planReady
    return task
  }

  @Test func goalThreadKeepsPlanAcceptanceAndStepMessagesVisible() {
    var task = task()
    let stepID = task.sharedContext.steps[0].id
    task.feedbackMessages = [
      .init(context: LoopFeedbackContext(task: task, tileID: task.docTileID, role: .doc),
        intent: .ask, text: "Why this boundary?"),
    ]
    task.feedbackMessages[0].reply = "Because the goal says 24 hours."
    let messages = task.messageThread()
    #expect(messages.contains { $0.kind == .plan && $0.pinned })
    #expect(messages.contains { $0.kind == .acceptance && $0.pinned })
    #expect(messages.contains { $0.kind == .step && $0.stepID == stepID })
    #expect(messages.contains { $0.kind == .user && $0.text.contains("boundary") })
    #expect(messages.contains { $0.kind == .agent && $0.text.contains("24 hours") })
  }

  @Test func stepThreadKeepsOnlyItsOwnConversation() {
    var task = task()
    let first = task.sharedContext.steps[0].id
    let second = task.sharedContext.steps[1].id
    var firstContext = LoopFeedbackContext(task: task, tileID: task.docTileID, role: .doc)
    firstContext.stepID = first
    var secondContext = firstContext
    secondContext.stepID = second
    task.feedbackMessages = [
      .init(context: firstContext, intent: .ask, text: "Question for the first step"),
      .init(context: secondContext, intent: .ask, text: "Question for the second step"),
    ]
    let firstThread = task.messageThread(stepID: first)
    #expect(firstThread.contains { $0.kind == .step && $0.stepID == first && $0.pinned })
    #expect(firstThread.contains { $0.kind == .user && $0.text.contains("first step") })
    #expect(!firstThread.contains { $0.kind == .user && $0.text.contains("second step") })
    #expect(firstThread.filter { $0.kind == .user || $0.kind == .agent }.allSatisfy { $0.stepID == first })
  }
}
