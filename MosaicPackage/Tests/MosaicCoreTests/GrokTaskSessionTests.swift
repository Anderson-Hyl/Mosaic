import Foundation
import Testing

@testable import MosaicCore

struct GrokTaskSessionTests {
  private final class Fixture {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("grok-session-" + UUID().uuidString)
    let project: URL
    let sessionID = UUID()

    init() throws {
      project = root.appendingPathComponent("project")
      try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    }

    var sessionsRoot: URL { root.appendingPathComponent("sessions") }

    func summary(id: UUID? = nil, folder: UUID? = nil, cwd: String? = nil) throws -> String {
      let id = id ?? sessionID
      let directory = sessionsRoot.appendingPathComponent("%2Fproject")
        .appendingPathComponent((folder ?? id).uuidString.lowercased())
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let file = directory.appendingPathComponent("summary.json")
      let body: [String: Any] = ["info": ["id": id.uuidString.lowercased(), "cwd": cwd ?? project.path], "num_messages": 1]
      try JSONSerialization.data(withJSONObject: body).write(to: file)
      return file.path
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
  }

  @Test func referenceValidatesIdFolderAndWorkingDirectory() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let file = try fixture.summary()
    let reference = try GrokTaskSessionReference(
      sessionID: fixture.sessionID, sessionFile: file, workingDirectory: fixture.project.path)
    #expect(reference.sessionFile == file)
    #expect(throws: GrokTaskSessionError.sessionIDMismatch) {
      try GrokTaskSessionReference(sessionID: UUID(), sessionFile: file, workingDirectory: fixture.project.path)
    }
    #expect(throws: GrokTaskSessionError.workingDirectoryMismatch) {
      try GrokTaskSessionReference(sessionID: fixture.sessionID, sessionFile: file, workingDirectory: "/tmp")
    }
    let unborn = UUID()
    #expect(throws: GrokTaskSessionError.sessionFileUnavailable) {
      try GrokTaskSessionReference(
        sessionID: unborn,
        sessionFile: fixture.sessionsRoot.appendingPathComponent("%2Fproject/" + unborn.uuidString.lowercased() + "/summary.json").path,
        workingDirectory: fixture.project.path)
    }
  }

  @Test func recordedIdMustMatchTheFolderItLivesIn() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let other = UUID()
    let file = try fixture.summary(id: other, folder: fixture.sessionID)
    #expect(throws: GrokTaskSessionError.sessionIDMismatch) {
      try GrokTaskSessionReference(sessionID: fixture.sessionID, sessionFile: file, workingDirectory: fixture.project.path)
    }
  }

  @Test func locateFindsOnlyTheExactSession() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    #expect(GrokTaskSessionReference.locate(
      sessionID: fixture.sessionID, workingDirectory: fixture.project.path, sessionsRoot: fixture.sessionsRoot) == nil)
    let file = try fixture.summary()
    _ = try fixture.summary(id: UUID())
    let found = GrokTaskSessionReference.locate(
      sessionID: fixture.sessionID, workingDirectory: fixture.project.path, sessionsRoot: fixture.sessionsRoot)
    #expect(found?.sessionFile == file)
    #expect(GrokTaskSessionReference.locate(
      sessionID: fixture.sessionID, workingDirectory: "/tmp", sessionsRoot: fixture.sessionsRoot) == nil)
  }

  @Test func trustedFoldersMatchTheFolderOrAnAncestor() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let file = fixture.root.appendingPathComponent("trusted.toml")
    let nested = fixture.project.appendingPathComponent("a/b")
    try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
    try """
      [folders."/nowhere"]
      trusted = true

      [folders."\(fixture.project.path)"]
      trusted = true
      decided_at = 1

      [folders."/denied"]
      trusted = false
      """.write(to: file, atomically: true, encoding: .utf8)
    #expect(GrokTrustedFolders.isTrusted(fixture.project.path, file: file))
    #expect(GrokTrustedFolders.isTrusted(nested.path, file: file))
    #expect(!GrokTrustedFolders.isTrusted(fixture.root.path, file: file))
    #expect(!GrokTrustedFolders.isTrusted("/denied", file: file))
    #expect(!GrokTrustedFolders.isTrusted(fixture.project.path, file: fixture.root.appendingPathComponent("none.toml")))
  }

  @Test func onlyAValidatedGrokSessionIsOfferedAsAnOwner() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let file = try fixture.summary()
    let good = CanvasNode(
      kind: .agent, title: "Grok", frame: .zero,
      content: AgentTileConfiguration(
        tool: .grok, sessionID: fixture.sessionID, workingDirectory: fixture.project.path, sessionFile: file).contentValue)
    let bare = CanvasNode(
      kind: .agent, title: "Grok", frame: .zero,
      content: AgentTileConfiguration(tool: .grok, sessionID: UUID()).contentValue)
    #expect(TaskSessionBinding.availableOwners(in: [good, bare], tasks: []).map(\.id) == [good.id])
  }
}
