import Foundation
import MosaicCore
import Testing

struct JumpPaletteCatalogTests {
  private let agent = CanvasNodeID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!)
  private let note = CanvasNodeID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!)
  private let remote = CanvasNodeID(rawValue: UUID(uuidString: "00000000-0000-0000-0000-00000000000C")!)
  private let otherRoom = UUID(uuidString: "00000000-0000-0000-0000-00000000000D")!

  @Test
  func emptyQueryKeepsSourceOrder() {
    let items = JumpPaletteCatalog.items(
      loadedTiles: [
        JumpPaletteSourceTile(
          id: note,
          title: "Scratch",
          kind: .note,
          status: .quiet
        ),
        JumpPaletteSourceTile(
          id: agent,
          title: "Agent · rebase",
          kind: .agent,
          status: .waiting,
          subtitle: "waiting · 4 min",
          waitingAt: Date(timeIntervalSince1970: 10)
        ),
      ],
      elsewhereWaiting: [
        JumpPaletteSourceTile(
          id: remote,
          title: "Agent · terminal",
          kind: .agent,
          roomID: otherRoom,
          roomName: "Mosaic",
          status: .waiting,
          subtitle: "waiting",
          waitingAt: Date(timeIntervalSince1970: 1)
        )
      ],
      rooms: [JumpPaletteSourceRoom(id: otherRoom, name: "Mosaic")]
    )

    #expect(items.map(\.section) == [
      .loadedTile, .loadedTile, .waitingElsewhere, .room, .action, .action,
    ])
    #expect(items[0].title == "Agent · rebase", "waiting tiles on this room come first")
    #expect(items[1].title == "Scratch")
    #expect(items[2].title == "Agent · terminal — Mosaic")
    #expect(items[3].title == "Mosaic")
    #expect(items[3].systemImage == "square.grid.2x2")
    #expect(items[4].destination == .action(.prReview))
    #expect(items[5].destination == .action(.worktree))
  }

  @Test
  func queryFiltersByTitleAndRecipeLabel() {
    let items = JumpPaletteCatalog.items(
      loadedTiles: [
        JumpPaletteSourceTile(id: agent, title: "Agent · rebase", kind: .agent),
        JumpPaletteSourceTile(id: note, title: "Scratch", kind: .note),
      ],
      rooms: [JumpPaletteSourceRoom(id: otherRoom, name: "Mosaic")]
    )

    let agents = JumpPaletteCatalog.filter(items, query: "ag")
    #expect(agents.map(\.title) == ["Agent · rebase"])

    let recipes = JumpPaletteCatalog.filter(items, query: "review")
    #expect(recipes.map(\.destination) == [.action(.prReview)])

    let rooms = JumpPaletteCatalog.filter(items, query: "mosaic")
    #expect(rooms.map(\.destination) == [.room(otherRoom)])
  }

  @Test
  func emptyFilterIsANoOp() {
    let items = JumpPaletteCatalog.items(
      loadedTiles: [
        JumpPaletteSourceTile(id: note, title: "Scratch", kind: .note)
      ]
    )
    #expect(JumpPaletteCatalog.filter(items, query: "   ").count == items.count)
  }

  @Test
  func blankTitleFallsBackToKind() {
    let items = JumpPaletteCatalog.items(
      loadedTiles: [
        JumpPaletteSourceTile(id: note, title: "", kind: .terminal)
      ]
    )
    #expect(items.first?.title == "Terminal")
  }

  @Test
  func lobbyRoomUsesAHouse() {
    let lobby = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
    let items = JumpPaletteCatalog.items(
      loadedTiles: [],
      rooms: [JumpPaletteSourceRoom(id: lobby, name: "Lobby", isLobby: true)],
      includeActions: false
    )
    #expect(items.map(\.systemImage) == ["house.fill"])
    #expect(items.map(\.destination) == [.room(lobby)])
  }
}
