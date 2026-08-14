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
}
