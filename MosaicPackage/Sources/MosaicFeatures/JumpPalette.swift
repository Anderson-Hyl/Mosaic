import Foundation
import MosaicCanvas
import MosaicCore
import MosaicPersistence

extension AppFeature {
  public enum JumpPaletteAction: Equatable, Sendable {
    case opened
    case dismissed
    case pick(JumpPalettePick)
  }
}

public enum JumpPalettePick: Equatable, Sendable {
  case tile(CanvasNodeID, fullscreen: Bool)
  case workspace(UUID)
  case elsewhere(roomID: UUID, tileID: CanvasNodeID, fullscreen: Bool)
  case room(UUID)
  case action(JumpPaletteActionID)
}

enum JumpPaletteAssembly {
  @MainActor
  static func items(
    nodes: some Sequence<CanvasNode>,
    workspaces: [CanvasWorkspace] = [],
    includeWorkspaceHubs: Bool = true,
    loadedRoomID: UUID?,
    outline: [RoomOutline],
    attention: TileAttentionStore,
    elsewhere: [RoomStore.TileJumpRecord],
    isPresentingMaximize: Bool = false,
    now: Date = Date()
  ) -> [JumpPaletteItem] {
    let loaded = nodes.map { node -> JumpPaletteSourceTile in
      let record = attention.record(for: node.id)
      return JumpPaletteSourceTile(
        id: node.id,
        title: node.title,
        kind: node.kind,
        roomID: loadedRoomID,
        shortcutDigit: node.shortcutDigit,
        status: record?.status ?? .quiet,
        subtitle: record.flatMap { TileAttentionCopy.tag(for: $0, now: now) },
        waitingAt: record?.status == .waiting ? record?.updatedAt : nil,
        profile: node.effectiveProfile
      )
    }
    let loadedIDs = Set(nodes.map(\.id))
    let remote = elsewhere.compactMap { tile -> JumpPaletteSourceTile? in
      let id = CanvasNodeID(rawValue: tile.id)
      guard !loadedIDs.contains(id) else { return nil }
      let record = attention.record(for: id)
      return JumpPaletteSourceTile(
        id: id,
        title: tile.title,
        kind: tile.kind,
        roomID: tile.roomID,
        roomName: tile.roomName,
        shortcutDigit: tile.shortcutDigit,
        status: record?.status ?? .waiting,
        subtitle: record.flatMap { TileAttentionCopy.tag(for: $0, now: now) },
        waitingAt: record?.updatedAt,
        profile: tile.profile
      )
    }
    let rooms = outline.compactMap { room -> JumpPaletteSourceRoom? in
      guard room.id != loadedRoomID else { return nil }
      return JumpPaletteSourceRoom(id: room.id, name: room.name, isLobby: room.isLobby)
    }
    let memberCounts = Dictionary(grouping: nodes.compactMap(\.workspaceID), by: { $0 })
      .mapValues(\.count)
    let loadedWorkspaces: [JumpPaletteSourceWorkspace] = includeWorkspaceHubs
      ? workspaces.map { workspace in
        let rawSubtitle = workspace.directoryPath ?? workspace.summary
        let subtitle = !rawSubtitle.isEmpty
          ? String(rawSubtitle.prefix(120))
          : nil
        return JumpPaletteSourceWorkspace(
          id: workspace.id,
          name: workspace.name,
          subtitle: subtitle,
          memberCount: memberCounts[workspace.id] ?? 0,
          shortcutDigit: workspace.shortcutDigit
        )
      }
      : []
    return JumpPaletteCatalog.items(
      loadedTiles: loaded,
      loadedWorkspaces: loadedWorkspaces,
      elsewhereWaiting: remote,
      rooms: rooms,
      includeNewWorkspace: !isPresentingMaximize
    )
  }
}
