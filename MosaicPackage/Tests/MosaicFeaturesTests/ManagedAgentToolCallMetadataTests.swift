import Foundation
import MosaicMCP
import Testing
@testable import MosaicFeatures

struct ManagedAgentToolCallMetadataTests {
  private func notification(_ id: String, server: String = "mosaic-task-loop-debug", tool: String = "mosaic_loop_plan") -> JSONValue {
    ["sessionUpdate": "tool_call", "toolCallId": .string(id), "kind": "other", "status": "pending",
      "rawInput": ["server": .string(server), "tool": .string(tool), "arguments": ["task_id": "task", "run_id": "run"]]]
  }

  @Test func sparseCodexApprovalRecoversIdentityAndMergesPartialUpdates() {
    let generation = UUID(), request = "request-1"
    var cache = ManagedAgentToolCallMetadata()
    cache.begin(generation: generation, requestID: request)
    cache.record(notification("call-1"), generation: generation, requestID: request)
    cache.record(["sessionUpdate": "tool_call_update", "toolCallId": "call-1", "status": "in_progress",
      "rawInput": ["arguments": ["understanding": "Visible guidance"]]], generation: generation, requestID: request)
    let sparse: JSONValue = ["toolCallId": "call-1", "kind": "other", "status": "pending"]
    let resolved = cache.resolving(sparse, generation: generation, requestID: request)
    #expect(resolved["rawInput"]?["server"]?.stringValue == "mosaic-task-loop-debug")
    #expect(resolved["rawInput"]?["tool"]?.stringValue == "mosaic_loop_plan")
    #expect(resolved["rawInput"]?["arguments"]?["task_id"]?.stringValue == "task")
    #expect(resolved["rawInput"]?["arguments"]?["understanding"]?.stringValue == "Visible guidance")
    // Direct permission metadata is newer than the cached notification.
    let foreign = cache.resolving(["toolCallId": "call-1", "rawInput": ["server": "another-server"]], generation: generation, requestID: request)
    #expect(foreign["rawInput"]?["server"]?.stringValue == "another-server")
    let clearedInput = cache.resolving(["toolCallId": "call-1", "rawInput": .null], generation: generation, requestID: request)
    #expect(clearedInput["rawInput"] == .null)
  }

  @Test func oldTurnGenerationAndUnmatchedUpdatesCannotSupplyAuthority() {
    let generation = UUID()
    var cache = ManagedAgentToolCallMetadata()
    cache.begin(generation: generation, requestID: "first")
    cache.record(notification("call-1"), generation: generation, requestID: "first")
    let sparse: JSONValue = ["toolCallId": "call-1", "kind": "other"]
    #expect(cache.resolving(sparse, generation: UUID(), requestID: "first") == sparse)
    #expect(cache.resolving(sparse, generation: generation, requestID: "second") == sparse)
    cache.begin(generation: generation, requestID: "second")
    cache.record(["sessionUpdate": "tool_call_update", "toolCallId": "call-1", "rawInput": ["server": "mosaic-task-loop-debug", "tool": "mosaic_loop_plan"]], generation: generation, requestID: "second")
    #expect(cache.resolving(sparse, generation: generation, requestID: "second") == sparse)
    cache.record(notification("call-1"), generation: generation, requestID: "first")
    #expect(cache.count == 0)
    cache.record(notification("call-2"), generation: generation, requestID: "second")
    cache.clear()
    #expect(cache.count == 0)
    #expect(cache.resolving(["toolCallId": "call-2"], generation: generation, requestID: "second")["rawInput"] == nil)
  }

  @Test func cacheIsBoundedAndOversizedOrReplacedMetadataDoesNotRetainAuthority() {
    let generation = UUID(), request = "request"
    var cache = ManagedAgentToolCallMetadata()
    cache.begin(generation: generation, requestID: request)
    for index in 0...ManagedAgentToolCallMetadata.maximumEntries {
      cache.record(notification("call-\(index)"), generation: generation, requestID: request)
    }
    #expect(cache.count == ManagedAgentToolCallMetadata.maximumEntries)
    #expect(cache.resolving(["toolCallId": "call-0"], generation: generation, requestID: request)["rawInput"] == nil)
    let current = "call-\(ManagedAgentToolCallMetadata.maximumEntries)"
    cache.record(["sessionUpdate": "tool_call_update", "toolCallId": .string(current),
      "rawInput": ["arguments": .string(String(repeating: "x", count: ManagedAgentToolCallMetadata.maximumEntryBytes))]], generation: generation, requestID: request)
    #expect(cache.resolving(["toolCallId": .string(current)], generation: generation, requestID: request)["rawInput"] == nil)
    cache.record(notification(current), generation: generation, requestID: request)
    // A new base notification cannot silently borrow the previous name.
    cache.record(["sessionUpdate": "tool_call", "toolCallId": .string(current), "kind": "other"], generation: generation, requestID: request)
    #expect(cache.resolving(["toolCallId": .string(current)], generation: generation, requestID: request)["rawInput"] == nil)
  }
}
