import Foundation
import MosaicCore
import Testing

@testable import MosaicFeatures

/// The order of Continue in Task is what keeps the user's conversation safe.
@MainActor
@Suite struct ContinueInTaskCoordinatorTests {
  private struct Failure: LocalizedError {
    var errorDescription: String? { "boom" }
  }

  @MainActor private final class Fake {
    var calls: [String] = []
    var reports: [String] = []
    var blocker: ContinueInTaskCoordinator.Refusal?
    var conversation: Result<ContinueInTaskCoordinator.Conversation, ContinueInTaskCoordinator.Refusal>
    var preflightFails = false
    var confirms = true
    var survivors: Set<Int32> = []
    var createFails = false
    var startFails = false
    var conversationAfterConfirm: Result<ContinueInTaskCoordinator.Conversation, ContinueInTaskCoordinator.Refusal>?
    var restarting: [Bool] = []
    let id = CanvasNodeID()
    let task: MosaicTask

    init(tool: AgentTool = .grok, restarts: Bool = true) {
      var configuration = AgentTileConfiguration(tool: tool, sessionID: UUID(), workingDirectory: "/tmp")
      configuration.sessionFile = "/tmp/summary.json"
      conversation = .success(.init(configuration: configuration, restarts: restarts))
      task = MosaicTask(title: "T", goal: "G", sourceTileID: id, sessionTileID: id)
    }

    func environment() -> ContinueInTaskCoordinator.Environment {
      .init(
        blocker: { _ in self.blocker },
        conversation: { _ in self.conversation },
        preflight: { _ in
          self.calls.append("preflight")
          if self.preflightFails { throw Failure() }
        },
        confirm: { _ in
          self.calls.append("confirm")
          if let next = self.conversationAfterConfirm { self.conversation = next }
          return self.confirms
        },
        bind: { _, _ in
          self.calls.append("bind")
          return CanvasNode(kind: .agent, title: "Grok", frame: .zero)
        },
        stop: { _ in
          self.calls.append("stop")
          return self.survivors
        },
        createTask: { _, _ in
          self.calls.append("create")
          if self.createFails { throw Failure() }
          return self.task
        },
        start: { _, _ in
          self.calls.append("start")
          if self.startFails { throw Failure() }
        },
        rollBack: { _, _ in self.calls.append("rollBack") },
        relaunch: { _ in self.calls.append("relaunch") },
        enter: { _ in self.calls.append("enter") },
        setRestarting: { _, value in self.restarting.append(value) },
        report: { self.reports.append($0) },
        log: { _ in }
      )
    }

    func run() async {
      await ContinueInTaskCoordinator(environment: environment()).run(id)
    }
  }

  @Test func successStopsBeforeCreatingThenStartsAndEnters() async {
    let fake = Fake()
    await fake.run()
    #expect(fake.calls == ["preflight", "confirm", "bind", "stop", "create", "start", "enter"])
    #expect(fake.reports.isEmpty)
    #expect(fake.restarting == [true, false])
  }

  @Test func noExactConversationChangesNothing() async {
    let fake = Fake()
    fake.conversation = .failure(.noExactID(.claude))
    await fake.run()
    #expect(fake.calls.isEmpty)
    #expect(fake.reports.count == 1)
  }

  @Test func blockerChangesNothing() async {
    let fake = Fake()
    fake.blocker = .lingering(.grok)
    await fake.run()
    #expect(fake.calls.isEmpty)
    #expect(fake.reports.count == 1)
  }

  @Test func missingDependenciesStopNothing() async {
    let fake = Fake()
    fake.preflightFails = true
    await fake.run()
    #expect(fake.calls == ["preflight"])
    #expect(fake.reports == ["boom"])
  }

  @Test func cancelStopsNothingAndIsSilent() async {
    let fake = Fake()
    fake.confirms = false
    await fake.run()
    #expect(fake.calls == ["preflight", "confirm"])
    #expect(fake.reports.isEmpty)
  }

  @Test func conversationChangedDuringDialogStopsNothing() async {
    let fake = Fake()
    fake.conversationAfterConfirm = .failure(.noAgent)
    await fake.run()
    #expect(!fake.calls.contains("stop"))
    #expect(fake.reports.count == 1)
  }

  @Test func survivorsMeanNoTask() async {
    let fake = Fake()
    fake.survivors = [123]
    await fake.run()
    #expect(fake.calls == ["preflight", "confirm", "bind", "stop"])
    #expect(fake.reports.count == 1)
    #expect(fake.restarting == [true, false])
  }

  @Test func taskCreationFailureResumesConversation() async {
    let fake = Fake()
    fake.createFails = true
    await fake.run()
    #expect(fake.calls == ["preflight", "confirm", "bind", "stop", "create", "relaunch"])
    #expect(fake.reports.count == 1)
  }

  @Test func bridgeStartFailureRemovesTaskAndResumes() async {
    let fake = Fake()
    fake.startFails = true
    await fake.run()
    #expect(fake.calls == ["preflight", "confirm", "bind", "stop", "create", "start", "rollBack", "relaunch"])
    #expect(!fake.calls.contains("enter"))
    #expect(fake.reports.count == 1)
  }

  @Test func primeIsBoundWithoutRestartAndEntersTask() async {
    let fake = Fake(tool: .prime, restarts: false)
    await fake.run()
    #expect(fake.calls == ["bind", "create", "enter"])
  }

  @Test func primeBindingFailureIsReportedNotAForm() async {
    let fake = Fake(tool: .prime, restarts: false)
    fake.createFails = true
    await fake.run()
    #expect(fake.calls == ["bind", "create"])
    #expect(fake.reports == ["boom"])
  }
}
