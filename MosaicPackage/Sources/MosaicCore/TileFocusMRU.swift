import Foundation
import MosaicGeometry

/// Per-room focus stack for MRU bounce.
///
/// Newest first. Adjacent repeats collapse; the list caps at `capacity`.
/// Runtime only — not persisted, not undoable. A room switch keeps the
/// stacks; a relaunch starts empty.
public struct TileFocusMRU: Equatable, Sendable {
  public static let capacity = 10

  public private(set) var stacks: [UUID: [CanvasNodeID]]

  public init(stacks: [UUID: [CanvasNodeID]] = [:]) {
    self.stacks = stacks
  }

  public func ids(in roomID: UUID) -> [CanvasNodeID] {
    stacks[roomID] ?? []
  }

  /// Records a whitelist focus. No-op when `id` is already on top.
  public mutating func record(_ id: CanvasNodeID, in roomID: UUID) {
    var stack = stacks[roomID] ?? []
    if stack.first == id { return }
    stack.removeAll { $0 == id }
    stack.insert(id, at: 0)
    if stack.count > Self.capacity {
      stack = Array(stack.prefix(Self.capacity))
    }
    stacks[roomID] = stack
  }

  /// Swaps the two most recent tiles. Returns the new current tile, or
  /// `nil` when the room has fewer than two entries.
  @discardableResult
  public mutating func bounce(in roomID: UUID) -> CanvasNodeID? {
    var stack = stacks[roomID] ?? []
    guard stack.count >= 2 else { return nil }
    stack.swapAt(0, 1)
    stacks[roomID] = stack
    return stack[0]
  }

  /// Swaps the two newest eligible entries in place. Ineligible entries stay
  /// in the stack at their exact positions, so a presentation-only filter
  /// (such as folded hidden members) never prunes or reshuffles stored MRU.
  @discardableResult
  public mutating func bounce(
    in roomID: UUID,
    eligible: Set<CanvasNodeID>
  ) -> CanvasNodeID? {
    var stack = stacks[roomID] ?? []
    let indices = stack.indices.filter { eligible.contains(stack[$0]) }
    guard indices.count >= 2 else { return nil }
    stack.swapAt(indices[0], indices[1])
    stacks[roomID] = stack
    return stack[indices[0]]
  }

  public mutating func remove(_ id: CanvasNodeID) {
    for key in stacks.keys {
      stacks[key]?.removeAll { $0 == id }
      if stacks[key]?.isEmpty == true {
        stacks[key] = nil
      }
    }
  }

  public mutating func prune(keeping known: Set<CanvasNodeID>, in roomID: UUID) {
    guard var stack = stacks[roomID] else { return }
    stack.removeAll { !known.contains($0) }
    stacks[roomID] = stack.isEmpty ? nil : stack
  }
}

/// In-flight ⌥Tab walk. The stack is snapshotted at start so later
/// records cannot reshuffle the HUD. Camera preview does not change
/// focus until commit.
public struct TileFocusWalk: Equatable, Sendable {
  public var roomID: UUID
  public var originViewport: CanvasViewport
  public var originFocused: CanvasNodeID?
  public var ids: [CanvasNodeID]
  public var index: Int

  public init(
    roomID: UUID,
    originViewport: CanvasViewport,
    originFocused: CanvasNodeID?,
    ids: [CanvasNodeID],
    index: Int
  ) {
    self.roomID = roomID
    self.originViewport = originViewport
    self.originFocused = originFocused
    self.ids = ids
    self.index = index
  }

  public var highlightedID: CanvasNodeID? {
    ids.indices.contains(index) ? ids[index] : nil
  }

  public mutating func step() {
    guard !ids.isEmpty else { return }
    index = (index + 1) % ids.count
  }
}
