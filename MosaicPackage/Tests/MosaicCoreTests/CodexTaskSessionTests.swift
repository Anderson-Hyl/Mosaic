import Foundation
import Testing

@testable import MosaicCore

struct CodexTaskSessionTests {
  private struct Fixture {
    let root: URL
    let project: URL
    let sessionID = UUID()

    init() throws {
      root = FileManager.default.temporaryDirectory.appendingPathComponent("codex-core-" + UUID().uuidString)
      project = root.appendingPathComponent("project")
      try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    }

    func rollout(id: UUID? = nil, cwd: String? = nil, name: String? = nil, day: String = "2026/11/15") throws -> String {
      let id = id ?? sessionID
      let directory = root.appendingPathComponent("sessions/" + day)
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let file = directory.appendingPathComponent(
        name ?? "rollout-2026-11-15T20-25-07-" + sessionID.uuidString.lowercased() + ".jsonl")
      let header: [String: Any] = [
        "type": "session_meta",
        "payload": ["id": id.uuidString.lowercased(), "cwd": cwd ?? project.path, "base_instructions": ["text": String(repeating: "x", count: 30_000)]],
      ]
      var data = try JSONSerialization.data(withJSONObject: header)
      data.append(0x0A)
      try data.write(to: file)
      return file.path
    }

    var sessionsRoot: URL { root.appendingPathComponent("sessions") }
    func remove() { try? FileManager.default.removeItem(at: root) }
  }

  @Test func onlyPiCodexGrokAndClaudeHaveATaskCapability() {
    #expect(AgentTool.pi.taskCapability == .init(idSource: .chosenAtLaunch, reviewTransport: .piExtension))
    #expect(AgentTool.codex.taskCapability == .init(idSource: .adoptedFromFirstToolCall, reviewTransport: .blockingMCP))
    #expect(AgentTool.claude.taskCapability == .init(idSource: .chosenAtLaunch, reviewTransport: .blockingMCP))
    #expect(AgentTool.grok.taskCapability == .init(idSource: .chosenAtLaunch, reviewTransport: .blockingMCP))
    #expect(AgentTool.prime.taskCapability == nil)
  }

  @Test func referenceValidatesIdNameAndWorkingDirectory() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let file = try fixture.rollout()
    let reference = try CodexTaskSessionReference(
      sessionID: fixture.sessionID, sessionFile: file, workingDirectory: fixture.project.path)
    #expect(reference.sessionFile == file)
    #expect(throws: CodexTaskSessionError.sessionIDMismatch) {
      try CodexTaskSessionReference(sessionID: UUID(), sessionFile: file, workingDirectory: fixture.project.path)
    }
    #expect(throws: CodexTaskSessionError.workingDirectoryMismatch) {
      try CodexTaskSessionReference(sessionID: fixture.sessionID, sessionFile: file, workingDirectory: fixture.root.path)
    }
    #expect(throws: (any Error).self) {
      try CodexTaskSessionReference(sessionID: fixture.sessionID, sessionFile: "relative.jsonl", workingDirectory: fixture.project.path)
    }
    // The header id must agree with the file name.
    let forged = try fixture.rollout(id: UUID(), day: "2026/11/16")
    #expect(throws: CodexTaskSessionError.sessionIDMismatch) {
      try CodexTaskSessionReference(sessionID: fixture.sessionID, sessionFile: forged, workingDirectory: fixture.project.path)
    }
  }

  @Test func locateFindsOnlyTheExactIdAndRefusesAmbiguity() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    #expect(CodexTaskSessionReference.locate(
      sessionID: fixture.sessionID, workingDirectory: fixture.project.path, sessionsRoot: fixture.sessionsRoot) == nil)
    // A newer rollout for another id in the same folder is never adopted.
    _ = try fixture.rollout(id: UUID(), name: "rollout-2026-11-15T21-00-00-" + UUID().uuidString.lowercased() + ".jsonl")
    #expect(CodexTaskSessionReference.locate(
      sessionID: fixture.sessionID, workingDirectory: fixture.project.path, sessionsRoot: fixture.sessionsRoot) == nil)
    let file = try fixture.rollout()
    #expect(CodexTaskSessionReference.locate(
      sessionID: fixture.sessionID, workingDirectory: fixture.project.path, sessionsRoot: fixture.sessionsRoot)?.sessionFile == file)
    _ = try fixture.rollout(day: "2026/11/14")
    #expect(CodexTaskSessionReference.locate(
      sessionID: fixture.sessionID, workingDirectory: fixture.project.path, sessionsRoot: fixture.sessionsRoot) == nil)
  }

  @Test func codexIsOfferedAsOwnerOnlyWithAValidatedRollout() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let file = try fixture.rollout()
    func node(_ configuration: AgentTileConfiguration) -> CanvasNode {
      CanvasNode(kind: .agent, title: "Codex", frame: .zero, content: configuration.contentValue)
    }
    let adopted = node(.init(tool: .codex, sessionID: fixture.sessionID, workingDirectory: fixture.project.path))
    let bound = node(.init(tool: .codex, sessionID: fixture.sessionID, workingDirectory: fixture.project.path, sessionFile: file))
    let wrongID = node(.init(tool: .codex, sessionID: UUID(), workingDirectory: fixture.project.path, sessionFile: file))
    let unbound = node(.init(tool: .codex, workingDirectory: fixture.project.path, requiresExplicitResume: true))
    let offered = TaskSessionBinding.availableOwners(in: [adopted, bound, wrongID, unbound], tasks: [])
    #expect(offered.map(\.id) == [bound.id])
  }

  @Test func aTaskCodexOwnerNeverFallsBackToTheBareCodexLaunchOrAdoption() {
    let configuration = AgentTileConfiguration(tool: .codex, workingDirectory: NSHomeDirectory(), requiresExplicitResume: true)
    let owner = CanvasNode(kind: .agent, title: "Codex", frame: .zero, content: configuration.contentValue)
    #expect(AgentLaunch.plan(node: owner, workingDirectory: NSHomeDirectory()) == nil)
  }
}
