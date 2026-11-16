import Foundation
import Testing

@testable import MosaicCore

struct ClaudeTaskSessionTests {
  private final class Fixture {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("claude-session-" + UUID().uuidString)
    let project: URL
    let sessionID = UUID()

    init() throws {
      project = root.appendingPathComponent("project")
      try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    }

    var configDirectory: URL { root.appendingPathComponent("config") }

    /// Claude's first records carry no cwd; the user record does.
    func transcript(id: UUID? = nil, cwd: String? = nil, named: UUID? = nil, withCwd: Bool = true) throws -> String {
      let id = id ?? sessionID
      let directory = configDirectory.appendingPathComponent("projects/-project")
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let file = directory.appendingPathComponent(id.uuidString.lowercased() + ".jsonl")
      let named = (named ?? id).uuidString.lowercased()
      var lines = ["{\"type\":\"queue-operation\",\"sessionId\":\"\(named)\"}"]
      if withCwd { lines.append("{\"type\":\"user\",\"sessionId\":\"\(named)\",\"cwd\":\"\(cwd ?? project.path)\"}") }
      try (lines.joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
      return file.path
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
  }

  @Test func referenceValidatesIdNameAndWorkingDirectory() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let file = try fixture.transcript()
    let reference = try ClaudeTaskSessionReference(
      sessionID: fixture.sessionID, sessionFile: file, workingDirectory: fixture.project.path)
    #expect(reference.sessionFile == file)
    #expect(throws: ClaudeTaskSessionError.sessionIDMismatch) {
      try ClaudeTaskSessionReference(sessionID: UUID(), sessionFile: file, workingDirectory: fixture.project.path)
    }
    #expect(throws: ClaudeTaskSessionError.workingDirectoryMismatch) {
      try ClaudeTaskSessionReference(sessionID: fixture.sessionID, sessionFile: file, workingDirectory: "/tmp")
    }
    let unborn = UUID()
    #expect(throws: ClaudeTaskSessionError.sessionFileUnavailable) {
      try ClaudeTaskSessionReference(
        sessionID: unborn,
        sessionFile: fixture.configDirectory.appendingPathComponent("projects/-project/\(unborn.uuidString.lowercased()).jsonl").path,
        workingDirectory: fixture.project.path)
    }
  }

  @Test func aRecordNamingAnotherSessionIsRefused() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let file = try fixture.transcript(named: UUID())
    #expect(throws: ClaudeTaskSessionError.sessionIDMismatch) {
      try ClaudeTaskSessionReference(sessionID: fixture.sessionID, sessionFile: file, workingDirectory: fixture.project.path)
    }
  }

  @Test func aTranscriptWithoutAnyCwdIsNotYetAReference() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let file = try fixture.transcript(withCwd: false)
    #expect(throws: ClaudeTaskSessionError.invalidHeader) {
      try ClaudeTaskSessionReference(sessionID: fixture.sessionID, sessionFile: file, workingDirectory: fixture.project.path)
    }
  }

  @Test func locateFindsTheExactTranscriptEvenWhenAConfigDirectoryIsListedTwice() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let other = fixture.root.appendingPathComponent("elsewhere")
    #expect(ClaudeTaskSessionReference.locate(
      sessionID: fixture.sessionID, workingDirectory: fixture.project.path,
      configDirectories: [fixture.configDirectory]) == nil)
    let file = try fixture.transcript()
    _ = try fixture.transcript(id: UUID())
    let found = ClaudeTaskSessionReference.locate(
      sessionID: fixture.sessionID, workingDirectory: fixture.project.path,
      configDirectories: [fixture.configDirectory, other, fixture.configDirectory])
    #expect(found?.sessionFile == file)
    #expect(ClaudeTaskSessionReference.locate(
      sessionID: fixture.sessionID, workingDirectory: "/tmp", configDirectories: [fixture.configDirectory]) == nil)
  }

  @Test func configDirectoriesPreferTheReportedThenEnvironmentThenHome() {
    let urls = ClaudeTaskSessionReference.configDirectories(
      extra: ["/a", "relative", "/a"], environment: ["CLAUDE_CONFIG_DIR": "/b"])
    #expect(urls.map(\.path) == ["/a", "/b", NSHomeDirectory() + "/.claude"])
  }

  @Test func onlyAValidatedClaudeSessionIsOfferedAsAnOwner() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let file = try fixture.transcript()
    let good = CanvasNode(
      kind: .agent, title: "Claude", frame: .zero,
      content: AgentTileConfiguration(
        tool: .claude, sessionID: fixture.sessionID, workingDirectory: fixture.project.path, sessionFile: file).contentValue)
    let bare = CanvasNode(
      kind: .agent, title: "Claude", frame: .zero,
      content: AgentTileConfiguration(tool: .claude, sessionID: UUID()).contentValue)
    #expect(TaskSessionBinding.availableOwners(in: [good, bare], tasks: []).map(\.id) == [good.id])
  }
}
