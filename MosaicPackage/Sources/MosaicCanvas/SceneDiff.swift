import Foundation
import MosaicCore

/// Pure, dependency-free diff between two canvas structure snapshots.
///
/// Used by the canvas view to decide which host-view and region-plate changes
/// are worth a short animation. Geometry only — selection, focus, viewport and
/// render tier are deliberately out of scope so pan/culling never looks like
/// a model mutation.
public struct SceneDiff: Equatable, Sendable {
  public var insertedNodeIDs: Set<CanvasNodeID>
  public var removedNodeIDs: Set<CanvasNodeID>
  /// Nodes present in both snapshots whose world frame changed.
  public var movedNodeIDs: Set<CanvasNodeID>

  public var insertedWorkspaceIDs: Set<UUID>
  public var removedWorkspaceIDs: Set<UUID>
  /// Workspaces present in both snapshots whose plate frame changed.
  public var movedWorkspaceIDs: Set<UUID>

  public init(
    insertedNodeIDs: Set<CanvasNodeID> = [],
    removedNodeIDs: Set<CanvasNodeID> = [],
    movedNodeIDs: Set<CanvasNodeID> = [],
    insertedWorkspaceIDs: Set<UUID> = [],
    removedWorkspaceIDs: Set<UUID> = [],
    movedWorkspaceIDs: Set<UUID> = []
  ) {
    self.insertedNodeIDs = insertedNodeIDs
    self.removedNodeIDs = removedNodeIDs
    self.movedNodeIDs = movedNodeIDs
    self.insertedWorkspaceIDs = insertedWorkspaceIDs
    self.removedWorkspaceIDs = removedWorkspaceIDs
    self.movedWorkspaceIDs = movedWorkspaceIDs
  }

  public var isEmpty: Bool {
    insertedNodeIDs.isEmpty
      && removedNodeIDs.isEmpty
      && movedNodeIDs.isEmpty
      && insertedWorkspaceIDs.isEmpty
      && removedWorkspaceIDs.isEmpty
      && movedWorkspaceIDs.isEmpty
  }

  public var hasNodeChanges: Bool {
    !insertedNodeIDs.isEmpty || !removedNodeIDs.isEmpty || !movedNodeIDs.isEmpty
  }

  /// Room switch / reload: the incoming set shares no ids with the outgoing
  /// one, so leftover hosts must be torn down rather than faded. An empty
  /// destination is still a replace — otherwise every tile becomes a departing
  /// ghost that survives the next room.
  public func isFullSceneReplace(incomingNodeIDs: Set<CanvasNodeID>) -> Bool {
    guard movedNodeIDs.isEmpty, insertedNodeIDs.isDisjoint(with: removedNodeIDs) else {
      return false
    }
    if incomingNodeIDs.isEmpty {
      return !removedNodeIDs.isEmpty && insertedNodeIDs.isEmpty
    }
    return !removedNodeIDs.isEmpty && insertedNodeIDs == incomingNodeIDs
  }

  /// Insert, delete or frame change of a workspace plate — the region layer
  /// crossfades for any of these.
  public var hasWorkspaceGeometryChanges: Bool {
    !insertedWorkspaceIDs.isEmpty
      || !removedWorkspaceIDs.isEmpty
      || !movedWorkspaceIDs.isEmpty
  }

  /// Diff model geometry only. Title/content/accent/layout changes that leave
  /// frames alone do not count as moves (hosts still update in place).
  public static func diff(
    from oldNodes: [CanvasNode],
    to newNodes: [CanvasNode],
    fromWorkspaces oldWorkspaces: [CanvasWorkspaceRegion] = [],
    toWorkspaces newWorkspaces: [CanvasWorkspaceRegion] = []
  ) -> SceneDiff {
    let oldNodeByID = Dictionary(uniqueKeysWithValues: oldNodes.map { ($0.id, $0) })
    let newNodeByID = Dictionary(uniqueKeysWithValues: newNodes.map { ($0.id, $0) })
    let oldNodeIDs = Set(oldNodeByID.keys)
    let newNodeIDs = Set(newNodeByID.keys)

    let insertedNodes = newNodeIDs.subtracting(oldNodeIDs)
    let removedNodes = oldNodeIDs.subtracting(newNodeIDs)
    var movedNodes: Set<CanvasNodeID> = []
    for id in oldNodeIDs.intersection(newNodeIDs) {
      if oldNodeByID[id]?.frame != newNodeByID[id]?.frame {
        movedNodes.insert(id)
      }
    }

    let oldWorkspaceByID = Dictionary(uniqueKeysWithValues: oldWorkspaces.map { ($0.id, $0) })
    let newWorkspaceByID = Dictionary(uniqueKeysWithValues: newWorkspaces.map { ($0.id, $0) })
    let oldWorkspaceIDs = Set(oldWorkspaceByID.keys)
    let newWorkspaceIDs = Set(newWorkspaceByID.keys)

    let insertedWorkspaces = newWorkspaceIDs.subtracting(oldWorkspaceIDs)
    let removedWorkspaces = oldWorkspaceIDs.subtracting(newWorkspaceIDs)
    var movedWorkspaces: Set<UUID> = []
    for id in oldWorkspaceIDs.intersection(newWorkspaceIDs) {
      if oldWorkspaceByID[id]?.frame != newWorkspaceByID[id]?.frame {
        movedWorkspaces.insert(id)
      }
    }

    return SceneDiff(
      insertedNodeIDs: insertedNodes,
      removedNodeIDs: removedNodes,
      movedNodeIDs: movedNodes,
      insertedWorkspaceIDs: insertedWorkspaces,
      removedWorkspaceIDs: removedWorkspaces,
      movedWorkspaceIDs: movedWorkspaces
    )
  }
}
