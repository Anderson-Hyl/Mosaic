import AppKit
import ComposableArchitecture
import MosaicCanvas
import MosaicCore
import Testing

@testable import MosaicFeatures

@MainActor
@Suite(.serialized)
struct LoopDecisionViewTests {
  @Test(arguments: ["accept", "limited", "reuse"])
  func delayedDecisionCannotApproveANewerAttempt(action: String) throws {
    _ = NSApplication.shared
    let snapshot = LoopSnapshot.make(head: "abc", status: " M retry.py", diff: "-old\n+new")
    var task = LoopTask(id: UUID(), roomID: UUID(), sourceTileID: UUID(), directory: "/tmp",
      revisions: [.init(goal: "Fix retry", understanding: "Correct the boundary", acceptance: "Checks pass",
        stepTitle: "Fix boundary", steps: ["Fix boundary"],
        observationGap: action == "limited" ? "Check the visible message" : nil)],
      snapshot: snapshot,
      groups: [.init(title: "Boundary", intent: "Correct comparison", files: [.init(path: "retry.py", patch: "@@ -1 +1 @@\n-old\n+new", noise: false)])],
      checks: [.init(name: "Boundary", command: "python3 -m unittest", exitCode: 0,
        evidence: "Passed", verdict: "Passed", snapshot: snapshot)],
      docTileID: UUID(), codeTileID: UUID(), verificationTileID: UUID())
    task.phase = action == "reuse" ? .paused : .awaitingReview
    task.showsChange = true
    task.showsVerification = true
    if action == "reuse" {
      task.revisions.append(task.revisions[0])
      task.activeRevision = 1
      task.selectedRevision = 1
    }
    task.runID = UUID()
    let oldDecision = LoopDecisionContext(task)
    let newRun = UUID()
    task.runID = newRun
    task.attempts[0].id = newRun
    let store = Store(initialState: CanvasFeature.State(loopTasks: [task])) { CanvasFeature() }
    let controller = CanvasWorkspaceViewController(store: store, terminalSessions: TerminalSessionStore())
    func findCanvas(_ view: NSView) -> InfiniteCanvasNSView? {
      if let canvas = view as? InfiniteCanvasNSView { return canvas }
      return view.subviews.lazy.compactMap(findCanvas).first
    }
    let canvas = try #require(findCanvas(controller.view))
    func decide(_ context: LoopDecisionContext) {
      switch action {
      case "limited": canvas.callbacks.loopLimitedAccept(context)
      case "reuse": canvas.callbacks.loopReuseRecord(context)
      default: canvas.callbacks.loopAccept(context)
      }
    }
    decide(oldDecision)
    #expect(store.loopTasks[0].acceptance == nil)
    #expect(store.loopTasks[0].recordReuse == nil)
    decide(LoopDecisionContext(task))
    if action == "reuse" { #expect(store.loopTasks[0].recordReuse?.attemptID == newRun) }
    else { #expect(store.loopTasks[0].acceptance?.attemptID == newRun) }
  }
}
