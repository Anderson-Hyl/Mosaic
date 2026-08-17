import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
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
  func loadOrCreateSeedsDefaultRoomOnce() async throws {
    let first = try await RoomStore.loadOrCreateActiveRoom()
    #expect(first.roomID == UUID(0))
    #expect(first.workspaceID == UUID(1))
    #expect(first.nodes.count == 4)
    #expect(first.nodes.map(\.title) == [
      "Readme",
      "Repo shell",
      "Scratch",
      "Far tile",
    ])
    #expect(first.backgroundStyle == .grid)

    let second = try await RoomStore.loadOrCreateActiveRoom()
    #expect(second == first)
  }

  @Test
  func persistCanvasUpdatesViewportStyleAndTiles() async throws {
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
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
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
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
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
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
