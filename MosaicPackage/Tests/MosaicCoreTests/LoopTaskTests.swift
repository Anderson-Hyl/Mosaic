import Foundation
import MosaicCore
import Testing

struct LoopTaskTests {
  @Test func historicalVerdictStaysWhenTheTreeMoves() {
    let recorded = LoopSnapshot.make(head: "abc1234", status: "", diff: "same")
    let moved = LoopSnapshot.make(head: "abc1234", status: " M File.swift", diff: "changed")
    let currency = LoopCurrency.judge(recorded: recorded, live: moved, verdict: "已采集")
    #expect(currency.matches == false)
    #expect(currency.historical == "已采集 · \(recorded.label)")
    #expect(currency.currentLine.contains("不是当前代码的结果"))
    #expect(!currency.historical.contains("已不同"))
  }

  @Test func matchingTreeKeepsTheRecordedLine() {
    let recorded = LoopSnapshot.make(head: "abc1234", status: "", diff: "")
    let currency = LoopCurrency.judge(recorded: recorded, live: recorded, verdict: "已采集")
    #expect(currency.matches)
    #expect(currency.currentLine.contains("一致"))
    #expect(currency.historical.hasPrefix("已采集"))
  }

  @Test func revisionSwitchDoesNotTouchTheSnapshot() {
    let snapshot = LoopSnapshot.make(head: "abc", status: "", diff: "")
    let task = LoopTask(
      id: UUID(),
      roomID: UUID(),
      sourceTileID: UUID(),
      directory: "/tmp/demo",
      revisions: LoopCopy.revisions(directory: "/tmp/demo", fromLastCommit: true),
      snapshot: snapshot,
      groups: [],
      checks: LoopCopy.checks(snapshot: snapshot, fromLastCommit: true),
      docTileID: UUID(),
      codeTileID: UUID(),
      verificationTileID: UUID()
    )
    let next = task.selectingRevision(1)
    #expect(next.snapshot == task.snapshot)
    #expect(next.selectedRevision == 1)
    #expect(next.revision?.goal != task.revision?.goal)
  }

  @Test func groupingFoldsNoiseAndKeepsARealFile() {
    let diff = """
      diff --git a/MosaicPackage/Sources/MosaicCore/CanvasModels.swift b/MosaicPackage/Sources/MosaicCore/CanvasModels.swift
      --- a/MosaicPackage/Sources/MosaicCore/CanvasModels.swift
      +++ b/MosaicPackage/Sources/MosaicCore/CanvasModels.swift
      +case loopDoc
      diff --git a/Design/shot.png b/Design/shot.png
      --- a/Design/shot.png
      +++ b/Design/shot.png
      +binary
      """
    let groups = LoopDiffGrouping.groups(from: diff)
    #expect(groups.map(\.title) == ["MosaicCore", "生成文件和媒体"])
    #expect(groups[0].files.map(\.path) == ["MosaicPackage/Sources/MosaicCore/CanvasModels.swift"])
    #expect(groups[0].intent.contains("CanvasModels.swift"))
    #expect(groups[1].files[0].noise)
  }

  @Test func foldingHidesTheStepTilesAndLeavesTheDoc() {
    let taskID = UUID()
    let docID = UUID()
    let codeID = UUID()
    let verificationID = UUID()
    let task = LoopTask(
      id: taskID,
      roomID: UUID(),
      sourceTileID: UUID(),
      directory: "/tmp",
      revisions: LoopCopy.revisions(directory: "/tmp", fromLastCommit: false),
      snapshot: LoopSnapshot.make(head: "a", status: "", diff: ""),
      groups: [],
      checks: [],
      docTileID: docID,
      codeTileID: codeID,
      verificationTileID: verificationID
    )
    let open = CanvasNode(
      id: CanvasNodeID(rawValue: docID),
      kind: .loopDoc,
      title: "Goal",
      frame: .zero,
      content: LoopTileBinding(taskID: taskID, role: .doc).contentValue
    )
    #expect(LoopTree.hiddenNodeIDs(tasks: [task], nodes: [open]).isEmpty)
    var folded = open
    folded.content = LoopTileBinding(taskID: taskID, role: .doc, collapsed: true).contentValue
    #expect(
      LoopTree.hiddenNodeIDs(tasks: [task], nodes: [folded])
        == Set([CanvasNodeID(rawValue: codeID), CanvasNodeID(rawValue: verificationID)])
    )
  }

  @Test func quotedGitPathKeepsTheFileName() {
    let quoted = """
      diff --git "a/Design/\\345\\206\\231\\344\\275\\234.md" "b/Design/\\345\\206\\231\\344\\275\\234.md"
      --- /dev/null
      +++ b/quoted
      +hello
      """
    let plain = """
      diff --git a/Foo.swift b/Foo.swift
      --- a/Foo.swift
      +++ b/Foo.swift
      +let value = 1
      """
    #expect(LoopDiffGrouping.groups(from: quoted).first?.files.first?.path == "Design/写作.md")
    #expect(LoopDiffGrouping.groups(from: plain).first?.files.first?.path == "Foo.swift")
  }

  @Test func retryKeepsTheRejectedDiffAndASecondNoteDoesNotStack() {
    var task = sampleTask()
    let firstGroups = task.groups
    task = task.aimingRetry(prompt: "  边界错了  ", id: UUID())
    #expect(task.attempts.count == 2)
    #expect(task.attempts[0].outcome == .rejected)
    #expect(task.attempts[0].groups == firstGroups)
    #expect(task.attempt.outcome == .waiting)
    #expect(task.attempt.prompt == "边界错了")
    #expect(task.attempt.groups.isEmpty)
    let again = task.aimingRetry(prompt: "其实是标题错了", id: UUID())
    #expect(again.attempts.count == 2)
    #expect(again.attempt.prompt == "其实是标题错了")
    #expect(task.aimingRetry(prompt: "   ", id: UUID()).attempts.count == 2)
  }

  @Test func abandonLeavesTheDiffAndRestoreBringsThePlanBack() {
    let task = sampleTask()
    let abandoned = task.abandoning(prompt: "整个方向不对")
    #expect(abandoned.abandoned)
    #expect(abandoned.groups == task.groups)
    #expect(abandoned.aimingRetry(prompt: "再试", id: UUID()) == abandoned)
    let restored = abandoned.restoring()
    #expect(!restored.abandoned)
    #expect(restored.abandonPrompt == "整个方向不对")
    #expect(task.abandoning(prompt: "  ") == task)
  }

  @Test func olderRecordWithoutAttemptsStillLoads() throws {
    let snapshot = LoopSnapshot.make(head: "abc", status: "", diff: "")
    let id = UUID()
    let legacy: [String: Any] = [
      "id": id.uuidString,
      "roomID": UUID().uuidString,
      "sourceTileID": UUID().uuidString,
      "directory": "/tmp",
      "revisions": [
        ["goal": "读清楚", "understanding": "", "acceptance": "能指出文件", "stepTitle": "读差异"],
      ],
      "selectedRevision": 0,
      "snapshot": [
        "head": snapshot.head,
        "fingerprint": snapshot.fingerprint,
        "dirty": snapshot.dirty,
        "label": snapshot.label,
      ],
      "groups": [],
      "checks": [],
      "docTileID": UUID().uuidString,
      "codeTileID": UUID().uuidString,
      "verificationTileID": UUID().uuidString,
    ]
    let data = try JSONSerialization.data(withJSONObject: legacy)
    let task = try JSONDecoder().decode(LoopTask.self, from: data)
    #expect(task.attempts.count == 1)
    #expect(task.attempt.outcome == .recorded)
    #expect(task.snapshot.label == snapshot.label)
  }

  private func sampleTask() -> LoopTask {
    let snapshot = LoopSnapshot.make(head: "abc1234", status: "", diff: "same")
    return LoopTask(
      id: UUID(),
      roomID: UUID(),
      sourceTileID: UUID(),
      directory: "/tmp/demo",
      revisions: LoopCopy.revisions(directory: "/tmp/demo", fromLastCommit: true),
      snapshot: snapshot,
      groups: [
        LoopDiffGroup(
          title: "Design",
          intent: "改动在 README.md。",
          files: [LoopDiffFile(path: "Design/README.md", patch: "+line", noise: false)]
        ),
      ],
      checks: LoopCopy.checks(snapshot: snapshot, fromLastCommit: true),
      docTileID: UUID(),
      codeTileID: UUID(),
      verificationTileID: UUID()
    )
  }

  @Test func theSwitchDoesNotInventAGoal() {
    let open = sampleTask()
    #expect(LoopGate.begin(armed: false, openTask: nil, goal: "空房间") == .off)
    #expect(LoopGate.begin(armed: true, openTask: nil, goal: "  ") == .off)
    #expect(LoopGate.begin(armed: true, openTask: nil, goal: " 空房间 ") == .start("空房间"))
    #expect(LoopGate.begin(armed: true, openTask: open, goal: "另一件") == .alreadyOpen(open.id))
    let plan = open.writingPlan(understanding: "发愣", acceptance: "知道第一步", stepTitle: "放一句")
    #expect(plan.snapshot == open.snapshot)
    #expect(plan.revision?.stepTitle == "放一句")
  }

  @Test func bindingRoundTrips() {
    let binding = LoopTileBinding(taskID: UUID(), role: .code)
    let parsed = LoopTileBinding.parse(content: binding.contentValue)
    #expect(parsed == binding)
  }
}
