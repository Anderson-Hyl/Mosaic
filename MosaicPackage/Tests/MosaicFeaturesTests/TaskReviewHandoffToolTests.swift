import ComposableArchitecture
import Foundation
import MosaicCore
import MosaicMCP
import Testing

@testable import MosaicFeatures

@MainActor
struct TaskReviewHandoffToolTests {
  @Test func deliveryToolPassesExactIdentityAndRequiresBothGrants() async throws {
    let store = Store(initialState: AppFeature.State()) { AppFeature() }
    let server = MosaicAgentServer(store: store)
    let tool = try #require(server.makeTools().first { $0.name == TaskReviewReceipt.handoffToolName })
    let expected = TaskReviewHandoff(taskID: UUID(), reviewID: UUID(), sessionID: UUID(),
      sessionFile: "/tmp/exact.jsonl", workingDirectory: "/tmp/project", receiptEntryID: "entry-7")
    var received: TaskReviewHandoff?
    server.completeTaskReview = { handoff, sessionCapability, reviewCapability in
      #expect(sessionCapability == "session-grant")
      #expect(reviewCapability == "review-grant")
      received = handoff
    }
    var arguments: [String: JSONValue] = [
      "task_id": .string(expected.taskID.uuidString), "review_id": .string(expected.reviewID.uuidString),
      "session_capability": .string("session-grant"), "review_capability": .string("review-grant"),
      "session_id": .string(expected.sessionID.uuidString), "session_file": .string(expected.sessionFile),
      "working_directory": .string(expected.workingDirectory), "receipt_entry_id": .string(expected.receiptEntryID),
    ]
    let response = try await tool.handler(.object(arguments))
    #expect(response == .object(["confirmed": .bool(true)]))
    #expect(received == expected)
    received = nil
    arguments.removeValue(forKey: "review_capability")
    await #expect(throws: (any Error).self) { _ = try await tool.handler(.object(arguments)) }
    #expect(received == nil)
  }

  @Test func codexUnavailableToolPassesIdentityAndRequiresBothGrants() async throws {
    let store = Store(initialState: AppFeature.State()) { AppFeature() }
    let server = MosaicAgentServer(store: store)
    let tool = try #require(server.makeTools().first { $0.name == "mosaic_provider_review_unavailable" })
    let taskID = UUID()
    let reviewID = UUID()
    var received: (UUID, UUID, String, String)?
    server.abandonCodexReview = { task, review, session, reviewGrant in received = (task, review, session, reviewGrant) }
    var arguments: [String: JSONValue] = [
      "task_id": .string(taskID.uuidString), "review_id": .string(reviewID.uuidString),
      "session_capability": .string("session-grant"), "review_capability": .string("review-grant"),
    ]
    #expect(try await tool.handler(.object(arguments)) == .object(["confirmed": .bool(true)]))
    #expect(received?.0 == taskID && received?.1 == reviewID)
    #expect(received?.2 == "session-grant" && received?.3 == "review-grant")
    received = nil
    arguments.removeValue(forKey: "review_capability")
    await #expect(throws: (any Error).self) { _ = try await tool.handler(.object(arguments)) }
    #expect(received == nil)
  }
}
