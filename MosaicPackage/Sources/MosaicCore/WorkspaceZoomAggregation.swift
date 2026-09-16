import Foundation
import MosaicGeometry

/// Transient camera presentation, deliberately unrelated to persisted isFolded.
public struct WorkspaceZoomAggregation: Equatable, Sendable {
  public private(set) var isDistant = false
  public init() {}

  public mutating func update(zoom: Double) {
    guard zoom.isFinite, zoom > 0 else { return }
    if isDistant {
      if zoom >= 0.40 { isDistant = false }
    } else if zoom <= 0.28 {
      isDistant = true
    }
  }

  public func workspaceIDs(workspaces: [CanvasWorkspace], nodes: [CanvasNode],
    visibleWorld: CanvasRect, protectedNodeIDs: Set<CanvasNodeID>,
    zoom: Double = 1, previouslyAggregatedIDs: Set<UUID> = []) -> Set<UUID> {
    guard isDistant, zoom.isFinite, zoom > 0,
      visibleWorld.width.isFinite, visibleWorld.height.isFinite,
      visibleWorld.width > 0, visibleWorld.height > 0 else { return [] }
    // Enter only once the 56pt proxy has breathing room. Retain until its
    // center leaves the viewport; never hide members behind an offscreen hub.
    let entryInset = 40 / zoom
    let protected = Set(nodes.compactMap { protectedNodeIDs.contains($0.id) ? $0.workspaceID : nil })
    return Set(workspaces.compactMap { workspace in
      guard !protected.contains(workspace.id), let anchor = workspace.anchor,
        visibleWorld.contains(anchor) else { return nil }
      if !previouslyAggregatedIDs.contains(workspace.id) {
        let edgeDistance = min(anchor.x - visibleWorld.minX, visibleWorld.maxX - anchor.x,
          anchor.y - visibleWorld.minY, visibleWorld.maxY - anchor.y)
        guard edgeDistance >= entryInset else { return nil }
      }
      return workspace.id
    })
  }
}
