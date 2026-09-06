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
  }
}

extension AppFeature.State {
  var inspectorSubject: InspectorSubject {
    guard usesWorkspaceHarness, phase == .ready, roomID != nil,
      pendingWorkspaceFocus == nil
    else { return .empty }
    guard canvas.selection.isEmpty, canvas.focusedNodeID == nil else {
      return .unsupportedSelection
    }
    // activeWorkspaceID survives Escape and room restoration as directory
    // context. Only the current Hub presentation is an inspected selection.
    guard let expandedWorkspaceID,
      let workspace = canvas.workspaceDomains.first(where: { $0.id == expandedWorkspaceID })
    else { return .empty }
    let members = canvas.nodes.filter { $0.workspaceID == workspace.id }
    return .workspace(.init(
      value: workspace,
      memberCount: members.count,
      processMemberIDs: members.filter(\.kind.carriesProcess).map(\.id)
    ))
  }
}
