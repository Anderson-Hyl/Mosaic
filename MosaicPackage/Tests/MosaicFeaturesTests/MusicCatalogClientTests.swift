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
  func catalogIdentityRecognizesLibraryIdsAndBuildsPlayableURLs() {
    #expect(MusicCatalogIdentity.isLibraryID("i.song"))
    #expect(MusicCatalogIdentity.isLibraryID("l.album"))
    #expect(MusicCatalogIdentity.isLibraryID("p.playlist"))
    #expect(MusicCatalogIdentity.isLibraryID("pl.u-catalog") == false)
    #expect(MusicCatalogIdentity.isLibraryID("448545204") == false)

    let libraryAlbum = URL(string: "https://music.apple.com/library/albums/l.album")!
    #expect(MusicCatalogIdentity.id(from: libraryAlbum) == "l.album")
    #expect(
      MusicCatalogIdentity.playableURL(kind: .album, id: "l.album")
        == URL(string: "https://music.apple.com/library/albums/l.album")
    )
    #expect(
      MusicCatalogIdentity.playableURL(kind: .song, id: "448545206")
        == URL(string: "https://music.apple.com/song/448545206")
    )
    #expect(
      MusicCatalogIdentity.playableURL(kind: .playlist, id: "pl.u-1")
        == URL(string: "https://music.apple.com/playlist/pl.u-1")
    )
    #expect(
      MusicCatalogIdentity.playableURL(kind: .station, id: "ra.123")
        == URL(string: "https://music.apple.com/station/ra.123")
    )
    #expect(
      MusicCatalogIdentity.id(from: URL(string: "https://music.apple.com/us/station/ra.123")!)
        == "ra.123"
    )
  }

  @Test
  func personalStationURLUsesTheStationsCollectionEndpoint() throws {
    let url = try #require(MusicCatalogClient.personalStationURL(storefront: "us"))
    #expect(url.path == "/v1/catalog/us/stations")
    #expect(url.path.contains("/stations/personal") == false)
    #expect(
      URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        == [URLQueryItem(name: "filter[identity]", value: "personal")]
    )
  }

  @Test
  func libraryPickFallsBackToAMusicAppURLWhenCatalogIsMissing() {
    let pick = SoundtrackPick(
      id: "i.song",
      kind: .song,
      title: "Montezuma",
      artistName: "Fleet Foxes",
      artworkURL: URL(string: "https://example.com/1400x1400.jpg")
    )
    let soundtrack = pick.fallbackSoundtrack()
    #expect(soundtrack?.kind == .song)
    #expect(soundtrack?.id == "i.song")
    #expect(soundtrack?.url.absoluteString == "https://music.apple.com/library/songs/i.song")
    #expect(soundtrack?.artworkURL?.absoluteString == "https://example.com/1400x1400.jpg")

    let unnamed = SoundtrackPick(id: "i.song", kind: .song, title: "", artistName: "")
    #expect(unnamed.fallbackSoundtrack() == nil)

    let station = SoundtrackPick(
      id: "ra.123",
      kind: .station,
      title: "Apple Music 1",
      artistName: "Apple Music",
      isLive: true
    )
    #expect(station.fallbackSoundtrack() == nil)
  }

  @Test
  func recentStationKeepsLiveMetadataAndOldRecentEntriesDefaultToFalse() throws {
    let live = SoundtrackPick(
      id: "ra.123",
      kind: .station,
      title: "Apple Music 1",
      artistName: "Apple Music",
      isLive: true
    )
    let encoded = try JSONEncoder().encode([SoundtrackRecentsFile.Entry(pick: live)])
    let decoded = try JSONDecoder().decode(
      [SoundtrackRecentsFile.Entry].self,
      from: encoded
    )
    #expect(decoded.first?.pick.isLive == true)

    let old = """
      [{"id":"ra.123","kind":"station","title":"Apple Music 1","artistName":"Apple Music","artworkURL":null}]
      """
    let oldDecoded = try JSONDecoder().decode(
      [SoundtrackRecentsFile.Entry].self,
      from: Data(old.utf8)
    )
    #expect(oldDecoded.first?.pick.isLive == false)
  }

  @Test
  func recentPickCarriesLiveMetadataIntoReplay() {
    let station = RoomSoundtrack(
      kind: .station,
      id: "ra.123",
      title: "Apple Music 1",
      artistName: "Apple Music",
      url: URL(string: "https://music.apple.com/us/station/ra.123")!,
      isLive: true
    )
    #expect(station.recentPick.isLive)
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
  func trackDurationFormatsMinutesAndSeconds() {
    let track = SoundtrackTrack(
      id: "1",
      title: "Montezuma",
      artistName: "Fleet Foxes",
      duration: 217,
      trackNumber: 5
    )
    #expect(track.durationText == "3:37")
    #expect(
      SoundtrackTrack(id: "2", title: "A", artistName: "B", trackNumber: 1).durationText.isEmpty
    )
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
  func libraryFeedDecodesStationsWithLiveMetadata() throws {
    let json = """
      {
        "data": [
          {
            "id": "ra.123",
            "type": "stations",
            "attributes": {
              "name": "Apple Music 1",
              "stationProviderName": "Apple Music",
              "isLive": true,
              "artwork": { "url": "https://example.com/{w}x{h}.jpg" }
            }
          }
        ]
      }
      """
    let picks = try RecentlyAddedFeed.decode(Data(json.utf8), kinds: [.station])
    #expect(picks.count == 1)
    #expect(picks[0].kind == .station)
    #expect(picks[0].id == "ra.123")
    #expect(picks[0].artistName == "Apple Music")
    #expect(picks[0].isLive)
  }

  @Test
  func libraryFeedKeepsLibraryIdsAndArtworkWithoutCatalogInclude() throws {
    let json = """
      {
        "data": [
          {
            "id": "i.song",
            "type": "library-songs",
            "attributes": {
              "name": "Montezuma",
              "artistName": "Fleet Foxes",
              "artwork": { "url": "https://example.com/{w}x{h}{c}.{f}" }
            }
          }
        ]
      }
      """
    let picks = try RecentlyAddedFeed.decode(Data(json.utf8), kinds: [.song])
    #expect(picks.count == 1)
    #expect(picks[0].id == "i.song")
    #expect(picks[0].artworkURL?.absoluteString == "https://example.com/1400x1400bb.jpg")
    #expect(
      picks[0].fallbackSoundtrack()?.url.absoluteString
        == "https://music.apple.com/library/songs/i.song"
    )
  }

  @Test
  func mixFeedKeepsReplayAndNameMixes() throws {
    let json = """
      {
        "data": [
          {
            "id": "p.replay",
            "type": "library-playlists",
            "attributes": { "name": "Replay 2024", "playlistType": "replay" }
          },
          {
            "id": "p.focus",
            "type": "library-playlists",
            "attributes": { "name": "Focus" }
          },
          {
            "id": "p.mix",
            "type": "library-playlists",
            "attributes": { "name": "Get Up Mix" }
          }
        ]
      }
      """
    let mixes = try RecentlyAddedFeed.decode(
      Data(json.utf8),
      kinds: [.playlist],
      onlyMixes: true
    )
    #expect(mixes.map(\.title) == ["Replay 2024", "Get Up Mix"])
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
    #expect(MusicCatalogClient.isMix(name: "Replay 2024"))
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
  func feedSessionSeparatesKindsAndRetainsRetryCursor() {
    var session = SoundtrackBrowseSession()
    let album = SoundtrackPick(id: "shared", kind: .album, title: "Album", artistName: "A")
    let song = SoundtrackPick(id: "shared", kind: .song, title: "Song", artistName: "A")

    session.apply(
      SoundtrackBrowsePage(items: [album], next: "cursor-2"),
      to: .recentlyPlayed
    )
    session.apply(
      SoundtrackBrowsePage(items: [album, song], next: "cursor-3"),
      to: .recentlyPlayed
    )
    #expect(session.items(for: .recentlyPlayed).map(\.kind) == [.album, .song])
    #expect(session.next(for: .recentlyPlayed) == "cursor-3")

    session.beginLoading(.recentlyPlayed)
    #expect(session.state(for: .recentlyPlayed) == .loading(cursor: "cursor-3"))
    session.fail(.recentlyPlayed, message: "network")
    #expect(
      session.state(for: .recentlyPlayed) == .failed(cursor: "cursor-3", message: "network")
    )
  }

  @Test
  func sourceDestinationsOwnIndependentFeeds() {
    #expect(SoundtrackDestination.allCases.map(\.title) == ["For You", "Discover", "Radio", "Library"])
    #expect(SoundtrackDestination.forYou.feeds.contains(.mosaicRecent))
    #expect(SoundtrackDestination.library.feeds.contains(.libraryPlaylists))
    #expect(SoundtrackFeed.liveStations.destination == .radio)
    #expect(SoundtrackFeed.mosaicRecent.isLocal)
  }

  @Test
  func browsePageSizeIsTen() {
    #expect(MusicCatalogClient.browsePageSize == 10)
  }
}
