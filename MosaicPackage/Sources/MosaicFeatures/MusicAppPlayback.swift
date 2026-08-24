import Foundation
import MediaPlayer
import MosaicCanvas
import MosaicCore
import MusicKit

enum MusicKitPlayableLookup {
  enum Source: Equatable, Sendable {
    case catalog
    case library
  }

  static func sourceOrder(id: String) -> [Source] {
    if MusicCatalogIdentity.isLibraryID(id) {
      return [.library, .catalog]
    }
    return [.catalog, .library]
  }
}

@MainActor
public final class MusicAppPlayback: RoomMusicPlaying {
  private var playGeneration = 0
  private var isWatchingPlayer = false
  private var loadedDuration: TimeInterval = 0

  public var didFailLastPlay = false
  public var onPlayerStateChange: (() -> Void)?

  public init() {}

  public func play(_ soundtrack: RoomSoundtrack) async {
    playGeneration += 1
    let generation = playGeneration
    didFailLastPlay = false
    ensureWatchingPlayer()
    SoundtrackDebugLog.notice(
      "musickit play begin gen=\(generation) kind=\(soundtrack.kind.rawValue) id=\(soundtrack.id) title=\(soundtrack.title)"
    )
    let authorization = await MusicAuthorization.request()
    guard isCurrent(generation) else {
      SoundtrackDebugLog.notice("musickit stale after auth gen=\(generation)")
      return
    }
    SoundtrackDebugLog.notice("musickit authorization=\(String(describing: authorization))")
    guard authorization == .authorized else {
      SoundtrackDebugLog.error("LOAD FAILED: MusicKit not authorized")
      didFailLastPlay = true
      onPlayerStateChange?()
      return
    }

    let player = ApplicationMusicPlayer.shared
    player.stop()
    do {
      try await enqueue(soundtrack, on: player, generation: generation)
      guard isCurrent(generation) else {
        SoundtrackDebugLog.notice("musickit stale after load gen=\(generation)")
        return
      }
      SoundtrackDebugLog.notice(
        "musickit queue set entry=\(player.queue.currentEntry?.title ?? "nil") status=\(String(describing: player.state.playbackStatus))"
      )
      try await Self.playShared()
      guard isCurrent(generation) else {
        SoundtrackDebugLog.notice("musickit stale after play gen=\(generation)")
        return
      }
      if player.state.playbackStatus != .playing || player.state.playbackRate == 0 {
        SoundtrackDebugLog.notice(
          "musickit play returned \(String(describing: player.state.playbackStatus)) rate=\(player.state.playbackRate); setting rate=1 and retrying play()"
        )
        player.state.playbackRate = 1
        try await Self.playShared()
      }
      guard isCurrent(generation) else {
        SoundtrackDebugLog.notice("musickit stale after retry gen=\(generation)")
        return
      }
      try? await Task.sleep(for: .milliseconds(400))
      guard isCurrent(generation) else { return }
      logPlaybackOutcome(player, expectedTitle: soundtrack.title)
      onPlayerStateChange?()
    } catch {
      guard isCurrent(generation) else { return }
      SoundtrackDebugLog.error("PLAY FAILED: \(Self.describe(error))")
      didFailLastPlay = true
      onPlayerStateChange?()
    }
  }

  public func pause() {
    let player = ApplicationMusicPlayer.shared
    player.pause()
    SoundtrackDebugLog.notice(
      "musickit pause status=\(String(describing: player.state.playbackStatus))"
    )
  }

  public func skipToNext() {
    Task { @MainActor [weak self] in
      do {
        try await ApplicationMusicPlayer.shared.skipToNextEntry()
        SoundtrackDebugLog.notice("musickit skip next")
        self?.onPlayerStateChange?()
      } catch {
        SoundtrackDebugLog.notice("musickit skip next failed \(Self.describe(error))")
      }
    }
  }

  public func skipToPrevious() {
    Task { @MainActor [weak self] in
      do {
        try await ApplicationMusicPlayer.shared.skipToPreviousEntry()
        SoundtrackDebugLog.notice("musickit skip previous")
        self?.onPlayerStateChange?()
      } catch {
        SoundtrackDebugLog.notice("musickit skip previous failed \(Self.describe(error))")
      }
    }
  }

  public func seek(to time: TimeInterval) {
    ApplicationMusicPlayer.shared.playbackTime = max(0, time)
    onPlayerStateChange?()
  }

  public var progress: SoundtrackPlaybackProgress {
    let player = ApplicationMusicPlayer.shared
    let info = MPNowPlayingInfoCenter.default().nowPlayingInfo
    let elapsed =
      (info?[MPNowPlayingInfoPropertyElapsedPlaybackTime] as? NSNumber)?.doubleValue
      ?? player.playbackTime
    let duration =
      (info?[MPMediaItemPropertyPlaybackDuration] as? NSNumber)?.doubleValue
      ?? loadedDuration
    let title =
      player.queue.currentEntry?.title
      ?? info?[MPMediaItemPropertyTitle] as? String
    let artist =
      (info?[MPMediaItemPropertyArtist] as? String)
      ?? player.queue.currentEntry?.subtitle
    let entries = player.queue.entries
    var index: Int?
    if let current = player.queue.currentEntry {
      index = entries.firstIndex { $0.id == current.id }
    }
    return SoundtrackPlaybackProgress(
      elapsed: max(0, elapsed),
      duration: max(0, duration),
      trackTitle: title,
      trackArtist: artist,
      canSkipPrevious: true,
      canSkipNext: index.map { $0 + 1 < entries.count } ?? (entries.count != 1)
    )
  }

  public var isActuallyPlaying: Bool {
    ApplicationMusicPlayer.shared.state.playbackStatus == .playing
      && ApplicationMusicPlayer.shared.state.playbackRate > 0
  }

  private func isCurrent(_ generation: Int) -> Bool {
    generation == playGeneration && !Task.isCancelled
  }

  private func ensureWatchingPlayer() {
    guard !isWatchingPlayer else { return }
    isWatchingPlayer = true
    Task { @MainActor [weak self] in
      let player = ApplicationMusicPlayer.shared
      var lastStatus = player.state.playbackStatus
      var lastRate = player.state.playbackRate
      var lastTime = player.playbackTime
      var lastTitle = player.queue.currentEntry?.title
      while !Task.isCancelled {
        try? await Task.sleep(for: .milliseconds(250))
        guard let self else { return }
        let status = player.state.playbackStatus
        let rate = player.state.playbackRate
        let time = player.playbackTime
        let title = player.queue.currentEntry?.title
        if status != lastStatus || abs(rate - lastRate) > 0.01
          || title != lastTitle || abs(time - lastTime) >= 0.2
        {
          lastStatus = status
          lastRate = rate
          lastTime = time
          lastTitle = title
          self.onPlayerStateChange?()
        }
      }
    }
  }

  private func enqueue(
    _ soundtrack: RoomSoundtrack,
    on player: ApplicationMusicPlayer,
    generation: Int
  ) async throws {
    switch soundtrack.kind {
    case .song:
      let song = try await loadSong(id: soundtrack.id)
      guard isCurrent(generation) else { return }
      loadedDuration = song.duration ?? 0
      SoundtrackDebugLog.notice(
        "musickit loaded song id=\(song.id.rawValue) title=\(song.title) playParams=\(song.playParameters != nil)"
      )
      player.queue = ApplicationMusicPlayer.Queue(for: [song])
    case .album:
      let album = try await loadAlbum(id: soundtrack.id)
      guard isCurrent(generation) else { return }
      loadedDuration = 0
      SoundtrackDebugLog.notice(
        "musickit loaded album id=\(album.id.rawValue) title=\(album.title) playParams=\(album.playParameters != nil) start=\(soundtrack.startSongID ?? "nil")"
      )
      player.queue = try await queue(for: album, startingAt: soundtrack.startSongID)
    case .playlist:
      let playlist = try await loadPlaylist(id: soundtrack.id)
      guard isCurrent(generation) else { return }
      loadedDuration = 0
      SoundtrackDebugLog.notice(
        "musickit loaded playlist id=\(playlist.id.rawValue) title=\(playlist.name) playParams=\(playlist.playParameters != nil) start=\(soundtrack.startSongID ?? "nil")"
      )
      player.queue = try await queue(for: playlist, startingAt: soundtrack.startSongID)
    }
  }

  private func queue(for album: Album, startingAt startID: String?) async throws
    -> ApplicationMusicPlayer.Queue
  {
    guard let startID, !startID.isEmpty else {
      return ApplicationMusicPlayer.Queue(for: [album])
    }
    let detailed = try await album.with([.tracks])
    let songs = Self.songs(from: detailed.tracks)
    if let index = songs.firstIndex(where: { $0.id.rawValue == startID }) {
      return ApplicationMusicPlayer.Queue(for: Array(songs[index...]), startingAt: songs[index])
    }
    return ApplicationMusicPlayer.Queue(for: [album])
  }

  private func queue(for playlist: Playlist, startingAt startID: String?) async throws
    -> ApplicationMusicPlayer.Queue
  {
    guard let startID, !startID.isEmpty else {
      return ApplicationMusicPlayer.Queue(for: [playlist])
    }
    let detailed = try await playlist.with([.tracks])
    let songs = Self.songs(from: detailed.tracks)
    if let index = songs.firstIndex(where: { $0.id.rawValue == startID }) {
      return ApplicationMusicPlayer.Queue(for: Array(songs[index...]), startingAt: songs[index])
    }
    return ApplicationMusicPlayer.Queue(for: [playlist])
  }

  private static func songs(from tracks: MusicItemCollection<Track>?) -> [Song] {
    guard let tracks else { return [] }
    return tracks.compactMap { track in
      if case .song(let song) = track { return song }
      return nil
    }
  }

  private func loadSong(id: String) async throws -> Song {
    var failures: [String] = []
    for source in MusicKitPlayableLookup.sourceOrder(id: id) {
      do {
        switch source {
        case .catalog:
          var request = MusicCatalogResourceRequest<Song>(matching: \.id, equalTo: MusicItemID(id))
          request.limit = 1
          if let song = try await request.response().items.first {
            SoundtrackDebugLog.notice("LOAD catalog song ok id=\(id)")
            return song
          }
          failures.append("catalog:empty")
        case .library:
          var request = MusicLibraryRequest<Song>()
          request.filter(matching: \.id, equalTo: MusicItemID(id))
          request.limit = 1
          if let song = try await request.response().items.first {
            SoundtrackDebugLog.notice("LOAD library song ok id=\(id)")
            return song
          }
          failures.append("library:empty")
        }
      } catch {
        let detail = Self.describe(error)
        failures.append("\(source)=\(detail)")
        SoundtrackDebugLog.error("LOAD \(source) song failed id=\(id) \(detail)")
      }
    }
    SoundtrackDebugLog.error("LOAD FAILED song id=\(id) \(failures.joined(separator: "; "))")
    throw MusicCatalogClientError.notFound
  }

  private func loadAlbum(id: String) async throws -> Album {
    var failures: [String] = []
    for source in MusicKitPlayableLookup.sourceOrder(id: id) {
      do {
        switch source {
        case .catalog:
          var request = MusicCatalogResourceRequest<Album>(matching: \.id, equalTo: MusicItemID(id))
          request.limit = 1
          if let album = try await request.response().items.first {
            SoundtrackDebugLog.notice("LOAD catalog album ok id=\(id)")
            return album
          }
          failures.append("catalog:empty")
        case .library:
          var request = MusicLibraryRequest<Album>()
          request.filter(matching: \.id, equalTo: MusicItemID(id))
          request.limit = 1
          if let album = try await request.response().items.first {
            if album.playParameters != nil {
              SoundtrackDebugLog.notice("LOAD library album ok id=\(id)")
              return album
            }
            if let catalog = try? await album.with([.tracks], preferredSource: .catalog),
              catalog.playParameters != nil
            {
              SoundtrackDebugLog.notice(
                "LOAD library album promoted to catalog id=\(catalog.id.rawValue)"
              )
              return catalog
            }
            SoundtrackDebugLog.notice("LOAD library album ok id=\(id) playParams=false")
            return album
          }
          failures.append("library:empty")
        }
      } catch {
        let detail = Self.describe(error)
        failures.append("\(source)=\(detail)")
        SoundtrackDebugLog.error("LOAD \(source) album failed id=\(id) \(detail)")
      }
    }
    SoundtrackDebugLog.error("LOAD FAILED album id=\(id) \(failures.joined(separator: "; "))")
    throw MusicCatalogClientError.notFound
  }

  private func loadPlaylist(id: String) async throws -> Playlist {
    var failures: [String] = []
    for source in MusicKitPlayableLookup.sourceOrder(id: id) {
      do {
        switch source {
        case .catalog:
          var request = MusicCatalogResourceRequest<Playlist>(
            matching: \.id,
            equalTo: MusicItemID(id)
          )
          request.limit = 1
          if let playlist = try await request.response().items.first {
            SoundtrackDebugLog.notice("LOAD catalog playlist ok id=\(id)")
            return playlist
          }
          failures.append("catalog:empty")
        case .library:
          var request = MusicLibraryRequest<Playlist>()
          request.filter(matching: \.id, equalTo: MusicItemID(id))
          request.limit = 1
          if let playlist = try await request.response().items.first {
            SoundtrackDebugLog.notice("LOAD library playlist ok id=\(id)")
            return playlist
          }
          failures.append("library:empty")
        }
      } catch {
        let detail = Self.describe(error)
        failures.append("\(source)=\(detail)")
        SoundtrackDebugLog.error("LOAD \(source) playlist failed id=\(id) \(detail)")
      }
    }
    SoundtrackDebugLog.error("LOAD FAILED playlist id=\(id) \(failures.joined(separator: "; "))")
    throw MusicCatalogClientError.notFound
  }

  private func logPlaybackOutcome(_ player: ApplicationMusicPlayer, expectedTitle: String) {
    let status = String(describing: player.state.playbackStatus)
    let entry = player.queue.currentEntry?.title ?? "nil"
    let time = player.playbackTime
    let rate = player.state.playbackRate
    if player.state.playbackStatus == .playing, rate > 0 {
      didFailLastPlay = false
      SoundtrackDebugLog.notice(
        "PLAY OK title=\(entry) expected=\(expectedTitle) time=\(time) rate=\(rate)"
      )
      return
    }
    didFailLastPlay = true
    SoundtrackDebugLog.error(
      "PLAY FAILED status=\(status) entry=\(entry) expected=\(expectedTitle) time=\(time) rate=\(rate)"
    )
  }

  nonisolated private static func playShared() async throws {
    try await ApplicationMusicPlayer.shared.play()
  }

  private static func describe(_ error: Error) -> String {
    let nsError = error as NSError
    return "\(nsError.domain) code=\(nsError.code) \(error.localizedDescription)"
  }
}
