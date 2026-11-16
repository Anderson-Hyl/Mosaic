import Foundation
import MosaicCore

@MainActor
public final class TaskReviewRouter {
  public struct PreparedReview: Equatable, Sendable {
    public let id: UUID
    public let environment: [String: String]
  }

  public enum RouteError: Error, Equatable, LocalizedError {
    case unavailable
    case invalidSource
    case conflict
    case completed
    case unsupportedSession(AgentTool)

    public var errorDescription: String? {
      switch self {
      case .unavailable: "Task review routing is unavailable in this app instance."
      case .invalidSource: "This review launch no longer matches its task conversation."
      case .conflict: "This review launch already belongs to another page. Start a new review launch."
      case .completed: "This review was delivered to its session and cannot be opened for another decision."
      case let .unsupportedSession(tool): "Task page interaction is not connected for \(tool.title). The conversation has not been replaced."
      }
    }
  }

  private struct Launch {
    var task: MosaicTask
    var configuration: AgentTileConfiguration
    var capability: String
    var tileID: CanvasNodeID?
    var url: PlannotatorReviewURL?
    var completion: TaskReviewCompletion?
    var abandoned = false
  }

  private var launches: [UUID: Launch] = [:]
  private var endpoint: String?
  private var browser: String?

  public init() {}

  public func enable(endpoint: String, browser: String) {
    self.endpoint = endpoint
    self.browser = browser
  }

  public func disable() {
    launches.removeAll()
    endpoint = nil
    browser = nil
  }

  public func prepare(task: MosaicTask, owner: CanvasNode?) throws -> PreparedReview {
    guard let endpoint, let browser else { throw RouteError.unavailable }
    let configuration = try TaskSessionBinding.configuration(for: owner)
    guard owner?.id == task.sessionTileID else { throw RouteError.invalidSource }
    let id = UUID()
    let capability = UUID().uuidString + UUID().uuidString
    launches[id] = Launch(task: task, configuration: configuration, capability: capability)
    return PreparedReview(id: id, environment: [
      "MOSAIC_MCP_SOCKET": endpoint,
      TaskReviewRoute.browserEnvironment: browser,
      TaskReviewRoute.capabilityEnvironment: capability,
      TaskReviewRoute.launchEnvironment: id.uuidString,
    ])
  }

  /// Prime reviews run `plannotator-prime` as a Mosaic-owned child process, so
  /// they need no MCP endpoint, browser helper or environment injection. The
  /// launch still pins the owner's exact conversation for hosting.
  public func prepareHosted(task: MosaicTask, owner: CanvasNode?) throws -> (id: UUID, capability: String) {
    let configuration = try TaskSessionBinding.configuration(for: owner)
    guard owner?.id == task.sessionTileID else { throw RouteError.invalidSource }
    let id = UUID()
    let capability = UUID().uuidString + UUID().uuidString
    launches[id] = Launch(task: task, configuration: configuration, capability: capability)
    return (id, capability)
  }

  public func resolve(
    id: UUID, capability: String, task: MosaicTask?, owner: CanvasNode?,
    url: PlannotatorReviewURL
  ) throws -> (task: MosaicTask, tileID: CanvasNodeID?, isNew: Bool) {
    let launch = try validatedLaunch(id: id, capability: capability, task: task, owner: owner)
    guard launch.completion == nil else { throw RouteError.completed }
    if let previous = launch.url, previous != url { throw RouteError.conflict }
    return (launch.task, launch.tileID, launch.tileID == nil)
  }

  public func taskID(for id: UUID, capability: String) -> UUID? {
    guard let launch = launches[id], launch.capability == capability else { return nil }
    return launch.task.id
  }

  public func commit(id: UUID, tileID: CanvasNodeID, url: PlannotatorReviewURL) {
    guard var launch = launches[id], launch.completion == nil else { return }
    launch.tileID = tileID
    launch.url = url
    launches[id] = launch
  }

  public func complete(
    handoff: TaskReviewHandoff, capability: String, task: MosaicTask?, owner: CanvasNode?,
    receipt: TaskReviewReceipt
  ) throws -> TaskReviewCompletion {
    var launch = try validatedLaunch(id: handoff.reviewID, capability: capability, task: task, owner: owner)
    guard receipt.handoff == handoff, handoff.taskID == launch.task.id,
      launch.configuration.tool.taskCapability != nil, handoff.sessionID == launch.configuration.sessionID,
      handoff.sessionFile == launch.configuration.sessionFile,
      handoff.workingDirectory == launch.configuration.workingDirectory,
      let tileID = launch.tileID, launch.url != nil
    else { throw RouteError.invalidSource }
    if let completion = launch.completion {
      guard completion.receipt == receipt else { throw RouteError.conflict }
      return completion
    }
    let completion = TaskReviewCompletion(ownerTileID: launch.task.sessionTileID, reviewTileID: tileID, receipt: receipt)
    launch.completion = completion
    launches[handoff.reviewID] = launch
    return completion
  }

  /// Marks one launch's open review as ended without a decision. Returns the
  /// review tile to show as unavailable, or nil when nothing is open (never
  /// opened, already delivered, or already marked). Never approves anything.
  public func abandon(
    id: UUID, capability: String, task: MosaicTask?, owner: CanvasNode?
  ) throws -> CanvasNodeID? {
    var launch = try validatedLaunch(id: id, capability: capability, task: task, owner: owner)
    guard launch.completion == nil, !launch.abandoned, let tileID = launch.tileID else { return nil }
    launch.abandoned = true
    launches[id] = launch
    return tileID
  }

  /// The owner conversation of `tool` ended: every review it still has open is gone.
  public func abandonOpenReviews(taskID: UUID, tool: AgentTool) -> [CanvasNodeID] {
    var tiles: [CanvasNodeID] = []
    for (id, var launch) in launches
    where launch.task.id == taskID && launch.configuration.tool == tool
      && launch.completion == nil && !launch.abandoned {
      guard let tileID = launch.tileID else { continue }
      launch.abandoned = true
      launches[id] = launch
      tiles.append(tileID)
    }
    return tiles
  }

  private func validatedLaunch(
    id: UUID, capability: String, task: MosaicTask?, owner: CanvasNode?
  ) throws -> Launch {
    guard let launch = launches[id], launch.capability == capability,
      let task, task == launch.task, owner?.id == task.sessionTileID,
      let configuration = try? TaskSessionBinding.configuration(for: owner),
      configuration.tool == launch.configuration.tool,
      configuration.sessionID == launch.configuration.sessionID,
      configuration.workingDirectory == launch.configuration.workingDirectory,
      configuration.sessionFile == launch.configuration.sessionFile
    else { throw RouteError.invalidSource }
    return launch
  }
}
