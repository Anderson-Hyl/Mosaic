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

  @Test func bothRecordsUseOneOutputWire() {
    let task = emptyRoomReview()
    let source = CanvasNode(id: .init(rawValue: task.sourceTileID), kind: .agent, title: "Grok", frame: .init(x: 0, y: 0, width: 200, height: 160))
    let doc = CanvasNode(id: .init(rawValue: task.docTileID), kind: .loopDoc, title: "Goal", frame: .init(x: 240, y: 0, width: 280, height: 360),
      content: LoopTileBinding(taskID: task.id, role: .doc).contentValue)
    let code = CanvasNode(id: .init(rawValue: task.codeTileID), kind: .loopCode, title: "Change", frame: .init(x: 560, y: 0, width: 320, height: 360))
    let verification = CanvasNode(id: .init(rawValue: task.verificationTileID), kind: .loopVerification, title: "Verification", frame: .init(x: 560, y: 400, width: 320, height: 240))
    let nodes = [source, doc, code, verification]
    #expect(LoopTree.hiddenNodeIDs(tasks: [task], nodes: nodes) == [CanvasNodeID(rawValue: task.verificationTileID)])
    let wires = LoopTree.wires(tasks: [task], nodes: nodes, rowsOrigin: 64)
    #expect(wires.count == 2)
    #expect(wires.compactMap(\.stepID) == [task.id])
    #expect(wires.contains { $0.label == "接入画布空态" && $0.stepID == task.id })
    #expect(wires.first { $0.stepID == task.id }?.from == LoopStepLayout.port(doc: doc.frame, rowsOrigin: 64, index: 0))
    #expect(!wires.contains { $0.label == nil && $0.to == LoopTree.port(.leading, verification.frame) })
  }

  @Test func openingTheNextStepKeepsTheAcceptedRecord() throws {
    let accepted = emptyRoomReview().acceptingLimited()
    let code = UUID()
    let verification = UUID()
    let attempt = UUID()
    let fresh = emptyRoomReview()
    #expect(fresh.openingNextStep(codeTileID: code, verificationTileID: verification, attemptID: attempt) == fresh)
    let opened = accepted.openingNextStep(codeTileID: code, verificationTileID: verification, attemptID: attempt)
    let nextID = LoopStepProjection.rows(accepted)[1].id
    #expect(opened.id == accepted.id)
    #expect(opened.docTileID == accepted.docTileID)
    #expect(opened.roomID == accepted.roomID)
    #expect(opened.phase == .planReady)
    #expect(opened.activeStepID == nextID)
    #expect(opened.showsChange == false)
    #expect(opened.acceptance == nil)
    #expect(opened.canOpenNextStep == false)
    let kept = try #require(opened.keptSteps.first)
    #expect(kept.stepID == accepted.id)
    #expect(kept.acceptance == accepted.acceptance)
    #expect(kept.codeTileID == accepted.codeTileID)
    #expect(kept.attempts == accepted.attempts)
    #expect(opened.codeTileID == code)
    #expect(opened.verificationTileID == verification)
    let rows = LoopStepProjection.rows(opened)
    #expect(rows[0].status == LoopStepProjection.accepted)
    #expect(rows[0].hasOutput)
    #expect(rows[0].isPointer == false)
    #expect(rows[1].status == LoopStepProjection.notStarted)
    #expect(rows[1].isPointer)
    #expect(rows[1].hasOutput == false)
    let pinned = LoopStepProjection.rows(opened, display: LoopDisplay(pinned: true, folded: false))
    #expect(pinned[0].status == "已接受 · 已钉住")
    #expect(LoopPresentation.doc(opened).contains {
      $0.text == "上一步已经接受。下一步是「核对创建与隐藏」。开始这一步才会写代码。"
    })
    #expect(LoopStepScope.agentSentence(opened).contains("Implement ONLY this step: 核对创建与隐藏"))
    #expect(LoopStepScope.agentSentence(accepted) == "Implement ONLY the first step: 接入画布空态.")
    let changed = opened.recordingChange(
      groups: [LoopDiffGroup(title: "隐藏", intent: "创建后隐藏引导。", files: [])],
      snapshot: LoopSnapshot.make(head: "def5678", status: " M Canvas.swift", diff: "created"),
      whileClosed: false
    )
    #expect(changed.keptSteps == opened.keptSteps)
    #expect(changed.showsChange)
    #expect(changed.activeStepID == opened.activeStepID)
    #expect(changed.outputTargets.map(\.stepID) == [accepted.id, opened.activeStepID])
    #expect(changed.attempt.groups.first?.intent == "创建后隐藏引导。")
    var implementing = opened
    implementing.phase = .implementing
    #expect(LoopPresentation.doc(implementing).contains {
      $0.text == "这一步只实施「核对创建与隐藏」。已经接受的步骤保持原样。"
    })
    let source = CanvasNode(id: .init(rawValue: opened.sourceTileID), kind: .agent, title: "Grok", frame: .init(x: 0, y: 0, width: 200, height: 160))
    let doc = CanvasNode(id: .init(rawValue: opened.docTileID), kind: .loopDoc, title: "Goal", frame: .init(x: 240, y: 0, width: 280, height: 360))
    let oldCode = CanvasNode(id: .init(rawValue: accepted.codeTileID), kind: .loopCode, title: "Change", frame: .init(x: 560, y: 0, width: 320, height: 360))
    let wires = LoopTree.wires(tasks: [opened], nodes: [source, doc, oldCode], rowsOrigin: 64)
    #expect(wires.compactMap(\.stepID) == [accepted.id])
    #expect(wires.first { $0.stepID == accepted.id }?.from == LoopStepLayout.port(doc: doc.frame, rowsOrigin: 64, index: 0))
    #expect(opened.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID()) == opened)
    let shown = opened.showing(kept)
    #expect(LoopStepProjection.current(shown)?.judgment == LoopStepProjection.accepted)
    #expect(shown.attempt.groups == accepted.attempt.groups)
  }

  @Test func regressionStepKeepsItsOwnCheck() throws {
    let first = emptyRoomReview().acceptingLimited()
    var second = first.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    let snapshot = LoopSnapshot.make(head: "def5678", status: " M Canvas.swift", diff: "created")
    second = second.recordingChange(
      groups: [LoopDiffGroup(title: "隐藏", intent: "创建后隐藏引导。", files: [])],
      snapshot: snapshot, whileClosed: false
    )
    second.phase = .awaitingReview
    second.attempts[second.attempts.count - 1].checks = [
      LoopCheck(name: "隐藏", command: "swift test --filter Hide", exitCode: 0, evidence: "ok", verdict: "通过", snapshot: snapshot),
    ]
    second.showsVerification = true
    let acceptedSecond = second.accepting()
    let third = acceptedSecond.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    #expect(third.keptSteps.count == 2)
    #expect(third.attempts.last?.checks.isEmpty == true)
    #expect(third.keptSteps[0].attempts.last?.checks.map(\.command) == ["swift test --filter RoomEmptyGuidance"])
    #expect(third.keptSteps[1].attempts.last?.checks.map(\.command) == ["swift test --filter Hide"])
    #expect(LoopStepProjection.rows(third)[2].name == "完成整体回归")
    #expect(LoopStepProjection.rows(third)[2].status == LoopStepProjection.notStarted)
    #expect(LoopStepProjection.rows(third)[2].hasOutput == false)
    let firstCard = LoopPresentation.code(third.showing(third.keptSteps[0])).map(\.text)
    let secondCard = LoopPresentation.code(third.showing(third.keptSteps[1])).map(\.text)
    #expect(firstCard.contains("接入画布空态"))
    #expect(firstCard.contains { $0.contains("RoomEmptyGuidance") })
    #expect(!firstCard.contains { $0.contains("Hide") })
    #expect(secondCard.contains("核对创建与隐藏"))
    #expect(secondCard.contains { $0.contains("Hide") })
    #expect(!secondCard.contains { $0.contains("RoomEmptyGuidance") })
  }

  @Test func laterStepDoesNotReuseTheEarlierObservationGap() throws {
    let accepted = emptyRoomReview().acceptingLimited()
    var reviewing = accepted.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    let snapshot = LoopSnapshot.make(head: "def5678", status: " M Canvas.swift", diff: "created")
    reviewing = reviewing.recordingChange(
      groups: [LoopDiffGroup(title: "隐藏", intent: "创建后隐藏引导。", files: [])],
      snapshot: snapshot, whileClosed: false
    )
    reviewing.phase = .awaitingReview
    let unverified = try #require(LoopStepProjection.current(reviewing))
    #expect(unverified.stepID == reviewing.activeStepID)
    #expect(unverified.judgment == LoopStepProjection.unverifiedChange)
    #expect(unverified.limitation == nil)
    #expect(unverified.decision == nil)
    #expect(LoopStepProjection.rows(reviewing)[0].status == LoopStepProjection.accepted)
    reviewing.attempts[reviewing.attempts.count - 1].checks = [
      LoopCheck(
        name: "隐藏", command: "swift test", exitCode: 0, evidence: "ok", verdict: "通过", snapshot: snapshot
      ),
    ]
    reviewing.showsVerification = true
    let passed = try #require(LoopStepProjection.current(reviewing))
    #expect(passed.judgment == LoopStepProjection.checksPassed)
    #expect(passed.decision == .accept)
    #expect(passed.limitation == nil)
    #expect(reviewing.acceptingLimited() == reviewing)
    let taken = reviewing.accepting()
    #expect(taken.acceptance?.limitation == "")
    #expect(taken.acceptance?.attemptID == reviewing.attempts.last?.id)
    #expect(taken.keptSteps == reviewing.keptSteps)
    #expect(taken.canOpenNextStep)
    #expect(LoopStepProjection.current(taken)?.judgment == LoopStepProjection.accepted)
    #expect(LoopStepProjection.rows(taken)[0].status == LoopStepProjection.accepted)
    #expect(!LoopPresentation.doc(taken).contains { $0.text.contains("创建后隐藏引导仍待观察") })
  }

  @Test func readingAnotherStepDoesNotMoveThePointerOrTheWire() {
    let task = emptyRoomReview()
    let rows = LoopStepProjection.rows(task)
    let other = rows[1]
    let before = task
    let display = LoopDisplay(pinned: false, folded: false, readingStepID: other.id)
    let doc = LoopPresentation.doc(task, display: display).map(\.text)
    #expect(doc.contains("正在阅读「\(other.name)」。这一步还没有产出。"))
    #expect(doc.contains("执行仍停在「接入画布空态」。"))
    #expect(LoopStepProjection.current(task)?.stepID == task.id)
    #expect(rows[0].isPointer)
    #expect(task == before)
    let source = CanvasNode(id: .init(rawValue: task.sourceTileID), kind: .agent, title: "Grok", frame: .init(x: 0, y: 0, width: 200, height: 160))
    let docNode = CanvasNode(id: .init(rawValue: task.docTileID), kind: .loopDoc, title: "Goal", frame: .init(x: 240, y: 0, width: 280, height: 360),
      content: LoopTileBinding(taskID: task.id, role: .doc, readingStepID: other.id).contentValue)
    let code = CanvasNode(id: .init(rawValue: task.codeTileID), kind: .loopCode, title: "Change", frame: .init(x: 560, y: 0, width: 320, height: 360))
    let wires = LoopTree.wires(tasks: [task], nodes: [source, docNode, code], rowsOrigin: 64)
    #expect(wires.compactMap(\.stepID) == [task.id])
    #expect(wires.first { $0.stepID == task.id }?.from == LoopStepLayout.port(doc: docNode.frame, rowsOrigin: 64, index: 0))
    let same = LoopPresentation.doc(task, display: LoopDisplay(pinned: false, folded: false, readingStepID: task.id))
    #expect(!same.contains { $0.text.contains("还没有产出") })
  }

  @Test func outputWireStaysOnTheStepThatHasARecord() {
    let task = emptyRoomReview()
    let source = CanvasNode(id: .init(rawValue: task.sourceTileID), kind: .agent, title: "Grok", frame: .init(x: 0, y: 0, width: 200, height: 160))
    let doc = CanvasNode(id: .init(rawValue: task.docTileID), kind: .loopDoc, title: "Goal", frame: .init(x: 240, y: 0, width: 280, height: 360),
      content: LoopTileBinding(taskID: task.id, role: .doc).contentValue)
    let code = CanvasNode(id: .init(rawValue: task.codeTileID), kind: .loopCode, title: "Change", frame: .init(x: 560, y: 0, width: 320, height: 360))
    let nodes = [source, doc, code]
    let origin = 64.0
    let inserted = task.writingPlan(
      understanding: "恢复边界要单独写。", acceptance: "房间恢复后引导重新出现。", stepTitle: "补充房间恢复边界",
      steps: ["补充房间恢复边界", "接入画布空态", "核对创建与隐藏", "完成整体回归"]
    )
    let moved = LoopTree.wires(tasks: [inserted], nodes: nodes, rowsOrigin: origin)
    #expect(moved.compactMap(\.stepID) == [task.id])
    #expect(moved.first { $0.stepID == task.id }?.from == LoopStepLayout.port(doc: doc.frame, rowsOrigin: origin, index: 1))
    #expect(moved.contains { $0.stepID == LoopStepProjection.rows(inserted)[0].id } == false)

    let removedTask = task.acceptingLimited().writingPlan(
      understanding: "这一步先拿掉。", acceptance: "其余步骤另算。", stepTitle: "核对创建与隐藏",
      steps: ["核对创建与隐藏", "完成整体回归"]
    )
    let marks = LoopStepLayout.marks(for: LoopStepProjection.rows(removedTask))
    let index = marks.firstIndex { $0.row?.hasOutput == true }
    let removed = LoopTree.wires(tasks: [removedTask], nodes: nodes, rowsOrigin: origin)
    #expect(index == marks.count - 1)
    #expect(removed.compactMap(\.stepID) == [task.id])
    #expect(removed.first { $0.stepID == task.id }?.from == LoopStepLayout.port(doc: doc.frame, rowsOrigin: origin, index: marks.count - 1))

    var folded = doc
    folded.content = LoopTileBinding(taskID: task.id, role: .doc, collapsed: true).contentValue
    let hidden = LoopTree.wires(tasks: [task], nodes: [source, folded, code], rowsOrigin: origin)
    #expect(hidden.compactMap(\.stepID).isEmpty)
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
    var open = sampleTask()
    #expect(LoopGate.begin(armed: true, openTask: open, goal: "真实任务") == .start("真实任务"))
    open.phase = .planReady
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

  @Test func emptyRoomStepSharesOneJudgment() throws {
    let task = emptyRoomReview()
    let step = try #require(LoopStepProjection.current(task))
    #expect(step.stepID == task.id)
    #expect(step.name == "接入画布空态")
    #expect(step.judgment == LoopStepProjection.observationOpen)
    #expect(step.headline == "第 1 / 3 步 · 人工观察未完成")
    #expect(step.attemptNumber == 1)
    #expect(step.planVersion == 1)
    #expect(step.decision == .limitedAccept(limitation: "创建后隐藏引导仍待观察"))
    let identity = "尝试 1 · 计划 v1 · \(step.codeVersion)"
    #expect(LoopPresentation.doc(task).contains { $0.text == step.headline })
    #expect(LoopPresentation.code(task).contains { $0.text == step.judgment })
    #expect(LoopPresentation.verification(task, live: nil).contains { $0.text == step.judgment })
    for surface in [
      LoopPresentation.doc(task), LoopPresentation.code(task), LoopPresentation.verification(task, live: nil),
    ] {
      #expect(surface.contains { $0.text == identity })
      #expect(surface.contains { $0.text == "限制：创建后隐藏引导仍待观察" })
    }
    #expect(!LoopPresentation.code(task).contains { $0.text == step.headline })
    #expect(LoopPresentation.code(task).filter { $0.text == step.judgment }.count == 1)
    #expect(LoopPresentation.code(task).contains { $0.text == "空态条件测试：swift test --filter RoomEmptyGuidance" })
    #expect(LoopPresentation.code(task).contains { $0.text == "结论" })
    #expect(LoopPresentation.verification(task, live: nil).contains { $0.text == "改动：接入画布刷新。" })
  }

  @Test func observationStaysShortOfAcceptance() throws {
    let task = emptyRoomReview()
    let noted = task.recordingObservation("创建后引导还在。")
    #expect(noted.phase == .awaitingReview)
    #expect(noted.acceptance == nil)
    #expect(noted.attempts.count == task.attempts.count)
    #expect(noted.attempts.last?.observation == "创建后引导还在。")
    let step = try #require(LoopStepProjection.current(noted))
    #expect(step.judgment == LoopStepProjection.observationOpen)
    #expect(step.decision == .limitedAccept(limitation: "创建后隐藏引导仍待观察"))
    #expect(LoopPresentation.verification(noted, live: nil).contains { $0.text == "观察：创建后引导还在。" })
    #expect(task.recordingObservation("   ") == task)
  }

  @Test func limitedAcceptStopsOnThisReport() throws {
    let task = emptyRoomReview()
    let accepted = task.acceptingLimited()
    #expect(accepted.phase == .awaitingReview)
    #expect(accepted.attempts.count == task.attempts.count)
    let record = try #require(accepted.acceptance)
    #expect(record.attemptID == task.attempts.last?.id)
    #expect(record.planRevision == task.activeRevision)
    #expect(record.codeFingerprint == task.snapshot.fingerprint)
    #expect(record.limitation == "创建后隐藏引导仍待观察")
    let step = try #require(LoopStepProjection.current(accepted))
    #expect(step.judgment == LoopStepProjection.accepted)
    #expect(step.decision == nil)
    #expect(accepted.acceptingLimited() == accepted)
    #expect(accepted.recordingObservation("太晚了") == accepted)
  }

  @Test func olderAttemptOnALaterStepStaysOnThatStep() throws {
    let first = emptyRoomReview().acceptingLimited()
    var second = first.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    second = second.recordingChange(
      groups: [LoopDiffGroup(title: "隐藏", intent: "创建后隐藏引导。", files: [])],
      snapshot: LoopSnapshot.make(head: "def5678", status: " M Canvas.swift", diff: "created"),
      whileClosed: false
    )
    let retried = second.aimingRetry(prompt: "再核对隐藏。", id: UUID())
    let latest = LoopSnapshot.make(head: "abc9999", status: " M Canvas.swift", diff: "hidden")
    var started = retried
    started.phase = .awaitingReview
    started.attempts[started.attempts.count - 1].outcome = .recorded
    started.attempts[started.attempts.count - 1].groups = [
      LoopDiffGroup(title: "隐藏", intent: "补上创建后隐藏。", files: []),
    ]
    started.attempts[started.attempts.count - 1].checks = [
      LoopCheck(name: "隐藏", command: "swift test --filter Hide", exitCode: 0, evidence: "ok", verdict: "通过", snapshot: latest),
    ]
    started.attempts[started.attempts.count - 1].snapshot = latest
    started.showsChange = true
    started.showsVerification = true
    let browsing = started.selectingAttempt(0)
    let history = try #require(LoopStepProjection.reading(browsing))
    #expect(history.isHistory)
    #expect(history.name == "核对创建与隐藏")
    #expect(history.index == 2)
    #expect(history.headline == "第 2 / 3 步 · 历史记录 · 不作为尝试 2 的通过")
    #expect(history.attemptNumber == 1)
    #expect(history.decision == nil)
    #expect(browsing.activeStepID == started.activeStepID)
    #expect(browsing.selectedAttempt == 0)
    let live = try #require(LoopStepProjection.current(browsing))
    #expect(live.attemptNumber == 2)
    #expect(live.judgment == LoopStepProjection.checksPassed)
    #expect(live.name == "核对创建与隐藏")
    #expect(LoopStepProjection.rows(browsing)[0].status == LoopStepProjection.accepted)
    let code = LoopPresentation.code(browsing).map(\.text)
    #expect(code.contains("核对创建与隐藏"))
    #expect(code.contains(history.judgment))
    #expect(code.contains("创建后隐藏引导。"))
    #expect(!code.contains(LoopStepProjection.checksPassed))
    let accepted = browsing.accepting()
    #expect(accepted.acceptance?.attemptID == started.attempts.last?.id)
    #expect(accepted.selectedAttempt == 0)
    #expect(accepted.keptSteps == started.keptSteps)
  }

  @Test func secondAttemptDoesNotBorrowTheEarlierPass() throws {
    let task = emptyRoomReview()
    let retried = task.aimingRetry(prompt: "补上工作区数量。", id: UUID())
    let nextSnapshot = LoopSnapshot.make(head: "def5678", status: " M Canvas.swift", diff: "workspaceCount == 0")
    var started = retried
    started.phase = .awaitingReview
    started.attempts[started.attempts.count - 1].outcome = .recorded
    started.attempts[started.attempts.count - 1].groups = [
      LoopDiffGroup(title: "空态", intent: "补上工作区数量为 0 的条件。", files: []),
    ]
    started.attempts[started.attempts.count - 1].checks = []
    started.attempts[started.attempts.count - 1].snapshot = nextSnapshot
    started.showsChange = true
    let live = try #require(LoopStepProjection.current(started))
    #expect(live.attemptNumber == 2)
    #expect(live.judgment == LoopStepProjection.unverifiedChange)
    #expect(live.decision == nil)
    #expect(live.codeVersion == nextSnapshot.label)
    let browsing = started.selectingAttempt(0)
    #expect(browsing.selectedAttempt == 0)
    #expect(browsing.attempts.count == 2)
    let rowsWhileBrowsing = LoopStepProjection.rows(browsing)
    #expect(rowsWhileBrowsing[0].status == LoopStepProjection.unverifiedChange)
    #expect(rowsWhileBrowsing[0].isPointer)
    #expect(rowsWhileBrowsing[1].status == LoopStepProjection.notStarted)
    #expect(!rowsWhileBrowsing[1].hasOutput)
    let history = try #require(LoopStepProjection.reading(browsing))
    #expect(history.isHistory)
    #expect(history.decision == nil)
    #expect(history.judgment == "历史记录 · 不作为尝试 2 的通过")
    #expect(history.attemptNumber == 1)
    #expect(LoopStepProjection.current(browsing)?.judgment == LoopStepProjection.unverifiedChange)
    #expect(LoopStepProjection.current(browsing)?.attemptNumber == 2)
    #expect(LoopPresentation.doc(browsing).contains { $0.text == "第 1 / 3 步 · 当前改动尚未验证" })
    #expect(LoopPresentation.doc(browsing).contains { $0.text == "正在查看尝试 1。当前尝试是 2。" })
    let code = LoopPresentation.code(browsing)
    #expect(code.contains { $0.text == history.judgment })
    #expect(code.contains { $0.text == "正在查看尝试 1。当前尝试是 2。此页不改变当前尝试。" })
    #expect(code.contains { $0.text == "空态条件测试：swift test --filter RoomEmptyGuidance" })
    #expect(!code.contains { $0.text == LoopStepProjection.unverifiedChange })
    #expect(browsing.acceptingLimited() == browsing)
  }

  @Test func pinAndFoldOnlyChangeHowAnAcceptedStepIsShown() throws {
    let accepted = emptyRoomReview().acceptingLimited()
    let before = accepted.acceptance
    let record = try #require(LoopStepProjection.current(accepted))
    #expect(record.judgment == LoopStepProjection.accepted)
    #expect(record.displayMark == nil)
    let pinned = record.marked(LoopDisplay(pinned: true, folded: false))
    #expect(pinned.judgment == LoopStepProjection.accepted)
    #expect(pinned.visibleJudgment == "已接受 · 已钉住")
    #expect(pinned.headline == "第 1 / 3 步 · 已接受 · 已钉住")
    let display = LoopDisplay(pinned: true, folded: true)
    let doc = LoopPresentation.doc(accepted, display: display).map(\.text)
    #expect(doc.contains("第 1 / 3 步 · 已接受 · 已钉住"))
    #expect(doc.contains("产出已收起 · 记录仍在完整计划中"))
    #expect(LoopPresentation.code(accepted, display: display).contains { $0.text == "已接受 · 已钉住" })
    #expect(LoopPresentation.code(accepted, display: display).contains { $0.text == "结果已由用户接受。" })
    #expect(accepted.acceptance == before)
    let open = LoopStepProjection.current(emptyRoomReview())
    #expect(open?.marked(LoopDisplay(pinned: true, folded: false)).visibleJudgment == LoopStepProjection.observationOpen)
    let legacy = #"{"taskID":"00000000-0000-4000-8000-0000000000AA","role":"doc","collapsed":false}"#
    let decoded = try JSONDecoder().decode(LoopTileBinding.self, from: Data(legacy.utf8))
    #expect(decoded.pinned == false)
    #expect(decoded.collapsed == false)
    #expect(decoded.readingStepID == nil)
  }

  @Test func stepRowsKeepIdentityAndLeaveUnstartedStepsWithoutOutput() throws {
    let task = emptyRoomReview()
    let rows = LoopStepProjection.rows(task)
    #expect(rows.map(\.name) == ["接入画布空态", "核对创建与隐藏", "完成整体回归"])
    #expect(rows.map(\.status) == [
      LoopStepProjection.observationOpen, LoopStepProjection.notStarted, LoopStepProjection.notStarted,
    ])
    #expect(rows[0].id == task.id)
    #expect(rows[0].isPointer)
    #expect(rows[0].hasOutput)
    #expect(rows[1].hasOutput == false)
    #expect(LoopStepProjection.rows(task).map(\.id) == rows.map(\.id))
    let doc = LoopPresentation.doc(task).map(\.text)
    #expect(doc.contains("1. 接入画布空态 · 人工观察未完成"))
    #expect(doc.contains("2. 核对创建与隐藏 · 未开始"))
    #expect(doc.contains("未开始的步骤没有产出。"))

    let pinned = LoopStepProjection.rows(
      task.acceptingLimited(), display: LoopDisplay(pinned: true, folded: true)
    )
    #expect(pinned[0].status == "已接受 · 已钉住")
    #expect(pinned[0].hasOutput)
    #expect(pinned[1].status == LoopStepProjection.notStarted)
    #expect(pinned[1].id == rows[1].id)

    let rewritten = task.writingPlan(
      understanding: "步骤名称没变。", acceptance: "验收没变。", stepTitle: "接入画布空态",
      steps: ["接入画布空态", "核对创建与隐藏", "完成整体回归"]
    )
    let kept = LoopStepProjection.rows(rewritten)
    #expect(kept.map(\.id) == rows.map(\.id))
    #expect(kept[0].status == LoopStepProjection.recheck)
    #expect(kept[0].isPointer)
    #expect(kept[1].isPointer == false)

    let adopted = task.writingPlan(
      understanding: "恢复边界要单独写。", acceptance: "房间恢复后引导重新出现。", stepTitle: "补充房间恢复边界",
      steps: ["补充房间恢复边界", "接入画布空态", "核对创建与隐藏", "完成整体回归"]
    )
    let moved = LoopStepProjection.rows(adopted)
    #expect(moved[0].status == LoopStepProjection.insertedNotStarted)
    #expect(moved[0].isPointer == false)
    #expect(moved[0].hasOutput == false)
    #expect(moved[1].id == task.id)
    #expect(moved[1].status == LoopStepProjection.recheck)
    #expect(moved[1].isPointer)
    #expect(moved[1].hasOutput)

    let removed = LoopStepProjection.rows(task.acceptingLimited().writingPlan(
      understanding: "这一步先拿掉。", acceptance: "其余步骤另算。", stepTitle: "核对创建与隐藏",
      steps: ["核对创建与隐藏", "完成整体回归"]
    ))
    let historical = try #require(removed.first { !$0.placed })
    #expect(historical.id == task.id)
    #expect(historical.status == LoopStepProjection.removedAccepted)
    #expect(historical.isPointer)
    #expect(historical.hasOutput)
    #expect(historical.line == "原 1. 接入画布空态 · 已接受 · 已移出")
    #expect(removed.filter(\.placed).allSatisfy { !$0.isPointer && !$0.hasOutput })
  }

  @Test func adoptingAPlanWhileOnALaterStepKeepsThatPointer() throws {
    let first = emptyRoomReview().acceptingLimited()
    var second = first.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    second = second.recordingChange(
      groups: [LoopDiffGroup(title: "隐藏", intent: "创建后隐藏引导。", files: [])],
      snapshot: LoopSnapshot.make(head: "def5678", status: " M Canvas.swift", diff: "created"),
      whileClosed: false
    )
    let pointer = second.activeStepID
    let adopted = second.writingPlan(
      understanding: "恢复边界要单独写。", acceptance: "房间恢复后引导重新出现。", stepTitle: "补充房间恢复边界",
      steps: ["补充房间恢复边界", "接入画布空态", "核对创建与隐藏", "完成整体回归"]
    )
    #expect(adopted.phase == .paused)
    #expect(adopted.activeStepID == pointer)
    #expect(adopted.revision?.stepTitle == "核对创建与隐藏")
    #expect(adopted.failure == "计划已采用，保持暂停。尚未用完的实施许可已撤销。当前步骤仍是「核对创建与隐藏」。")
    let rows = LoopStepProjection.rows(adopted)
    #expect(rows.first { $0.name == "补充房间恢复边界" }?.status == LoopStepProjection.insertedNotStarted)
    #expect(rows.first { $0.name == "接入画布空态" }?.status == LoopStepProjection.accepted)
    #expect(rows.first { $0.name == "接入画布空态" }?.isPointer == false)
    #expect(rows.first { $0.isPointer }?.name == "核对创建与隐藏")
    #expect(rows.first { $0.isPointer }?.status == LoopStepProjection.recheck)
    #expect(adopted.keptSteps == second.keptSteps)
    #expect(adopted.canOpenNextStep == false)
    #expect(adopted.reusingRecord().phase == .paused)
  }

  @Test func adoptingAPlanPausesAndKeepsTheCurrentStep() throws {
    let task = emptyRoomReview()
    let adopted = task.writingPlan(
      understanding: "恢复边界要单独写。", acceptance: "房间恢复后引导重新出现。", stepTitle: "补充房间恢复边界",
      steps: ["补充房间恢复边界", "接入画布空态", "核对创建与隐藏", "完成整体回归"]
    )
    #expect(adopted.phase == .paused)
    #expect(adopted.attempts.count == task.attempts.count)
    #expect(adopted.acceptance == nil)
    #expect(adopted.revision?.stepTitle == "接入画布空态")
    let steps = try #require(adopted.revision?.planSteps)
    #expect(steps.map(\.name) == ["补充房间恢复边界", "接入画布空态", "核对创建与隐藏", "完成整体回归"])
    #expect(steps[0].relation == .inserted)
    #expect(steps[1].id == task.id)
    #expect(steps[1].relation == .carried)
    let step = try #require(LoopStepProjection.current(adopted))
    #expect(step.judgment == LoopStepProjection.recheck)
    #expect(step.headline == "第 2 / 4 步 · 原记录待核对")
    #expect(step.decision == nil)
    #expect(step.planVersion == 1)
    #expect(step.name == "接入画布空态")
    let doc = LoopPresentation.doc(adopted).map(\.text).joined(separator: "\n")
    #expect(doc.contains("补充房间恢复边界 · 未开始 · 本版新增"))
    #expect(doc.contains("当前步骤仍是「接入画布空态」"))
    #expect(doc.contains("沿用记录只是核对，不恢复写代码的许可。"))
    #expect(adopted.acceptingLimited() == adopted)
  }

  @Test func reusingARecordStaysPaused() throws {
    let adopted = emptyRoomReview().writingPlan(
      understanding: "恢复边界要单独写。", acceptance: "房间恢复后引导重新出现。", stepTitle: "补充房间恢复边界",
      steps: ["补充房间恢复边界", "接入画布空态", "核对创建与隐藏", "完成整体回归"]
    )
    let kept = adopted.reusingRecord()
    #expect(kept.phase == .paused)
    #expect(kept.attempts.count == adopted.attempts.count)
    #expect(kept.acceptance == nil)
    #expect(kept.showsChange)
    let step = try #require(LoopStepProjection.current(kept))
    #expect(step.judgment == LoopStepProjection.observationOpen)
    #expect(step.decision == nil)
    #expect(step.planVersion == 1)
    #expect(step.headline == "第 2 / 4 步 · 人工观察未完成")
    #expect(step.name == "接入画布空态")
    let doc = LoopPresentation.doc(kept).map(\.text).joined(separator: "\n")
    #expect(doc.contains("记录已沿用。写代码的许可没有恢复。"))
    #expect(doc.contains("补充房间恢复边界 · 未开始 · 本版新增"))
    #expect(kept.reusingRecord() == kept)
  }

  @Test func removingTheCurrentStepKeepsItsOutput() throws {
    let accepted = emptyRoomReview().acceptingLimited()
    let adopted = accepted.writingPlan(
      understanding: "这一步先拿掉。", acceptance: "其余步骤另算。", stepTitle: "核对创建与隐藏",
      steps: ["核对创建与隐藏", "完成整体回归"]
    )
    #expect(adopted.phase == .paused)
    #expect(adopted.revision?.stepTitle == "接入画布空态")
    let removed = try #require(adopted.revision?.removedSteps)
    #expect(removed.map(\.name) == ["接入画布空态"])
    #expect(removed[0].id == accepted.id)
    #expect(removed[0].formerNumber == 1)
    let step = try #require(LoopStepProjection.current(adopted))
    #expect(step.judgment == LoopStepProjection.removedAccepted)
    #expect(step.headline == "原 1 · 已接受 · 已移出")
    #expect(step.decision == nil)
    #expect(step.attemptID == accepted.attempts[0].id)
    let doc = LoopPresentation.doc(adopted).map(\.text).joined(separator: "\n")
    #expect(doc.contains("已移出当前计划"))
    #expect(doc.contains("原 1. 接入画布空态"))
    #expect(doc.contains("1. 核对创建与隐藏"))
    #expect(adopted.showsChange)
    #expect(adopted.acceptingLimited() == adopted)
  }

  @Test func changeWithoutAPassingCheckIsUnverified() throws {
    var task = emptyRoomReview()
    task.attempts[0].checks = []
    let step = try #require(LoopStepProjection.current(task))
    #expect(step.judgment == LoopStepProjection.unverifiedChange)
    #expect(step.headline == "第 1 / 3 步 · 当前改动尚未验证")
    #expect(step.decision == nil)
    #expect(task.acceptingLimited() == task)
  }

  @Test func gapIsRequiredBeforeTheSharedJudgment() {
    var task = emptyRoomReview()
    task.revisions[0].observationGap = nil
    #expect(LoopStepProjection.current(task) == nil)
    let text = LoopPresentation.doc(task).map(\.text).joined(separator: "\n")
    #expect(!text.contains("人工观察未完成"))
    task.attempts[0].checks[0].verdict = "失败"
    task.attempts[0].checks[0].exitCode = 1
    task.revisions[0].observationGap = "创建后隐藏引导仍待观察"
    #expect(LoopStepProjection.current(task) == nil)
  }

  @Test func olderRecordsDecodeWithoutTheJudgmentFields() throws {
    let task = emptyRoomReview()
    let data = try JSONEncoder().encode(task)
    #expect(try JSONDecoder().decode(LoopTask.self, from: data) == task)
    var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    object.removeValue(forKey: "acceptance")
    var attempts = try #require(object["attempts"] as? [[String: Any]])
    attempts[0].removeValue(forKey: "observation")
    object["attempts"] = attempts
    var revisions = try #require(object["revisions"] as? [[String: Any]])
    revisions[0].removeValue(forKey: "observationGap")
    object["revisions"] = revisions
    let legacy = try JSONSerialization.data(withJSONObject: object)
    let decoded = try JSONDecoder().decode(LoopTask.self, from: legacy)
    #expect(decoded.acceptance == nil)
    #expect(decoded.attempts[0].observation == nil)
    #expect(decoded.revisions[0].observationGap == nil)
    #expect(decoded.id == task.id)
    #expect(decoded.attempts[0].checks[0].verdict == "通过")
  }
}

private func emptyRoomReview() -> LoopTask {
  let snapshot = LoopSnapshot.make(head: "abc1234", status: " M Canvas.swift", diff: "workspaceCount == 0")
  var task = LoopTask(
    id: UUID(),
    roomID: UUID(),
    sourceTileID: UUID(),
    directory: "/tmp/empty-room",
    revisions: [
      LoopRevision(
        goal: "为空房间增加清楚的开始引导。",
        understanding: "普通空房间需要自己的显示条件。",
        acceptance: "空房间显示引导，创建后隐藏。",
        stepTitle: "接入画布空态",
        steps: ["接入画布空态", "核对创建与隐藏", "完成整体回归"],
        observationGap: "创建后隐藏引导仍待观察"
      ),
    ],
    snapshot: snapshot,
    groups: [LoopDiffGroup(title: "空态", intent: "接入画布刷新。", files: [])],
    checks: [
      LoopCheck(
        name: "空态条件测试", command: "swift test --filter RoomEmptyGuidance", exitCode: 0,
        evidence: "6 / 6", verdict: "通过", snapshot: snapshot
      ),
    ],
    docTileID: UUID(),
    codeTileID: UUID(),
    verificationTileID: UUID()
  )
  task.phase = .awaitingReview
  task.showsChange = true
  task.showsVerification = true
  return task
}
