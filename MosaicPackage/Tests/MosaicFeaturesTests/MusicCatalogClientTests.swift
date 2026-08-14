import Foundation
import MosaicCore
import Testing

@testable import MosaicFeatures

struct MusicCatalogClientTests {
  @Test
  func catalogIdentityReadsTheNumericPathComponent() {
    let song = URL(string: "https://music.apple.com/us/song/helplessness-blues/448545206")!
    let album = URL(string: "https://music.apple.com/us/album/helplessness-blues/448545204")!
    #expect(MusicCatalogIdentity.id(from: song) == "448545206")
    #expect(MusicCatalogIdentity.id(from: album) == "448545204")
    #expect(
      MusicCatalogIdentity.id(from: URL(string: "https://music.apple.com/us/song/foo")!) == nil
    )
  }

  @Test
  func pickDisplayNameMatchesASongHit() {
    let hit = CatalogSongHit(
      id: "1",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes"
    )
    #expect(hit.pick.displayName == hit.displayName)
    #expect(hit.pick.kind == .song)
  }

  @Test
  func soundtrackRequiresAMusicURL() {
    let missing = CatalogSongHit(id: "1", title: "A", artistName: "B")
    #expect(missing.soundtrack() == nil)

    let bound = CatalogSongHit(
      id: "1",
      title: "A",
      artistName: "B",
      url: URL(string: "https://music.apple.com/us/song/a/1")!
    )
    #expect(bound.soundtrack()?.id == "1")
  }

  @Test
  func recentlyAddedFeedKeepsAlbumsAndSkipsStations() throws {
    let json = """
      {
        "data": [
          {
            "id": "l.album",
            "type": "library-albums",
            "attributes": {
              "name": "Helplessness Blues",
              "artistName": "Fleet Foxes",
              "artwork": { "url": "https://example.com/{w}x{h}.jpg" },
              "dateAdded": "2026-08-01T12:00:00Z"
            },
            "relationships": {
              "catalog": {
                "data": [{ "id": "448545204" }]
              }
            }
          },
          {
            "id": "l.station",
            "type": "stations",
            "attributes": { "name": "Discovery Station" }
          }
        ]
      }
      """
    let picks = try RecentlyAddedFeed.decode(Data(json.utf8))
    #expect(picks.count == 1)
    #expect(picks[0].kind == .album)
    #expect(picks[0].id == "448545204")
    #expect(picks[0].title == "Helplessness Blues")
    #expect(picks[0].artworkURL?.absoluteString == "https://example.com/1400x1400.jpg")
  }

  @Test
  func libraryFeedDecodesSongs() throws {
    let json = """
      {
        "data": [
          {
            "id": "i.song",
            "type": "library-songs",
            "attributes": {
              "name": "Montezuma",
              "artistName": "Fleet Foxes",
              "artwork": { "url": "https://example.com/{w}x{h}.jpg" }
            },
            "relationships": {
              "catalog": { "data": [{ "id": "11" }] }
            }
          }
        ]
      }
      """
    let picks = try RecentlyAddedFeed.decode(Data(json.utf8), kinds: [.song])
    #expect(picks.count == 1)
    #expect(picks[0].kind == .song)
    #expect(picks[0].id == "11")
    #expect(picks[0].title == "Montezuma")
  }

  @Test
  func playlistsSegmentDropsMixes() throws {
    let json = """
      {
        "data": [
          {
            "id": "p.1",
            "type": "library-playlists",
            "attributes": { "name": "Get Up Mix", "playlistType": "personal-mix" }
          },
          {
            "id": "p.2",
            "type": "library-playlists",
            "attributes": { "name": "Focus" }
          }
        ]
      }
      """
    let playlists = try RecentlyAddedFeed.decode(
      Data(json.utf8),
      kinds: [.playlist],
      excludingMixes: true
    )
    #expect(playlists.map(\.title) == ["Focus"])
    #expect(MusicCatalogClient.isMix(name: "Favorites Mix"))
    #expect(MusicCatalogClient.isMix(name: "Chill", playlistType: "personal-mix"))
    #expect(MusicCatalogClient.isMix(name: "Focus") == false)
  }

  @Test
  func unavailableCatalogIsEmptyAndCannotResolvePicks() async throws {
    let catalog = MusicCatalogClient.unavailable
    #expect(await catalog.requestAuthorization() == .unavailable)
    #expect(try await catalog.search("fleet").isEmpty)
    #expect(try await catalog.recentlyAdded().isEmpty)
    #expect(try await catalog.browse(.albums, nil).items.isEmpty)
    await #expect(throws: MusicCatalogClientError.notFound) {
      _ = try await catalog.resolvePick(
        SoundtrackPick(id: "1", kind: .album, title: "A", artistName: "B")
      )
    }
  }

  @Test
  func libraryFeedSkipsBadItemsAndKeepsNext() throws {
    let json = """
      {
        "next": "/v1/me/library/albums?offset=10",
        "data": [
          { "id": 1, "type": "library-albums" },
          {
            "id": "l.ok",
            "type": "library-albums",
            "attributes": {
              "name": "Helplessness Blues",
              "artistName": "Fleet Foxes",
              "playParams": { "catalogId": "448545204" }
            }
          }
        ]
      }
      """
    let feed = try JSONDecoder().decode(RecentlyAddedFeed.self, from: Data(json.utf8))
    #expect(feed.next == "/v1/me/library/albums?offset=10")
    let picks = feed.picks(kinds: [.album])
    #expect(picks.count == 1)
    #expect(picks[0].id == "448545204")
    #expect(picks[0].title == "Helplessness Blues")
  }

  @Test
  func browseSessionCachesPagesAndSkipsDuplicates() {
    var session = SoundtrackBrowseSession()
    #expect(session.hasLoaded(.albums) == false)

    session.apply(
      SoundtrackBrowsePage(
        items: [
          SoundtrackPick(id: "1", kind: .album, title: "A", artistName: "X"),
          SoundtrackPick(id: "2", kind: .album, title: "B", artistName: "Y"),
        ],
        next: "cursor-2"
      ),
      to: .albums
    )
    #expect(session.hasLoaded(.albums))
    #expect(session.next(for: .albums) == "cursor-2")
    #expect(session.items(for: .albums).map(\.id) == ["1", "2"])
    #expect(session.hasLoaded(.songs) == false)

    session.apply(
      SoundtrackBrowsePage(
        items: [
          SoundtrackPick(id: "2", kind: .album, title: "B", artistName: "Y"),
          SoundtrackPick(id: "3", kind: .album, title: "C", artistName: "Z"),
        ],
        next: nil
      ),
      to: .albums
    )
    #expect(session.items(for: .albums).map(\.id) == ["1", "2", "3"])
    #expect(session.next(for: .albums) == nil)
  }

  @Test
  func browseSessionFinishesWhenAPageIsEmpty() {
    var session = SoundtrackBrowseSession()
    session.apply(
      SoundtrackBrowsePage(
        items: [SoundtrackPick(id: "1", kind: .song, title: "A", artistName: "X")],
        next: "cursor-2"
      ),
      to: .songs
    )
    session.apply(SoundtrackBrowsePage(items: [], next: "cursor-3"), to: .songs)
    #expect(session.items(for: .songs).map(\.id) == ["1"])
    #expect(session.next(for: .songs) == nil)
  }

  @Test
  func browsePageSizeIsTen() {
    #expect(MusicCatalogClient.browsePageSize == 10)
  }
}
