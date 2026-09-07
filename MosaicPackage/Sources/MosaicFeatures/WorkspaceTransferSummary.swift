import Foundation
import MosaicCore

/// Snapshot of the exact membership being confirmed, not a new source of truth.
public struct WorkspaceTransferSummary: Equatable, Sendable {
  public var text: String
  public var memberIDs: Set<CanvasNodeID>
  public var originalBindings: [CanvasNodeID: UUID]

  static func make(nodes: [CanvasNode], workspaces: [CanvasWorkspace]) -> Self? {
    let bound = nodes.filter { $0.workspaceID != nil }
    guard !bound.isEmpty else { return nil }
    let bindings = Dictionary(uniqueKeysWithValues: bound.compactMap { node in
      node.workspaceID.map { (node.id, $0) }
    })
    let counts = Dictionary(grouping: bound, by: { $0.workspaceID! }).mapValues(\.count)
    let freeCount = nodes.count - bound.count
    var lines = ["Creating this workspace will move \(bound.count) existing \(bound.count == 1 ? "tile" : "tiles"):"]
    for workspace in workspaces where counts[workspace.id] != nil {
      let count = counts[workspace.id]!
      lines.append("• \(workspace.name): \(count) \(count == 1 ? "tile" : "tiles")")
    }
    if freeCount > 0 {
      lines.append("Also connects \(freeCount) unassigned \(freeCount == 1 ? "tile" : "tiles").")
    }
    lines.append("Tile positions and sizes stay unchanged. Cancel makes no changes.")
    return Self(text: lines.joined(separator: "\n"), memberIDs: Set(nodes.map(\.id)), originalBindings: bindings)
  }

  func matches(nodes: [CanvasNode]) -> Bool {
    let selected = nodes.filter { memberIDs.contains($0.id) }
    return Set(selected.map(\.id)) == memberIDs
      && Dictionary(uniqueKeysWithValues: selected.compactMap { node in
        node.workspaceID.map { (node.id, $0) }
      }) == originalBindings
  }
}
