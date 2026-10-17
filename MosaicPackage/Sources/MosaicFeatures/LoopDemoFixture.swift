import Foundation
import MosaicCore

/// Builds one deterministic Task loop for reading-surface work. This is used
/// only by the debug control socket; it never asks a model or writes code.
enum LoopDemoFixture {
  struct Demo {
    var task: LoopTask
    var source: CanvasNode
  }

  static func make(roomID: UUID, sourceFrame: CanvasRect) -> Demo {
    let taskID = UUID()
    let sourceID = UUID()
    let docID = UUID()
    let codeID = UUID()
    let verificationID = UUID()
    let directory = "/tmp/mosaic-loop-demo"

    let step1 = LoopPlanStep(
      id: taskID, name: "Add the empty-room guidance condition", relation: .carried
    )
    let step2 = LoopPlanStep(
      id: UUID(), name: "Wire the guidance into the canvas", relation: .carried,
      dependsOn: [step1.id], isKey: true,
      keyReason: "This is the behavior the room actually shows."
    )
    let step3 = LoopPlanStep(
      id: UUID(), name: "Keep the lobby unchanged", relation: .carried
    )
    let step4 = LoopPlanStep(
      id: UUID(), name: "Run the guidance and canvas checks", relation: .carried,
      dependsOn: [step2.id]
    )
    let steps = [step1, step2, step3, step4]
    let revision = LoopRevision(
      goal: "When a room is empty, show a quiet line that explains how to start. Hide it as soon as the first tile or workspace appears.",
      understanding: "A new room has no tiles or workspaces. The guidance must sit above the empty canvas, stay out of the lobby, and not touch persistence or undo.",
      acceptance: "An empty room shows the guidance; the first tile or workspace hides it. Existing content, maximize and overview do not show it. The guidance is not written to the database or undo.",
      stepTitle: step1.name,
      title: "Empty-room guidance",
      steps: steps.map(\.name),
      planSteps: steps,
      dependencyPolicy: .explicit
    )

    let capture = try? LoopGit.capture(directory: directory)
    let snapshot = capture?.snapshot ?? LoopSnapshot.make(
      head: "demo123", status: " M Sources/WorkspaceOpenSpace.swift", diff: ""
    )
    let groups = capture?.groups ?? [
      LoopDiffGroup(
        title: "Sources",
        intent: "Show the guidance only while the room has no tiles or workspaces.",
        files: [
          LoopDiffFile(
            path: "Sources/WorkspaceOpenSpace.swift",
            patch: "@@ -6,6 +6,9 @@\n CanvasGrid()\n+if nodes.isEmpty && workspaces.isEmpty {\n+    EmptyRoomGuidance()\n+}\n ForEach(nodes)",
            noise: false
          )
        ]
      )
    ]
    let checks = [
      LoopCheck(
        name: "Guidance visibility",
        command: "swift test --filter WorkspaceOpenSpaceTests",
        exitCode: 0,
        evidence: "4 tests passed",
        verdict: "Passed",
        snapshot: snapshot
      ),
      LoopCheck(
        name: "Canvas boundary",
        command: "swift test --filter CanvasFeatureTests",
        exitCode: 0,
        evidence: "18 tests passed",
        verdict: "Passed",
        snapshot: snapshot
      ),
    ]

    var task = LoopTask(
      id: taskID,
      roomID: roomID,
      sourceTileID: sourceID,
      directory: directory,
      revisions: [revision],
      snapshot: snapshot,
      groups: groups,
      checks: checks,
      docTileID: docID,
      codeTileID: codeID,
      verificationTileID: verificationID
    )
    task.phase = .awaitingReview
    task.showsChange = true
    task.showsVerification = true
    task.attempts[0].prompt = "Add the empty-room guidance and verify it."
    task.dependencyEdits = [
      LoopDependencyEdit(
        stepID: step4.id,
        dependsOn: [],
        rationale: "The final regression reads the rendered guidance, not the canvas state.",
        planRevision: 0
      )
    ]

    let source = CanvasNode(
      id: CanvasNodeID(rawValue: sourceID),
      kind: .note,
      title: "Demo request",
      frame: sourceFrame,
      content: "Add clear start guidance to an empty room.\nKeep the lobby unchanged and check the first create."
    )
    return Demo(task: task, source: source)
  }
}
