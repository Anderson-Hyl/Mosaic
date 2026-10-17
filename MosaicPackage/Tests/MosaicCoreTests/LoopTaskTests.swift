import Foundation
import MosaicCore
import Testing

struct LoopTaskTests {
  @Test func historicalVerdictStaysWhenTheTreeMoves() {
    let recorded = LoopSnapshot.make(head: "abc1234", status: "", diff: "same")
    let moved = LoopSnapshot.make(head: "abc1234", status: " M File.swift", diff: "changed")
    let currency = LoopCurrency.judge(recorded: recorded, live: moved, verdict: "Collected")
    #expect(currency.matches == false)
    #expect(currency.historical == "Collected · \(recorded.label)")
    #expect(currency.currentLine.contains("not to the current code"))
    #expect(!currency.historical.contains("Changed"))
  }

  @Test func matchingTreeKeepsTheRecordedLine() {
    let recorded = LoopSnapshot.make(head: "abc1234", status: "", diff: "")
    let currency = LoopCurrency.judge(recorded: recorded, live: recorded, verdict: "Collected")
    #expect(currency.matches)
    #expect(currency.currentLine.contains("Matches"))
    #expect(currency.historical.hasPrefix("Collected"))
  }

  @Test func newPlanStaysUnseenUntilTheReaderLeavesTheOldOne() throws {
    let task = emptyRoomReview()
    let followed = task.writingPlan(
      understanding: "Second revision understanding.", acceptance: "It still hides.", stepTitle: "Wire up the empty canvas state",
      steps: ["Wire up the empty canvas state", "Check create and hide", "Finish the full regression"]
    )
    #expect(followed.selectedRevision == followed.activeRevision)
    #expect(followed.newerPlanUnseen == false)
    #expect(!LoopPresentation.doc(followed).contains { $0.text == "A newer version is available." })
    let reading = followed.selectingRevision(0)
    #expect(reading.newerPlanUnseen == false)
    #expect(reading.activeRevision == followed.activeRevision)
    let arrived = reading.writingPlan(
      understanding: "Third revision understanding.", acceptance: "It still hides.", stepTitle: "Wire up the empty canvas state",
      steps: ["Wire up the empty canvas state", "Check create and hide"]
    )
    #expect(arrived.selectedRevision == 0)
    #expect(arrived.activeRevision == 2)
    #expect(arrived.newerPlanUnseen)
    #expect(arrived.phase == .paused)
    #expect(arrived.attempts == reading.attempts)
    #expect(arrived.acceptance == reading.acceptance)
    #expect(arrived.pointerStepID == reading.pointerStepID)
    let doc = LoopPresentation.doc(arrived).map(\.text)
    #expect(doc.contains("A newer version is available."))
    #expect(doc.contains("Viewing plan v1. The adopted plan is v3. This page cannot approve anything; decisions stay bound to the adopted plan."))
    #expect(doc.contains("A plain empty room needs its own display condition."))
    #expect(!doc.contains("Third revision understanding."))
    let back = arrived.selectingRevision(2)
    #expect(back.newerPlanUnseen == false)
    #expect(back.selectedRevision == 2)
    #expect(!LoopPresentation.doc(back).contains { $0.text == "A newer version is available." })
    #expect(LoopPresentation.doc(back).contains { $0.text == "Third revision understanding." })
    let data = try JSONEncoder().encode(arrived)
    var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    object.removeValue(forKey: "newerPlanUnseen")
    let legacy = try JSONSerialization.data(withJSONObject: object)
    #expect(try JSONDecoder().decode(LoopTask.self, from: legacy).newerPlanUnseen == false)
    let stayed = followed.stayingOnRevision(0)
    #expect(stayed.selectedRevision == 0)
    #expect(stayed.activeRevision == followed.activeRevision)
    #expect(stayed.newerPlanUnseen)
    #expect(stayed.phase == followed.phase)
    #expect(LoopPresentation.doc(stayed).contains { $0.text == "A newer version is available." })
    #expect(followed.stayingOnRevision(followed.activeRevision) == followed)
  }

  @Test func planningKeepsTheRequestAndCannotStart() throws {
    var draft = emptyRoomReview()
    draft.phase = .planning
    draft.showsChange = false
    draft.showsVerification = false
    draft.revisions = [
      LoopRevision(
        goal: "Add clear start guidance to an empty room.", understanding: "No understanding written yet.",
        acceptance: "No acceptance written yet.", stepTitle: "No steps yet", steps: ["No steps yet"]
      ),
    ]
    let draftDoc = LoopPresentation.doc(draft).map(\.text)
    #expect(draftDoc.contains("Planning"))
    #expect(draftDoc.contains("This is a draft; implementation cannot start yet."))
    #expect(draftDoc.contains("Add clear start guidance to an empty room."))
    #expect(!draftDoc.contains("No understanding written yet."))
    #expect(!draftDoc.contains("No acceptance written yet."))
    #expect(!draftDoc.contains("No steps yet"))
    #expect(LoopStepProjection.current(draft) == nil)
    let published = draft.writingPlan(
      understanding: "A plain empty room needs its own display condition.", acceptance: "An empty room shows the guidance; hidden after a create.",
      stepTitle: "Wire up the empty canvas state", steps: ["Wire up the empty canvas state", "Check create and hide", "Finish the full regression"]
    )
    #expect(published.phase == .planReady)
    #expect(!LoopPresentation.doc(published).contains { $0.text == "This is a draft; implementation cannot start yet." })
    #expect(LoopPresentation.doc(published).contains { $0.text == "A plain empty room needs its own display condition." })

    var replanning = emptyRoomReview()
    replanning.beginPlanning(session: "session", prompt: "prompt", text: "Look at the empty room once more.")
    #expect(replanning.phase == .planning)
    #expect(replanning.revisions == emptyRoomReview().revisions)
    #expect(replanning.feedback == "Look at the empty room once more.")
    let kept = LoopPresentation.doc(replanning).map(\.text)
    #expect(kept.contains("Planning. Below is still the previous complete plan; implementation cannot start yet."))
    #expect(kept.contains("A plain empty room needs its own display condition."))
    #expect(kept.contains { $0.contains("Wire up the empty canvas state") })
  }

  @Test func oldPlanStaysReadableAndCannotBeApproved() throws {
    var task = emptyRoomReview()
    task.revisions.append(LoopRevision(
      goal: "Second revision goal.", understanding: "Changed the scope.", acceptance: "It still hides.",
      stepTitle: "Wire up the empty canvas state", steps: ["Wire up the empty canvas state", "Check create and hide", "Finish the full regression"]
    ))
    task.activeRevision = 1
    let viewing = task.selectingRevision(0)
    #expect(viewing.activeRevision == 1)
    #expect(viewing.selectedRevision == 0)
    #expect(viewing.phase == task.phase)
    #expect(viewing.acceptance == nil)
    #expect(viewing.pointerStepID == task.pointerStepID)
    #expect(viewing.attempts == task.attempts)
    let line = "Viewing plan v1. The adopted plan is v2. This page cannot approve anything; decisions stay bound to the adopted plan."
    let doc = LoopPresentation.doc(viewing).map(\.text)
    #expect(doc.contains(line))
    #expect(doc.contains("Add clear start guidance to an empty room."))
    #expect(!doc.contains("Second revision goal."))
    #expect(doc.contains("Plan 1 / 2"))
    #expect(!doc.contains { $0.contains("Accept with limit") })
    #expect(LoopStepProjection.current(viewing) == nil)
    let back = viewing.selectingRevision(1)
    #expect(back.activeRevision == 1)
    #expect(!LoopPresentation.doc(back).contains { $0.text == line })
    #expect(LoopPresentation.doc(back).contains { $0.text == "Second revision goal." })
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
    #expect(groups.map(\.title) == ["MosaicCore", "Generated files and media"])
    #expect(groups[0].files.map(\.path) == ["MosaicPackage/Sources/MosaicCore/CanvasModels.swift"])
    #expect(groups[0].intent.contains("CanvasModels.swift"))
    #expect(groups[1].files[0].noise)
  }

  @Test func foldingHidesTheStepTilesAndLeavesTheDoc() {
    let taskID = UUID()
    let docID = UUID()
    let codeID = UUID()
    let verificationID = UUID()
    var task = LoopTask(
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
    task.showsChange = true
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
    #expect(wires.contains { $0.label == "Wire up the empty canvas state" && $0.stepID == task.id })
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
    #expect(pinned[0].status == "Accepted · pinned")
    #expect(LoopPresentation.doc(opened).contains {
      $0.text == "The previous step was accepted. The next step is “Check create and hide”. Implementation starts only when you start this step."
    })
    #expect(LoopStepScope.agentSentence(opened).contains("Implement ONLY this step: Check create and hide"))
    #expect(LoopStepScope.agentSentence(accepted) == "Implement ONLY the first step: Wire up the empty canvas state.")
    let changed = opened.recordingChange(
      groups: [LoopDiffGroup(title: "Hide", intent: "Hide the guidance after a create.", files: [])],
      snapshot: LoopSnapshot.make(head: "def5678", status: " M Canvas.swift", diff: "created"),
      whileClosed: false
    )
    #expect(changed.keptSteps == opened.keptSteps)
    #expect(changed.showsChange)
    #expect(changed.activeStepID == opened.activeStepID)
    #expect(changed.outputTargets.map(\.stepID) == [accepted.id, opened.activeStepID])
    #expect(changed.attempt.groups.first?.intent == "Hide the guidance after a create.")
    var implementing = opened
    implementing.phase = .implementing
    #expect(LoopPresentation.doc(implementing).contains {
      $0.text == "This step implements only “Check create and hide”. Accepted steps stay recorded."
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
      groups: [LoopDiffGroup(title: "Hide", intent: "Hide the guidance after a create.", files: [])],
      snapshot: snapshot, whileClosed: false
    )
    second.phase = .awaitingReview
    second.attempts[second.attempts.count - 1].checks = [
      LoopCheck(name: "Hide", command: "swift test --filter Hide", exitCode: 0, evidence: "ok", verdict: "Passed", snapshot: snapshot),
    ]
    second.showsVerification = true
    let acceptedSecond = second.accepting()
    let third = acceptedSecond.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    #expect(third.keptSteps.count == 2)
    #expect(third.attempts.last?.checks.isEmpty == true)
    #expect(third.keptSteps[0].attempts.last?.checks.map(\.command) == ["swift test --filter RoomEmptyGuidance"])
    #expect(third.keptSteps[1].attempts.last?.checks.map(\.command) == ["swift test --filter Hide"])
    #expect(LoopStepProjection.rows(third)[2].name == "Finish the full regression")
    #expect(LoopStepProjection.rows(third)[2].status == LoopStepProjection.notStarted)
    #expect(LoopStepProjection.rows(third)[2].hasOutput == false)
    let firstCard = LoopPresentation.code(third.showing(third.keptSteps[0])).map(\.text)
    let secondCard = LoopPresentation.code(third.showing(third.keptSteps[1])).map(\.text)
    #expect(firstCard.contains("Wire up the empty canvas state"))
    #expect(firstCard.contains { $0.contains("RoomEmptyGuidance") })
    #expect(!firstCard.contains { $0.contains("Hide") })
    #expect(secondCard.contains("Check create and hide"))
    #expect(secondCard.contains { $0.contains("Hide") })
    #expect(!secondCard.contains { $0.contains("RoomEmptyGuidance") })
  }

  @Test func investigationKeepsTheEvidenceAndLeavesTheEarlierStepAccepted() throws {
    let accepted = emptyRoomReview().acceptingLimited()
    var opened = accepted.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    let noted = opened.recordingInvestigation(
      intent: "Actually create a Note, watch whether the guidance disappears, then check what happens when the room becomes empty again.",
      notes: [
        LoopObservationNote(name: "After a Note is created, a plain empty room's guidance disappears.", verdict: "Observed"),
        LoopObservationNote(name: "Whether it comes back after the last Tile is deleted", verdict: "Still to observe"),
        LoopObservationNote(name: "   ", verdict: "Observed"),
        LoopObservationNote(name: "Should not write", verdict: "Passed"),
      ]
    )
    #expect(noted.showsChange == false)
    #expect(noted.showsVerification)
    #expect(noted.phase == .planReady)
    #expect(noted.keptSteps == opened.keptSteps)
    #expect(noted.attempts.last?.checks.map(\.verdict) == ["Observed", "Still to observe"])
    #expect(noted.keptSteps[0].attempts.last?.checks.map(\.command) == ["swift test --filter RoomEmptyGuidance"])
    #expect(opened.recordingChange(
      groups: [LoopDiffGroup(title: "Hide", intent: "Hide the guidance after a create.", files: [])],
      snapshot: opened.attempt.snapshot, whileClosed: false
    ).recordingInvestigation(intent: "Should not overwrite the change", notes: [
      LoopObservationNote(name: "After a Note is created, a plain empty room's guidance disappears.", verdict: "Observed"),
    ]) .showsChange)
    var reviewing = noted
    reviewing.phase = .awaitingReview
    let step = try #require(LoopStepProjection.current(reviewing))
    #expect(step.name == "Check create and hide")
    #expect(step.judgment == LoopStepProjection.observationPending)
    #expect(step.headline == "Step 2 / 3 · observation still open")
    #expect(step.decision == nil)
    #expect(step.limitation == nil)
    #expect(step.codeVersion == "Investigation record")
    #expect(reviewing.accepting() == reviewing)
    #expect(reviewing.acceptingLimited() == reviewing)
    let rows = LoopStepProjection.rows(reviewing)
    #expect(rows[0].status == LoopStepProjection.accepted)
    #expect(rows[0].hasOutput)
    #expect(rows[0].isPointer == false)
    #expect(rows[1].status == LoopStepProjection.observationPending)
    #expect(rows[1].isPointer)
    #expect(rows[1].hasOutput)
    #expect(rows[2].status == LoopStepProjection.notStarted)
    #expect(rows[2].hasOutput == false)
    let card = LoopPresentation.verification(reviewing, live: nil).map(\.text)
    let code = LoopPresentation.code(reviewing).map(\.text)
    let evidence = "This investigation changed no files. Only existing evidence is shown; no empty change column is left behind."
    for surface in [card, code] {
      #expect(surface.filter { $0 == LoopStepProjection.observationPending }.count == 1)
      #expect(surface.contains("Investigation evidence"))
      #expect(surface.contains("Actually create a Note, watch whether the guidance disappears, then check what happens when the room becomes empty again."))
      #expect(surface.contains("After a Note is created, a plain empty room's guidance disappears.: Observed"))
      #expect(surface.contains("Whether it comes back after the last Tile is deleted: Still to observe"))
      #expect(surface.contains(evidence))
      #expect(surface.contains("Attempt 1 · plan v1 · Investigation record"))
      #expect(!surface.contains { $0 == "Change" || $0.hasPrefix("Change: ") })
      #expect(!surface.contains("Verdict"))
      #expect(!surface.contains("Current tree"))
      #expect(!surface.contains { $0.contains("RoomEmptyGuidance") })
      #expect(!surface.contains { $0.hasPrefix("Gap: ") })
    }
    let zones = LoopZoneLayout.split(LoopPresentation.code(reviewing))
    #expect(!zones.hasPair)
    #expect(!zones.usesColumns(width: 800))
    #expect(LoopPresentation.doc(reviewing).contains { $0.text == step.headline })
    #expect(LoopPresentation.doc(reviewing).map(\.text).contains("1. Wire up the empty canvas state · Accepted"))
    #expect(LoopPresentation.doc(reviewing).map(\.text).contains("2. Check create and hide · observation still open"))
    let source = CanvasNode(id: .init(rawValue: reviewing.sourceTileID), kind: .agent, title: "Grok", frame: .init(x: 0, y: 0, width: 200, height: 160))
    let doc = CanvasNode(id: .init(rawValue: reviewing.docTileID), kind: .loopDoc, title: "Goal", frame: .init(x: 240, y: 0, width: 280, height: 360))
    let earlier = CanvasNode(id: .init(rawValue: accepted.codeTileID), kind: .loopCode, title: "Wire up the empty canvas state", frame: .init(x: 560, y: 0, width: 320, height: 360))
    let evidenceTile = CanvasNode(id: .init(rawValue: reviewing.verificationTileID), kind: .loopVerification, title: "Check create and hide", frame: .init(x: 560, y: 400, width: 360, height: 320))
    let nodes = [source, doc, earlier, evidenceTile]
    #expect(!LoopTree.hiddenNodeIDs(tasks: [reviewing], nodes: nodes).contains(evidenceTile.id))
    let wires = LoopTree.wires(tasks: [reviewing], nodes: nodes, rowsOrigin: 64)
    let liveWire = try #require(wires.first { $0.stepID == reviewing.activeStepID })
    #expect(liveWire.to == LoopTree.port(.leading, evidenceTile.frame))
    #expect(liveWire.label == "Check create and hide")
    #expect(wires.first { $0.stepID == accepted.id }?.to == LoopTree.port(.leading, earlier.frame))
  }

  @Test func laterStepDoesNotReuseTheEarlierObservationGap() throws {
    let accepted = emptyRoomReview().acceptingLimited()
    var reviewing = accepted.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    let snapshot = LoopSnapshot.make(head: "def5678", status: " M Canvas.swift", diff: "created")
    reviewing = reviewing.recordingChange(
      groups: [LoopDiffGroup(title: "Hide", intent: "Hide the guidance after a create.", files: [])],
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
        name: "Hide", command: "swift test", exitCode: 0, evidence: "ok", verdict: "Passed", snapshot: snapshot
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
    #expect(!LoopPresentation.doc(taken).contains { $0.text.contains("guidance hiding after a create still to observe") })
  }

  @Test func readingAnotherStepDoesNotMoveThePointerOrTheWire() {
    let task = emptyRoomReview()
    let rows = LoopStepProjection.rows(task)
    let other = rows[1]
    let before = task
    let display = LoopDisplay(pinned: false, folded: false, readingStepID: other.id)
    let doc = LoopPresentation.doc(task, display: display).map(\.text)
    #expect(doc.contains("Reading “\(other.name)”. This step has no output yet."))
    #expect(doc.contains("Execution is still on “Wire up the empty canvas state”."))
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
    #expect(!same.contains { $0.text.contains("No output yet") })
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
      understanding: "The restore boundary needs its own step.", acceptance: "The guidance comes back after the room is restored.", stepTitle: "Add the room-restore boundary",
      steps: ["Add the room-restore boundary", "Wire up the empty canvas state", "Check create and hide", "Finish the full regression"]
    )
    let moved = LoopTree.wires(tasks: [inserted], nodes: nodes, rowsOrigin: origin)
    #expect(moved.compactMap(\.stepID) == [task.id])
    #expect(moved.first { $0.stepID == task.id }?.from == LoopStepLayout.port(doc: doc.frame, rowsOrigin: origin, index: 1))
    #expect(moved.contains { $0.stepID == LoopStepProjection.rows(inserted)[0].id } == false)

    let removedTask = task.acceptingLimited().writingPlan(
      understanding: "Drop this step for now.", acceptance: "The remaining steps count separately.", stepTitle: "Check create and hide",
      steps: ["Check create and hide", "Finish the full regression"]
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
    task = task.aimingRetry(prompt: "  Wrong boundary  ", id: UUID())
    #expect(task.attempts.count == 2)
    #expect(task.attempts[0].outcome == .rejected)
    #expect(task.attempts[0].groups == firstGroups)
    #expect(task.attempt.outcome == .waiting)
    #expect(task.attempt.prompt == "Wrong boundary")
    #expect(task.attempt.groups.isEmpty)
    let again = task.aimingRetry(prompt: "Actually the title is wrong", id: UUID())
    #expect(again.attempts.count == 2)
    #expect(again.attempt.prompt == "Actually the title is wrong")
    #expect(task.aimingRetry(prompt: "   ", id: UUID()).attempts.count == 2)
  }

  @Test func abandonLeavesTheDiffAndRestoreBringsThePlanBack() {
    let task = sampleTask()
    let abandoned = task.abandoning(prompt: "The whole direction is wrong")
    #expect(abandoned.abandoned)
    #expect(abandoned.groups == task.groups)
    #expect(abandoned.aimingRetry(prompt: "Try again", id: UUID()) == abandoned)
    let restored = abandoned.restoring()
    #expect(!restored.abandoned)
    #expect(restored.abandonPrompt == "The whole direction is wrong")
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
        ["goal": "Read clearly", "understanding": "", "acceptance": "Can name the files", "stepTitle": "Read the diff"],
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
          intent: "Changed README.md.",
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
    #expect(LoopGate.begin(armed: true, openTask: open, goal: "Real task") == .start("Real task"))
    open.phase = .planReady
    #expect(LoopGate.begin(armed: false, openTask: nil, goal: "empty room") == .off)
    #expect(LoopGate.begin(armed: true, openTask: nil, goal: "  ") == .off)
    #expect(LoopGate.begin(armed: true, openTask: nil, goal: " empty room ") == .start("empty room"))
    #expect(LoopGate.begin(armed: true, openTask: open, goal: "Something else") == .alreadyOpen(open.id))
    let plan = open.writingPlan(
      understanding: "Zoned out", acceptance: "Knows the first step", stepTitle: "Read this step's diff"
    )
    #expect(plan.snapshot == open.snapshot)
    #expect(plan.revision?.stepTitle == "Read this step's diff")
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
    #expect(step.name == "Wire up the empty canvas state")
    #expect(step.judgment == LoopStepProjection.observationOpen)
    #expect(step.headline == "Step 1 / 3 · human observation still open")
    #expect(step.attemptNumber == 1)
    #expect(step.planVersion == 1)
    #expect(step.decision == .limitedAccept(limitation: "guidance hiding after a create still to observe"))
    let identity = "Attempt 1 · plan v1 · \(step.codeVersion)"
    #expect(LoopPresentation.doc(task).contains { $0.text == step.headline })
    #expect(LoopPresentation.code(task).contains { $0.text == step.judgment })
    #expect(LoopPresentation.verification(task, live: nil).contains { $0.text == step.judgment })
    for surface in [
      LoopPresentation.doc(task), LoopPresentation.code(task), LoopPresentation.verification(task, live: nil),
    ] {
      #expect(surface.contains { $0.text == identity })
      #expect(surface.contains { $0.text == "Limit: guidance hiding after a create still to observe" })
    }
    #expect(!LoopPresentation.code(task).contains { $0.text == step.headline })
    #expect(LoopPresentation.code(task).filter { $0.text == step.judgment }.count == 1)
    let code = LoopPresentation.code(task).map(\.text)
    let change = try #require(code.firstIndex(of: "Change"))
    let verify = try #require(code.firstIndex(of: "Verification"))
    let judgment = try #require(code.firstIndex(of: step.judgment))
    #expect(judgment < change)
    #expect(change < verify)
    #expect(code[change..<verify].contains("Wire up the canvas refresh."))
    #expect(code[verify...].contains("Empty-state condition test: swift test --filter RoomEmptyGuidance"))
    #expect(code[verify...].contains("Verdict"))
    #expect(code[verify...].contains("Gap: guidance hiding after a create still to observe"))
    #expect(LoopPresentation.verification(task, live: nil).contains { $0.text == "Change: Wire up the canvas refresh." })
    #expect(LoopPresentation.verification(task, live: nil).contains { $0.text == "Gap: guidance hiding after a create still to observe" })
    let zones = LoopZoneLayout.split(LoopPresentation.code(task))
    #expect(zones.header.contains { $0.text == step.judgment })
    #expect(!zones.header.contains { $0.text == "Verdict" })
    #expect(zones.change.contains { $0.text == "Wire up the canvas refresh." })
    #expect(!zones.change.contains { $0.text == "Verdict" })
    #expect(zones.verification.contains { $0.text == "Verdict" })
    #expect(zones.verification.contains { $0.text == "Gap: guidance hiding after a create still to observe" })
    #expect(!zones.verification.contains { $0.text == step.judgment })
    #expect(zones.blocks(focus: .overview) == LoopPresentation.code(task))
    #expect(zones.blocks(focus: .change) == zones.header + zones.change)
    #expect(zones.blocks(focus: .verification) == zones.header + zones.verification)
    #expect(zones.blocks(focus: .change).filter { $0.text == step.judgment }.count == 1)
    #expect(zones.blocks(focus: .verification).filter { $0.text == step.judgment }.count == 1)
    #expect(!zones.blocks(focus: .change).contains { $0.text == "Verdict" })
    #expect(zones.blocks(focus: .verification).contains { $0.text == "Verdict" })
    #expect(!zones.usesColumns(width: LoopZoneLayout.sideBySideMinimum - 1))
    #expect(zones.usesColumns(width: LoopZoneLayout.sideBySideMinimum))
    #expect(zones.usesColumns(width: 800, focus: .overview))
    #expect(!zones.usesColumns(width: 800, focus: .change))
    #expect(!zones.usesColumns(width: 800, focus: .verification))
  }

  @Test func observationStaysShortOfAcceptance() throws {
    let task = emptyRoomReview()
    let noted = task.recordingObservation("The guidance is still there after a create.")
    #expect(noted.phase == .awaitingReview)
    #expect(noted.acceptance == nil)
    #expect(noted.attempts.count == task.attempts.count)
    #expect(noted.attempts.last?.observation == "The guidance is still there after a create.")
    let step = try #require(LoopStepProjection.current(noted))
    #expect(step.judgment == LoopStepProjection.observationOpen)
    #expect(step.decision == .limitedAccept(limitation: "guidance hiding after a create still to observe"))
    #expect(LoopPresentation.verification(noted, live: nil).contains { $0.text == "Observation: The guidance is still there after a create." })
    #expect(task.recordingObservation("   ") == task)
  }

  @Test func limitedAcceptNamesTheStepReportAndStaysHere() throws {
    let task = emptyRoomReview()
    let step = try #require(LoopStepProjection.current(task))
    let limited = "Accept with limit the step report for attempt 1, plan v1, \(step.codeVersion). Accepting stops at this step and does not start the next one."
    for surface in [
      LoopPresentation.doc(task), LoopPresentation.code(task), LoopPresentation.verification(task, live: nil),
    ] {
      #expect(surface.filter { $0.text == limited }.count == 1)
      #expect(surface.contains { $0.text == "Limit: guidance hiding after a create still to observe" })
    }
    let zones = LoopZoneLayout.split(LoopPresentation.code(task))
    #expect(zones.header.filter { $0.text == limited }.count == 1)
    #expect(!zones.change.contains { $0.text == limited })
    #expect(!zones.verification.contains { $0.text == limited })
    #expect(zones.blocks(focus: .change).filter { $0.text == limited }.count == 1)
    #expect(zones.blocks(focus: .verification).filter { $0.text == limited }.count == 1)
    let noted = task.recordingObservation("The guidance is still there after a create.")
    #expect(noted.acceptance == nil)
    #expect(noted.phase == task.phase)
    #expect(LoopPresentation.code(noted).filter { $0.text == limited }.count == 1)
    let accepted = task.acceptingLimited()
    #expect(accepted.phase == .awaitingReview)
    #expect(accepted.activeStepID == task.activeStepID)
    #expect(accepted.keptSteps.isEmpty)
    #expect(accepted.canOpenNextStep)
    #expect(LoopStepProjection.current(accepted)?.judgment == LoopStepProjection.accepted)
    #expect(LoopStepProjection.current(accepted)?.decision == nil)
    #expect(!LoopPresentation.doc(accepted).contains { $0.text == limited })
    #expect(!LoopPresentation.code(accepted).contains { $0.text == limited })
    #expect(LoopPresentation.code(accepted).contains { $0.text == "Limit: guidance hiding after a create still to observe" })
    #expect(accepted.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID()) != accepted)

    var passed = emptyRoomReview()
    passed.revisions[0].observationGap = nil
    let open = try #require(LoopStepProjection.current(passed))
    let full = "Accept the step report for attempt 1, plan v1, \(open.codeVersion). Accepting stops at this step and does not start the next one."
    #expect(open.decision == .accept)
    #expect(LoopPresentation.doc(passed).filter { $0.text == full }.count == 1)
    #expect(LoopPresentation.code(passed).filter { $0.text == full }.count == 1)
    let taken = passed.accepting()
    #expect(taken.phase == .awaitingReview)
    #expect(taken.activeStepID == passed.activeStepID)
    #expect(taken.canOpenNextStep)
    #expect(LoopStepProjection.current(taken)?.judgment == LoopStepProjection.accepted)
    #expect(!LoopPresentation.doc(taken).contains { $0.text == full })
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
    #expect(record.limitation == "guidance hiding after a create still to observe")
    let step = try #require(LoopStepProjection.current(accepted))
    #expect(step.judgment == LoopStepProjection.accepted)
    #expect(step.decision == nil)
    #expect(accepted.acceptingLimited() == accepted)
    #expect(accepted.recordingObservation("Too late") == accepted)
  }

  @Test func olderAttemptOnALaterStepStaysOnThatStep() throws {
    let first = emptyRoomReview().acceptingLimited()
    var second = first.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    second = second.recordingChange(
      groups: [LoopDiffGroup(title: "Hide", intent: "Hide the guidance after a create.", files: [])],
      snapshot: LoopSnapshot.make(head: "def5678", status: " M Canvas.swift", diff: "created"),
      whileClosed: false
    )
    let retried = second.aimingRetry(prompt: "Recheck the hiding.", id: UUID())
    let latest = LoopSnapshot.make(head: "abc9999", status: " M Canvas.swift", diff: "hidden")
    var started = retried
    started.phase = .awaitingReview
    started.attempts[started.attempts.count - 1].outcome = .recorded
    started.attempts[started.attempts.count - 1].groups = [
      LoopDiffGroup(title: "Hide", intent: "Add the hide-after-create.", files: []),
    ]
    started.attempts[started.attempts.count - 1].checks = [
      LoopCheck(name: "Hide", command: "swift test --filter Hide", exitCode: 0, evidence: "ok", verdict: "Passed", snapshot: latest),
    ]
    started.attempts[started.attempts.count - 1].snapshot = latest
    started.showsChange = true
    started.showsVerification = true
    let browsing = started.selectingAttempt(0)
    let history = try #require(LoopStepProjection.reading(browsing))
    #expect(history.isHistory)
    #expect(history.name == "Check create and hide")
    #expect(history.index == 2)
    #expect(history.headline == "Step 2 / 3 · History · not a pass for attempt 2")
    #expect(history.attemptNumber == 1)
    #expect(history.decision == nil)
    #expect(browsing.activeStepID == started.activeStepID)
    #expect(browsing.selectedAttempt == 0)
    let live = try #require(LoopStepProjection.current(browsing))
    #expect(live.attemptNumber == 2)
    #expect(live.judgment == LoopStepProjection.checksPassed)
    #expect(live.name == "Check create and hide")
    #expect(LoopStepProjection.rows(browsing)[0].status == LoopStepProjection.accepted)
    let code = LoopPresentation.code(browsing).map(\.text)
    #expect(code.contains("Check create and hide"))
    #expect(code.contains(history.judgment))
    #expect(code.contains("Hide the guidance after a create."))
    #expect(!code.contains(LoopStepProjection.checksPassed))
    let accepted = browsing.accepting()
    #expect(accepted.acceptance?.attemptID == started.attempts.last?.id)
    #expect(accepted.selectedAttempt == 0)
    #expect(accepted.keptSteps == started.keptSteps)
  }

  @Test func secondAttemptDoesNotBorrowTheEarlierPass() throws {
    let task = emptyRoomReview()
    let retried = task.aimingRetry(prompt: "Add the workspace count.", id: UUID())
    let nextSnapshot = LoopSnapshot.make(head: "def5678", status: " M Canvas.swift", diff: "workspaceCount == 0")
    var started = retried
    started.phase = .awaitingReview
    started.attempts[started.attempts.count - 1].outcome = .recorded
    started.attempts[started.attempts.count - 1].groups = [
      LoopDiffGroup(title: "Empty state", intent: "Add the workspace-count-is-0 condition.", files: []),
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
    #expect(history.judgment == "History · not a pass for attempt 2")
    #expect(history.attemptNumber == 1)
    #expect(LoopStepProjection.current(browsing)?.judgment == LoopStepProjection.unverifiedChange)
    #expect(LoopStepProjection.current(browsing)?.attemptNumber == 2)
    #expect(LoopPresentation.doc(browsing).contains { $0.text == "Step 1 / 3 · current change is not verified yet" })
    #expect(LoopPresentation.doc(browsing).contains { $0.text == "Viewing attempt 1. The current attempt is 2." })
    let code = LoopPresentation.code(browsing)
    #expect(code.contains { $0.text == history.judgment })
    #expect(code.contains { $0.text == "Viewing attempt 1. The current attempt is 2. This page does not change the current attempt." })
    #expect(code.contains { $0.text == "Empty-state condition test: swift test --filter RoomEmptyGuidance" })
    #expect(!code.contains { $0.text == LoopStepProjection.unverifiedChange })
    #expect(!code.contains { $0.text.hasPrefix("Gap: ") })
    let liveCard = LoopPresentation.code(started).map(\.text)
    let liveChange = try #require(liveCard.firstIndex(of: "Change"))
    let liveVerify = try #require(liveCard.firstIndex(of: "Verification"))
    #expect(liveChange < liveVerify)
    #expect(liveCard[liveChange..<liveVerify].contains("Add the workspace-count-is-0 condition."))
    #expect(liveCard[liveVerify...].contains("No check result for this attempt yet."))
    #expect(!liveCard.contains("Empty-state condition test: swift test --filter RoomEmptyGuidance"))
    #expect(liveCard.filter { $0 == LoopStepProjection.unverifiedChange }.count == 1)
    let liveZones = LoopZoneLayout.split(LoopPresentation.code(started))
    #expect(liveZones.blocks(focus: .overview).map(\.text) == liveCard)
    #expect(liveZones.blocks(focus: .change).contains { $0.text == "Add the workspace-count-is-0 condition." })
    #expect(!liveZones.blocks(focus: .change).contains { $0.text == "No check result for this attempt yet." })
    #expect(!liveZones.blocks(focus: .change).contains { $0.text.contains("RoomEmptyGuidance") })
    #expect(liveZones.blocks(focus: .verification).contains { $0.text == "No check result for this attempt yet." })
    #expect(!liveZones.blocks(focus: .verification).contains { $0.text.contains("RoomEmptyGuidance") })
    #expect(liveZones.blocks(focus: .change).filter { $0.text == LoopStepProjection.unverifiedChange }.count == 1)
    #expect(liveZones.blocks(focus: .verification).filter { $0.text == LoopStepProjection.unverifiedChange }.count == 1)
    #expect(liveZones.usesColumns(width: 800))
    #expect(!liveZones.usesColumns(width: 800, focus: .change))
    #expect(!liveZones.usesColumns(width: 800, focus: .verification))
    let waiting = LoopZoneLayout.split(LoopPresentation.code(retried))
    #expect(!waiting.hasPair)
    #expect(waiting.blocks(focus: .change) == LoopPresentation.code(retried))
    #expect(browsing.acceptingLimited() == browsing)
  }

  @Test func earlierCheckStaysHistoryAndDoesNotCoverTheNewCode() throws {
    let task = emptyRoomReview()
    let retried = task.aimingRetry(prompt: "Add the workspace count.", id: UUID())
    let nextSnapshot = LoopSnapshot.make(head: "def5678", status: " M Canvas.swift", diff: "workspaceCount == 0")
    var started = retried
    started.phase = .awaitingReview
    started.attempts[started.attempts.count - 1].outcome = .recorded
    started.attempts[started.attempts.count - 1].groups = [
      LoopDiffGroup(title: "Empty state", intent: "Add the workspace-count-is-0 condition.", files: []),
    ]
    started.attempts[started.attempts.count - 1].checks = []
    started.attempts[started.attempts.count - 1].snapshot = nextSnapshot
    started.showsChange = true
    let oldLabel = started.attempts[0].snapshot.label
    let prior = "Attempt 1 against \(oldLabel): Empty-state condition test 6 / 6, human observation still open. That record is not evidence that \(nextSnapshot.label) passed."
    let live = LoopPresentation.code(started)
    let zones = LoopZoneLayout.split(live)
    #expect(LoopStepProjection.current(started)?.judgment == LoopStepProjection.unverifiedChange)
    #expect(zones.verification.contains { $0.text == "No check result for this attempt yet." })
    #expect(zones.verification.contains { $0.text == prior })
    #expect(!zones.change.contains { $0.text == prior })
    #expect(!zones.verification.contains { $0.text.contains("RoomEmptyGuidance") })
    #expect(LoopPresentation.verification(started, live: nil).contains { $0.text == prior })
    #expect(!LoopPresentation.doc(started).contains { $0.text == prior })
    let history = LoopPresentation.code(started.selectingAttempt(0))
    #expect(history.contains { $0.text == "Empty-state condition test: swift test --filter RoomEmptyGuidance" })
    #expect(!history.contains { $0.text == prior })
    #expect(history.contains { $0.text == "History · not a pass for attempt 2" })

    var same = retried
    same.phase = .awaitingReview
    same.attempts[same.attempts.count - 1].outcome = .recorded
    same.attempts[same.attempts.count - 1].groups = started.attempts[1].groups
    same.attempts[same.attempts.count - 1].checks = []
    same.showsChange = true
    let sameCard = LoopPresentation.code(same).map(\.text)
    #expect(same.attempts[0].snapshot.fingerprint == same.attempts[1].snapshot.fingerprint)
    #expect(sameCard.contains("No check result for this attempt yet."))
    #expect(!sameCard.contains { $0.contains("evidence of a pass") })

    var failed = started
    failed.attempts[0].checks[0].verdict = "Failed"
    failed.attempts[0].checks[0].exitCode = 1
    let failedLine = "Attempt 1 against \(oldLabel): Empty-state condition test · Failed. That record is not evidence that \(nextSnapshot.label) passed."
    let failedCard = LoopPresentation.code(failed).map(\.text)
    #expect(failedCard.contains(failedLine))
    #expect(!failedCard.contains { $0.contains(LoopStepProjection.observationOpen) })
    #expect(LoopStepProjection.current(failed)?.judgment == LoopStepProjection.unverifiedChange)
  }

  @Test func earlierFailureAcceptanceAndInterruptionStayReadable() throws {
    var failed = emptyRoomReview()
    failed.attempts[0].checks[0].verdict = "Failed"
    failed.attempts[0].checks[0].exitCode = 1
    failed.attempts[0].checks[0].evidence = "Guidance still there"
    let failedRetry = failed.aimingRetry(prompt: "The hide condition is wrong.", id: UUID())
    var failedNext = failedRetry
    failedNext.phase = .awaitingReview
    failedNext.attempts[failedNext.attempts.count - 1].outcome = .recorded
    failedNext.attempts[failedNext.attempts.count - 1].checks = []
    failedNext.attempts[failedNext.attempts.count - 1].groups = [
      LoopDiffGroup(title: "Empty state", intent: "Add the workspace-count-is-0 condition.", files: []),
    ]
    failedNext.attempts[failedNext.attempts.count - 1].snapshot = LoopSnapshot.make(
      head: "def5678", status: " M Canvas.swift", diff: "workspaceCount == 0"
    )
    failedNext.showsChange = true
    let failedHistory = LoopPresentation.code(failedNext.selectingAttempt(0)).map(\.text)
    #expect(failedHistory.contains("This attempt was rejected."))
    #expect(failedHistory.contains("Empty-state condition test: swift test --filter RoomEmptyGuidance"))
    #expect(failedHistory.contains { $0.contains("Guidance still there") })
    #expect(failedHistory.contains("Wire up the canvas refresh."))
    #expect(failedHistory.contains("History · not a pass for attempt 2"))
    #expect(LoopStepProjection.current(failedNext)?.judgment == LoopStepProjection.unverifiedChange)
    #expect(!LoopPresentation.code(failedNext).map(\.text).contains { $0.contains("Guidance still there") })
    #expect(failedNext.selectingAttempt(0).phase == failedNext.phase)
    #expect(failedNext.selectingAttempt(0).accepting() == failedNext.selectingAttempt(0))

    let accepted = emptyRoomReview().acceptingLimited()
    let acceptedRetry = accepted.aimingRetry(prompt: "Add one more spot.", id: UUID())
    var acceptedNext = acceptedRetry
    acceptedNext.phase = .awaitingReview
    acceptedNext.attempts[acceptedNext.attempts.count - 1].outcome = .recorded
    acceptedNext.attempts[acceptedNext.attempts.count - 1].checks = []
    acceptedNext.attempts[acceptedNext.attempts.count - 1].groups = failedNext.attempts[1].groups
    acceptedNext.attempts[acceptedNext.attempts.count - 1].snapshot = failedNext.attempts[1].snapshot
    acceptedNext.showsChange = true
    let acceptedHistory = LoopPresentation.code(acceptedNext.selectingAttempt(0)).map(\.text)
    #expect(acceptedHistory.contains("Accepted · not a pass for attempt 2"))
    #expect(acceptedHistory.contains("The user accepted this result."))
    #expect(acceptedHistory.contains("Limit: guidance hiding after a create still to observe"))
    #expect(acceptedHistory.contains("Empty-state condition test: swift test --filter RoomEmptyGuidance"))
    #expect(acceptedHistory.contains("Wire up the canvas refresh."))
    #expect(!acceptedHistory.contains("This attempt was rejected."))
    #expect(!acceptedHistory.contains { $0.hasPrefix("Gap: ") })
    let browsing = acceptedNext.selectingAttempt(0)
    #expect(LoopPresentation.doc(browsing).contains { $0.text == "Step 1 / 3 · current change is not verified yet" })
    #expect(LoopPresentation.doc(browsing).contains { $0.text == "Viewing attempt 1. The current attempt is 2." })
    #expect(browsing.accepting() == browsing)
    #expect(browsing.acceptance == acceptedNext.acceptance)
    #expect(LoopStepProjection.current(browsing)?.attemptNumber == 2)

    var interrupted = emptyRoomReview()
    interrupted.attempts[0].checks = [
      LoopCheck(
        name: "Empty-state condition test", command: "swift test --filter RoomEmptyGuidance", exitCode: nil,
        evidence: "The check was cancelled, so there is no reliable exit status.", verdict: "Result unknown", snapshot: interrupted.snapshot
      ),
    ]
    let interruptedCard = LoopPresentation.code(interrupted).map(\.text)
    let interruptedVerification = LoopPresentation.verification(interrupted, live: nil).map(\.text)
    for surface in [interruptedCard, interruptedVerification] {
      #expect(surface.contains { $0.contains("The check was cancelled, so there is no reliable exit status.") })
      #expect(surface.contains { $0.contains("Result unknown") })
      #expect(surface.contains("Empty-state condition test: swift test --filter RoomEmptyGuidance"))
      #expect(!surface.contains("No check result for this attempt yet."))
      #expect(!surface.contains { $0.contains("recorded checks passed") })
      #expect(!surface.contains { $0.contains("a check failed or did not finish") })
    }
    let interruptedStep = try #require(LoopStepProjection.current(interrupted))
    #expect(interruptedStep.judgment == LoopStepProjection.unverifiedChange)
    #expect(interruptedStep.decision == nil)
    #expect(interrupted.accepting() == interrupted)
    var pending = emptyRoomReview()
    pending.attempts[0].checks = [
      LoopCheck(
        name: "Behavior check", command: "Not specified yet", exitCode: nil,
        evidence: "No behavior check has run for this step yet.", verdict: "Not run"
      ),
    ]
    let pendingCard = LoopPresentation.code(pending).map(\.text)
    #expect(pendingCard.contains("No check result for this attempt yet."))
    #expect(!pendingCard.contains { $0.contains("Not specified yet") })
    #expect(!pendingCard.contains { $0.contains("Result unknown") })
    let kept = interrupted.aimingRetry(prompt: "Check once more.", id: UUID())
    var resumed = kept
    resumed.phase = .awaitingReview
    resumed.attempts[resumed.attempts.count - 1].outcome = .recorded
    resumed.attempts[resumed.attempts.count - 1].checks = []
    resumed.attempts[resumed.attempts.count - 1].groups = failedNext.attempts[1].groups
    resumed.showsChange = true
    let resumedHistory = LoopPresentation.code(resumed.selectingAttempt(0)).map(\.text)
    #expect(resumedHistory.contains { $0.contains("The check was cancelled, so there is no reliable exit status.") })
    #expect(resumed.attempts[0].checks.map(\.verdict) == ["Result unknown"])
    #expect(LoopStepProjection.current(resumed)?.judgment == LoopStepProjection.unverifiedChange)
    #expect(!LoopPresentation.code(resumed).map(\.text).contains { $0.contains("Check cancelled") })
  }

  @Test func pinAndFoldOnlyChangeHowAnAcceptedStepIsShown() throws {
    let accepted = emptyRoomReview().acceptingLimited()
    let before = accepted.acceptance
    let record = try #require(LoopStepProjection.current(accepted))
    #expect(record.judgment == LoopStepProjection.accepted)
    #expect(record.displayMark == nil)
    let pinned = record.marked(LoopDisplay(pinned: true, folded: false))
    #expect(pinned.judgment == LoopStepProjection.accepted)
    #expect(pinned.visibleJudgment == "Accepted · pinned")
    #expect(pinned.headline == "Step 1 / 3 · Accepted · pinned")
    let display = LoopDisplay(pinned: true, folded: true)
    let doc = LoopPresentation.doc(accepted, display: display).map(\.text)
    #expect(doc.contains("Step 1 / 3 · Accepted · pinned"))
    #expect(doc.contains("Output folded away · the record is still in the complete plan"))
    #expect(LoopPresentation.code(accepted, display: display).contains { $0.text == "Accepted · pinned" })
    #expect(LoopPresentation.code(accepted, display: display).contains { $0.text == "The user accepted this result." })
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
    #expect(rows.map(\.name) == ["Wire up the empty canvas state", "Check create and hide", "Finish the full regression"])
    #expect(rows.map(\.status) == [
      LoopStepProjection.observationOpen, LoopStepProjection.notStarted, LoopStepProjection.notStarted,
    ])
    #expect(rows[0].id == task.id)
    #expect(rows[0].isPointer)
    #expect(rows[0].hasOutput)
    #expect(rows[1].hasOutput == false)
    #expect(LoopStepProjection.rows(task).map(\.id) == rows.map(\.id))
    let doc = LoopPresentation.doc(task).map(\.text)
    #expect(doc.contains("1. Wire up the empty canvas state · human observation still open"))
    #expect(doc.contains("2. Check create and hide · Not started"))
    #expect(doc.contains("Steps that have not started have no output."))

    let pinned = LoopStepProjection.rows(
      task.acceptingLimited(), display: LoopDisplay(pinned: true, folded: true)
    )
    #expect(pinned[0].status == "Accepted · pinned")
    #expect(pinned[0].hasOutput)
    #expect(pinned[1].status == LoopStepProjection.notStarted)
    #expect(pinned[1].id == rows[1].id)

    let rewritten = task.writingPlan(
      understanding: "The step name did not change.", acceptance: "Acceptance did not change.", stepTitle: "Wire up the empty canvas state",
      steps: ["Wire up the empty canvas state", "Check create and hide", "Finish the full regression"]
    )
    let kept = LoopStepProjection.rows(rewritten)
    #expect(kept.map(\.id) == rows.map(\.id))
    #expect(kept[0].status == LoopStepProjection.recheck)
    #expect(kept[0].isPointer)
    #expect(kept[1].isPointer == false)

    let adopted = task.writingPlan(
      understanding: "The restore boundary needs its own step.", acceptance: "The guidance comes back after the room is restored.", stepTitle: "Add the room-restore boundary",
      steps: ["Add the room-restore boundary", "Wire up the empty canvas state", "Check create and hide", "Finish the full regression"]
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
      understanding: "Drop this step for now.", acceptance: "The remaining steps count separately.", stepTitle: "Check create and hide",
      steps: ["Check create and hide", "Finish the full regression"]
    ))
    let historical = try #require(removed.first { !$0.placed })
    #expect(historical.id == task.id)
    #expect(historical.status == LoopStepProjection.removedAccepted)
    #expect(historical.isPointer)
    #expect(historical.hasOutput)
    #expect(historical.line == "was 1. Wire up the empty canvas state · Accepted · removed")
    #expect(removed.filter(\.placed).allSatisfy { !$0.isPointer && !$0.hasOutput })
  }

  @Test func adoptingAPlanWhileOnALaterStepKeepsThatPointer() throws {
    let first = emptyRoomReview().acceptingLimited()
    var second = first.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    second = second.recordingChange(
      groups: [LoopDiffGroup(title: "Hide", intent: "Hide the guidance after a create.", files: [])],
      snapshot: LoopSnapshot.make(head: "def5678", status: " M Canvas.swift", diff: "created"),
      whileClosed: false
    )
    let pointer = second.activeStepID
    let adopted = second.writingPlan(
      understanding: "The restore boundary needs its own step.", acceptance: "The guidance comes back after the room is restored.", stepTitle: "Add the room-restore boundary",
      steps: ["Add the room-restore boundary", "Wire up the empty canvas state", "Check create and hide", "Finish the full regression"]
    )
    #expect(adopted.phase == .paused)
    #expect(adopted.activeStepID == pointer)
    #expect(adopted.revision?.stepTitle == "Check create and hide")
    #expect(adopted.failure == "Plan adopted; the loop stays paused. The unused implementation permit was revoked. The current step is still “Check create and hide”.")
    let rows = LoopStepProjection.rows(adopted)
    #expect(rows.first { $0.name == "Add the room-restore boundary" }?.status == LoopStepProjection.insertedNotStarted)
    #expect(rows.first { $0.name == "Wire up the empty canvas state" }?.status == LoopStepProjection.accepted)
    #expect(rows.first { $0.name == "Wire up the empty canvas state" }?.isPointer == false)
    #expect(rows.first { $0.isPointer }?.name == "Check create and hide")
    #expect(rows.first { $0.isPointer }?.status == LoopStepProjection.recheck)
    #expect(adopted.keptSteps == second.keptSteps)
    #expect(adopted.canOpenNextStep == false)
    #expect(adopted.reusingRecord().phase == .paused)
  }

  @Test func adoptingAPlanPausesAndKeepsTheCurrentStep() throws {
    let task = emptyRoomReview()
    let adopted = task.writingPlan(
      understanding: "The restore boundary needs its own step.", acceptance: "The guidance comes back after the room is restored.", stepTitle: "Add the room-restore boundary",
      steps: ["Add the room-restore boundary", "Wire up the empty canvas state", "Check create and hide", "Finish the full regression"]
    )
    #expect(adopted.phase == .paused)
    #expect(adopted.attempts.count == task.attempts.count)
    #expect(adopted.acceptance == nil)
    #expect(adopted.revision?.stepTitle == "Wire up the empty canvas state")
    let steps = try #require(adopted.revision?.planSteps)
    #expect(steps.map(\.name) == ["Add the room-restore boundary", "Wire up the empty canvas state", "Check create and hide", "Finish the full regression"])
    #expect(steps[0].relation == .inserted)
    #expect(steps[1].id == task.id)
    #expect(steps[1].relation == .carried)
    let step = try #require(LoopStepProjection.current(adopted))
    #expect(step.judgment == LoopStepProjection.recheck)
    #expect(step.headline == "Step 2 / 4 · recorded result to recheck")
    #expect(step.decision == nil)
    #expect(step.planVersion == 1)
    #expect(step.name == "Wire up the empty canvas state")
    let doc = LoopPresentation.doc(adopted).map(\.text).joined(separator: "\n")
    #expect(doc.contains("Add the room-restore boundary · Not started · added in this revision"))
    #expect(doc.contains("The current step is still “Wire up the empty canvas state”"))
    #expect(doc.contains("Reusing the record only checks it; it does not restore permission to write code."))
    #expect(adopted.acceptingLimited() == adopted)
  }

  @Test func reusingARecordStaysPaused() throws {
    let adopted = emptyRoomReview().writingPlan(
      understanding: "The restore boundary needs its own step.", acceptance: "The guidance comes back after the room is restored.", stepTitle: "Add the room-restore boundary",
      steps: ["Add the room-restore boundary", "Wire up the empty canvas state", "Check create and hide", "Finish the full regression"]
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
    #expect(step.headline == "Step 2 / 4 · human observation still open")
    #expect(step.name == "Wire up the empty canvas state")
    let doc = LoopPresentation.doc(kept).map(\.text).joined(separator: "\n")
    #expect(doc.contains("The record was reused. Permission to write code was not restored."))
    #expect(doc.contains("Add the room-restore boundary · Not started · added in this revision"))
    #expect(kept.reusingRecord() == kept)
  }

  @Test func removingTheCurrentStepKeepsItsOutput() throws {
    let accepted = emptyRoomReview().acceptingLimited()
    let adopted = accepted.writingPlan(
      understanding: "Drop this step for now.", acceptance: "The remaining steps count separately.", stepTitle: "Check create and hide",
      steps: ["Check create and hide", "Finish the full regression"]
    )
    #expect(adopted.phase == .paused)
    #expect(adopted.revision?.stepTitle == "Wire up the empty canvas state")
    let removed = try #require(adopted.revision?.removedSteps)
    #expect(removed.map(\.name) == ["Wire up the empty canvas state"])
    #expect(removed[0].id == accepted.id)
    #expect(removed[0].formerNumber == 1)
    let step = try #require(LoopStepProjection.current(adopted))
    #expect(step.judgment == LoopStepProjection.removedAccepted)
    #expect(step.headline == "was 1 · Accepted · removed")
    #expect(step.decision == nil)
    #expect(step.attemptID == accepted.attempts[0].id)
    let doc = LoopPresentation.doc(adopted).map(\.text).joined(separator: "\n")
    #expect(doc.contains("Removed from the current plan"))
    #expect(doc.contains("was 1. Wire up the empty canvas state"))
    #expect(doc.contains("1. Check create and hide"))
    #expect(adopted.showsChange)
    #expect(adopted.acceptingLimited() == adopted)
  }

  @Test func changeWithoutAPassingCheckIsUnverified() throws {
    var task = emptyRoomReview()
    task.attempts[0].checks = []
    let step = try #require(LoopStepProjection.current(task))
    #expect(step.judgment == LoopStepProjection.unverifiedChange)
    #expect(step.headline == "Step 1 / 3 · current change is not verified yet")
    #expect(step.decision == nil)
    #expect(task.acceptingLimited() == task)
  }

  @Test func gapIsRequiredBeforeTheSharedJudgment() {
    var task = emptyRoomReview()
    task.revisions[0].observationGap = nil
    #expect(LoopStepProjection.current(task)?.judgment == LoopStepProjection.checksPassed)
    let text = LoopPresentation.doc(task).map(\.text).joined(separator: "\n")
    #expect(!text.contains("human observation still open"))
    task.attempts[0].checks[0].verdict = "Failed"
    task.attempts[0].checks[0].exitCode = 1
    task.revisions[0].observationGap = "guidance hiding after a create still to observe"
    #expect(LoopStepProjection.current(task) == nil)
  }

  @Test func lateCheckStaysOnTheOriginalAttempt() throws {
    var paused = emptyRoomReview()
    paused.pause("Loop is off and the current turn has stopped. Existing changes are kept.")
    paused.recordedWhileClosed = true
    let generic = "One record arrived after the loop was closed."
    #expect(LoopPresentation.doc(paused).contains { $0.text == generic })
    let command = "swift test --filter RoomEmptyGuidance"
    let closedLine = "Check \(command) returned after the loop closed; owner attempt 1, goal still paused."
    #expect(paused.recordingCheck(
      command: "missing", exitCode: 0, evidence: "", verdict: "Passed", whileClosed: false, attemptID: UUID()
    ) == paused)
    let returned = paused.recordingCheck(
      command: command, exitCode: 0, evidence: "6 / 6", verdict: "Passed", whileClosed: true
    )
    #expect(returned.phase == .paused)
    #expect(returned.recordedWhileClosed)
    #expect(returned.selectedAttempt == paused.selectedAttempt)
    #expect(returned.attempts[0].checks.last?.arrival == .closed)
    #expect(LoopStepProjection.current(returned)?.decision == nil)
    #expect(returned.accepting() == returned)
    let closedDoc = LoopPresentation.doc(returned).map(\.text)
    let closedCode = LoopPresentation.code(returned).map(\.text)
    #expect(closedDoc.contains(closedLine))
    #expect(closedCode.contains(closedLine))
    #expect(!closedDoc.contains(generic))
    #expect(!closedCode.contains(generic))

    let review = emptyRoomReview()
    let retried = review.aimingRetry(prompt: "Add the workspace count.", id: UUID())
    let base = try #require(retried.attempts.last).snapshot
    var started = retried.recordingChange(
      groups: [LoopDiffGroup(title: "Empty state", intent: "Add the workspace-count-is-0 condition.", files: [])],
      snapshot: base, whileClosed: false
    )
    started.phase = .awaitingReview
    started.attempts[started.attempts.count - 1].checks = []
    started.showsVerification = false
    let lateCommand = "swift test --filter LateRoomEmpty"
    let later = started.recordingCheck(
      command: lateCommand, exitCode: 0, evidence: "ok", verdict: "Passed", whileClosed: false,
      attemptID: started.attempts[0].id
    )
    #expect(later.phase == .awaitingReview)
    #expect(later.selectedAttempt == started.attempts.count - 1)
    #expect(later.showsVerification == false)
    #expect(later.attempts[1].checks.isEmpty)
    #expect(!later.attempts[1].checks.contains { $0.command == lateCommand })
    #expect(later.attempts[0].checks.contains { $0.command == lateCommand && $0.arrival == .later && $0.verdict == "Passed" })
    #expect(LoopStepProjection.current(later)?.judgment == LoopStepProjection.unverifiedChange)
    let laterLine = "Check \(lateCommand) arrived late; owner attempt 1. The current attempt does not change."
    let laterDoc = LoopPresentation.doc(later).map(\.text)
    #expect(laterDoc.contains(laterLine))
    #expect(!laterDoc.contains { $0.contains("returned after the loop closed") })
    let liveCard = LoopPresentation.code(later).map(\.text)
    #expect(!liveCard.contains { $0.contains("arrived late") })
    #expect(!liveCard.contains { $0.contains(lateCommand) })
    #expect(!liveCard.contains(LoopStepProjection.checksPassed))
    let earlierCard = LoopPresentation.code(later.selectingAttempt(0)).map(\.text)
    #expect(earlierCard.contains { $0.contains(lateCommand) })
    #expect(earlierCard.contains(laterLine))

    let accepted = emptyRoomReview().acceptingLimited()
    let opened = accepted.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    let keptID = try #require(opened.keptSteps.first?.attempts.first).id
    let kept = opened.recordingCheck(
      command: command, exitCode: 0, evidence: "late", verdict: "Passed", whileClosed: false, attemptID: keptID
    )
    #expect(kept.phase == .planReady)
    #expect(kept.activeStepID == opened.activeStepID)
    #expect(kept.selectedAttempt == opened.selectedAttempt)
    #expect(kept.acceptance == nil)
    #expect(kept.showsChange == false)
    #expect(kept.showsVerification == false)
    #expect(kept.attempts.last?.checks.isEmpty == true)
    #expect(kept.keptSteps.count == 1)
    #expect(kept.keptSteps[0].showsVerification)
    #expect(kept.keptSteps[0].acceptance == opened.keptSteps[0].acceptance)
    #expect(kept.keptSteps[0].attempts[0].checks.contains { $0.command == command && $0.arrival == .later })
    let rows = LoopStepProjection.rows(kept)
    #expect(rows[0].status == LoopStepProjection.accepted)
    #expect(rows[1].status == LoopStepProjection.notStarted)
    #expect(rows[1].isPointer)
    let keptLine = "Check \(command) arrived late; owner attempt 1 of “Wire up the empty canvas state”. The current attempt does not change."
    #expect(LoopPresentation.doc(kept).contains { $0.text == keptLine })
    let liveNext = LoopPresentation.code(kept).map(\.text)
    #expect(!liveNext.contains(LoopStepProjection.checksPassed))
    #expect(!liveNext.contains { $0.contains("arrived late") })
    let keptCard = LoopPresentation.code(kept.showing(kept.keptSteps[0])).map(\.text)
    #expect(keptCard.contains { $0.contains(command) })
    #expect(keptCard.contains { $0.contains("arrived late") && $0.contains("The current attempt does not change.") })

    var closedAfter = opened
    closedAfter.pause("Closed")
    let closedKept = closedAfter.recordingCheck(
      command: command, exitCode: 0, evidence: "late", verdict: "Passed", whileClosed: true, attemptID: keptID
    )
    let closedKeptLine = "Check \(command) returned after the loop closed; owner attempt 1 of “Wire up the empty canvas state”, goal still paused. The current attempt does not change."
    #expect(closedKept.phase == .paused)
    #expect(closedKept.showsVerification == false)
    #expect(closedKept.activeStepID == opened.activeStepID)
    #expect(closedKept.recordedWhileClosed)
    #expect(LoopPresentation.doc(closedKept).contains { $0.text == closedKeptLine })
    #expect(!LoopPresentation.doc(closedKept).contains { $0.text == generic })

    let bare = #"{"name":"Behavior check","command":"swift test","evidence":"ok","verdict":"Passed"}"#
    let decoded = try JSONDecoder().decode(LoopCheck.self, from: Data(bare.utf8))
    #expect(decoded.arrival == .recorded)
    #expect(decoded.exitCode == nil)
    #expect(decoded.snapshot == nil)
    let again = try JSONDecoder().decode(LoopCheck.self, from: JSONEncoder().encode(decoded))
    #expect(again == decoded)
  }

  @Test func aProblemOnAnEarlierStepStopsLaterWorkAndKeepsTheOldAcceptance() throws {
    let accepted = emptyRoomReview().acceptingLimited()
    let opened = accepted.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    let first = try #require(opened.keptSteps.first)
    let issueID = UUID()
    let reported = opened.reportingIssue(
      "Step one treats data that has not loaded yet as an empty room.", onStep: first.stepID, id: issueID
    )
    #expect(reported.phase == .paused)
    #expect(reported.issues.count == 1)
    let issue = try #require(reported.issues.first)
    #expect(issue.id == issueID)
    #expect(issue.stepID == first.stepID)
    #expect(issue.status == .reported)
    #expect(issue.attemptID == first.attempts[first.selectedAttempt].id)
    #expect(issue.affectedStepIDs == Array(LoopStepProjection.rows(opened).dropFirst().map(\.id)))
    #expect(issue.assumedSerialDependency)
    #expect(reported.keptSteps.first?.acceptance == first.acceptance)
    #expect(reported.keptSteps.first?.attempts == first.attempts)
    let rows = LoopStepProjection.rows(reported)
    #expect(rows[0].status == "Accepted · problem reported")
    #expect(rows[1].status == LoopStepProjection.dependencyReview)
    #expect(rows[2].status == LoopStepProjection.dependencyReview)
    let live = try #require(LoopStepProjection.current(reported))
    #expect(live.judgment == LoopStepProjection.dependencyReview)
    #expect(live.decision == nil)
    #expect(live.issue == nil)
    #expect(live.dependencyIssue?.id == issueID)
    #expect(!reported.canOpenNextStep)
    #expect(reported.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID()) == reported)
    let doc = LoopPresentation.doc(reported).map(\.text)
    #expect(doc.contains("Problems"))
    #expect(doc.contains(issue.text))
    #expect(doc.contains { $0.contains("affects Check create and hide, Finish the full regression") })
    #expect(doc.contains { $0.contains("No explicit dependencies were recorded") })
    #expect(doc.contains { $0.contains("Impact follows the serial assumption") })
    #expect(doc.contains { $0.contains("No new work will be dispatched") })

    let reading = reported.showing(reported.keptSteps[0])
    let keptStep = try #require(LoopStepProjection.current(reading))
    #expect(keptStep.judgment == LoopStepProjection.issueReported)
    #expect(keptStep.decision == nil)
    #expect(keptStep.issue?.id == issueID)
    let code = LoopPresentation.code(reading).map(\.text)
    #expect(code.contains("Reported problem: \(issue.text)"))
    #expect(code.contains("The user accepted this result."))
  }

  @Test func deferringAKnownProblemKeepsTheWordsAndDoesNotResolveIt() throws {
    let task = emptyRoomReview().acceptingLimited()
    let reported = task.reportingIssue("The hide step still shows after a create.", onStep: task.id, id: UUID())
    #expect(reported.phase == .paused)
    let id = try #require(reported.issues.first?.id)
    let deferred = reported.deferringIssue(id)
    #expect(deferred.phase == .awaitingReview)
    #expect(deferred.issues.first?.status == .deferred)
    #expect(deferred.unresolvedIssues.isEmpty)
    #expect(deferred.failure?.contains("It is not resolved.") == true)
    #expect(deferred.canOpenNextStep)
    #expect(deferred.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID()) != deferred)
    #expect(deferred.phase == .awaitingReview)
    let doc = LoopPresentation.doc(deferred).map(\.text)
    #expect(doc.contains("Continuing with a known problem: The hide step still shows after a create. It is not resolved."))
    #expect(!doc.contains("Resolved"))
    #expect(LoopStepProjection.rows(deferred)[0].status == LoopStepProjection.accepted)
    #expect(deferred.reportingIssue("The hide step still shows after a create.", onStep: task.id) == deferred)
  }

  @Test func explicitDependenciesNarrowTheImpactAndLeaveAnIndependentStepAlone() throws {
    let base = emptyRoomReview()
    let planned = base.writingPlan(
      understanding: "Four steps with recorded dependencies.",
      acceptance: "The same empty-room behavior, checked in order.",
      stepTitle: "Wire up the empty canvas state",
      steps: [
        "Wire up the empty canvas state", "Check create and hide",
        "Independent tooltip", "Finish the full regression",
      ],
      dependencies: [[], [1], [], [2]]
    )
    let revision = try #require(planned.adoptedPlan)
    #expect(revision.dependencyPolicy == .explicit)
    let steps = try #require(revision.planSteps)
    #expect(steps.count == 4)
    #expect(steps[0].dependsOn.isEmpty)
    #expect(steps[1].dependsOn == [steps[0].id])
    #expect(steps[2].dependsOn.isEmpty)
    #expect(steps[3].dependsOn == [steps[1].id])
    #expect(LoopPresentation.doc(planned).contains {
      $0.text == "“Check create and hide” depends on “Wire up the empty canvas state”."
    })

    let reported = planned.reportingIssue(
      "Step one treats loading as empty.", onStep: steps[0].id, id: UUID()
    )
    let issue = try #require(reported.issues.first)
    #expect(issue.affectedStepIDs == [steps[1].id, steps[3].id])
    #expect(!issue.assumedSerialDependency)
    let rows = LoopStepProjection.rows(reported)
    #expect(rows[0].isPointer)
    #expect(rows[1].status == LoopStepProjection.dependencyReview)
    #expect(rows[2].status != LoopStepProjection.dependencyReview)
    #expect(rows[3].status == LoopStepProjection.dependencyReview)
    #expect(LoopPresentation.doc(reported).contains { $0.text == "Dependencies were recorded." })
  }

  @Test func invalidDependencyReferencesAreDropped() throws {
    let base = emptyRoomReview()
    let planned = base.writingPlan(
      understanding: "A plan with invalid references.",
      acceptance: "Nothing pretends to depend on an unknown step.",
      stepTitle: "Wire up the empty canvas state",
      steps: ["Wire up the empty canvas state", "Check create and hide"],
      dependencies: [[0], [99]]
    )
    let revision = try #require(planned.adoptedPlan)
    #expect(revision.dependencyPolicy == .explicit)
    let steps = try #require(revision.planSteps)
    #expect(steps.allSatisfy { $0.dependsOn.isEmpty })
    #expect(LoopPresentation.doc(planned).contains {
      $0.text == "Dependencies were recorded: no step depends on another."
    })
  }

  @Test func adoptingANewPlanRecalculatesTheReportedImpact() throws {
    let accepted = emptyRoomReview().acceptingLimited()
    let opened = accepted.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    let first = try #require(opened.keptSteps.first)
    let reported = opened.reportingIssue("The empty check is wrong.", onStep: first.stepID, id: UUID())
    #expect(reported.issues.first?.affectedStepIDs.count == 2)
    let revised = reported.writingPlan(
      understanding: "Add one more check before the regression.",
      acceptance: "Same behavior, with the new check recorded.",
      stepTitle: "Wire up the empty canvas state",
      steps: [
        "Wire up the empty canvas state", "Check create and hide", "Check the loading state",
        "Finish the full regression",
      ]
    )
    let issue = try #require(revised.issues.first)
    #expect(issue.planRevision == 0)
    #expect(issue.affectedStepIDs.count == 3)
    let third = LoopStepProjection.rows(revised)[2].id
    #expect(issue.affectedStepIDs.contains(third))
    #expect(revised.blockingIssue(affecting: third)?.id == issue.id)
  }

  @Test func aProblemOnTheCurrentStepCannotBeAccepted() throws {
    let task = emptyRoomReview()
    let reported = task.reportingIssue("The guidance is wrong.", onStep: task.activeStepID, id: UUID())
    #expect(reported.phase == .paused)
    #expect(reported.issues.first?.attemptID == task.attempts.last?.id)
    let live = try #require(LoopStepProjection.current(reported))
    #expect(live.judgment == LoopStepProjection.issueReported)
    #expect(live.decision == nil)
    #expect(reported.accepting() == reported)
    #expect(reported.acceptingLimited() == reported)
    let data = try JSONEncoder().encode(reported)
    let decoded = try JSONDecoder().decode(LoopTask.self, from: data)
    #expect(decoded == reported)
    #expect(decoded.issues.first?.text == "The guidance is wrong.")
    var object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
    object.removeValue(forKey: "issues")
    let legacy = try JSONSerialization.data(withJSONObject: object)
    #expect(try JSONDecoder().decode(LoopTask.self, from: legacy).issues.isEmpty)
  }

  @Test func aRepairWarnsWhenItSharesFilesWithALaterStep() throws {
    let first = emptyRoomReview().acceptingLimited()
    var second = first.openingNextStep(
      codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID()
    )
    let snapshot = LoopSnapshot.make(head: "def5678", status: " M Canvas.swift", diff: "changed")
    second = second.recordingChange(
      groups: [LoopDiffGroup(
        title: "Canvas", intent: "Change the canvas.",
        files: [LoopDiffFile(path: "Sources/Canvas.swift", patch: "+later", noise: false)]
      )],
      snapshot: snapshot, whileClosed: false
    )
    second = second.recordingCheck(
      command: "swift test", exitCode: 0, evidence: "passed", verdict: "Passed",
      whileClosed: false
    )
    second.phase = .awaitingReview
    let acceptedSecond = second.accepting()
    let reported = acceptedSecond.reportingIssue(
      "The first step is wrong.", onStep: first.id, id: UUID()
    )
    let repairing = reported.startingRepair(
      issueID: try #require(reported.issues.first).id,
      attemptID: UUID(), snapshot: snapshot
    )
    let repaired = repairing.recordingChange(
      groups: [LoopDiffGroup(
        title: "Repair", intent: "Repair the same file.",
        files: [LoopDiffFile(path: "Sources/Canvas.swift", patch: "+repair", noise: false)]
      )],
      snapshot: snapshot, whileClosed: false
    )
    #expect(repaired.repairConflictStepIDs == [acceptedSecond.activeStepID])
    #expect(LoopPresentation.doc(repaired).contains {
      $0.text.contains("File overlap with “Check create and hide”")
    })
  }

  @Test func aRepairReturnsToTheLaterStepAndMarksItsEvidenceForRecheck() throws {
    let first = emptyRoomReview().acceptingLimited()
    let secondCode = UUID()
    let secondVerify = UUID()
    var second = first.openingNextStep(
      codeTileID: secondCode, verificationTileID: secondVerify, attemptID: UUID()
    )
    let secondSnapshot = LoopSnapshot.make(
      head: "def5678", status: " M Canvas.swift", diff: "hide after create"
    )
    second = second.recordingChange(
      groups: [LoopDiffGroup(title: "Hide", intent: "Hide the guidance.", files: [])],
      snapshot: secondSnapshot, whileClosed: false
    )
    second = second.recordingCheck(
      command: "swift test --filter Hide", exitCode: 0, evidence: "hide passed",
      verdict: "Passed", whileClosed: false
    )
    second.phase = .awaitingReview
    let acceptedSecond = second.accepting()
    #expect(acceptedSecond.acceptance != nil)
    #expect(acceptedSecond.canOpenNextStep)
    let issueID = UUID()
    let reported = acceptedSecond.reportingIssue(
      "Step one treats data that has not loaded yet as an empty room.", onStep: first.id, id: issueID
    )
    #expect(reported.phase == .paused)
    let repairAttempt = UUID()
    let repairSnapshot = LoopSnapshot.make(
      head: "abc9999", status: " M Canvas.swift", diff: "loading is not empty"
    )
    let repairing = reported.startingRepair(
      issueID: issueID, attemptID: repairAttempt, snapshot: repairSnapshot
    )
    #expect(repairing.repair?.kind == .repair)
    #expect(repairing.phase == .implementing)
    #expect(repairing.activeStepID == first.id)
    #expect(repairing.repair?.returnStepID == acceptedSecond.activeStepID)
    #expect(repairing.repair?.suspendedStep?.stepID == acceptedSecond.activeStepID)
    #expect(repairing.attempts.last?.repairIssueID == issueID)
    #expect(repairing.issues.first?.status == .repairNeeded)
    #expect(!repairing.keptSteps.contains { $0.stepID == first.id })
    #expect(repairing.codeTileID == acceptedSecond.keptSteps[0].codeTileID)
    #expect(repairing.outputTargets.contains { $0.stepID == acceptedSecond.activeStepID })
    #expect(!repairing.canOpenNextStep)
    let repairRows = LoopStepProjection.rows(repairing)
    #expect(repairRows[0].status == "repairing · current code")
    #expect(repairRows[0].hasOutput)
    #expect(LoopPresentation.doc(repairing).contains {
      $0.text == "Repairing “Wire up the empty canvas state” on the current code. Accepted steps are not redone."
    })
    let encoded = try JSONEncoder().encode(repairing)
    #expect(try JSONDecoder().decode(LoopTask.self, from: encoded) == repairing)

    var repaired = repairing.recordingChange(
      groups: [LoopDiffGroup(title: "Loading", intent: "Separate loading from empty.", files: [])],
      snapshot: repairSnapshot, whileClosed: false
    )
    repaired = repaired.recordingCheck(
      command: "swift test --filter Loading", exitCode: 0, evidence: "loading passed",
      verdict: "Passed", whileClosed: false
    )
    repaired.phase = .awaitingReview
    let live = try #require(LoopStepProjection.current(repaired))
    #expect(live.issue == nil)
    #expect(live.decision != nil)
    let acceptedRepair = repaired.acceptingLimited()
    #expect(acceptedRepair.repair == nil)
    #expect(acceptedRepair.activeStepID == acceptedSecond.activeStepID)
    #expect(acceptedRepair.phase == .paused)
    #expect(acceptedRepair.issues.first?.status == .resolved)
    #expect(acceptedRepair.issues.first?.repairAttemptID == repairAttempt)
    #expect(acceptedRepair.recheckStepIDs == [acceptedSecond.activeStepID])
    #expect(acceptedRepair.keptSteps.contains { $0.stepID == first.id })
    #expect(!acceptedRepair.canOpenNextStep)
    #expect(LoopStepProjection.current(acceptedRepair)?.judgment == LoopStepProjection.recheckPending)
    #expect(try JSONDecoder().decode(LoopTask.self, from: JSONEncoder().encode(acceptedRepair)) == acceptedRepair)
    let rows = LoopStepProjection.rows(acceptedRepair)
    #expect(rows[0].status == "Accepted · recheck pending" || rows[0].status == LoopStepProjection.accepted)

    let recheckAttempt = UUID()
    let rechecking = acceptedRepair.startingRecheck(
      stepID: acceptedSecond.activeStepID, attemptID: recheckAttempt, snapshot: repairSnapshot
    )
    #expect(rechecking.repair?.kind == .recheck)
    #expect(rechecking.phase == .implementing)
    #expect(rechecking.activeStepID == acceptedSecond.activeStepID)
    var rechecked = rechecking.recordingCheck(
      command: "swift test --filter Room", exitCode: 0, evidence: "regression passed",
      verdict: "Passed", whileClosed: false
    )
    rechecked.phase = .awaitingReview
    #expect(!rechecked.showsChange)
    #expect(LoopStepProjection.current(rechecked)?.decision == .accept)
    let done = rechecked.accepting()
    #expect(done.repair == nil)
    #expect(done.recheckStepIDs.isEmpty)
    #expect(done.phase == .awaitingReview)
    #expect(done.canOpenNextStep)
    #expect(done.issues.first?.status == .resolved)
    #expect(done.attempts.last?.checks.contains { $0.verdict == "Passed" } == true)
  }

  @Test func aRepairCannotStartWhileTheTurnIsImplementing() {
    let task = emptyRoomReview()
    let reported = task.reportingIssue("Wrong.", onStep: task.id, id: UUID())
    var running = reported
    running.phase = .implementing
    #expect(running.startingRepair(
      issueID: reported.issues[0].id, attemptID: UUID(),
      snapshot: LoopSnapshot.make(head: "abc", status: "", diff: "")
    ) == running)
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
    revisions[0].removeValue(forKey: "dependencyPolicy")
    object["revisions"] = revisions
    let legacy = try JSONSerialization.data(withJSONObject: object)
    let decoded = try JSONDecoder().decode(LoopTask.self, from: legacy)
    #expect(decoded.acceptance == nil)
    #expect(decoded.attempts[0].observation == nil)
    #expect(decoded.revisions[0].observationGap == nil)
    #expect(decoded.revisions[0].dependencyPolicy == .serialAssumption)
    #expect(decoded.id == task.id)
    #expect(decoded.attempts[0].checks[0].verdict == "Passed")
  }

  @Test func docLeadsWithGoalAndKeepsSourceLast() {
    let texts = LoopPresentation.doc(emptyRoomReview()).map(\.text)
    let goal = texts.firstIndex(of: "Goal")
    let source = texts.firstIndex(of: "Source")
    #expect(goal != nil)
    #expect(source != nil)
    if let goal, let source { #expect(goal < source) }
  }
}

func emptyRoomReview() -> LoopTask {
  let snapshot = LoopSnapshot.make(head: "abc1234", status: " M Canvas.swift", diff: "workspaceCount == 0")
  var task = LoopTask(
    id: UUID(),
    roomID: UUID(),
    sourceTileID: UUID(),
    directory: "/tmp/empty-room",
    revisions: [
      LoopRevision(
        goal: "Add clear start guidance to an empty room.",
        understanding: "A plain empty room needs its own display condition.",
        acceptance: "An empty room shows the guidance; hidden after a create.",
        stepTitle: "Wire up the empty canvas state",
        steps: ["Wire up the empty canvas state", "Check create and hide", "Finish the full regression"],
        observationGap: "guidance hiding after a create still to observe"
      ),
    ],
    snapshot: snapshot,
    groups: [LoopDiffGroup(title: "Empty state", intent: "Wire up the canvas refresh.", files: [])],
    checks: [
      LoopCheck(
        name: "Empty-state condition test", command: "swift test --filter RoomEmptyGuidance", exitCode: 0,
        evidence: "6 / 6", verdict: "Passed", snapshot: snapshot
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
