import CryptoKit
import Foundation
import MosaicCore
import Testing

struct TaskReviewLifecycleTests {
  @Test(arguments: [TaskReviewDecision.approved, .changesRequested, .staleApproval])
  func readsOnlyTheExactPersistedDecision(decision: TaskReviewDecision) throws {
    try withReceipt(decision: decision) { handoff, entry in
      let original = try Data(contentsOf: URL(fileURLWithPath: handoff.sessionFile))
      let receipt = try TaskReviewReceipt.read(handoff: handoff)
      #expect(receipt.handoff == handoff)
      #expect(receipt.decision == decision)
      let details = try #require(entry["details"] as? [String: Any])
      #expect(receipt.reviewedText == details["reviewedText"] as? String)
      #expect(receipt.feedback == "Keep the exact snapshot.")
      #expect(try Data(contentsOf: URL(fileURLWithPath: handoff.sessionFile)) == original)
    }
  }

  @Test
  func unrelatedOrIncompleteRecordsCannotConfirmDelivery() throws {
    try withReceipt { handoff, entry in
      let file = URL(fileURLWithPath: handoff.sessionFile)
      let contents = try Data(contentsOf: file)
      let missing = TaskReviewHandoff(taskID: handoff.taskID, reviewID: handoff.reviewID,
        sessionID: handoff.sessionID, sessionFile: handoff.sessionFile,
        workingDirectory: handoff.workingDirectory, receiptEntryID: "not-the-receipt")
      #expect(throws: TaskReviewReceiptError.unconfirmed) { try TaskReviewReceipt.read(handoff: missing) }
      let header = contents.prefix(through: try #require(contents.firstIndex(of: 0x0A)))
      var incomplete = Data(header)
      incomplete.append(try JSONSerialization.data(withJSONObject: entry))
      try incomplete.write(to: file)
      #expect(throws: TaskReviewReceiptError.unconfirmed) { try TaskReviewReceipt.read(handoff: handoff) }
    }
  }

  @Test
  func receiptIdentityAndSnapshotMustMatchNotJustItsEntryID() throws {
    try withReceipt { handoff, entry in
      let file = URL(fileURLWithPath: handoff.sessionFile)
      let original = try Data(contentsOf: file)
      let header = original.prefix(through: try #require(original.firstIndex(of: 0x0A)))
      let changes: [[String: Any]] = [
        ["taskID": UUID().uuidString], ["reviewID": UUID().uuidString],
        ["sessionID": UUID().uuidString], ["sha256": String(repeating: "0", count: 64)],
        ["reviewedText": "A later plan"], ["approved": true, "stale": true],
      ]
      for change in changes {
        var changed = entry
        var details = try #require(changed["details"] as? [String: Any])
        details.merge(change) { _, value in value }
        changed["details"] = details
        var data = Data(header)
        data.append(try JSONSerialization.data(withJSONObject: changed))
        data.append(0x0A)
        try data.write(to: file)
        #expect(throws: TaskReviewReceiptError.unconfirmed) { try TaskReviewReceipt.read(handoff: handoff) }
      }
    }
  }

  private func withReceipt(
    decision: TaskReviewDecision = .approved,
    _ body: (TaskReviewHandoff, [String: Any]) throws -> Void
  ) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("review-receipt-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("session.jsonl")
    let handoff = TaskReviewHandoff(taskID: UUID(), reviewID: UUID(), sessionID: UUID(),
      sessionFile: file.path, workingDirectory: directory.path, receiptEntryID: "receipt-1")
    let text = "# Reviewed snapshot\n"
    let hash = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    let entry: [String: Any] = [
      "type": "custom_message", "id": handoff.receiptEntryID,
      "customType": TaskReviewReceipt.messageType, "display": true, "content": "Review result",
      "details": [
        "taskID": handoff.taskID.uuidString, "reviewID": handoff.reviewID.uuidString,
        "sessionID": handoff.sessionID.uuidString, "path": directory.appendingPathComponent("plan.md").path,
        "sha256": hash, "reviewedText": text, "approved": decision == .approved,
        "feedback": "Keep the exact snapshot.", "stale": decision == .staleApproval,
      ],
    ]
    var contents = try JSONSerialization.data(withJSONObject: [
      "type": "session", "id": handoff.sessionID.uuidString, "cwd": directory.path,
    ])
    contents.append(0x0A)
    contents.append(Data("unrelated history need not decode\n".utf8))
    contents.append(try JSONSerialization.data(withJSONObject: entry))
    contents.append(0x0A)
    try contents.write(to: file)
    try body(handoff, entry)
  }
}
