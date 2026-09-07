#if DEBUG
import Foundation
import MosaicCore

/// Camera-independent geometry. Membership/frame changes invalidate only their
/// own relation; metadata, folding and viewport changes do not change routes.
struct WorkspaceCircleRouteCache {
  struct Input: Equatable {
    var anchor: CanvasPoint
    var frame: CanvasRect
    var titleHeight: Double
  }
  struct Entry {
    var input: Input
    var result: WorkspaceCircleRouting.Result
  }
  private(set) var entries: [ConnectionID: Entry] = [:]
  private(set) var members: [UUID: [CanvasNode]] = [:]
  private(set) var recomputeCount = 0
  private(set) var titleHeight: Double?

  mutating func update(workspaces: [CanvasWorkspace], nodes: [CanvasNode], titleHeight: Double) {
    self.titleHeight = titleHeight
    members = Dictionary(grouping: nodes.filter { $0.workspaceID != nil }, by: { $0.workspaceID! })
    var retained = Set<ConnectionID>()
    for workspace in workspaces {
      guard let anchor = workspace.anchor else { continue }
      for node in members[workspace.id] ?? [] {
        let id = ConnectionID(workspaceID: workspace.id, nodeID: node.id)
        retained.insert(id)
        let input = Input(anchor: anchor, frame: node.frame, titleHeight: min(titleHeight, node.frame.height))
        guard entries[id]?.input != input else { continue }
        entries[id] = Entry(input: input, result: WorkspaceCircleRouting.route(
          id: id, center: anchor, radius: 40, tile: node.frame,
          titleBarHeight: input.titleHeight, cornerInset: 6, clearance: 24))
        recomputeCount += 1
      }
    }
    entries = entries.filter { retained.contains($0.key) }
  }
}
#endif
