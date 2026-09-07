import Foundation
import MosaicCore

/// Classifies explicit membership only; neither geometry nor majority
/// directory can decide whether a selection is already one workspace.
enum WorkspaceCreationSelection: Equatable {
  case empty
  case invalid
  case existing(UUID)
  case free
  case mixed

  static func resolve(selection: Set<CanvasNodeID>, nodes: [CanvasNode], workspaceIDs: Set<UUID>) -> Self {
    guard !selection.isEmpty else { return .empty }
    let selected = nodes.filter { selection.contains($0.id) }
    guard Set(selected.map(\.id)) == selection,
      selected.allSatisfy({ $0.workspaceID.map(workspaceIDs.contains) ?? true })
    else { return .invalid }
    let memberships = Set(selected.compactMap(\.workspaceID))
    if memberships.isEmpty { return .free }
    if memberships.count == 1, selected.allSatisfy({ $0.workspaceID != nil }), let id = memberships.first {
      return .existing(id)
    }
    return .mixed
  }
}
