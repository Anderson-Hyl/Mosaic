import Foundation
import MosaicCore

struct WorkspaceCircleRouteCache {
  struct Input: Equatable {
    var anchor: CanvasPoint
    var frame: CanvasRect
    var titleHeight: Double
    var siblingIndex: Int
    var siblingCount: Int
  }
  struct Entry {
    var input: Input
    var result: WorkspaceWireRouter.Result
  }
  private(set) var entries: [ConnectionID: Entry] = [:]
  private(set) var members: [UUID: [CanvasNode]] = [:]
  private(set) var recomputeCount = 0
  private(set) var titleHeight: Double?
  private(set) var shape: WorkspaceWireRouter.Shape = .circuit

  mutating func update(
    workspaces: [CanvasWorkspace],
    nodes: [CanvasNode],
    titleHeight: Double,
    shape: WorkspaceWireRouter.Shape,
    parameters: WorkspaceWireRouter.Parameters
  ) {
    if self.shape != shape {
      entries.removeAll(keepingCapacity: true)
    }
    self.shape = shape
    self.titleHeight = titleHeight
    members = Dictionary(grouping: nodes.filter { $0.workspaceID != nil }, by: { $0.workspaceID! })
    var retained = Set<ConnectionID>()
    for workspace in workspaces {
      guard let anchor = workspace.anchor else { continue }
      let siblings = (members[workspace.id] ?? []).sorted {
        $0.id.rawValue.uuidString < $1.id.rawValue.uuidString
      }
      let siblingCount = siblings.count
      for (index, node) in siblings.enumerated() {
        let id = ConnectionID(workspaceID: workspace.id, nodeID: node.id)
        retained.insert(id)
        let input = Input(
          anchor: anchor,
          frame: node.frame,
          titleHeight: min(titleHeight, node.frame.height),
          siblingIndex: index,
          siblingCount: siblingCount)
        if entries[id]?.input == input { continue }
        let previous: WorkspaceWireRouter.Previous? = {
          guard case let .routed(route) = entries[id]?.result else { return nil }
          return WorkspaceWireRouter.Previous(edge: route.tileEdge, family: route.family)
        }()
        var parameters = parameters
        parameters.titleBarHeight = input.titleHeight
        entries[id] = Entry(
          input: input,
          result: WorkspaceWireRouter.route(
            id: id,
            center: anchor,
            tile: node.frame,
            siblingIndex: index,
            siblingCount: siblingCount,
            previous: previous,
            shape: shape,
            parameters: parameters))
        recomputeCount += 1
      }
    }
    entries = entries.filter { retained.contains($0.key) }
  }
}
