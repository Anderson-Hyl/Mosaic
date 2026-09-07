import Foundation
import MosaicCore

/// A read-only projection, not a second selection store. Window visibility is
/// owned by the native split item and never follows this value.
enum InspectorSubject: Equatable {
  case empty
  case unsupportedSelection
  case workspace(Workspace)

  struct Workspace: Equatable {
    var value: CanvasWorkspace
    var memberCount: Int
    var processMemberIDs: [CanvasNodeID]
    var members: [Member] = []
    var shortcutOwners: [Int: String] = [:]
    var destinations: [Destination] = []
    var roomDestinations: [Destination] = []
  }

  struct Destination: Equatable {
    var id: UUID
    var name: String
  }

  struct Member: Equatable {
    var id: CanvasNodeID
    var title: String
    var kind: CanvasNodeKind
    /// Persistent fold/reveal only; camera aggregation is not membership state.
    var isHidden: Bool
  }
}

extension AppFeature.State {
  var inspectorSubject: InspectorSubject {
    guard usesWorkspaceHarness, phase == .ready, roomID != nil,
      pendingWorkspaceFocus == nil
    else { return .empty }
    // activeWorkspaceID survives Escape and room restoration as directory
    // context. Only the current Hub presentation is an inspected selection.
    guard let expandedWorkspaceID,
      let workspace = canvas.workspaceDomains.first(where: { $0.id == expandedWorkspaceID })
    else { return canvas.selection.isEmpty && canvas.focusedNodeID == nil ? .empty : .unsupportedSelection }
    let selectedIDs = canvas.selection.union(canvas.focusedNodeID.map { [$0] } ?? [])
    guard selectedIDs.allSatisfy({ canvas.nodes[id: $0]?.workspaceID == workspace.id }) else {
      return .unsupportedSelection
    }
    let members = canvas.nodes.filter { $0.workspaceID == workspace.id }
    return .workspace(.init(
      value: workspace,
      memberCount: members.count,
      processMemberIDs: members.filter(\.kind.carriesProcess).map(\.id),
      members: members.map {
        .init(id: $0.id, title: $0.title, kind: $0.kind,
          isHidden: workspace.isFolded && !revealedWorkspaceMemberIDs.contains($0.id))
      },
      shortcutOwners: canvas.workspaceDomains.reduce(into: [:]) { result, other in
        guard other.id != workspace.id, let digit = other.shortcutDigit else { return }
        result[digit] = other.name.isEmpty ? "Untitled Workspace" : other.name
      },
      destinations: canvas.workspaceDomains.filter { $0.id != workspace.id }.map {
        .init(id: $0.id, name: $0.name.isEmpty ? "Untitled Workspace" : $0.name)
      },
      roomDestinations: outline.filter { $0.id != roomID }.map {
        .init(id: $0.id, name: $0.name.isEmpty ? "Untitled Room" : $0.name)
      }
    ))
  }
}
