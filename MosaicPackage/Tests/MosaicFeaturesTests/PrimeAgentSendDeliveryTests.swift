import CryptoKit
import Foundation
import MosaicCore
import Testing

@testable import MosaicFeatures

/// A scripted `prime-agent`. Never starts or contacts a real Prime session.
private final class FakeSendRunner: PrimeAgentSendRunner, @unchecked Sendable {
  private let lock = NSLock()
  private var _sends: [(agent: String, message: String)] = []
  private var _lists = 0
  var sessions: [PrimeSessionDiscovery.ListedSession]?
  var result: PrimeSendResult = .exited(0, output: "")

  var sends: [(agent: String, message: String)] { lock.withLock { _sends } }
  var lists: Int { lock.withLock { _lists } }

  init(sessions: [PrimeSessionDiscovery.ListedSession]?) { self.sessions = sessions }

  func listSessions() async -> [PrimeSessionDiscovery.ListedSession]? {
    lock.withLock { _lists += 1 }
    return sessions
  }

  func send(agent: String, message: String) async -> PrimeSendResult {
    lock.withLock { _sends.append((agent, message)) }
    return result
  }
}

@Suite(.serialized)
struct PrimeAgentSendDeliveryTests {
  private struct Fixture {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("prime-send-" + UUID().uuidString)
    let sessionID = UUID()
    let plan = "/work/plan.md"
    let reference: PrimeTaskSessionReference
    var ledgerURL: URL { root.appendingPathComponent("delivered.json") }

    init() throws {
      let sessionID = self.sessionID
      let directory = root.appendingPathComponent("project").path
      try FileManager.default.createDirectory(at: root.appendingPathComponent("project"), withIntermediateDirectories: true)
      try FileManager.default.createDirectory(at: root.appendingPathComponent("sessions"), withIntermediateDirectories: true)
      let file = root.appendingPathComponent("sessions/\(sessionID.uuidString.lowercased()).jsonl").path
      let header = #"{"type":"session","version":3,"id":"\#(sessionID.uuidString.lowercased())","cwd":"\#(directory)"}"#
      try Data((header + "\n").utf8).write(to: URL(fileURLWithPath: file))
      reference = try PrimeTaskSessionReference(sessionID: sessionID, sessionFile: file, workingDirectory: directory)
    }

    func listed(agent: String? = "91bf442301b4", lifecycle: String = "live", isChild: Bool = false)
      -> PrimeSessionDiscovery.ListedSession
    {
      .init(
        sessionID: sessionID, sessionFile: reference.sessionFile, workingDirectory: reference.workingDirectory,
        workerPid: 1, lifecycle: lifecycle, isChild: isChild, agentID: agent)
    }

    func approval(text: String = "# Plan\n", resultFile: String = "/r/1.json") throws -> PrimeReviewDeliveryRequest {
      let digest = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
      let json = try JSONSerialization.data(withJSONObject: [
        "decision": "approved",
        "approvedSnapshot": ["path": plan, "hash": "sha256:" + digest, "text": text],
      ])
      return PrimeReviewDeliveryRequest(
        taskID: UUID(), session: reference, planPath: plan,
        outcome: try PrimeReviewResult.parse(json, expectedPlanPath: plan), resultFile: resultFile)
    }

    func feedback(_ text: String, resultFile: String) -> PrimeReviewDeliveryRequest {
      PrimeReviewDeliveryRequest(
        taskID: UUID(), session: reference, planPath: plan, outcome: .annotated(feedback: text),
        resultFile: resultFile)
    }

    func delivery(_ runner: FakeSendRunner) -> PrimeAgentSendDelivery {
      PrimeAgentSendDelivery(runner: runner, ledger: PrimeDeliveryLedger(url: ledgerURL))
    }
  }

  @Test func approvalIsSentOnceWithFollowUpToTheExactAgent() async throws {
    let fixture = try Fixture()
    let runner = FakeSendRunner(sessions: [fixture.listed()])
    let request = try fixture.approval()
    let delivery = fixture.delivery(runner)

    #expect(await delivery.deliver(request) == .delivered)
    #expect(runner.sends.count == 1)
    #expect(runner.sends[0].agent == "91bf442301b4")
    #expect(runner.sends[0].message == request.message)
    #expect(runner.sends[0].message.contains("Path: /work/plan.md"))
    #expect(runner.sends[0].message.contains("Hash: sha256:"))

    // A second delivery of the same snapshot never sends again.
    #expect(await delivery.deliver(request) == .delivered)
    #expect(runner.sends.count == 1)
  }

  @Test func relaunchDoesNotResendADeliveredResult() async throws {
    let fixture = try Fixture()
    let request = try fixture.approval()
    let first = FakeSendRunner(sessions: [fixture.listed()])
    #expect(await fixture.delivery(first).deliver(request) == .delivered)

    // A new process: new delivery, new ledger instance over the same file.
    let second = FakeSendRunner(sessions: [fixture.listed()])
    #expect(await fixture.delivery(second).deliver(request) == .delivered)
    #expect(second.sends.isEmpty)
    #expect(second.lists == 0)
  }

  @Test func differentSnapshotAndFeedbackAreSeparateResults() async throws {
    let fixture = try Fixture()
    let runner = FakeSendRunner(sessions: [fixture.listed()])
    let delivery = fixture.delivery(runner)
    _ = await delivery.deliver(try fixture.approval(text: "# One\n"))
    _ = await delivery.deliver(try fixture.approval(text: "# Two\n"))
    _ = await delivery.deliver(fixture.feedback("Rework.", resultFile: "/r/a.json"))
    _ = await delivery.deliver(fixture.feedback("Rework.", resultFile: "/r/b.json"))
    #expect(runner.sends.count == 4)
    let keys = Set([
      try fixture.approval(text: "# One\n").idempotencyKey, try fixture.approval(text: "# Two\n").idempotencyKey,
      fixture.feedback("Rework.", resultFile: "/r/a.json").idempotencyKey,
      fixture.feedback("Rework.", resultFile: "/r/b.json").idempotencyKey,
    ])
    #expect(keys.count == 4)
    #expect(runner.sends[2].message.hasSuffix("Rework."))
  }

  @Test func failedSendIsShownAndNeverRetried() async throws {
    let fixture = try Fixture()
    let runner = FakeSendRunner(sessions: [fixture.listed()])
    runner.result = .exited(1, output: "agent busy\n")
    let request = try fixture.approval()
    let delivery = fixture.delivery(runner)

    let first = await delivery.deliver(request)
    guard case let .failed(message) = first else { Issue.record("expected failed, got \(first)"); return }
    #expect(message.contains("agent busy"))

    runner.result = .exited(0, output: "")
    guard case .failed = await delivery.deliver(request) else { Issue.record("retried"); return }
    #expect(runner.sends.count == 1)
    // Also after a relaunch.
    let relaunched = FakeSendRunner(sessions: [fixture.listed()])
    guard case .failed = await fixture.delivery(relaunched).deliver(request) else { Issue.record("retried"); return }
    #expect(relaunched.sends.isEmpty)
  }

  @Test func timeoutIsUnconfirmedNotDeliveredAndNeverResent() async throws {
    let fixture = try Fixture()
    let runner = FakeSendRunner(sessions: [fixture.listed()])
    runner.result = .timedOut
    let request = try fixture.approval()
    let delivery = fixture.delivery(runner)

    guard case .unconfirmed = await delivery.deliver(request) else { Issue.record("expected unconfirmed"); return }
    runner.result = .exited(0, output: "")
    guard case .unconfirmed = await delivery.deliver(request) else { Issue.record("expected unconfirmed"); return }
    #expect(runner.sends.count == 1)
    // Crash between claim and result looks the same after relaunch.
    let relaunched = FakeSendRunner(sessions: [fixture.listed()])
    guard case .unconfirmed = await fixture.delivery(relaunched).deliver(request) else {
      Issue.record("expected unconfirmed"); return
    }
    #expect(relaunched.sends.isEmpty)
  }

  @Test func launchFailureIsReportedAsFailed() async throws {
    let fixture = try Fixture()
    let runner = FakeSendRunner(sessions: [fixture.listed()])
    runner.result = .launchFailed("prime-agent was not found.")
    guard case let .failed(message) = await fixture.delivery(runner).deliver(try fixture.approval()) else {
      Issue.record("expected failed"); return
    }
    #expect(message == "prime-agent was not found.")
  }

  @Test func noExactLiveConversationMeansNoSend() async throws {
    let fixture = try Fixture()
    let cases: [[PrimeSessionDiscovery.ListedSession]?] = [
      nil, [], [fixture.listed(lifecycle: "saved")], [fixture.listed(isChild: true)],
      [fixture.listed(agent: nil)], [fixture.listed(agent: "--steer")],
      [fixture.listed(agent: "a"), fixture.listed(agent: "b")],
    ]
    for sessions in cases {
      let runner = FakeSendRunner(sessions: sessions)
      guard case .failed = await fixture.delivery(runner).deliver(try fixture.approval(resultFile: UUID().uuidString)) else {
        Issue.record("expected failed for \(String(describing: sessions))"); continue
      }
      #expect(runner.sends.isEmpty)
    }
  }

  @Test func messageComesFromTheResultOnly() async throws {
    let fixture = try Fixture()
    let approved = try fixture.approval(text: "# Plan\nBody must not be echoed.\n")
    #expect(!approved.message.contains("Body must not be echoed"))
    #expect(fixture.feedback("Fix $(rm -rf /) `x` ; y", resultFile: "/r").message.contains("Fix $(rm -rf /) `x` ; y"))
  }

  @Test func dismissalIsNeverSent() async throws {
    let fixture = try Fixture()
    let runner = FakeSendRunner(sessions: [fixture.listed()])
    let request = PrimeReviewDeliveryRequest(
      taskID: UUID(), session: fixture.reference, planPath: fixture.plan, outcome: .dismissed)
    #expect(await fixture.delivery(runner).deliver(request) == .notApplicable)
    #expect(runner.sends.isEmpty)
  }

  @Test func receiptSummaryNeverClaimsUnconfirmedAsSent() {
    let receipt = PrimeReviewReceipt(
      taskID: UUID(), planPath: "/p.md", state: .feedback("x"), delivery: .unconfirmed("later"))
    #expect(receipt.summary == "Changes requested · Send unconfirmed: later")
  }
}
