import Foundation
import MosaicGeometry

public enum LobbyGraduate {
  public static let splitRoomItemID = "mosaic.graduate.split-room"
  public static let encloseWorkspaceItemID = "mosaic.graduate.enclose-workspace"
  public static let enclosePadding: Double = 12

  public static func encloseFrame<S: Sequence>(
    tiles: S,
    padding: Double = enclosePadding,
    titleInset: Double = WorkspaceLayout.titleInset
  ) -> CanvasRect? where S.Element == CanvasRect {
    var union: CanvasRect?
    for frame in tiles {
      union = union.map { $0.union(frame) } ?? frame
    }
    guard let union, !union.isEmpty else { return nil }
    return CanvasRect(
      x: union.minX - padding,
      y: union.minY - titleInset - padding,
      width: union.width + padding * 2,
      height: union.height + titleInset + padding * 2
    )
  }
}

public enum WorkspaceBirth {
  public static func hubFrame(
    selection: [CanvasRect],
    hubSize: CanvasSize = ExpandedWorkspaceLayout.minimumSize,
    occupied: [CanvasRect] = [],
    gap: Double = ExpandedWorkspaceLayout.frontColumnGutter
  ) -> CanvasRect? {
    var union: CanvasRect?
    for frame in selection where !frame.isEmpty {
      union = union.map { $0.union(frame) } ?? frame
    }
    guard let union, !union.isEmpty, hubSize.width > 0, hubSize.height > 0 else { return nil }

    let candidates: [CanvasRect] = [
      CanvasRect(
        x: union.minX - gap - hubSize.width,
        y: union.minY,
        width: hubSize.width,
        height: hubSize.height
      ),
      CanvasRect(
        x: union.minX,
        y: union.minY - gap - hubSize.height,
        width: hubSize.width,
        height: hubSize.height
      ),
      CanvasRect(
        x: union.maxX + gap,
        y: union.minY,
        width: hubSize.width,
        height: hubSize.height
      ),
      CanvasRect(
        x: union.minX,
        y: union.maxY + gap,
        width: hubSize.width,
        height: hubSize.height
      ),
    ]

    let blockers = occupied.filter { occupiedFrame in
      !occupiedFrame.isEmpty && !selection.contains(where: { $0 == occupiedFrame })
    }
    for candidate in candidates {
      if !blockers.contains(where: { $0.intersects(candidate) }) {
        return candidate
      }
    }
    return candidates[0]
  }
}

public enum WorkspaceContextNotice: Equatable, Sendable {
  case shellRestart(directory: String, nodeID: CanvasNodeID)
  case agentNew(directory: String, workspaceID: UUID, tool: AgentTool)

  public var message: String {
    switch self {
    case let .shellRestart(directory, _):
      return "Shell started in \(Self.displayPath(directory))"
    case let .agentNew(directory, _, _):
      return "Agent keeps \(Self.displayPath(directory))"
    }
  }

  public var actionTitle: String {
    switch self {
    case .shellRestart:
      return "Restart here"
    case .agentNew:
      return "Start a new agent here"
    }
  }

  public static func notices(
    connectedNodeIDs: [CanvasNodeID],
    workspaceID: UUID,
    nodes: [CanvasNode],
    workspaces: [CanvasWorkspace],
    sessionDirectory: (CanvasNodeID) -> String?,
    isRunning: (CanvasNodeID) -> Bool
  ) -> [WorkspaceContextNotice] {
    guard let workspace = workspaces.first(where: { $0.id == workspaceID }),
      let workspaceDirectory = TileDirectory.inherited(workspace: workspace.directoryPath, room: nil)
    else { return [] }

    var notices: [WorkspaceContextNotice] = []
    for id in connectedNodeIDs {
      guard let node = nodes.first(where: { $0.id == id }), isRunning(id) else { continue }
      let launch = sessionDirectory(id) ?? TileDirectory.resolvedLaunch(
        node: node,
        workspaces: workspaces,
        room: nil
      )
      guard TileDirectory.isDirectoryLagging(launch: launch, workspace: workspaceDirectory),
        let launch
      else { continue }
      switch node.kind {
      case .terminal:
        notices.append(.shellRestart(directory: launch, nodeID: id))
      case .agent:
        let tool = node.agentTool ?? .claude
        notices.append(.agentNew(directory: launch, workspaceID: workspaceID, tool: tool))
      default:
        break
      }
    }
    return notices
  }

  private static func displayPath(_ path: String) -> String {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    if path == home { return "~" }
    if path.hasPrefix(home + "/") {
      return "~" + String(path.dropFirst(home.count))
    }
    return path
  }
}
