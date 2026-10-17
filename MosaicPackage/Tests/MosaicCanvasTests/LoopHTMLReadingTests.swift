import AppKit
import MosaicComponents
import MosaicCore
import Testing
@testable import MosaicCanvas

@MainActor
struct LoopHTMLReadingTests {
  @Test func docHTMLKeepsStatusPlanAndEscapesUserText() throws {
    _ = NSApplication.shared
    let task = makeTask()
    let doc = try #require(LoopHTMLDocument.make(task: task, role: .doc, display: .plain))
    let html = LoopHTMLRenderer.render(doc, role: .doc, theme: .standard)

    #expect(html.contains("Checks passed"))
    #expect(html.contains("Goal"))
    #expect(html.contains("Plan"))
    #expect(html.contains("data-step-id="))
    #expect(html.contains("Depends on 1"))
    #expect(html.contains("Gates 1"))
    #expect(html.contains("key-chip"))
    #expect(html.contains("This step is the behavior the room shows."))
    #expect(html.contains("--head-h"))
    #expect(html.contains("position:sticky"))
    #expect(html.contains("table-scroll"))
    #expect(html.contains("type:'copy'"))
    #expect(html.contains("aria-label="))
    #expect(html.contains("Copy code"))
    #expect(html.contains("Dependencies"))
    #expect(html.contains("1 → 2"))
    #expect(!html.contains("<script>alert(1)</script>"))
    #expect(html.contains("&lt;script&gt;alert(1)&lt;/script&gt;"))
  }

  @Test func codeHTMLRendersDiffWithoutInjectingTags() throws {
    _ = NSApplication.shared
    let task = makeTask()
    let doc = try #require(LoopHTMLDocument.make(task: task, role: .code, display: .plain))
    let html = LoopHTMLRenderer.render(doc, role: .code, theme: .standard)

    #expect(html.contains("Sources/WorkspaceOpenSpace.swift"))
    #expect(html.contains("class=add"))
    #expect(html.contains("&lt; 3"))
    #expect(!html.contains("+let a = 2 < 3"))
    #expect(!html.contains("<script>alert"))
  }

  @Test func verificationHTMLRendersChecks() throws {
    _ = NSApplication.shared
    let task = makeTask()
    let doc = try #require(LoopHTMLDocument.make(task: task, role: .verification, display: .plain))
    let html = LoopHTMLRenderer.render(doc, role: .verification, theme: .standard)

    #expect(html.contains("Guidance visibility"))
    #expect(html.contains("Passed"))
    #expect(html.contains("swift test"))
  }

  @Test func readingStepIsVisibleInTheHTMLPlan() throws {
    _ = NSApplication.shared
    let task = makeTask()
    let stepID = try #require(task.revision?.planSteps?.last?.id)
    let display = LoopDisplay(pinned: false, folded: false, readingStepID: stepID)
    let doc = try #require(LoopHTMLDocument.make(task: task, role: .doc, display: display))
    let html = LoopHTMLRenderer.render(doc, role: .doc, theme: .standard)

    #expect(html.contains("reading-chip"))
    #expect(html.contains("Reading"))
  }

  @Test func compactDocCanOmitThePlan() throws {
    _ = NSApplication.shared
    let task = makeTask()
    let doc = try #require(
      LoopHTMLDocument.make(task: task, role: .doc, display: .plain, includePlan: false))
    let html = LoopHTMLRenderer.render(doc, role: .doc, theme: .standard)

    #expect(!html.contains("data-step-id="))
    #expect(html.contains("Goal"))
    #expect(html.contains("Understanding"))
  }

  private func makeTask() -> LoopTask {
    let step1 = LoopPlanStep(id: UUID(), name: "Add the guidance", relation: .carried)
    let step2 = LoopPlanStep(
      id: UUID(), name: "Wire it into the canvas", relation: .carried, dependsOn: [step1.id],
      isKey: true, keyReason: "This step is the behavior the room shows.")
    let revision = LoopRevision(
      goal: "Show a quiet hint <script>alert(1)</script>",
      understanding: "The room has no tiles.\n\n| Check | Result |\n| --- | --- |\n| Empty | Shows |",
      acceptance: "The first tile hides it.",
      stepTitle: step1.name,
      steps: [step1.name, step2.name],
      planSteps: [step1, step2],
      dependencyPolicy: .explicit
    )
    let snapshot = LoopSnapshot.make(head: "abc1234", status: " M Sources/App.swift", diff: "")
    let group = LoopDiffGroup(
      title: "Sources",
      intent: "Add the condition.",
      files: [
        LoopDiffFile(
          path: "Sources/WorkspaceOpenSpace.swift",
          patch: "@@ -1,1 +1,2 @@\n-let a = 1\n+let a = 2 < 3\n+EmptyRoomGuidance()",
          noise: false
        )
      ]
    )
    let checks = [
      LoopCheck(
        name: "Guidance visibility", command: "swift test", exitCode: 0,
        evidence: "4 tests passed", verdict: "Passed", snapshot: snapshot
      )
    ]
    var task = LoopTask(
      id: UUID(), roomID: UUID(), sourceTileID: UUID(), directory: "/tmp/mosaic-loop-demo",
      revisions: [revision], snapshot: snapshot, groups: [group], checks: checks,
      docTileID: UUID(), codeTileID: UUID(), verificationTileID: UUID()
    )
    task.phase = .awaitingReview
    task.attempts[0].prompt = "Add the empty-room guidance."
    return task
  }
}
