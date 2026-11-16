import Foundation
import MosaicCore

/// Orders snapshots when the edit is handled, before their effects are scheduled.
/// This is runtime state only; undo creates a new request just like any other edit.
public final class CanvasSaveSequence: @unchecked Sendable {
  private let lock = NSLock()
  private var revision: UInt64 = 0
  private var latest: [UUID: UInt64] = [:]
  private var completedTaskReviews: [CanvasNodeID: UUID] = [:]

  public init() {}

  public func next(roomID: UUID) -> CanvasSaveToken {
    lock.lock()
    defer { lock.unlock() }
    revision += 1
    latest[roomID] = revision
    return CanvasSaveToken(sequence: self, roomID: roomID, revision: revision)
  }

  public func completeTaskReview(_ id: CanvasNodeID, taskID: UUID) {
    lock.lock()
    defer { lock.unlock() }
    completedTaskReviews[id] = taskID
  }

  fileprivate func isCompletedTaskReview(_ node: CanvasNode) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    guard let taskID = node.taskReview?.taskID else { return false }
    return completedTaskReviews[node.id] == taskID
  }

  public func invalidateAll() {
    lock.lock()
    defer { lock.unlock() }
    latest.removeAll()
  }

  fileprivate func isCurrent(roomID: UUID, revision: UInt64) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    return latest[roomID] == revision
  }
}

public struct CanvasSaveToken: Sendable {
  fileprivate let sequence: CanvasSaveSequence
  fileprivate let roomID: UUID
  fileprivate let revision: UInt64

  func isCurrent(for roomID: UUID) -> Bool {
    self.roomID == roomID && sequence.isCurrent(roomID: roomID, revision: revision)
  }

  func isCompletedTaskReview(_ node: CanvasNode) -> Bool {
    sequence.isCompletedTaskReview(node)
  }
}
