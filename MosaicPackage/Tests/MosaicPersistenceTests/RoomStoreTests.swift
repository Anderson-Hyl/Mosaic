import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import SQLiteData
import Testing

@testable import MosaicPersistence

@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
struct RoomStoreTests {
  @Test
  func loadOrCreateSeedsLobbyOnce() async throws {
    let first = try await RoomStore.loadOrCreateActiveRoom()
    #expect(first.roomID == Room.lobbyID)
    #expect(first.roomName == Room.lobbyName)
    #expect(first.isLobby)
    #expect(first.workspaceID == nil)
    #expect(first.nodes.isEmpty)
    #expect(first.workspaces.isEmpty)
    #expect(first.backgroundStyle == .grid)

    let second = try await RoomStore.loadOrCreateActiveRoom()
    #expect(second == first)

    let outline = try await RoomStore.loadOutline()
    #expect(outline.filter(\.isLobby).count == 1)
    #expect(outline.first?.id == Room.lobbyID)
  }

  @Test
  func relaunchOpensTheLastOpenedRoomNotTheLobby() async throws {
    let lobby = try await RoomStore.loadOrCreateActiveRoom()
    #expect(lobby.isLobby)
    let created = try await RoomStore.createRoom(
      name: "Studio",
      includeStarterWorkspace: false
    )
    let studio = try #require(created.first { $0.name == "Studio" })
    _ = try await RoomStore.activateWorkspace(roomID: studio.id, workspaceID: nil)

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.roomID == studio.id)
    #expect(!reloaded.isLobby)

    let outline = try await RoomStore.loadOutline()
    let opened = try #require(outline.first { $0.id == studio.id })
    #expect(opened.lastOpenedAt != nil)
    #expect(outline.first { $0.isLobby }?.id == Room.lobbyID)
  }

  @Test
  func renamingOrRebindingTheLobbyIsANoOp() async throws {
    let lobby = try await RoomStore.loadOrCreateActiveRoom()
    _ = try await RoomStore.renameRoom(roomID: lobby.roomID, name: "Kitchen")
    _ = try await RoomStore.updateRoom(
      roomID: lobby.roomID,
      name: "Kitchen",
      directoryPath: "/tmp"
    )
    let outline = try await RoomStore.loadOutline()
    let room = try #require(outline.first { $0.id == lobby.roomID })
    #expect(room.name == Room.lobbyName)
    #expect(room.directoryPath == nil)
  }

  @Test
  func loadRestoresLobbyNameAndClearsABoundFolder() async throws {
    let lobby = try await RoomStore.loadOrCreateActiveRoom()
    @Dependency(\.defaultDatabase) var database
    try await database.write { db in
      guard var room = try Room.find(lobby.roomID).fetchOne(db) else { return }
      room.name = "Kitchen"
      room.directoryPath = "/tmp"
      try Room.upsert { room }.execute(db)
    }
    let restored = try await RoomStore.loadOrCreateActiveRoom()
    #expect(restored.roomName == Room.lobbyName)
    #expect(restored.roomDirectory == nil)
  }

  @Test
  func deleteLobbyLeavesItInPlace() async throws {
    let lobby = try await RoomStore.loadOrCreateActiveRoom()
    let result = try await RoomStore.deleteRoom(roomID: lobby.roomID)
    #expect(result.outline.contains { $0.id == lobby.roomID && $0.isLobby })
    #expect(result.fallback.roomID == lobby.roomID)
    #expect(result.fallback.isLobby)
  }

  @Test
  func persistCanvasUpdatesViewportStyleAndTiles() async throws {
    let snapshot = try await RoomStore.seedDemoRoom()
    var nodes = snapshot.nodes
    nodes[0].frame = CanvasRect(x: 42, y: -7, width: 240, height: 160)
    nodes[0].title = "Vision notes (edited)"

    let viewport = CanvasViewport(center: CanvasPoint(x: 12, y: 34), zoom: 1.5)
    try await RoomStore.persistCanvas(
      roomID: snapshot.roomID,
      workspaceID: snapshot.workspaceID,
      viewport: viewport,
      backgroundStyle: .blank,
      nodes: nodes
    )

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.viewport == viewport.clamped())
    #expect(reloaded.backgroundStyle == .blank)
    #expect(reloaded.nodes[0].title == "Vision notes (edited)")
    #expect(reloaded.nodes[0].frame == nodes[0].frame)
    #expect(reloaded.nodes.count == nodes.count)
  }

  @Test
  func persistCanvasInsertsAndDeletesTiles() async throws {
    let snapshot = try await RoomStore.seedDemoRoom()
    var nodes = snapshot.nodes
    let added = CanvasNode(
      id: CanvasNodeID(rawValue: UUID(100)),
      kind: .note,
      title: "Fresh note",
      frame: CanvasRect(x: 0, y: 0, width: 240, height: 160)
    )
    nodes.append(added)
    nodes.removeAll { $0.id.rawValue == UUID(2) }

    try await RoomStore.persistCanvas(
      roomID: snapshot.roomID,
      workspaceID: snapshot.workspaceID,
      viewport: snapshot.viewport,
      backgroundStyle: snapshot.backgroundStyle,
      nodes: nodes
    )

    let reloaded = try await RoomStore.loadOrCreateActiveRoom()
    #expect(reloaded.nodes.count == nodes.count)
    #expect(reloaded.nodes.contains(where: { $0.title == "Fresh note" }))
    #expect(!reloaded.nodes.contains(where: { $0.id.rawValue == UUID(2) }))
  }

  @Test
  func appSoundtrackSurvivesCanvasSave() async throws {
    let snapshot = try await RoomStore.seedDemoRoom()
    let soundtrack = RoomSoundtrack(
      id: "song.7",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/song/helplessness-blues/7")!
    )

    try await AppSettingsStore.setSoundtrack(soundtrack)
    #expect(try await AppSettingsStore.loadSoundtrack() == soundtrack)

    try await RoomStore.persistCanvas(
      roomID: snapshot.roomID,
      workspaceID: snapshot.workspaceID,
      viewport: snapshot.viewport,
      backgroundStyle: .dots,
      nodes: snapshot.nodes
    )

    #expect(try await AppSettingsStore.loadSoundtrack() == soundtrack)
    let afterCanvas = try await RoomStore.loadOrCreateActiveRoom()
    #expect(afterCanvas.backgroundStyle == .dots)

    try await AppSettingsStore.setSoundtrack(nil)
    #expect(try await AppSettingsStore.loadSoundtrack() == nil)
  }
}
