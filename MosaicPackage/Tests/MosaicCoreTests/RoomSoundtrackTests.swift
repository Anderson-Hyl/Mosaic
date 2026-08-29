import Foundation
import Testing

@testable import MosaicCore

struct RoomSoundtrackTests {
  @Test
  func rawValueRoundTripsAndKeepsSortedKeys() {
    let soundtrack = RoomSoundtrack(
      id: "song.42",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/song/helplessness-blues/42")!,
      artworkURL: URL(string: "https://example.com/{w}x{h}.jpg")
    )
    let raw = soundtrack.rawValue
    #expect(raw.contains("\"artistName\""))
    #expect(RoomSoundtrack(raw: raw) == soundtrack)
  }

  @Test
  func emptyAndGarbageRawAreNil() {
    #expect(RoomSoundtrack(raw: "") == nil)
    #expect(RoomSoundtrack(raw: "   ") == nil)
    #expect(RoomSoundtrack(raw: "{") == nil)
    #expect(RoomSoundtrack(raw: "{\"id\":\"\"}") == nil)
  }

  @Test
  func displayNameJoinsTitleAndArtist() {
    let named = RoomSoundtrack(
      id: "1",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/s/1")!
    )
    #expect(named.displayName == "Helplessness Blues  ·  Fleet Foxes")

    let untitled = RoomSoundtrack(
      id: "1",
      title: "Helplessness Blues",
      artistName: "  ",
      url: URL(string: "https://music.apple.com/s/1")!
    )
    #expect(untitled.displayName == "Helplessness Blues")
  }

  @Test
  func albumKindRoundTrips() {
    let soundtrack = RoomSoundtrack(
      kind: .album,
      id: "448545204",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/album/helplessness-blues/448545204")!
    )
    #expect(soundtrack.kindLabel == "Album")
    #expect(RoomSoundtrack(raw: soundtrack.rawValue) == soundtrack)
  }

  @Test
  func startTrackJoinsTheDisplayNameAndRoundTrips() {
    let album = RoomSoundtrack(
      kind: .album,
      id: "448545204",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/album/helplessness-blues/448545204")!
    )
    let started = album.startingAt(songID: "5", title: "Montezuma")
    #expect(started.displayName == "Montezuma  ·  Fleet Foxes")
    #expect(started.startSongID == "5")
    #expect(RoomSoundtrack(raw: started.rawValue) == started)
    #expect(RoomSoundtrack(raw: album.rawValue)?.startSongID == nil)
  }

  @Test
  func liveStationRoundTripsAndLegacyBindingsDefaultToNonLive() {
    let station = RoomSoundtrack(
      kind: .station,
      id: "ra.123",
      title: "Apple Music 1",
      artistName: "Apple Music",
      url: URL(string: "https://music.apple.com/us/station/ra.123")!,
      isLive: true
    )
    #expect(RoomSoundtrack(raw: station.rawValue)?.isLive == true)

    let legacy = """
      {"kind":"station","id":"ra.123","title":"Apple Music 1","artistName":"Apple Music","url":"https://music.apple.com/us/station/ra.123"}
      """
    #expect(RoomSoundtrack(raw: legacy)?.isLive == false)
  }
}
