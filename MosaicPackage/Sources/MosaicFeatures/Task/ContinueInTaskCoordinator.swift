import Foundation
import MosaicCore

/// Continue in Task: the conversation already running in a tile becomes a
/// Task, without the Start Task form.
///
/// The Task review bridge can only be given to an agent at process start, so
/// every provider except Prime is stopped and resumed on the same session id
/// with the bridge. The order keeps the user's conversation safe:
///
/// 1. Name the conversation exactly from the running process
///    (`LiveSessionEvidence`, Kiro's lock). No evidence, no action.
/// 2. Check the provider's dependencies. Nothing has changed yet.
/// 3. Ask. Then check that nothing moved while the dialog was up.
/// 4. Stop the tile's processes. If any survive, stop here: no Task exists
///    and nothing resumes next to the survivors.
/// 5. Create the Task. On failure, resume the conversation as it was.
/// 6. Resume with the bridge. On failure, delete the Task, restore the tile
///    and resume the conversation as it was.
/// 7. Enter Task.
///
/// All side effects are in `Environment`, so the order is testable.
@MainActor
final class ContinueInTaskCoordinator {
  struct Conversation: Equatable, Sendable {
    /// Exact id, session file and folder.
    var configuration: AgentTileConfiguration
    /// Prime reviews run outside the agent, so it is bound without a restart.
    var restarts: Bool
  }

  enum Refusal: Error, Equatable, LocalizedError, Sendable {
    case noAgent
    case alreadyTask
    case busy
    case lingering(AgentTool?)
    case unsupported(AgentTool)
    case noExactID(AgentTool)
    case notOnDisk(AgentTool)
    case changed
    case didNotExit(AgentTool)

    var errorDescription: String? {
      switch self {
      case .noAgent: "No agent is running in this tile."
      case .alreadyTask: "This tile is already a Task."
      case .busy: "Another Task is being started. Try again in a moment."
      case .lingering(let tool):
        "A previous \(tool?.title ?? "agent") process from this tile is still running. Mosaic will not resume the conversation next to it."
      case .unsupported(let tool): "\(tool.title) conversations cannot continue in Task."
      case .noExactID(let tool):
        "Mosaic cannot tell exactly which \(tool.title) conversation is running here. Start it from an Agent tile, or with an explicit session id, to continue it in Task."
      case .notOnDisk(let tool):
        "Mosaic cannot find this \(tool.title) conversation on disk yet. Send it a message, then try again."
      case .changed: "The conversation in this tile changed. Nothing was restarted."
      case .didNotExit(let tool):
        "\(tool.title) did not exit, so it was not restarted and no Task was created."
      }
    }
  }

  struct Environment {
    /// Why the tile cannot start a conversion right now (already a Task,
    /// another start in flight, survivors of an earlier stop), or nil.
    var blocker: @MainActor (CanvasNodeID) -> Refusal?
    /// The exact conversation running in the tile.
    var conversation: @MainActor (CanvasNodeID) -> Result<Conversation, Refusal>
    /// The provider's dependency checks for this folder.
    var preflight: @MainActor (AgentTileConfiguration) throws -> Void
    var confirm: @MainActor (AgentTool) async -> Bool
    /// Stores the exact configuration on the tile (no Task yet) and returns
    /// the tile as it now is: the state to restore on failure.
    var bind: @MainActor (CanvasNodeID, AgentTileConfiguration) -> CanvasNode?
    /// Stops the tile's processes; returns the survivors.
    var stop: @MainActor (CanvasNodeID) async -> Set<Int32>
    var createTask: @MainActor (CanvasNodeID, AgentTileConfiguration) async throws -> MosaicTask
    /// Resumes the conversation with the Task bridge.
    var start: @MainActor (MosaicTask, CanvasNodeID) throws -> Void
    /// Deletes the Task and puts the tile back to `restored`.
    var rollBack: @MainActor (MosaicTask, _ restored: CanvasNode) async -> Void
    /// Resumes the conversation as it was before, without the bridge.
    var relaunch: @MainActor (CanvasNodeID) -> Void
    var enter: @MainActor (CanvasNodeID) -> Void
    var setRestarting: @MainActor (CanvasNodeID, Bool) -> Void
    var report: @MainActor (String) -> Void
    var log: @MainActor (String) -> Void
  }

  private let environment: Environment

  init(environment: Environment) {
    self.environment = environment
  }

  func run(_ id: CanvasNodeID) async {
    let env = environment
    func refuse(_ message: String) {
      env.log("refused: " + message)
      env.report(message)
    }
    if let blocker = env.blocker(id) { return refuse(blocker.localizedDescription) }
    let conversation: Conversation
    switch env.conversation(id) {
    case .success(let found): conversation = found
    case .failure(let refusal): return refuse(refusal.localizedDescription)
    }
    let configuration = conversation.configuration
    let tool = configuration.tool
    env.log("continue \(tool.rawValue) id=\(configuration.sessionID?.uuidString ?? "-") file=\(configuration.sessionFile ?? "-") dir=\(configuration.workingDirectory ?? "-")")

    guard conversation.restarts else {
      guard env.bind(id, configuration) != nil else { return refuse(Refusal.changed.localizedDescription) }
      do {
        _ = try await env.createTask(id, configuration)
        env.enter(id)
      } catch {
        refuse(error.localizedDescription)
      }
      return
    }

    do { try env.preflight(configuration) } catch { return refuse(error.localizedDescription) }
    guard await env.confirm(tool) else { return env.log("cancelled") }
    if let blocker = env.blocker(id) { return refuse(blocker.localizedDescription) }
    guard case .success(let again) = env.conversation(id), again == conversation else {
      return refuse(Refusal.changed.localizedDescription)
    }
    guard let restored = env.bind(id, configuration) else { return refuse(Refusal.changed.localizedDescription) }

    env.setRestarting(id, true)
    defer { env.setRestarting(id, false) }
    let survivors = await env.stop(id)
    guard survivors.isEmpty else {
      env.log("survivors \(survivors.sorted())")
      return refuse(Refusal.didNotExit(tool).localizedDescription)
    }
    let task: MosaicTask
    do {
      task = try await env.createTask(id, configuration)
    } catch {
      env.log("task not created: \(error.localizedDescription)")
      env.relaunch(id)
      return env.report(error.localizedDescription + " The conversation was resumed as it was.")
    }
    do {
      try env.start(task, id)
    } catch {
      env.log("restart failed: \(error.localizedDescription)")
      await env.rollBack(task, restored)
      env.relaunch(id)
      return env.report(error.localizedDescription + " The Task was removed and the conversation resumed as it was.")
    }
    env.log("restarted with bridge")
    env.enter(id)
  }
}
