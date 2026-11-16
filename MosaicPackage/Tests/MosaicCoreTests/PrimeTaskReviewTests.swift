import CryptoKit
import Foundation
import Testing

@testable import MosaicCore

@Suite
struct PrimeTaskReviewTests {
  private struct Fixture {
    let root: URL
    let sessionID = UUID()
    var directory: String { root.appendingPathComponent("project").path }
    var sessionFile: String { root.appendingPathComponent("sessions/\(sessionID.uuidString.lowercased()).jsonl").path }
    var plan: String { root.appendingPathComponent("project/plan.md").path }

    init() throws {
      root = FileManager.default.temporaryDirectory.appendingPathComponent("prime-task-" + UUID().uuidString)
      try FileManager.default.createDirectory(
        at: root.appendingPathComponent("project"), withIntermediateDirectories: true)
      try FileManager.default.createDirectory(
        at: root.appendingPathComponent("sessions"), withIntermediateDirectories: true)
      try Data("# Plan\n".utf8).write(to: URL(fileURLWithPath: plan))
      let header = #"{"type":"session","version":3,"id":"\#(sessionID.uuidString.lowercased())","cwd":"\#(directory)"}"#
      try Data((header + "\n").utf8).write(to: URL(fileURLWithPath: sessionFile))
    }

    func launcher() throws -> String {
      let path = root.appendingPathComponent("plannotator-prime").path
      try Data("#!/bin/sh\n".utf8).write(to: URL(fileURLWithPath: path))
      try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
      return path
    }
  }

  private func hash(_ text: String) -> String {
    "sha256:" + SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
  }

  private func record(decision: String, path: String? = nil, text: String? = nil,
    hash: String? = nil, feedback: String? = nil) -> Data {
    var object: [String: Any] = ["decision": decision]
    if let path, let text { object["approvedSnapshot"] = ["path": path, "hash": hash ?? self.hash(text), "text": text] }
    if let feedback { object["feedback"] = feedback }
    return try! JSONSerialization.data(withJSONObject: object)
  }

  @Test
  func sessionReferenceRequiresTheExactDurableFileIdentity() throws {
    let fixture = try Fixture()
    let reference = try PrimeTaskSessionReference(
      sessionID: fixture.sessionID, sessionFile: fixture.sessionFile, workingDirectory: fixture.directory)
    #expect(reference.sessionID == fixture.sessionID)
    #expect(throws: PrimeTaskError.session(.sessionIDMismatch)) {
      let other = UUID()
      let copy = fixture.root.appendingPathComponent("sessions/\(other.uuidString.lowercased()).jsonl").path
      try FileManager.default.copyItem(atPath: fixture.sessionFile, toPath: copy)
      _ = try PrimeTaskSessionReference(sessionID: other, sessionFile: copy, workingDirectory: fixture.directory)
    }
    #expect(throws: PrimeTaskError.sessionFileNameMismatch) {
      let renamed = fixture.root.appendingPathComponent("sessions/latest.jsonl").path
      try FileManager.default.copyItem(atPath: fixture.sessionFile, toPath: renamed)
      _ = try PrimeTaskSessionReference(sessionID: fixture.sessionID, sessionFile: renamed, workingDirectory: fixture.directory)
    }
    #expect(throws: PrimeTaskError.session(.workingDirectoryMismatch)) {
      _ = try PrimeTaskSessionReference(
        sessionID: fixture.sessionID, sessionFile: fixture.sessionFile, workingDirectory: fixture.root.path)
    }
  }

  @Test
  func invocationIsTheFixedSessionBoundAnnotateCommand() throws {
    let fixture = try Fixture()
    let session = try PrimeTaskSessionReference(
      sessionID: fixture.sessionID, sessionFile: fixture.sessionFile, workingDirectory: fixture.directory)
    let result = fixture.root.appendingPathComponent("result-1.json").path
    let invocation = try PrimeReviewInvocation(
      executable: try fixture.launcher(), session: session, planPath: fixture.plan, resultFile: result)
    #expect(invocation.arguments == [
      "--session", fixture.sessionID.uuidString.lowercased(), "annotate", fixture.plan,
      "--result-file", result,
    ])
    #expect(invocation.workingDirectory == fixture.directory)
    #expect(throws: PrimeTaskError.invalidPlan) {
      try PrimeReviewInvocation(executable: try fixture.launcher(), session: session,
        planPath: "plan.md", resultFile: result)
    }
    #expect(throws: PrimeTaskError.invalidPlan) {
      try PrimeReviewInvocation(executable: try fixture.launcher(), session: session,
        planPath: fixture.directory, resultFile: result)
    }
    #expect(throws: PrimeTaskError.launcherUnavailable) {
      try PrimeReviewInvocation(executable: "/nonexistent/plannotator-prime", session: session,
        planPath: fixture.plan, resultFile: result)
    }
    try Data("{}".utf8).write(to: URL(fileURLWithPath: result))
    #expect(throws: PrimeTaskError.invalidResultFile) {
      try PrimeReviewInvocation(executable: try fixture.launcher(), session: session,
        planPath: fixture.plan, resultFile: result)
    }
    let dangling = fixture.root.appendingPathComponent("dangling.json").path
    try FileManager.default.createSymbolicLink(atPath: dangling, withDestinationPath: "/nonexistent/x")
    #expect(throws: PrimeTaskError.invalidResultFile) {
      try PrimeReviewInvocation(executable: try fixture.launcher(), session: session,
        planPath: fixture.plan, resultFile: dangling)
    }
  }

  @Test
  func environmentDropsPrivatePrimeRuntimeVariables() {
    let cleaned = PrimeReviewInvocation.sanitizedEnvironment([
      "PRIME_AGENT_INTERNAL_TOKEN": "x", "PRIME_AGENT_KERNEL_OWNER_PID": "1",
      "PRIME_AGENT_SESSION_DIR": "/x", "PRIME_AGENT_CODING_AGENT_DIR": "/keep",
      "PRIME_AGENT_DAEMON_SOCKET": "/keep.sock", "PATH": "/bin",
    ])
    #expect(cleaned == [
      "PRIME_AGENT_CODING_AGENT_DIR": "/keep", "PRIME_AGENT_DAEMON_SOCKET": "/keep.sock", "PATH": "/bin",
    ])
  }

  @Test
  func approvalRequiresAnExactHashedSnapshotOfTheReviewedFile() throws {
    let path = "/tmp/project/plan.md"
    let text = "# Plan\n\nDo the thing.\n"
    let outcome = try PrimeReviewResult.parse(
      record(decision: "approved", path: path, text: text, feedback: "ship it"), expectedPlanPath: path)
    guard case let .approved(snapshot, feedback) = outcome else { Issue.record("not approved"); return }
    #expect(snapshot.text == text)
    #expect(feedback == "ship it")
    #expect(PrimeReviewResult.isCurrent(snapshot, planFileContents: Data(text.utf8)))
    #expect(!PrimeReviewResult.isCurrent(snapshot, planFileContents: Data((text + "more").utf8)))

    #expect(throws: PrimeTaskError.approvalWithoutSnapshot) {
      try PrimeReviewResult.parse(record(decision: "approved"), expectedPlanPath: path)
    }
    #expect(throws: PrimeTaskError.snapshotPathMismatch) {
      try PrimeReviewResult.parse(
        record(decision: "approved", path: "/tmp/other/plan.md", text: text), expectedPlanPath: path)
    }
    #expect(throws: PrimeTaskError.snapshotHashMismatch) {
      try PrimeReviewResult.parse(
        record(decision: "approved", path: path, text: text, hash: "sha256:" + String(repeating: "0", count: 64)),
        expectedPlanPath: path)
    }
  }

  @Test
  func feedbackDismissalAndGarbageAreNeverApproval() throws {
    let path = "/tmp/project/plan.md"
    #expect(try PrimeReviewResult.parse(
      record(decision: "annotated", feedback: "change step 2"), expectedPlanPath: path)
      == .annotated(feedback: "change step 2"))
    #expect(try PrimeReviewResult.parse(record(decision: "dismissed"), expectedPlanPath: path) == .dismissed)
    #expect(throws: PrimeTaskError.malformedResult) {
      try PrimeReviewResult.parse(record(decision: "annotated"), expectedPlanPath: path)
    }
    #expect(throws: PrimeTaskError.malformedResult) {
      try PrimeReviewResult.parse(record(decision: "maybe"), expectedPlanPath: path)
    }
    #expect(throws: PrimeTaskError.malformedResult) {
      try PrimeReviewResult.parse(Data("{\"decision\":\"appr".utf8), expectedPlanPath: path)
    }
    #expect(throws: PrimeTaskError.malformedResult) {
      try PrimeReviewResult.parse(Data(), expectedPlanPath: path)
    }
  }
}
