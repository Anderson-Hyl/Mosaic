import Foundation
import Testing

@testable import MosaicCore

struct KiroTaskSessionTests {
  private final class Fixture {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("kiro-session-" + UUID().uuidString)
    let project: URL
    var sessions: URL { root.appendingPathComponent("sessions") }

    init() throws {
      project = root.appendingPathComponent("project")
      try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    }

    /// Writes `<sessions>/<hash of cwd>/<native id>/{session.json,.lock}`.
    @discardableResult
    func session(
      id: UUID = UUID(), idInFile: String? = nil, cwd: String? = nil, workspace: String? = nil, pid: Int32? = nil
    ) throws -> (id: UUID, file: String) {
      let cwd = cwd ?? project.path
      let directory = sessions
        .appendingPathComponent(KiroTaskSessionReference.directoryName(workingDirectory: cwd))
        .appendingPathComponent(KiroTaskSessionReference.nativeID(id))
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let file = directory.appendingPathComponent("session.json")
      let json = "{\"id\":\"\(idInFile ?? KiroTaskSessionReference.nativeID(id))\",\"workspacePaths\":[\"\(workspace ?? cwd)\"]}"
      try json.write(to: file, atomically: true, encoding: .utf8)
      if let pid { try "{\"pid\":\(pid),\"started_at\":\"x\"}".write(to: directory.appendingPathComponent(".lock"), atomically: true, encoding: .utf8) }
      return (id, file.path)
    }

    func remove() { try? FileManager.default.removeItem(at: root) }
  }

  @Test func directoryNameIsTheFirstSixteenHexOfTheCwdHash() {
    // Observed on a real ~/.kiro/sessions: /Users/anderson/Work/feature/STTiOS -> 02715cf01219a9f3.
    #expect(KiroTaskSessionReference.directoryName(workingDirectory: "/Users/anderson/Work/feature/STTiOS") == "02715cf01219a9f3")
  }

  @Test func nativeIDRoundTrips() {
    let id = UUID()
    #expect(KiroTaskSessionReference.sessionID(native: KiroTaskSessionReference.nativeID(id)) == id)
    #expect(KiroTaskSessionReference.sessionID(native: id.uuidString) == nil)
  }

  @Test func referenceValidatesIdFolderAndWorkspace() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let made = try fixture.session()
    let reference = try KiroTaskSessionReference(sessionID: made.id, sessionFile: made.file, workingDirectory: fixture.project.path)
    #expect(reference.sessionFile == made.file)
    #expect(throws: KiroTaskSessionError.sessionIDMismatch) {
      try KiroTaskSessionReference(sessionID: UUID(), sessionFile: made.file, workingDirectory: fixture.project.path)
    }
    #expect(throws: KiroTaskSessionError.workingDirectoryMismatch) {
      try KiroTaskSessionReference(sessionID: made.id, sessionFile: made.file, workingDirectory: "/tmp")
    }
    let lying = try fixture.session(idInFile: "sess_" + UUID().uuidString.lowercased())
    #expect(throws: KiroTaskSessionError.sessionIDMismatch) {
      try KiroTaskSessionReference(sessionID: lying.id, sessionFile: lying.file, workingDirectory: fixture.project.path)
    }
    let elsewhere = try fixture.session(workspace: "/somewhere/else")
    #expect(throws: KiroTaskSessionError.workingDirectoryMismatch) {
      try KiroTaskSessionReference(sessionID: elsewhere.id, sessionFile: elsewhere.file, workingDirectory: fixture.project.path)
    }
  }

  @Test func locateBindsExactlyOneSessionWhoseLockIsAnAncestor() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    let mine = try fixture.session(pid: 100)
    try fixture.session(pid: 999)  // another kiro-cli, not an ancestor
    try fixture.session()  // no lock
    let found = KiroTaskSessionReference.locate(
      pids: [100, 50], workingDirectory: fixture.project.path, sessionsRoot: fixture.sessions)
    #expect(found?.sessionID == mine.id)
    #expect(KiroTaskSessionReference.locate(
      pids: [50], workingDirectory: fixture.project.path, sessionsRoot: fixture.sessions) == nil)
  }

  @Test func locateRefusesTwoSessionsLockedByTheSameProcess() throws {
    let fixture = try Fixture()
    defer { fixture.remove() }
    try fixture.session(pid: 100)
    try fixture.session(pid: 100)
    #expect(KiroTaskSessionReference.locate(
      pids: [100], workingDirectory: fixture.project.path, sessionsRoot: fixture.sessions) == nil)
  }
}
