import Foundation
import Testing

@testable import MosaicCore

@Suite struct LiveSessionEvidenceTests {
  private let a = UUID(uuidString: "11111111-2222-4333-8444-555555555555")!
  private let b = UUID(uuidString: "aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee")!

  private func process(_ name: String, _ args: [String]) -> AgentHostDiscovery.ProcessSnapshot {
    .init(pid: 42, executableName: name, arguments: [name] + args)
  }

  @Test func claudeSessionIDArgument() {
    #expect(LiveSessionEvidence.sessionID(
      tool: .claude, processes: [process("claude", ["--session-id", a.uuidString])], openFiles: []) == a)
  }

  @Test func bareClaudeHasNoEvidence() {
    #expect(LiveSessionEvidence.sessionID(tool: .claude, processes: [process("claude", [])], openFiles: []) == nil)
  }

  @Test func codexOpenRollout() {
    let file = "/Users/me/.codex/sessions/2026/11/18/rollout-2026-11-18T17-23-22-\(a.uuidString.lowercased()).jsonl"
    #expect(LiveSessionEvidence.sessionID(tool: .codex, processes: [process("codex", [])], openFiles: [file]) == a)
  }

  @Test func grokShortFlagsAndActiveRow() {
    #expect(LiveSessionEvidence.sessionID(
      tool: .grok, processes: [process("grok", ["-r", a.uuidString.lowercased(), "prompt"])], openFiles: []) == a)
    #expect(LiveSessionEvidence.sessionID(
      tool: .grok, processes: [process("grok", [])], openFiles: [], grokSessionIDs: [b]) == b)
  }

  @Test func twoDifferentIDsAreUnknown() {
    let file = "/Users/me/.claude/projects/x/\(b.uuidString.lowercased()).jsonl"
    #expect(LiveSessionEvidence.sessionID(
      tool: .claude, processes: [process("claude", ["--resume", a.uuidString])], openFiles: [file]) == nil)
  }

  @Test func anotherToolsArgumentsDoNotCount() {
    #expect(LiveSessionEvidence.sessionID(
      tool: .claude, processes: [process("codex", ["resume", a.uuidString])], openFiles: []) == nil)
  }

  @Test func unrelatedFilesDoNotCount() {
    #expect(LiveSessionEvidence.sessionID(
      tool: .claude, processes: [process("claude", [])],
      openFiles: ["/tmp/\(a.uuidString).jsonl", "/Users/me/notes.jsonl"]) == nil)
  }
}
