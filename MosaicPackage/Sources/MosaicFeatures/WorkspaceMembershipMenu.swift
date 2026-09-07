import Foundation
import MosaicComponents
import MosaicCore

public enum WorkspaceMembershipMenu {
  public static let connectPrefix = "mosaic.workspace.connect."
  public static let movePrefix = "mosaic.workspace.move."
  public static let disconnectID = "mosaic.workspace.disconnect"
  public static let connectMenuID = "mosaic.workspace.connect"
  public static let moveMenuID = "mosaic.workspace.move"
  public static let restartHereID = "mosaic.workspace.port.restart-here"
  public static let sendCdID = "mosaic.workspace.port.send-cd"

  public static let sendCdHelp =
    "Types a quoted cd into the live shell and can interrupt unsubmitted input."

  public static func entries(
    selectedMemberships: [UUID?],
    workspaces: [(id: UUID, name: String)]
  ) -> [MosaicContextMenuEntry] {
    guard !selectedMemberships.isEmpty else { return [] }
    let uniqueMemberships = Set(selectedMemberships)
    let allFree = uniqueMemberships == [nil]
    let anyMember = selectedMemberships.contains { $0 != nil }
    let sharedMembership: UUID? = {
      guard uniqueMemberships.count == 1, let only = uniqueMemberships.first else { return nil }
      return only
    }()

    var entries: [MosaicContextMenuEntry] = []
    if allFree {
      if let connect = destinationMenu(
        title: "Connect to Workspace…",
        menuID: connectMenuID,
        prefix: connectPrefix,
        destinations: workspaces,
        systemImage: "link"
      ) {
        entries.append(connect)
      }
    } else if let shared = sharedMembership {
      let moveTargets = workspaces.filter { $0.id != shared }
      if let move = destinationMenu(
        title: "Move to Workspace…",
        menuID: moveMenuID,
        prefix: movePrefix,
        destinations: moveTargets,
        systemImage: "arrow.left.arrow.right"
      ) {
        entries.append(move)
      }
      entries.append(disconnectItem())
    } else if anyMember {
      if let connect = destinationMenu(
        title: "Connect to Workspace…",
        menuID: connectMenuID,
        prefix: connectPrefix,
        destinations: workspaces,
        systemImage: "link"
      ) {
        entries.append(connect)
      }
      entries.append(disconnectItem())
    }
    return entries
  }

  public static func portEntries(
    workspaces: [(id: UUID, name: String)],
    currentWorkspaceID: UUID,
    kind: CanvasNodeKind,
    workspaceDirectory: String?,
    isTerminalRunning: Bool
  ) -> [MosaicContextMenuEntry] {
    let directory = TileDirectory.inherited(workspace: workspaceDirectory, room: nil)
    let canRestart = kind == .terminal && directory != nil
    let canSendCd = kind == .terminal && isTerminalRunning && directory != nil
    var entries: [MosaicContextMenuEntry] = [
      .item(
        MosaicContextMenuItem(
          id: restartHereID,
          title: "Restart here",
          systemImage: "arrow.triangle.2.circlepath",
          isEnabled: canRestart
        )
      ),
      .item(
        MosaicContextMenuItem(
          id: sendCdID,
          title: "Send cd…",
          systemImage: "terminal",
          isEnabled: canSendCd,
          accessibilityHelp: sendCdHelp
        )
      ),
      disconnectItem(),
    ]
    let moveTargets = workspaces.filter { $0.id != currentWorkspaceID }
    if let move = destinationMenu(
      title: "Move to…",
      menuID: moveMenuID,
      prefix: movePrefix,
      destinations: moveTargets,
      systemImage: "arrow.left.arrow.right"
    ) {
      entries.append(move)
    }
    return entries
  }

  public static func membershipTarget(from selected: String) -> UUID?? {
    if selected == disconnectID { return .some(nil) }
    if selected.hasPrefix(connectPrefix) {
      return UUID(uuidString: String(selected.dropFirst(connectPrefix.count))).map { .some($0) }
    }
    if selected.hasPrefix(movePrefix) {
      return UUID(uuidString: String(selected.dropFirst(movePrefix.count))).map { .some($0) }
    }
    return nil
  }

  public static func isMembershipSelection(_ selected: String) -> Bool {
    selected == disconnectID
      || selected.hasPrefix(connectPrefix)
      || selected.hasPrefix(movePrefix)
  }

  public static func cdCommand(for directory: String) -> String? {
    guard let quoted = AgentLaunch.shellQuoted(directory) else { return nil }
    return "cd \(quoted)"
  }

  private static func disconnectItem() -> MosaicContextMenuEntry {
    .item(
      MosaicContextMenuItem(
        id: disconnectID,
        title: "Disconnect from Workspace",
        systemImage: "link.badge.minus",
        isDestructive: true
      )
    )
  }

  private static func destinationMenu(
    title: String,
    menuID: String,
    prefix: String,
    destinations: [(id: UUID, name: String)],
    systemImage: String
  ) -> MosaicContextMenuEntry? {
    guard !destinations.isEmpty else { return nil }
    if destinations.count == 1, let dest = destinations.first {
      let name = dest.name.isEmpty ? "Untitled Workspace" : dest.name
      let flattenedTitle: String
      if title.hasPrefix("Connect") {
        flattenedTitle = "Connect to \(name)"
      } else if title.hasPrefix("Move to Workspace") {
        flattenedTitle = "Move to \(name)"
      } else {
        flattenedTitle = "Move to \(name)"
      }
      return .item(
        MosaicContextMenuItem(
          id: prefix + dest.id.uuidString,
          title: flattenedTitle,
          systemImage: systemImage
        )
      )
    }
    return .item(
      MosaicContextMenuItem(
        id: menuID,
        title: title,
        systemImage: systemImage,
        submenu: destinations.map { dest in
          let name = dest.name.isEmpty ? "Untitled Workspace" : dest.name
          return .item(
            MosaicContextMenuItem(
              id: prefix + dest.id.uuidString,
              title: name,
              systemImage: "folder"
            )
          )
        }
      )
    )
  }
}
