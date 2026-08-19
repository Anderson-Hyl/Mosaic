import Foundation
import MosaicCore
import MosaicPersistence

enum LobbyQuickStartAssembly {
  static func recentRooms(from outline: [RoomOutline]) -> [LobbyQuickStartRoom] {
    LobbyQuickStart.recentRooms(
      outline.compactMap { room in
        guard !room.isLobby else { return nil }
        return LobbyQuickStartRoom(
          id: room.id,
          name: room.name,
          lastOpenedAt: room.lastOpenedAt,
          tileCount: room.tileCount,
          hasFolder: room.directoryPath != nil,
          tint: room.tint
        )
      }
    )
  }
}
