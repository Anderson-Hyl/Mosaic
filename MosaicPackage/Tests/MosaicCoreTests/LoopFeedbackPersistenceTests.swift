import Foundation
import MosaicCore
import Testing

struct LoopFeedbackPersistenceTests {
  @Test func legacyTasksDefaultToNoDialogueAndNewMessagesRoundTrip() throws {
    var task = LoopTask(id: UUID(), roomID: UUID(), sourceTileID: UUID(), directory: "/tmp",
      revisions: [.init(goal: "Goal", understanding: "Plan", acceptance: "Works", stepTitle: "Implement")],
      snapshot: .make(head: "abc1234", status: "", diff: ""), groups: [], checks: [],
      docTileID: UUID(), codeTileID: UUID(), verificationTileID: UUID())
    let encoder = JSONEncoder(), decoder = JSONDecoder()
    let legacy = try encoder.encode(task)
    #expect(try decoder.decode(LoopTask.self, from: legacy).feedbackMessages.isEmpty)
    let context = LoopFeedbackContext(task: task, tileID: task.codeTileID, role: .code)
    task.feedbackMessages = [.init(context: context, intent: .ask, text: "Why this branch?", reply: "It handles an empty room.", status: .answered)]
    let restored = try decoder.decode(LoopTask.self, from: encoder.encode(task))
    #expect(restored == task)
    #expect(restored.feedbackMessages.first?.context.attemptID == task.attempts[0].id)
    #expect(restored.feedbackMessages.first?.context.codeFingerprint == task.attempts[0].snapshot.fingerprint)
  }
}
