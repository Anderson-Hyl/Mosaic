import ComposableArchitecture
import CryptoKit
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import MosaicPersistence
import Testing

@testable import MosaicFeatures

/// A scripted `plannotator-prime`. Never a real Prime or Plannotator process.
private final class FakePrimeProcess: PrimeReviewProcess, @unchecked Sendable {
  let lines: AsyncStream<String>
  private let continuation: AsyncStream<String>.Continuation
  private let exit: PrimeReviewExit
  private let holdsOpen: Bool
  private let lock = NSLock()
  private var terminated = false
  private var exitContinuation: CheckedContinuation<PrimeReviewExit, Never>?
  private let beforeExit: @Sendable () -> Void

  init(lines output: [String], exit: PrimeReviewExit, holdsOpen: Bool = false,
    beforeExit: @escaping @Sendable () -> Void = {}) {
    let (stream, continuation) = AsyncStream<String>.makeStream()
    self.lines = stream
    self.continuation = continuation
    self.exit = exit
    self.holdsOpen = holdsOpen
    self.beforeExit = beforeExit
    for line in output { continuation.yield(line) }
    if !holdsOpen { continuation.finish() }
  }

  var wasTerminated: Bool { lock.withLock { terminated } }

  func waitForExit() async -> PrimeReviewExit {
    if holdsOpen {
      return await withCheckedContinuation { next in
        let ready = lock.withLock { () -> Bool in
          if terminated { return true }
          exitContinuation = next
          return false
        }
        if ready { next.resume(returning: .signal(15)) }
      }
    }
    beforeExit()
    return exit
  }

  func terminate() {
    let pending = lock.withLock { () -> CheckedContinuation<PrimeReviewExit, Never>? in
      terminated = true
      defer { exitContinuation = nil }
      return exitContinuation
    }
    continuation.finish()
    pending?.resume(returning: .signal(15))
  }
}

private final class Recorder: @unchecked Sendable {
  private let lock = NSLock()
  private var _invocations: [PrimeReviewInvocation] = []
  private var _environments: [[String: String]] = []
  var invocations: [PrimeReviewInvocation] { lock.withLock { _invocations } }
  var environments: [[String: String]] { lock.withLock { _environments } }
  func record(_ invocation: PrimeReviewInvocation, _ environment: [String: String]) {
    lock.withLock {
      _invocations.append(invocation)
      _environments.append(environment)
    }
  }
}

private final class DeliveryRecorder: PrimeReviewResultDelivery, @unchecked Sendable {
  private let lock = NSLock()
  private var _requests: [PrimeReviewDeliveryRequest] = []
  var requests: [PrimeReviewDeliveryRequest] { lock.withLock { _requests } }
  func deliver(_ request: PrimeReviewDeliveryRequest) async -> PrimeReviewDeliveryState {
    lock.withLock { _requests.append(request) }
    return .delivered
  }
}

@MainActor
@Suite(.serialized, .dependencies {
  $0.uuid = .incrementing
  $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
  try $0.bootstrapDatabase()
})
struct PrimeTaskReviewCoordinatorTests {
  nonisolated private static let reviewURL = "http://localhost:19432"

  private struct Fixture {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("prime-review-" + UUID().uuidString)
    let sessionID = UUID()
    let planText = "# Plan\nDo the thing.\n"
    var directory: String { root.appendingPathComponent("project").path }
    var plan: String { root.appendingPathComponent("project/plan.md").path }
    var launcher: String { root.appendingPathComponent("plannotator-prime").path }
    var results: URL { root.appendingPathComponent("results") }
    var sessionFile: String { root.appendingPathComponent("sessions/\(sessionID.uuidString.lowercased()).jsonl").path }
    let owner: CanvasNode
    let task: MosaicTask

    init() throws {
      let sessionID = self.sessionID
      let root = self.root
      let directory = root.appendingPathComponent("project").path
      try FileManager.default.createDirectory(
        at: root.appendingPathComponent("project"), withIntermediateDirectories: true)
      try FileManager.default.createDirectory(
        at: root.appendingPathComponent("sessions"), withIntermediateDirectories: true)
      let file = root.appendingPathComponent("sessions/\(sessionID.uuidString.lowercased()).jsonl").path
      let header = #"{"type":"session","version":3,"id":"\#(sessionID.uuidString.lowercased())","cwd":"\#(directory)"}"#
      try Data((header + "\n").utf8).write(to: URL(fileURLWithPath: file))
      try Data(planText.utf8).write(to: URL(fileURLWithPath: root.appendingPathComponent("project/plan.md").path))
      let script = root.appendingPathComponent("plannotator-prime").path
      try Data("#!/bin/sh\n".utf8).write(to: URL(fileURLWithPath: script))
      try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script)
      owner = CanvasNode(
        kind: .agent, title: "Prime", frame: .zero,
        content: AgentTileConfiguration(
          tool: .prime, sessionID: sessionID, workingDirectory: directory,
          requiresExplicitResume: true, sessionFile: file
        ).contentValue)
      task = MosaicTask(title: "Plan", goal: "Review", sourceTileID: owner.id, sessionTileID: owner.id)
    }
  }

  private struct Harness {
    let coordinator: PrimeTaskReviewCoordinator
    let router: TaskReviewRouter
    let recorder: Recorder
    let hosted: Box<[PlannotatorReviewURL]>
    let receipts: Box<[PrimeReviewReceipt]>
    let processes: Box<[FakePrimeProcess]>
  }

  final class Box<Value>: @unchecked Sendable {
    var value: Value
    init(_ value: Value) { self.value = value }
  }

  /// `script` builds the scripted process for the invocation actually launched.
  private func harness(
    _ fixture: Fixture, executable: String? = "launcher", hostFailure: String? = nil,
    environment: [String: String] = [:], delivery: any PrimeReviewResultDelivery = NoOpPrimeReviewResultDelivery(),
    script: @escaping @Sendable (PrimeReviewInvocation) -> FakePrimeProcess
  ) -> Harness {
    let router = TaskReviewRouter()
    let recorder = Recorder()
    let hosted = Box<[PlannotatorReviewURL]>([])
    let receipts = Box<[PrimeReviewReceipt]>([])
    let processes = Box<[FakePrimeProcess]>([])
    let owner = fixture.owner
    let task = fixture.task
    let coordinator = PrimeTaskReviewCoordinator(
      router: router, resultDirectory: fixture.results,
      host: { id, capability, url in
        if let hostFailure { throw NSError(domain: "host", code: 1, userInfo: [NSLocalizedDescriptionKey: hostFailure]) }
        // Same pinned-owner check the app's review tile uses before it opens a page.
        let resolved = try router.resolve(id: id, capability: capability, task: task, owner: owner, url: url)
        let tileID = CanvasNodeID()
        router.commit(id: id, tileID: tileID, url: url)
        hosted.value.append(url)
        return resolved.tileID ?? tileID
      },
      executable: { executable == nil ? nil : fixture.launcher },
      environment: { environment },
      launcher: { invocation, environment in
        recorder.record(invocation, environment)
        let process = script(invocation)
        MainActor.assumeIsolated { processes.value.append(process) }
        return process
      },
      delivery: delivery
    )
    coordinator.onReceipt = { receipts.value.append($0) }
    return Harness(
      coordinator: coordinator, router: router, recorder: recorder, hosted: hosted,
      receipts: receipts, processes: processes)
  }

  nonisolated private func hash(_ text: String) -> String {
    "sha256:" + SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
  }

  nonisolated private func write(_ object: [String: Any], to path: String) {
    try? JSONSerialization.data(withJSONObject: object).write(to: URL(fileURLWithPath: path))
  }

  nonisolated private func approved(_ fixture: Fixture, text: String? = nil, hash override: String? = nil,
    path: String? = nil) -> [String: Any] {
    let text = text ?? fixture.planText
    return [
      "decision": "approved",
      "approvedSnapshot": ["path": path ?? fixture.plan, "hash": override ?? hash(text), "text": text],
    ]
  }

  private func run(
    _ fixture: Fixture, exit: PrimeReviewExit, lines: [String]? = nil,
    result: (@Sendable (PrimeReviewInvocation) -> Void)? = nil,
    delivery: any PrimeReviewResultDelivery = NoOpPrimeReviewResultDelivery(),
    hostFailure: String? = nil
  ) async throws -> Harness {
    let harness = harness(fixture, hostFailure: hostFailure, delivery: delivery) { invocation in
      FakePrimeProcess(
        lines: lines ?? ["Plannotator is running at \(Self.reviewURL)"], exit: exit,
        beforeExit: { result?(invocation) })
    }
    try harness.coordinator.startReview(task: fixture.task, owner: fixture.owner, planPath: fixture.plan)
    await harness.coordinator.waitUntilFinished(taskID: fixture.task.id)
    return harness
  }

  private func finalState(_ harness: Harness) -> PrimeReviewReceiptState? {
    harness.receipts.value.last?.state
  }

  // MARK: Launch routing

  @Test func launchesTheFixedInvocationForTheOwnersExactConversation() async throws {
    let fixture = try Fixture()
    let secret = ["PRIME_AGENT_INTERNAL_TOKEN": "x", "PRIME_AGENT_KERNEL_OWNER_PID": "1",
      "PRIME_AGENT_SESSION_DIR": "/x", "PRIME_AGENT_CODING_AGENT_DIR": "/keep", "HOME": "/home"]
    let harness = harness(fixture, environment: secret) { _ in
      FakePrimeProcess(lines: [], exit: .code(1))
    }
    try harness.coordinator.startReview(task: fixture.task, owner: fixture.owner, planPath: fixture.plan)
    await harness.coordinator.waitUntilFinished(taskID: fixture.task.id)
    let invocation = try #require(harness.recorder.invocations.first)
    #expect(harness.recorder.invocations.count == 1)
    #expect(invocation.executable == fixture.launcher)
    #expect(Array(invocation.arguments.prefix(4)) == [
      "--session", fixture.sessionID.uuidString.lowercased(), "annotate", fixture.plan,
    ])
    #expect(invocation.arguments[4] == "--result-file")
    #expect(invocation.arguments[5].hasPrefix(fixture.results.path + "/"))
    #expect(invocation.arguments.count == 6)
    #expect(invocation.workingDirectory == fixture.directory)
    let environment = try #require(harness.recorder.environments.first)
    #expect(environment["PRIME_AGENT_INTERNAL_TOKEN"] == nil)
    #expect(environment["PRIME_AGENT_KERNEL_OWNER_PID"] == nil)
    #expect(environment["PRIME_AGENT_SESSION_DIR"] == nil)
    #expect(environment["PRIME_AGENT_CODING_AGENT_DIR"] == "/keep")
    #expect(environment["HOME"] == "/home")
  }

  @Test func eachReviewGetsAFreshResultFile() async throws {
    let fixture = try Fixture()
    let harness = harness(fixture) { _ in FakePrimeProcess(lines: [Self.reviewURL], exit: .code(1)) }
    try harness.coordinator.startReview(task: fixture.task, owner: fixture.owner, planPath: fixture.plan)
    await harness.coordinator.waitUntilFinished(taskID: fixture.task.id)
    try harness.coordinator.startReview(task: fixture.task, owner: fixture.owner, planPath: fixture.plan)
    await harness.coordinator.waitUntilFinished(taskID: fixture.task.id)
    let files = harness.recorder.invocations.map(\.resultFile)
    #expect(files.count == 2)
    #expect(Set(files).count == 2)
  }

  @Test func refusesWhatItCannotRouteWithoutLaunching() async throws {
    let fixture = try Fixture()
    let launched = Recorder()
    func coordinator(executable: String?) -> PrimeTaskReviewCoordinator {
      PrimeTaskReviewCoordinator(
        router: TaskReviewRouter(), resultDirectory: fixture.results,
        host: { _, _, _ in CanvasNodeID() },
        executable: { executable },
        launcher: { invocation, environment in
          launched.record(invocation, environment)
          return FakePrimeProcess(lines: [], exit: .code(1))
        })
    }
    let pi = CanvasNode(
      id: fixture.owner.id, kind: .agent, title: "Pi", frame: .zero,
      content: AgentTileConfiguration(tool: .pi, sessionID: UUID(), workingDirectory: fixture.directory).contentValue)
    #expect(throws: PrimeTaskReviewCoordinator.StartError.notPrimeSession) {
      try coordinator(executable: fixture.launcher).startReview(task: fixture.task, owner: pi, planPath: fixture.plan)
    }
    let unbound = CanvasNode(
      id: fixture.owner.id, kind: .agent, title: "Prime", frame: .zero,
      content: AgentTileConfiguration(tool: .prime).contentValue)
    #expect(throws: TaskSessionError.unconfirmedSession) {
      try coordinator(executable: fixture.launcher).startReview(task: fixture.task, owner: unbound, planPath: fixture.plan)
    }
    let noFile = CanvasNode(
      id: fixture.owner.id, kind: .agent, title: "Prime", frame: .zero,
      content: AgentTileConfiguration(tool: .prime, sessionID: fixture.sessionID, workingDirectory: fixture.directory).contentValue)
    #expect(throws: TaskSessionError.sessionUnavailable) {
      try coordinator(executable: fixture.launcher).startReview(task: fixture.task, owner: noFile, planPath: fixture.plan)
    }
    let otherTile = CanvasNode(kind: .agent, title: "Other", frame: .zero, content: fixture.owner.content)
    #expect(throws: (any Error).self) {
      try coordinator(executable: fixture.launcher).startReview(task: fixture.task, owner: otherTile, planPath: fixture.plan)
    }
    #expect(throws: PrimeTaskError.launcherUnavailable) {
      try coordinator(executable: nil).startReview(task: fixture.task, owner: fixture.owner, planPath: fixture.plan)
    }
    #expect(throws: PrimeTaskError.invalidPlan) {
      try coordinator(executable: fixture.launcher).startReview(
        task: fixture.task, owner: fixture.owner, planPath: fixture.root.appendingPathComponent("project/missing.md").path)
    }
    #expect(launched.invocations.isEmpty)
  }

  @Test func allowsOneOpenReviewPerTask() async throws {
    let fixture = try Fixture()
    let harness = harness(fixture) { _ in
      FakePrimeProcess(lines: [Self.reviewURL], exit: .code(1), holdsOpen: true)
    }
    try harness.coordinator.startReview(task: fixture.task, owner: fixture.owner, planPath: fixture.plan)
    #expect(harness.coordinator.isReviewing(fixture.task.id))
    #expect(throws: PrimeTaskReviewCoordinator.StartError.alreadyRunning) {
      try harness.coordinator.startReview(task: fixture.task, owner: fixture.owner, planPath: fixture.plan)
    }
    #expect(harness.recorder.invocations.count == 1)
    harness.coordinator.cancel(taskID: fixture.task.id)
    await harness.coordinator.waitUntilFinished(taskID: fixture.task.id)
    #expect(!harness.coordinator.isReviewing(fixture.task.id))
  }

  // MARK: URL hosting

  @Test func hostsOnlyTheFirstPrintedLoopbackURLInTheReviewTile() async throws {
    let fixture = try Fixture()
    let harness = try await run(fixture, exit: .code(1), lines: [
      "Starting review…",
      "Docs at https://plannotator.ai and http://example.com:80/x",
      "Plannotator is running at \(Self.reviewURL).",
      "http://localhost:20000",
      #"{"decision":"dismissed","note":"see http://localhost:30000"}"#,
    ])
    #expect(harness.hosted.value.map(\.rawValue) == [Self.reviewURL])
    #expect(harness.receipts.value.map { $0.state }.contains(.reviewing(try #require(PlannotatorReviewURL(Self.reviewURL)))))
  }

  @Test func theReviewLaunchIsPinnedToTheOwnersConversationAndURL() async throws {
    let fixture = try Fixture()
    let router = TaskReviewRouter()
    let launch = try router.prepareHosted(task: fixture.task, owner: fixture.owner)
    let url = try #require(PlannotatorReviewURL(Self.reviewURL))
    let resolved = try router.resolve(
      id: launch.id, capability: launch.capability, task: fixture.task, owner: fixture.owner, url: url)
    #expect(resolved.isNew)
    #expect(throws: TaskReviewRouter.RouteError.invalidSource) {
      try router.resolve(id: launch.id, capability: "wrong", task: fixture.task, owner: fixture.owner, url: url)
    }
    let swapped = CanvasNode(
      id: fixture.owner.id, kind: .agent, title: "Prime", frame: .zero,
      content: AgentTileConfiguration(
        tool: .prime, sessionID: UUID(), workingDirectory: fixture.directory,
        sessionFile: fixture.sessionFile).contentValue)
    #expect(throws: TaskReviewRouter.RouteError.invalidSource) {
      try router.resolve(id: launch.id, capability: launch.capability, task: fixture.task, owner: swapped, url: url)
    }
    router.commit(id: launch.id, tileID: CanvasNodeID(), url: url)
    let other = try #require(PlannotatorReviewURL("http://localhost:1"))
    #expect(throws: TaskReviewRouter.RouteError.conflict) {
      try router.resolve(id: launch.id, capability: launch.capability, task: fixture.task, owner: fixture.owner, url: other)
    }
  }

  @Test func aFailureToHostTheURLStopsTheLauncherAndIsNeverApproval() async throws {
    let fixture = try Fixture()
    let harness = harness(fixture, hostFailure: "No space is available.") { invocation in
      // An approval even exists on disk, but the page never opened.
      FakePrimeProcess(lines: [Self.reviewURL], exit: .code(0), holdsOpen: true)
    }
    try harness.coordinator.startReview(task: fixture.task, owner: fixture.owner, planPath: fixture.plan)
    await harness.coordinator.waitUntilFinished(taskID: fixture.task.id)
    #expect(harness.processes.value.first?.wasTerminated == true)
    #expect(finalState(harness) == .notApproved(.hostingFailed("No space is available.")))
  }

  @Test func aReviewThatNeverPrintedAURLCannotBeApproved() async throws {
    let fixture = try Fixture()
    let harness = try await run(fixture, exit: .code(0), lines: ["starting"]) { invocation in
      self.write(self.approved(fixture), to: invocation.resultFile)
    }
    #expect(harness.hosted.value.isEmpty)
    guard case .notApproved(.hostingFailed) = finalState(harness) else {
      Issue.record("Expected a hosting failure, got \(String(describing: finalState(harness)))")
      return
    }
  }

  // MARK: Results

  @Test func exitZeroWithTheExactCurrentSnapshotIsTheOnlyApproval() async throws {
    let fixture = try Fixture()
    let harness = try await run(fixture, exit: .code(0)) { invocation in
      self.write(self.approved(fixture), to: invocation.resultFile)
    }
    guard case let .approved(snapshot, feedback) = finalState(harness) else {
      Issue.record("Expected approval, got \(String(describing: finalState(harness)))")
      return
    }
    #expect(snapshot.path == fixture.plan)
    #expect(snapshot.text == fixture.planText)
    #expect(feedback == nil)
    #expect(harness.receipts.value.last?.state.isApproval == true)
  }

  @Test func feedbackAndDismissalAreNotApproval() async throws {
    let fixture = try Fixture()
    let feedback = try await run(fixture, exit: .code(1)) { invocation in
      self.write(["decision": "annotated", "feedback": "Split step 2."], to: invocation.resultFile)
    }
    #expect(finalState(feedback) == .feedback("Split step 2."))
    #expect(feedback.receipts.value.last?.state.isApproval == false)
    let dismissed = try await run(fixture, exit: .code(1)) { invocation in
      self.write(["decision": "dismissed"], to: invocation.resultFile)
    }
    #expect(finalState(dismissed) == .dismissed)
  }

  @Test func aMissingResultIsNeverApproval() async throws {
    let fixture = try Fixture()
    let harness = try await run(fixture, exit: .code(0))
    #expect(finalState(harness) == .notApproved(.missingResult))
    let feedbackExit = try await run(fixture, exit: .code(1))
    #expect(finalState(feedbackExit) == .notApproved(.missingResult))
  }

  @Test func aStaleSnapshotIsNeverApproval() async throws {
    let fixture = try Fixture()
    let harness = try await run(fixture, exit: .code(0)) { invocation in
      self.write(self.approved(fixture), to: invocation.resultFile)
      // The plan is edited after approval, keeping its filename.
      try? Data("# Plan\nDo something else.\n".utf8).write(to: URL(fileURLWithPath: fixture.plan))
    }
    #expect(finalState(harness) == .notApproved(.staleSnapshot))
    // An unreadable plan cannot be shown to match either.
    let gone = try Fixture()
    let vanished = try await run(gone, exit: .code(0)) { invocation in
      self.write(self.approved(gone), to: invocation.resultFile)
      try? FileManager.default.removeItem(atPath: gone.plan)
    }
    #expect(finalState(vanished) == .notApproved(.staleSnapshot))
  }

  @Test func aDisconnectedOrKilledLauncherIsNeverApproval() async throws {
    let fixture = try Fixture()
    let write: @Sendable (PrimeReviewInvocation) -> Void = { invocation in
      // Even a complete approval on disk does not count once the launcher was lost.
      self.write(self.approved(fixture), to: invocation.resultFile)
    }
    for exit in [PrimeReviewExit.signal(9), .signal(15), .lost, .code(130), .code(143)] {
      let harness = try await run(fixture, exit: exit, result: write)
      #expect(finalState(harness) == .notApproved(.disconnected), "exit \(exit)")
    }
  }

  @Test func cancellingTheReviewEndsItAsDisconnectedAndStopsOnlyTheLauncher() async throws {
    let fixture = try Fixture()
    let harness = harness(fixture) { _ in
      FakePrimeProcess(lines: [Self.reviewURL], exit: .code(0), holdsOpen: true)
    }
    try harness.coordinator.startReview(task: fixture.task, owner: fixture.owner, planPath: fixture.plan)
    harness.coordinator.cancel(taskID: fixture.task.id)
    await harness.coordinator.waitUntilFinished(taskID: fixture.task.id)
    #expect(harness.processes.value.first?.wasTerminated == true)
    #expect(finalState(harness) == .notApproved(.disconnected))
  }

  @Test func processFailuresAndTheGateErrorExitAreNeverApproval() async throws {
    let fixture = try Fixture()
    let write: @Sendable (PrimeReviewInvocation) -> Void = { invocation in
      self.write(self.approved(fixture), to: invocation.resultFile)
    }
    let gate = try await run(fixture, exit: .code(2), result: write)
    #expect(finalState(gate) == .notApproved(.gateError))
    for code: Int32 in [3, 4, 64, 127] {
      let harness = try await run(fixture, exit: .code(code), result: write)
      #expect(finalState(harness) == .notApproved(.processFailed(code)), "exit \(code)")
    }
  }

  @Test func garbageOrPartialResultsAreNeverApproval() async throws {
    let fixture = try Fixture()
    let samples: [String] = [
      "", "not json", "{", #"{"decision":"approved"}"#,
      #"{"decision":"approved","approvedSnapshot":{"path":"\#(fixture.plan)"}}"#,
      #"{"decision":"maybe"}"#, #"{"decision":"annotated"}"#,
    ]
    for sample in samples {
      let harness = try await run(fixture, exit: .code(0)) { invocation in
        try? Data(sample.utf8).write(to: URL(fileURLWithPath: invocation.resultFile))
      }
      #expect(finalState(harness)?.isApproval == false, "\(sample)")
      guard case .notApproved(.malformedResult) = finalState(harness) else {
        Issue.record("Expected malformed for \(sample), got \(String(describing: finalState(harness)))")
        continue
      }
    }
    let mismatched = try await run(fixture, exit: .code(0)) { invocation in
      self.write(self.approved(fixture, hash: "sha256:" + String(repeating: "0", count: 64)), to: invocation.resultFile)
    }
    #expect(mismatched.receipts.value.last?.state.isApproval == false)
    let otherFile = try await run(fixture, exit: .code(0)) { invocation in
      self.write(self.approved(fixture, path: "/tmp/other.md"), to: invocation.resultFile)
    }
    #expect(otherFile.receipts.value.last?.state.isApproval == false)
  }

  @Test func theExitStatusAndTheResultMustAgree() async throws {
    let fixture = try Fixture()
    let approvedWithFeedbackExit = try await run(fixture, exit: .code(1)) { invocation in
      self.write(self.approved(fixture), to: invocation.resultFile)
    }
    #expect(finalState(approvedWithFeedbackExit) == .notApproved(.inconsistentResult))
    let feedbackWithApprovalExit = try await run(fixture, exit: .code(0)) { invocation in
      self.write(["decision": "annotated", "feedback": "x"], to: invocation.resultFile)
    }
    #expect(finalState(feedbackWithApprovalExit) == .notApproved(.inconsistentResult))
    let dismissedWithApprovalExit = try await run(fixture, exit: .code(0)) { invocation in
      self.write(["decision": "dismissed"], to: invocation.resultFile)
    }
    #expect(finalState(dismissedWithApprovalExit) == .notApproved(.inconsistentResult))
  }

  // MARK: Receipt state and the delivery seam

  @Test func theDefaultDeliveryDeliversNothingAndTheReceiptSaysSo() async throws {
    let fixture = try Fixture()
    let harness = try await run(fixture, exit: .code(0)) { invocation in
      self.write(self.approved(fixture), to: invocation.resultFile)
    }
    let receipt = try #require(harness.receipts.value.last)
    #expect(receipt.state.isApproval)
    #expect(receipt.delivery == .notDelivered)
    #expect(receipt.summary == "Approved · Not sent to this session")
    #expect(harness.coordinator.receipts[fixture.task.id] == receipt)
    let states = harness.receipts.value.map(\.state)
    #expect(states.first == .starting)
    #expect(states.dropLast().allSatisfy { !$0.isFinished })
  }

  @Test func onlyAnApprovalOfTheCurrentSnapshotOrFeedbackIsOfferedToDelivery() async throws {
    let fixture = try Fixture()
    let delivery = DeliveryRecorder()
    let approval = try await run(fixture, exit: .code(0), result: { invocation in
      self.write(self.approved(fixture), to: invocation.resultFile)
    }, delivery: delivery)
    #expect(approval.receipts.value.last?.delivery == .delivered)
    #expect(delivery.requests.count == 1)
    #expect(delivery.requests.first?.session.sessionID == fixture.sessionID)
    #expect(delivery.requests.first?.taskID == fixture.task.id)
    _ = try await run(fixture, exit: .code(1), result: { invocation in
      self.write(["decision": "annotated", "feedback": "Rework."], to: invocation.resultFile)
    }, delivery: delivery)
    #expect(delivery.requests.count == 2)
    #expect(delivery.requests.last?.outcome == .annotated(feedback: "Rework."))

    let blocked = DeliveryRecorder()
    let write: @Sendable (PrimeReviewInvocation) -> Void = { invocation in
      self.write(self.approved(fixture), to: invocation.resultFile)
    }
    _ = try await run(fixture, exit: .code(2), result: write, delivery: blocked)
    _ = try await run(fixture, exit: .signal(9), result: write, delivery: blocked)
    _ = try await run(fixture, exit: .code(0), delivery: blocked)
    _ = try await run(fixture, exit: .code(1), result: { invocation in
      self.write(["decision": "dismissed"], to: invocation.resultFile)
    }, delivery: blocked)
    _ = try await run(fixture, exit: .code(0), result: { invocation in
      self.write(self.approved(fixture), to: invocation.resultFile)
      try? Data("changed\n".utf8).write(to: URL(fileURLWithPath: fixture.plan))
    }, delivery: blocked)
    #expect(blocked.requests.isEmpty)
  }

  // MARK: The real process wrapper, against a scripted stand-in executable

  @Test func theSystemLauncherReadsThePrintedURLAndExitStatus() async throws {
    let fixture = try Fixture()
    let script = fixture.root.appendingPathComponent("fake-launcher").path
    let body = """
      #!/bin/sh
      echo "Plannotator is running at \(Self.reviewURL)"
      echo "PRIME_AGENT_INTERNAL_X=${PRIME_AGENT_INTERNAL_X:-unset}" >&2
      echo '{"decision":"dismissed"}' > "$6"
      exit 1
      """
    try Data(body.utf8).write(to: URL(fileURLWithPath: script))
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script)
    let session = try PrimeTaskSessionReference(
      sessionID: fixture.sessionID, sessionFile: fixture.sessionFile, workingDirectory: fixture.directory)
    try FileManager.default.createDirectory(at: fixture.results, withIntermediateDirectories: true)
    let invocation = try PrimeReviewInvocation(
      executable: script, session: session, planPath: fixture.plan,
      resultFile: fixture.results.appendingPathComponent("r.json").path)
    let process = try SystemPrimeReviewProcess.launch(
      invocation, PrimeReviewInvocation.sanitizedEnvironment(["PRIME_AGENT_INTERNAL_X": "secret", "PATH": "/usr/bin:/bin"]))
    var lines: [String] = []
    for await line in process.lines { lines.append(line) }
    let exit = await process.waitForExit()
    #expect(exit == .code(1))
    #expect(lines.first == "Plannotator is running at \(Self.reviewURL)")
    #expect(lines.contains("PRIME_AGENT_INTERNAL_X=unset"))
    #expect(FileManager.default.fileExists(atPath: invocation.resultFile))
  }

  // MARK: Owner entry in the reducer

  @Test func theReceiptSummaryReachesTheHeaderWithoutRemovingAnyTile() async throws {
    let fixture = try Fixture()
    let review = CanvasNode(
      kind: .web, title: "Review", frame: .zero, taskReview: TaskReviewBinding(taskID: fixture.task.id))
    let store = Store(initialState: AppFeature.State(
      phase: .ready, canvas: CanvasFeature.State(nodes: [fixture.owner, review]),
      roomID: UUID(), tasks: [fixture.task])) { AppFeature() }
    store.send(.taskImmersionRequested(ownerID: fixture.owner.id, viewport: .default))
    store.send(.taskPrimeReviewReceipt(taskID: fixture.task.id, summary: "Approved · Not sent to this session"))
    #expect(store.taskReviewReceipts[fixture.task.id] == "Approved · Not sent to this session")
    #expect(store.canvas.taskImmersion?.receipt == "Approved · Not sent to this session")
    #expect(store.canvas.nodes[id: review.id] != nil)
    store.send(.taskPrimeReviewReceipt(taskID: UUID(), summary: "Other"))
    #expect(store.taskReviewReceipts.count == 1)
  }
}
