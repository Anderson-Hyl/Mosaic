import Foundation

public struct TaskImmersion: Equatable, Sendable {
  public var taskID: UUID
  public var title: String
  public var sessionTileID: CanvasNodeID
  public var reviewTileID: CanvasNodeID?
  public var originViewport: CanvasViewport
  public var originSelection: Set<CanvasNodeID>
  public var originFocusedNodeID: CanvasNodeID?
  public var receipt: String?

  public init(
    taskID: UUID, title: String, sessionTileID: CanvasNodeID,
    originViewport: CanvasViewport, originSelection: Set<CanvasNodeID>,
    originFocusedNodeID: CanvasNodeID?
  ) {
    self.taskID = taskID
    self.title = title
    self.sessionTileID = sessionTileID
    self.originViewport = originViewport
    self.originSelection = originSelection
    self.originFocusedNodeID = originFocusedNodeID
  }

  public var presentedNodeID: CanvasNodeID { reviewTileID ?? sessionTileID }
}
