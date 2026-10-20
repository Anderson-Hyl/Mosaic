import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import MosaicMCP
import Testing
@testable import MosaicFeatures

@Suite(.serialized, .dependencies {
  $0.uuid = .incrementing
  $0.date.now = Date(timeIntervalSince1970: 0)
  try $0.bootstrapDatabase()
})
@MainActor
struct LoopFeedbackTests {
  @Test func askUsesOriginalSessionAndDoesNotMoveTheLoop() async throws {
    var sent = ""
    var runtime = TerminalRuntimeClient.unavailable
    runtime.isRunning = { _ in true }
    runtime.sendLoopInput = { _, _, text, submit in
      sent = text
      return .init(byteCount: text.utf8.count, submitted: submit)
    }
    let h = try await LoopFlowTests().harness(runtime: runtime)
    try h.server.setLoopEnabled(.init(rawValue: h.source), enabled: true)
    _ = try await h.event("user_prompt_submit", prompt: "Show empty room guidance")
    try await h.plan("One line of guidance")
    _ = try await h.event("stop")
    let before = h.task
    let context = LoopFeedbackContext(task: before, tileID: before.docTileID, role: .doc)
    try await h.server.submitLoopFeedback(context, intent: .ask, text: "Does this disappear after adding a tile?")
    #expect(sent.contains("READ-ONLY"))
    #expect(h.server.loopBusySessions.contains(h.session))
    _ = try await h.event("user_prompt_submit", prompt: sent, id: "page-discussion")
    #expect(h.task.phase == before.phase)
    #expect(h.task.runID == before.runID)
    #expect(h.task.promptID == before.promptID)
    #expect(h.task.activeStepID == before.activeStepID)
    #expect(h.task.revisions == before.revisions)
    #expect(h.task.attempts == before.attempts)
    #expect(h.task.acceptance == before.acceptance)
    for operation in ["search_replace", "run_terminal_command", "mosaic_loop_plan", "mosaic_loop_change", "mosaic_loop_run_check", "unknown_operation"] {
      let result = try await h.event("pre_tool_use", id: "page-discussion", extra: ["toolName": .string(operation)])
      #expect(result["decision"]?.stringValue == "deny", "\(operation) must not execute during Ask")
    }
    for operation in ["read_file", "mosaic_loop_status", "mosaic_loop_reply"] {
      let result = try await h.event("pre_tool_use", id: "page-discussion", extra: ["toolName": .string(operation)])
      #expect(result["decision"] == nil)
    }
    let id = try #require(h.task.feedbackMessages.last?.id)
    _ = try await h.call("mosaic_loop_reply", ["feedback_id": .string(id.uuidString), "text": "Yes, adding a tile hides it."])
    _ = try await h.event("stop", id: "page-discussion")
    var after = h.task
    #expect(after.feedbackMessages.last?.reply == "Yes, adding a tile hides it.")
    #expect(after.feedbackMessages.last?.status == .answered)
    after.feedbackMessages = before.feedbackMessages
    #expect(after == before)
    #expect(!h.server.loopBusySessions.contains(h.session))
    await #expect(throws: MCPToolFailure.self) {
      _ = try await h.call("mosaic_loop_reply", ["feedback_id": .string(id.uuidString), "text": "Late answer"])
    }
  }

  @Test func revokedDiscussionCannotReplanOrAcquireToolApproval() async throws {
    var sent = ""
    var runtime = TerminalRuntimeClient.unavailable
    runtime.isRunning = { _ in true }
    runtime.sendLoopInput = { _, _, text, submit in
      sent = text
      return .init(byteCount: text.utf8.count, submitted: submit)
    }
    let h = try await LoopFlowTests().harness(runtime: runtime)
    try h.server.setLoopEnabled(.init(rawValue: h.source), enabled: true)
    _ = try await h.event("user_prompt_submit", prompt: "Goal")
    try await h.plan("Plan")
    _ = try await h.event("stop")
    let before = h.task
    let context = LoopFeedbackContext(task: before, tileID: before.docTileID, role: .doc)
    try await h.server.submitLoopFeedback(context, intent: .ask, text: "Why?")
    let discussion = sent
    _ = try await h.event("user_prompt_submit", prompt: discussion, id: "discussion")
    try h.server.setLoopEnabled(.init(rawValue: h.source), enabled: false)
    let denied = try await h.event("pre_tool_use", id: "discussion", extra: ["toolName": "read_file"])
    #expect(denied["decision"]?.stringValue == "deny")
    _ = try await h.event("stop_cancelled", id: "discussion")
    try h.server.setLoopEnabled(.init(rawValue: h.source), enabled: true)
    let stale = try await h.event("user_prompt_submit", prompt: discussion, id: "late-discussion")
    #expect(stale["decision"]?.stringValue == "block")
    #expect(h.task.runID == before.runID)
    #expect(h.task.revisions == before.revisions)
    #expect(h.task.feedbackMessages.last?.status == .failed)
    #expect(ManagedAgentCoordinator.discussionPermissionAllowed(name: "read_file", kind: "read", ownServer: false))
    #expect(ManagedAgentCoordinator.discussionPermissionAllowed(name: "grep", kind: "search", ownServer: false))
    #expect(ManagedAgentCoordinator.discussionPermissionAllowed(name: "mosaic_loop_reply", kind: "other", ownServer: true))
    for kind in ["execute", "edit", "delete", "other", ""] {
      #expect(!ManagedAgentCoordinator.discussionPermissionAllowed(name: "unknown", kind: kind, ownServer: false))
    }
    for name in ["mosaic_loop_plan", "mosaic_loop_change", "mosaic_loop_run_check", "Bash", "Edit"] {
      #expect(!ManagedAgentCoordinator.discussionPermissionAllowed(name: name, kind: "read", ownServer: false))
    }
    #expect(ManagedAgentCoordinator.discussionPermissionAllowed(name: "", kind: "other", ownServer: true))
    for name in ["mosaic_loop_plan", "mosaic_loop_change", "mosaic_loop_run_check"] {
      #expect(!ManagedAgentCoordinator.discussionPermissionAllowed(name: name, kind: "other", ownServer: true))
    }
  }

  @Test func refiningTheGoalPublishesANewPlanAndWaitsForStart() async throws {
    var sent = ""
    var runtime = TerminalRuntimeClient.unavailable
    runtime.isRunning = { _ in true }
    runtime.sendLoopInput = { _, _, text, submit in sent = text; return .init(byteCount: text.utf8.count, submitted: submit) }
    let h = try await LoopFlowTests().harness(runtime: runtime)
    try h.server.setLoopEnabled(.init(rawValue: h.source), enabled: true)
    _ = try await h.event("user_prompt_submit", prompt: "Add empty-room guidance")
    try await h.plan("Initial understanding")
    _ = try await h.event("stop")
    let before = h.task
    try await h.server.submitLoopFeedback(.init(task: before, tileID: before.docTileID, role: .doc),
      intent: .refine, text: "An empty room with hidden tiles should still show guidance.")
    #expect(sent.contains("smallest plan adjustment"))
    #expect(h.task.phase == .planReady)
    _ = try await h.event("user_prompt_submit", prompt: sent, id: "goal-refinement")
    #expect(h.task.phase == .planning)
    let denied = try await h.event("pre_tool_use", id: "goal-refinement", extra: ["toolName": "run_terminal_command"])
    #expect(denied["decision"]?.stringValue == "deny")
    try await h.plan("Include rooms whose tiles are all hidden")
    let beforeReply = h.task
    let feedbackID = try #require(h.task.feedbackMessages.last?.id)
    let replyGate = try await h.event("pre_tool_use", id: "goal-refinement", extra: ["toolName": "mosaic_loop_reply"])
    #expect(replyGate["decision"] == nil)
    _ = try await h.call("mosaic_loop_reply", ["feedback_id": .string(feedbackID.uuidString), "text": "I clarified how hidden tiles affect emptiness."])
    var afterReply = h.task
    afterReply.feedbackMessages = beforeReply.feedbackMessages
    #expect(afterReply == beforeReply)
    let stillDenied = try await h.event("pre_tool_use", id: "goal-refinement", extra: ["toolName": "run_terminal_command"])
    #expect(stillDenied["decision"]?.stringValue == "deny")
    _ = try await h.event("stop", id: "goal-refinement")
    #expect(h.task.phase == .planReady)
    #expect(h.task.revisions.count == before.revisions.count + 1)
    #expect(h.task.revisions.allSatisfy { $0.goal == "Add empty-room guidance" })
    #expect(h.task.attempts == before.attempts)
    #expect(!h.task.showsChange)
    #expect(h.task.feedbackMessages.last?.intent == .refine)
    #expect(h.task.feedbackMessages.last?.status == .answered)
  }

  @Test(arguments: [LoopFeedbackIntent.refine, .rewrite], [false, true])
  func codeFeedbackCreatesScopedAttemptAndPreservesHistory(intent: LoopFeedbackIntent, afterReplan: Bool) async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("mosaic-feedback-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let git = Process()
    git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    git.arguments = ["init", "-q", directory.path]
    try git.run(); git.waitUntilExit()
    var sent = ""
    var runtime = TerminalRuntimeClient.unavailable
    runtime.isRunning = { _ in true }
    runtime.sendLoopInput = { _, _, text, submit in
      sent = text
      return .init(byteCount: text.utf8.count, submitted: submit)
    }
    let h = try await LoopFlowTests().harness(runtime: runtime, directory: directory.path)
    try h.server.setLoopEnabled(.init(rawValue: h.source), enabled: true)
    _ = try await h.event("user_prompt_submit", prompt: "Add guidance")
    try await h.plan("Show guidance")
    _ = try await h.event("stop")
    var report = h.task
    report.phase = .awaitingReview
    report.showsChange = true
    report.attempts[0].groups = [.init(title: "Guidance", intent: "Show it", files: [])]
    if afterReplan {
      report = report.writingPlan(understanding: "Refined scope", acceptance: "Only visible content hides guidance",
        stepTitle: "Implement empty-room guidance", steps: ["Implement empty-room guidance", "Verify the non-empty state"])
      #expect(report.phase == .paused)
    }
    try h.server.saveLoop(report)
    let context = LoopFeedbackContext(task: report, tileID: report.codeTileID, role: .code)
    try await h.server.submitLoopFeedback(context, intent: intent, text: "Only hide guidance when the room contains visible tiles.")
    #expect(h.task.phase == .implementing)
    #expect(h.task.attempts.count == 2)
    #expect(h.task.attempts.first == report.attempts.first)
    #expect(h.task.attempts.last?.checks.isEmpty == true)
    #expect(h.task.runID != report.runID)
    #expect(sent.contains(intent == .refine ? "targeted correction" : "Rewrite the implementation"))
    #expect(h.task.activeStepID == report.activeStepID)
    _ = try await h.event("user_prompt_submit", prompt: sent, id: "correction")
    _ = try await h.event("user_prompt_submit", prompt: sent, id: "correction")
    #expect(h.server.loopBusySessions.contains(h.session))
    #expect(h.task.phase == .implementing)
    #expect(h.task.revisions == report.revisions)
    let beforeReply = h.task
    let feedbackID = try #require(h.task.feedbackMessages.last?.id)
    _ = try await h.call("mosaic_loop_reply", ["feedback_id": .string(feedbackID.uuidString), "text": "I will address the specific visible-tile condition."])
    var afterReply = h.task
    afterReply.feedbackMessages = beforeReply.feedbackMessages
    #expect(afterReply == beforeReply)
    #expect(h.task.phase == .implementing)
    #expect(!h.task.showsChange && !h.task.showsVerification)
    #expect(h.task.acceptance == nil)
  }

  @Test func replanningAnExistingReportCanResumeReviewWithoutStartingWork() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("mosaic-resume-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let git = Process()
    git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    git.arguments = ["init", "-q", directory.path]
    try git.run(); git.waitUntilExit()
    var sent = ""
    var runtime = TerminalRuntimeClient.unavailable
    runtime.isRunning = { _ in true }
    runtime.sendLoopInput = { _, _, text, submit in sent = text; return .init(byteCount: text.utf8.count, submitted: submit) }
    let h = try await LoopFlowTests().harness(runtime: runtime, directory: directory.path)
    try h.server.setLoopEnabled(.init(rawValue: h.source), enabled: true)
    _ = try await h.event("user_prompt_submit", prompt: "Add guidance")
    try await h.plan("Show guidance")
    _ = try await h.event("stop")
    var report = h.task
    report.phase = .awaitingReview
    report.showsChange = true
    report.showsVerification = true
    let snapshot = try #require(LoopGit.liveSnapshot(directory: directory.path))
    report.attempts[0].snapshot = snapshot
    report.attempts[0].groups = [.init(title: "Guidance", intent: "Show it", files: [.init(path: "Room.swift", patch: "+guidance", noise: false)])]
    report.attempts[0].checks = [.init(name: "Check", command: "test", exitCode: 0, evidence: "Passed", verdict: "Passed", snapshot: snapshot)]
    try h.server.saveLoop(report)
    try await h.server.submitLoopFeedback(.init(task: report, tileID: report.docTileID, role: .doc),
      intent: .refine, text: "Clarify the acceptance wording without changing scope.")
    _ = try await h.event("user_prompt_submit", prompt: sent, id: "refined-plan")
    try await h.plan("Same implementation, clearer acceptance")
    #expect(h.task.phase == .paused)
    let reused = h.task.reusingRecord()
    try h.server.saveLoop(reused)
    await #expect(throws: MCPToolFailure.self) {
      try await h.server.advanceLoop(reused.id, decision: .init(reused))
    }
    #expect(h.task.runID == reused.runID && h.task.promptID == "refined-plan")
    _ = try await h.event("stop", id: "refined-plan")
    #expect(!h.server.loopBusySessions.contains(h.session))
    let planningPrompt = sent
    try await h.server.advanceLoop(reused.id, decision: .init(reused))
    #expect(h.task.phase == .awaitingReview)
    #expect(h.task.runID == nil && h.task.promptID == nil)
    #expect(h.task.attempts == report.attempts)
    #expect(h.task.acceptance == nil)
    #expect(sent == planningPrompt)
    #expect(LoopStepProjection.current(h.task)?.decision == .accept)
  }

  @Test(arguments: [LoopFeedbackIntent.refine, .rewrite])
  func repairReportCanBeRefinedWithoutLosingItsScope(intent: LoopFeedbackIntent) async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("mosaic-repair-feedback-\(UUID())")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let git = Process()
    git.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    git.arguments = ["init", "-q", directory.path]
    try git.run(); git.waitUntilExit()
    var sent = ""
    var runtime = TerminalRuntimeClient.unavailable
    runtime.isRunning = { _ in true }
    runtime.sendLoopInput = { _, _, text, submit in sent = text; return .init(byteCount: text.utf8.count, submitted: submit) }
    let h = try await LoopFlowTests().harness(runtime: runtime, directory: directory.path)
    try h.server.setLoopEnabled(.init(rawValue: h.source), enabled: true)
    _ = try await h.event("user_prompt_submit", prompt: "Add guidance")
    try await h.plan("Show guidance and verify it")
    _ = try await h.event("stop")
    var first = h.task
    first.phase = .awaitingReview
    first.showsChange = true
    first.showsVerification = true
    first.attempts[0].groups = [.init(title: "Guidance", intent: "Show it", files: [])]
    first.attempts[0].checks = [.init(name: "Check", command: "test", exitCode: 0, evidence: "Passed", verdict: "Passed", snapshot: first.attempts[0].snapshot)]
    first.acceptance = .init(attemptID: first.attempts[0].id, planRevision: first.activeRevision,
      codeFingerprint: first.attempts[0].snapshot.fingerprint, limitation: "")
    let firstStepID = first.activeStepID
    let second = first.openingNextStep(codeTileID: UUID(), verificationTileID: UUID(), attemptID: UUID())
    #expect(second.activeStepID != firstStepID)
    try h.server.saveLoop(second)
    try h.server.reportLoopIssue(second.id, stepID: firstStepID, text: "The hint remains after adding a tile")
    let issueID = try #require(h.task.issues.last?.id)
    try await h.server.startLoopRepair(h.task.id, issueID: issueID)
    _ = try await h.event("user_prompt_submit", prompt: sent, id: "first-repair")
    var report = h.task
    report.phase = .awaitingReview
    report.showsChange = true
    report.showsVerification = true
    let last = report.attempts.count - 1
    report.attempts[last].groups = [.init(title: "Repair", intent: "Hide the hint", files: [])]
    report.attempts[last].checks = [.init(name: "Check", command: "test", exitCode: 0, evidence: "Passed", verdict: "Passed", snapshot: report.attempts[last].snapshot)]
    report.attempts[last].outcome = .recorded
    try h.server.saveLoop(report)
    _ = try await h.event("stop", id: "first-repair")
    let before = h.task
    let scope = try #require(before.repair)
    #expect(before.acceptance != nil)
    let doc = LoopFeedbackContext(task: before, tileID: before.docTileID, role: .doc)
    await #expect(throws: MCPToolFailure.self) { try await h.server.submitLoopFeedback(doc, intent: .refine, text: "Change the plan while repairing") }
    #expect(h.task == before)
    try await h.server.submitLoopFeedback(.init(task: before, tileID: before.codeTileID, role: .code), intent: intent,
      text: "This still leaves the hint visible when adding a web tile.")
    #expect(sent.contains("web tile"))
    #expect(sent.contains(intent == .refine ? "targeted correction" : "Rewrite the implementation"))
    #expect(h.task.phase == .implementing)
    #expect(h.task.activeStepID == firstStepID)
    #expect(h.task.repair?.stepID == scope.stepID)
    #expect(h.task.repair?.returnStepID == second.activeStepID)
    #expect(h.task.repair?.returnPhase == scope.returnPhase)
    #expect(h.task.repair?.suspendedStep == scope.suspendedStep)
    #expect(h.task.repair?.previousSelectedAttempt == scope.previousSelectedAttempt)
    #expect(h.task.repair?.attemptID == h.task.attempts.last?.id)
    #expect(Array(h.task.attempts.dropLast()) == before.attempts)
    #expect(h.task.attempts.last?.repairIssueID == issueID)
    #expect(h.task.issues == before.issues)
    #expect(h.task.acceptance == before.acceptance)
    #expect(h.task.acceptance?.attemptID != h.task.attempts.last?.id)
    _ = try await h.event("user_prompt_submit", prompt: sent, id: "refined-repair")
    #expect(h.task.phase == .implementing)
    #expect(h.task.repair?.returnStepID == second.activeStepID)
    // Publishing a corrected report still does not accept or leave the repair.
    var corrected = h.task
    let current = corrected.attempts.count - 1
    corrected.showsChange = true; corrected.showsVerification = true
    corrected.attempts[current].groups = [.init(title: "Corrected repair", intent: "Hide for every visible tile", files: [])]
    corrected.attempts[current].checks = [.init(name: "Check", command: "test", exitCode: 0, evidence: "Passed", verdict: "Passed", snapshot: corrected.attempts[current].snapshot)]
    corrected.attempts[current].outcome = .recorded
    try h.server.saveLoop(corrected)
    _ = try await h.event("stop", id: "refined-repair")
    #expect(h.task.phase == .awaitingReview)
    #expect(h.task.repair != nil)
    #expect(h.task.issues.last?.status == .repairNeeded)
    let accepted = h.task.accepting()
    #expect(accepted.repair == nil)
    #expect(accepted.activeStepID == second.activeStepID)
    #expect(accepted.attempts == scope.suspendedStep?.attempts)
    #expect(accepted.issues.last?.status == .resolved)
    #expect(accepted.keptSteps.first(where: { $0.stepID == firstStepID })?.attempts.count == before.attempts.count + 1)
  }

  @Test func broadDiscussionTransportStillCannotMutateAnOtherwiseWritablePhase() async throws {
    var sent = ""
    var runtime = TerminalRuntimeClient.unavailable
    runtime.isRunning = { _ in true }
    runtime.sendLoopInput = { _, _, text, submit in sent = text; return .init(byteCount: text.utf8.count, submitted: submit) }
    let h = try await LoopFlowTests().harness(runtime: runtime)
    try h.server.setLoopEnabled(.init(rawValue: h.source), enabled: true)
    _ = try await h.event("user_prompt_submit", prompt: "Goal")
    try await h.plan("Plan")
    _ = try await h.event("stop")
    try await h.server.submitLoopFeedback(.init(task: h.task, tileID: h.task.docTileID, role: .doc), intent: .ask, text: "Why?")
    _ = try await h.event("user_prompt_submit", prompt: sent, id: "discussion")
    #expect(ManagedAgentCoordinator.discussionPermissionAllowed(name: "", kind: "other", ownServer: true))
    var otherwiseWritable = h.task
    otherwiseWritable.phase = .planning
    try h.server.saveLoop(otherwiseWritable)
    await #expect(throws: MCPToolFailure.self) { try await h.plan("Must never be adopted from a discussion transport grant") }
    #expect(h.task.revisions == otherwiseWritable.revisions)
    #expect(h.task.runID == otherwiseWritable.runID)
  }

  @Test func historicalCodeCanBeDiscussedButNotSilentlyModified() async throws {
    var sent = ""
    var runtime = TerminalRuntimeClient.unavailable
    runtime.isRunning = { _ in true }
    runtime.sendLoopInput = { _, _, text, submit in sent = text; return .init(byteCount: text.utf8.count, submitted: submit) }
    let h = try await LoopFlowTests().harness(runtime: runtime)
    try h.server.setLoopEnabled(.init(rawValue: h.source), enabled: true)
    _ = try await h.event("user_prompt_submit", prompt: "Goal")
    try await h.plan("First plan")
    _ = try await h.event("stop")
    var task = h.task
    task.attempts[0].groups = [.init(title: "First implementation", intent: "Show guidance", files: [.init(path: "Room.swift", patch: "+ historical captured guidance", noise: false)])]
    let kept = LoopKeptStep(stepID: task.activeStepID, attempts: task.attempts, selectedAttempt: 0,
      showsChange: true, showsVerification: false, acceptance: nil,
      codeTileID: task.codeTileID, verificationTileID: task.verificationTileID)
    task.keptSteps = [kept]
    task.pointerStepID = try #require(task.adoptedPlan?.planSteps?[1].id)
    task.codeTileID = UUID(); task.verificationTileID = UUID()
    task.attempts = [.init(id: UUID(), snapshot: kept.attempts[0].snapshot, groups: [], checks: [], outcome: .waiting)]
    try h.server.saveLoop(task)
    let context = LoopFeedbackContext(task: task.showing(kept), tileID: kept.codeTileID, role: .code)
    await #expect(throws: MCPToolFailure.self) { try await h.server.submitLoopFeedback(context, intent: .rewrite, text: "Change this old code") }
    #expect(sent.isEmpty)
    #expect(h.task.activeStepID == task.activeStepID)
    #expect(h.task.keptSteps == task.keptSteps)
    var foreign = context
    foreign.tileID = UUID()
    await #expect(throws: MCPToolFailure.self) { try await h.server.submitLoopFeedback(foreign, intent: .ask, text: "Unknown tile") }
    foreign = context; foreign.codeFingerprint = "a different code version"
    await #expect(throws: MCPToolFailure.self) { try await h.server.submitLoopFeedback(foreign, intent: .ask, text: "Changed code") }
    try await h.server.submitLoopFeedback(context, intent: .ask, text: "Why was this code added?")
    #expect(sent.contains("historical captured guidance"))
    _ = try await h.event("user_prompt_submit", prompt: sent, id: "historical-discussion")
    _ = try await h.event("stop", id: "historical-discussion")
    #expect(h.task.activeStepID == task.activeStepID)
    #expect(h.task.attempts == task.attempts)
    #expect(h.task.keptSteps == task.keptSteps)
    #expect(h.task.feedbackMessages.last?.context == context)
  }

  @Test func disconnectRevokesAskWithoutChangingTheTaskPointerOrPlan() async throws {
    var sent = ""
    var runtime = TerminalRuntimeClient.unavailable
    runtime.isRunning = { _ in true }
    runtime.sendLoopInput = { _, _, text, submit in sent = text; return .init(byteCount: text.utf8.count, submitted: submit) }
    let h = try await LoopFlowTests().harness(runtime: runtime)
    try h.server.setLoopEnabled(.init(rawValue: h.source), enabled: true)
    _ = try await h.event("user_prompt_submit", prompt: "Goal")
    try await h.plan("Plan")
    _ = try await h.event("stop")
    let task = h.task
    try await h.server.submitLoopFeedback(.init(task: task, tileID: task.docTileID, role: .doc), intent: .ask, text: "Explain this plan")
    _ = try await h.event("user_prompt_submit", prompt: sent, id: "discussion")
    h.server.loopConnections.remove(tileID: h.source)
    h.server.checkLoopConnections()
    #expect(!h.server.isLoopDiscussion(sourceID: h.source, requestID: "discussion"))
    #expect(h.task.feedbackMessages.last?.status == .failed)
    #expect(h.task.phase == task.phase)
    #expect(h.task.runID == task.runID)
    #expect(h.task.promptID == task.promptID)
    #expect(h.task.revisions == task.revisions)
    #expect(h.task.activeStepID == task.activeStepID)
    let messageID = try #require(h.task.feedbackMessages.last?.id)
    await #expect(throws: MCPToolFailure.self) {
      _ = try await h.call("mosaic_loop_reply", ["feedback_id": .string(messageID.uuidString), "text": "Late disconnected answer"])
    }
  }

  @Test func staleModificationIsNotRedirectedAndBusyDoesNotQueue() async throws {
    var sent = ""
    var runtime = TerminalRuntimeClient.unavailable
    runtime.isRunning = { _ in true }
    runtime.sendLoopInput = { _, _, text, submit in sent = text; return .init(byteCount: text.utf8.count, submitted: submit) }
    let h = try await LoopFlowTests().harness(runtime: runtime)
    try h.server.setLoopEnabled(.init(rawValue: h.source), enabled: true)
    _ = try await h.event("user_prompt_submit", prompt: "Goal")
    try await h.plan("First plan")
    _ = try await h.event("stop")
    let old = LoopFeedbackContext(task: h.task, tileID: h.task.docTileID, role: .doc)
    var updated = h.task.writingPlan(understanding: "Revised", acceptance: "Still visible", stepTitle: "Implement empty-room guidance", steps: ["Implement empty-room guidance", "Verify the non-empty state"])
    updated.selectedRevision = updated.activeRevision
    try h.server.saveLoop(updated)
    await #expect(throws: MCPToolFailure.self) { try await h.server.submitLoopFeedback(old, intent: .refine, text: "Fix this old page") }
    #expect(sent.isEmpty)
    #expect(h.task.feedbackMessages.isEmpty)
    try await h.server.submitLoopFeedback(old, intent: .ask, text: "Why did the previous plan say this?")
    let first = sent
    let count = h.task.feedbackMessages.count
    await #expect(throws: MCPToolFailure.self) { try await h.server.submitLoopFeedback(old, intent: .ask, text: "A second question") }
    #expect(sent == first)
    #expect(h.task.feedbackMessages.count == count)
  }
}
