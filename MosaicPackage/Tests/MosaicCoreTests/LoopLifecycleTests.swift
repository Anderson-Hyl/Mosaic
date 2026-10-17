import Foundation
import MosaicCore
import Testing

struct LoopLifecycleTests {
  private func task() -> LoopTask {
    LoopTask(id: UUID(), roomID: UUID(), sourceTileID: UUID(), directory: "/tmp",
      revisions: [LoopRevision(goal: "The real goal", understanding: "", acceptance: "", stepTitle: "First step")],
      snapshot: LoopSnapshot.make(head: "abc", status: " M file", diff: "A"),
      groups: [], checks: [], docTileID: UUID(), codeTileID: UUID(), verificationTileID: UUID())
  }

  private func nodes(_ task: LoopTask) -> [CanvasNode] {
    [
      CanvasNode(id: .init(rawValue: task.sourceTileID), kind: .agent, title: "Agent", frame: .zero),
      CanvasNode(id: .init(rawValue: task.docTileID), kind: .loopDoc, title: "Doc", frame: .zero,
        content: LoopTileBinding(taskID: task.id, role: .doc).contentValue),
      CanvasNode(id: .init(rawValue: task.codeTileID), kind: .loopCode, title: "Code", frame: .zero),
      CanvasNode(id: .init(rawValue: task.verificationTileID), kind: .loopVerification, title: "Verification", frame: .zero)
    ]
  }

  @Test func newCaptureMustNotReusePreviousPass() {
    let checked = task().recordingCheck(command: "test-A", exitCode: 0, evidence: "A passed", verdict: "Passed", whileClosed: false)
    let next = LoopSnapshot.make(head: "abc", status: " M file", diff: "B")
    let changed = checked.recordingChange(groups: [], snapshot: next, whileClosed: false)
    #expect(changed.checks.isEmpty)
    #expect(changed.attempts.contains { $0.checks.contains { $0.command == "test-A" && $0.verdict == "Passed" } })
  }

  @Test func codeBranchConnectsBeforeVerificationExists() {
    let task = task()
    let visible = nodes(task).filter { $0.kind != .loopVerification }
    #expect(LoopTree.wires(tasks: [task], nodes: visible).count == 2)
  }

  @Test func survivingChildrenStayConnectedAfterSourceCloses() {
    let task = task()
    let visible = nodes(task).filter { $0.kind != .agent }
    #expect(LoopTree.wires(tasks: [task], nodes: visible).count == 2)
  }

  @Test func untrackedLine41MustChangeFingerprint() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("loop-git-repro-\(UUID())")
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    func git(_ args: [String]) throws {
      let process = Process()
      process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
      process.arguments = ["-C", root.path] + args
      process.standardOutput = FileHandle.nullDevice
      process.standardError = FileHandle.nullDevice
      try process.run()
      process.waitUntilExit()
      #expect(process.terminationStatus == 0)
    }
    try git(["init", "-q"])
    try git(["-c", "user.name=LoopReview", "-c", "user.email=review@example.invalid", "-c", "commit.gpgsign=false", "commit", "--allow-empty", "-qm", "baseline"])
    let file = root.appendingPathComponent("New.swift")
    let prefix = (1...40).map { "// line \($0)" }.joined(separator: "\n")
    try (prefix + "\nlet behavior = 1\n").write(to: file, atomically: true, encoding: .utf8)
    let first = try LoopGit.capture(directory: root.path).snapshot
    try (prefix + "\nlet behavior = 2\n").write(to: file, atomically: true, encoding: .utf8)
    let second = try LoopGit.capture(directory: root.path).snapshot
    #expect(first.fingerprint != second.fingerprint, "A real edit on line 41 of a new file did not change the tree fingerprint")
  }
}
