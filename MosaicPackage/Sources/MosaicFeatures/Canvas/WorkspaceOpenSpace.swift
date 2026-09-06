import Foundation
import MosaicCore

struct WorkspaceOpenSpace {
  var workspace: CanvasWorkspacePresentation
  var anchor: CanvasPoint
  var members: [CanvasNode]
  var bounds: CanvasRect
  var obstacles: [CanvasRect]

  init?(id: UUID, nodes: [CanvasNode], workspaces: [CanvasWorkspacePresentation]) {
    let matches = workspaces.filter { $0.id == id }
    guard matches.count == 1, let workspace = matches.first, let anchor = workspace.anchor,
      anchor.x.isFinite, anchor.y.isFinite else { return nil }
    let members = nodes.filter { $0.workspaceID == id }
    let obstacles = nodes.filter { $0.workspaceID != id }.map(\.frame)
      + workspaces.filter { $0.id != id }.map { item in
        item.anchor.map(Self.hubBounds) ?? item.frame
      }
    guard (nodes.map(\.frame) + obstacles + [workspace.frame]).allSatisfy(Self.finite) else { return nil }
    let bounds = members.filter { !$0.frame.isEmpty }.reduce(Self.hubBounds(anchor)) { $0.union($1.frame) }
    guard Self.finite(bounds) else { return nil }
    self.workspace = workspace
    self.anchor = anchor
    self.members = members
    self.bounds = bounds
    self.obstacles = obstacles.filter { !$0.isEmpty }
  }

  var isClear: Bool {
    !obstacles.contains { $0.intersects(bounds.expanded(by: CanvasFeature.openSpaceMargin / 2)) }
  }

  func relocation() -> OpenSpaceRelocation? {
    let destination = CanvasFeature.freeFrame(size: bounds.size, near: bounds.center,
      avoiding: obstacles, margin: CanvasFeature.openSpaceMargin)
    guard destination != bounds, Self.finite(destination),
      !obstacles.contains(where: { $0.intersects(destination.expanded(by: CanvasFeature.openSpaceMargin / 2)) })
    else { return nil }
    let delta = CanvasPoint(x: destination.minX - bounds.minX, y: destination.minY - bounds.minY)
    return OpenSpaceRelocation(oldBounds: bounds, newBounds: destination,
      nodeUpdates: members.map { .init(id: $0.id, frame: $0.frame.offset(by: delta)) },
      regionID: workspace.id,
      regionFrame: workspace.frame.isEmpty ? workspace.frame : workspace.frame.offset(by: delta),
      regionAnchor: CanvasPoint(x: anchor.x + delta.x, y: anchor.y + delta.y))
  }

  private static func hubBounds(_ anchor: CanvasPoint) -> CanvasRect {
    CanvasRect(x: anchor.x - 40, y: anchor.y - 40, width: 80, height: 80)
  }

  private static func finite(_ rect: CanvasRect) -> Bool {
    rect.minX.isFinite && rect.minY.isFinite && rect.maxX.isFinite && rect.maxY.isFinite
      && rect.width.isFinite && rect.height.isFinite && rect.width >= 0 && rect.height >= 0
  }
}
