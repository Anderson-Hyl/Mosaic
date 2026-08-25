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

  static func startIndex(
    ids: [String],
    titles: [String] = [],
    startID: String?,
    startTitle: String? = nil
  ) -> Int {
    if let startID, let index = ids.firstIndex(of: startID) {
      return index
    }
    if let startTitle {
      let needle = startTitle.trimmingCharacters(in: .whitespacesAndNewlines)
      if !needle.isEmpty, let index = titles.firstIndex(of: needle) {
        return index
      }
    }
    return 0
  }

  static func queueIDs(_ ids: [String], startingAt startID: String?) -> [String] {
    let index = startIndex(ids: ids, startID: startID)
    return Array(ids[index...])
  }
}

@MainActor
public final class MusicAppPlayback: RoomMusicPlaying {
  private var playGeneration = 0
  private var isWatchingPlayer = false
  private var loadedDuration: TimeInterval = 0
  private var upNextIDs: [String] = []
  private var loadedSong: Song?

  public var didFailLastPlay = false
  public var onPlayerStateChange: (() -> Void)?

  public init() {}

  public func play(_ soundtrack: RoomSoundtrack) async {
    playGeneration += 1
    let generation = playGeneration
    didFailLastPlay = false
    loadedSong = nil
    ensureWatchingPlayer()
    SoundtrackDebugLog.notice(
      "musickit play begin gen=\(generation) kind=\(soundtrack.kind.rawValue) id=\(soundtrack.id) title=\(soundtrack.title) start=\(soundtrack.startSongID ?? "nil") startTitle=\(soundtrack.startSongTitle ?? "nil")"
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
    await waitForIdleQueue(player, generation: generation)
    SoundtrackDebugLog.notice(
      "musickit stopped before queue status=\(String(describing: player.state.playbackStatus)) entry=\(player.queue.currentEntry?.title ?? "nil") entries=\(player.queue.entries.count)"
    )
    let expectedTitle = soundtrack.startSongTitle ?? soundtrack.title
    let matchTitle = soundtrack.kind == .song ? soundtrack.title : soundtrack.startSongTitle
    var triedCatalogSongs = false
    do {
      try await enqueue(soundtrack, on: player, generation: generation)
      guard isCurrent(generation) else {
        SoundtrackDebugLog.notice("musickit stale after load gen=\(generation)")
        return
      }
      await waitForQueue(player, generation: generation, expectedTitle: matchTitle)
      logQueue("after enqueue", player, expectedTitle: matchTitle)
      if soundtrack.kind == .playlist,
        !Self.queueMatches(player, expectedTitle: matchTitle)
      {
        SoundtrackDebugLog.notice(
          "playlist queue mismatch, trying catalog songs start=\(soundtrack.startSongID ?? "nil")"
        )
        triedCatalogSongs = true
        if await enqueuePlaylistCatalogSongs(
          soundtrack,
          on: player,
          generation: generation
        ) {
          await waitForQueue(player, generation: generation, expectedTitle: matchTitle)
          logQueue("after catalog songs", player, expectedTitle: matchTitle)
        }
      }
      try await startPlayer(player, generation: generation, expectedTitle: expectedTitle)
      if soundtrack.kind == .song, let song = loadedSong {
        extendSongQueue(song, on: player, generation: generation)
      }
    } catch {
      guard isCurrent(generation) else { return }
      SoundtrackDebugLog.notice("play threw \(Self.describe(error))")
      if soundtrack.kind == .playlist,
        await recoverPlaylist(
          soundtrack,
          on: player,
          generation: generation,
          expectedTitle: expectedTitle,
          matchTitle: matchTitle,
          triedCatalogSongs: triedCatalogSongs
        )
      {
        return
      }
      SoundtrackDebugLog.error("PLAY FAILED: \(Self.describe(error))")
      didFailLastPlay = true
      onPlayerStateChange?()
    }
  }

  /// Falling straight back to the picked song leaves a one-entry queue, and Next dies with it.
  private func recoverPlaylist(
    _ soundtrack: RoomSoundtrack,
    on player: ApplicationMusicPlayer,
    generation: Int,
    expectedTitle: String,
    matchTitle: String?,
    triedCatalogSongs: Bool
  ) async -> Bool {
    if !triedCatalogSongs,
      await enqueuePlaylistCatalogSongs(soundtrack, on: player, generation: generation)
    {
      guard isCurrent(generation) else { return true }
      await waitForQueue(player, generation: generation, expectedTitle: matchTitle)
      logQueue("after catalog songs recovery", player, expectedTitle: matchTitle)
      do {
        try await startPlayer(player, generation: generation, expectedTitle: expectedTitle)
        return true
      } catch {
        SoundtrackDebugLog.notice("recovered playlist play threw \(Self.describe(error))")
      }
    }
    guard isCurrent(generation) else { return true }
    guard let startID = soundtrack.startSongID else { return false }
    return await retryPlaylistAsSong(startID, on: player, generation: generation)
  }

  public func pause() {
    let player = ApplicationMusicPlayer.shared
    player.pause()
    SoundtrackDebugLog.notice(
      "musickit pause status=\(String(describing: player.state.playbackStatus))"
    )
  }

  /// Resumes the loaded queue where it stopped. Reloading through `play` would
  /// stop the player and rebuild the queue, which restarts the track at 0:00.
  public func resume() {
    ensureWatchingPlayer()
    didFailLastPlay = false
    Task { @MainActor [weak self] in
      guard let self else { return }
      do {
        try await Self.playShared()
        SoundtrackDebugLog.notice(
          "musickit resume ok status=\(String(describing: ApplicationMusicPlayer.shared.state.playbackStatus)) time=\(ApplicationMusicPlayer.shared.playbackTime)"
        )
      } catch {
        SoundtrackDebugLog.error("RESUME FAILED \(Self.describe(error))")
        self.didFailLastPlay = true
      }
      self.onPlayerStateChange?()
    }
  }

  public func skipToNext() {
    Task { @MainActor [weak self] in
      guard let self else { return }
      self.logQueue("before skip next", ApplicationMusicPlayer.shared, expectedTitle: nil)
      do {
        try await Self.skipToNextShared()
        self.logQueue("after skip next", ApplicationMusicPlayer.shared, expectedTitle: nil)
      } catch {
        SoundtrackDebugLog.notice("musickit skip next failed \(Self.describe(error))")
      }
      self.onPlayerStateChange?()
    }
  }

  public func skipToPrevious() {
    Task { @MainActor [weak self] in
      guard let self else { return }
      self.logQueue("before skip previous", ApplicationMusicPlayer.shared, expectedTitle: nil)
      do {
        try await Self.skipToPreviousShared()
        self.logQueue("after skip previous", ApplicationMusicPlayer.shared, expectedTitle: nil)
      } catch {
        SoundtrackDebugLog.notice("musickit skip previous failed \(Self.describe(error))")
      }
      self.onPlayerStateChange?()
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
      trackArtworkURL: Self.artworkURL(of: player.queue.currentEntry),
      canSkipPrevious: true,
      canSkipNext: index.map { $0 + 1 < entries.count } ?? (entries.count > 1)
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
      loadedSong = song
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
      SoundtrackDebugLog.notice(
        "musickit loaded playlist id=\(playlist.id.rawValue) title=\(playlist.name) kind=\(String(describing: playlist.kind)) playParams=\(playlist.playParameters != nil) start=\(soundtrack.startSongID ?? "nil") startTitle=\(soundtrack.startSongTitle ?? "nil")"
      )
      player.queue = try await queue(
        for: playlist,
        startingAt: soundtrack.startSongID,
        startTitle: soundtrack.startSongTitle
      )
    }
  }

  /// What the picker had below the row that was played, so Next means "the next
  /// row in the list" rather than "the next track on some album".
  public func setUpNext(_ songIDs: [String]) {
    upNextIDs = songIDs
    SoundtrackDebugLog.notice("up next count=\(songIDs.count)")
  }

  /// A picked song still needs somewhere to skip to, but it should start playing
  /// now — so the rest arrives behind it once the player is already running.
  private func extendSongQueue(
    _ song: Song,
    on player: ApplicationMusicPlayer,
    generation: Int
  ) {
    if let start = upNextIDs.firstIndex(of: song.id.rawValue) {
      let rest = Array(upNextIDs[(start + 1)...].prefix(24))
      guard !rest.isEmpty else { return }
      Task { await self.appendLoading(rest, on: player, generation: generation) }
    } else {
      Task { await self.appendAlbumTail(after: song, on: player, generation: generation) }
    }
  }

  private func appendLoading(
    _ ids: [String],
    on player: ApplicationMusicPlayer,
    generation: Int
  ) async {
    var batch: [Song] = []
    for id in ids {
      guard isCurrent(generation) else { return }
      guard let next = try? await loadSong(id: id), next.playParameters != nil else { continue }
      batch.append(next)
      guard batch.count == 4 else { continue }
      await append(batch, on: player, generation: generation)
      batch = []
    }
    guard !batch.isEmpty else { return }
    await append(batch, on: player, generation: generation)
  }

  private func appendAlbumTail(
    after song: Song,
    on player: ApplicationMusicPlayer,
    generation: Int
  ) async {
    do {
      guard let album = try await song.with([.albums]).albums?.first else { return }
      guard isCurrent(generation) else { return }
      let songs = Self.songs(from: try await album.with([.tracks]).tracks)
      guard let index = songs.firstIndex(where: { $0.id.rawValue == song.id.rawValue }) else {
        return
      }
      let tail = Array(songs.dropFirst(index + 1).prefix(24))
      guard !tail.isEmpty else { return }
      SoundtrackDebugLog.notice("song album tail album=\(album.title) tracks=\(tail.count)")
      await append(tail, on: player, generation: generation)
    } catch {
      SoundtrackDebugLog.notice("song album tail failed \(Self.describe(error))")
    }
  }

  private func append(
    _ songs: [Song],
    on player: ApplicationMusicPlayer,
    generation: Int
  ) async {
    guard isCurrent(generation) else { return }
    do {
      try await Self.insertShared(songs)
      SoundtrackDebugLog.notice(
        "queue extended by=\(songs.count) entries=\(player.queue.entries.count)"
      )
      onPlayerStateChange?()
    } catch {
      SoundtrackDebugLog.notice("queue extend failed \(Self.describe(error))")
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

  private func queue(
    for playlist: Playlist,
    startingAt startID: String?,
    startTitle: String?
  ) async throws -> ApplicationMusicPlayer.Queue {
    let detailed = try await playlist.with([.entries, .tracks])
    let entries = Array(detailed.entries ?? [])
    let songs = Self.songs(from: detailed.tracks)
    SoundtrackDebugLog.notice(
      "playlist entries=\(entries.count) tracks=\(songs.count) startID=\(startID ?? "nil") startTitle=\(startTitle ?? "nil")"
    )
    for (index, entry) in entries.prefix(5).enumerated() {
      SoundtrackDebugLog.notice(
        "playlist entry[\(index)] id=\(entry.id.rawValue) title=\(entry.title) item=\(Self.describeEntryItem(entry)) playParams=\(entry.playParameters != nil)"
      )
    }
    if let start = Self.matchingEntry(entries, startID: startID, startTitle: startTitle) {
      loadedDuration = start.duration ?? 0
      SoundtrackDebugLog.notice(
        "playlist queued via entries start=\(start.title) entry=\(start.id.rawValue) item=\(Self.describeEntryItem(start))"
      )
      return ApplicationMusicPlayer.Queue(playlist: detailed, startingAt: start)
    }
    SoundtrackDebugLog.notice(
      "playlist falling back to container queue id=\(playlist.id.rawValue) entries=\(entries.count)"
    )
    return ApplicationMusicPlayer.Queue(for: [playlist])
  }

  private func enqueuePlaylistCatalogSongs(
    _ soundtrack: RoomSoundtrack,
    on player: ApplicationMusicPlayer,
    generation: Int
  ) async -> Bool {
    do {
      let playlist = try await loadPlaylist(id: soundtrack.id)
      guard isCurrent(generation) else { return true }
      let detailed = try await playlist.with([.tracks])
      let songs = Self.songs(from: detailed.tracks)
      let ids = songs.map(\.id.rawValue)
      let titles = songs.map(\.title)
      let start = MusicKitPlayableLookup.startIndex(
        ids: ids,
        titles: titles,
        startID: soundtrack.startSongID,
        startTitle: soundtrack.startSongTitle
      )
      SoundtrackDebugLog.notice(
        "playlist catalog fallback tracks=\(songs.count) startIndex=\(start) startID=\(ids.dropFirst(start).first ?? "nil")"
      )
      var loaded: [Song] = []
      for id in ids.dropFirst(start).prefix(25) {
        guard isCurrent(generation) else { return true }
        do {
          let song = try await loadSong(id: id)
          guard song.playParameters != nil else {
            SoundtrackDebugLog.notice("playlist catalog song skipped id=\(id) playParams=false")
            continue
          }
          loaded.append(song)
        } catch {
          SoundtrackDebugLog.notice(
            "playlist catalog song skipped id=\(id) \(Self.describe(error))"
          )
        }
      }
      guard isCurrent(generation), let first = loaded.first else { return false }
      loadedDuration = first.duration ?? 0
      player.stop()
      await waitForIdleQueue(player, generation: generation)
      player.queue = ApplicationMusicPlayer.Queue(for: loaded, startingAt: first)
      SoundtrackDebugLog.notice(
        "playlist queued \(loaded.count) catalog songs start=\(first.title) id=\(first.id.rawValue)"
      )
      return true
    } catch {
      SoundtrackDebugLog.notice("playlist catalog fallback failed \(Self.describe(error))")
      return false
    }
  }

  private func waitForIdleQueue(
    _ player: ApplicationMusicPlayer,
    generation: Int
  ) async {
    for _ in 0..<20 {
      guard isCurrent(generation) else { return }
      if player.queue.currentEntry == nil, player.queue.entries.isEmpty { return }
      try? await Task.sleep(for: .milliseconds(50))
    }
    SoundtrackDebugLog.notice(
      "queue still occupied after stop entry=\(player.queue.currentEntry?.title ?? "nil") entries=\(player.queue.entries.count)"
    )
  }

  private func waitForQueue(
    _ player: ApplicationMusicPlayer,
    generation: Int,
    expectedTitle: String?
  ) async {
    for step in 0..<40 {
      guard isCurrent(generation) else { return }
      if Self.queueMatches(player, expectedTitle: expectedTitle) { return }
      if step == 10 || step == 25 {
        logQueue("waiting step=\(step)", player, expectedTitle: expectedTitle)
      }
      try? await Task.sleep(for: .milliseconds(50))
    }
  }

  private static func queueMatches(
    _ player: ApplicationMusicPlayer,
    expectedTitle: String?
  ) -> Bool {
    guard let entry = player.queue.currentEntry else { return false }
    let expected = expectedTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if expected.isEmpty { return true }
    return entry.title == expected
  }

  private func logQueue(
    _ label: String,
    _ player: ApplicationMusicPlayer,
    expectedTitle: String?
  ) {
    let entry = player.queue.currentEntry
    SoundtrackDebugLog.notice(
      "queue \(label) entry=\(entry?.title ?? "nil") id=\(entry?.id ?? "nil") entries=\(player.queue.entries.count) expected=\(expectedTitle ?? "nil") status=\(String(describing: player.state.playbackStatus)) prepared=\(player.isPreparedToPlay) rate=\(player.state.playbackRate)"
    )
  }

  private static func matchingEntry(
    _ entries: [Playlist.Entry],
    startID: String?,
    startTitle: String?
  ) -> Playlist.Entry? {
    if entries.isEmpty { return nil }
    if let startID {
      if let match = entries.first(where: { $0.id.rawValue == startID }) {
        return match
      }
      if let match = entries.first(where: { Self.entryItemID($0) == startID }) {
        return match
      }
    }
    if let startTitle {
      let needle = startTitle.trimmingCharacters(in: .whitespacesAndNewlines)
      if !needle.isEmpty, let match = entries.first(where: { $0.title == needle }) {
        return match
      }
    }
    return entries.first
  }

  private static func entryItemID(_ entry: Playlist.Entry) -> String? {
    switch entry.item {
    case .song(let song): song.id.rawValue
    case .musicVideo(let video): video.id.rawValue
    case .none: nil
    @unknown default: nil
    }
  }

  private static func describeEntryItem(_ entry: Playlist.Entry) -> String {
    switch entry.item {
    case .song(let song):
      "song id=\(song.id.rawValue) playParams=\(song.playParameters != nil)"
    case .musicVideo(let video):
      "musicVideo id=\(video.id.rawValue)"
    case .none:
      "nil"
    @unknown default:
      "unknown"
    }
  }

  private func startPlayer(
    _ player: ApplicationMusicPlayer,
    generation: Int,
    expectedTitle: String
  ) async throws {
    do {
      try await Self.prepareShared()
    } catch {
      SoundtrackDebugLog.notice("prepareToPlay \(Self.describe(error))")
    }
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
    logPlaybackOutcome(player, expectedTitle: expectedTitle)
    onPlayerStateChange?()
  }

  private func retryPlaylistAsSong(
    _ startID: String,
    on player: ApplicationMusicPlayer,
    generation: Int
  ) async -> Bool {
    SoundtrackDebugLog.notice("playlist play failed, retrying as song id=\(startID)")
    do {
      let song = try await loadSong(id: startID)
      guard isCurrent(generation) else { return true }
      loadedDuration = song.duration ?? 0
      player.stop()
      await waitForIdleQueue(player, generation: generation)
      player.queue = ApplicationMusicPlayer.Queue(for: [song])
      await waitForQueue(player, generation: generation, expectedTitle: song.title)
      logQueue("after song retry", player, expectedTitle: song.title)
      try await startPlayer(player, generation: generation, expectedTitle: song.title)
      return isCurrent(generation) && !didFailLastPlay && player.state.playbackStatus == .playing
    } catch {
      SoundtrackDebugLog.error("playlist song retry failed \(Self.describe(error))")
      return false
    }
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
        "PLAY OK title=\(entry) expected=\(expectedTitle) time=\(time) rate=\(rate) entries=\(player.queue.entries.count)"
      )
      return
    }
    didFailLastPlay = true
    SoundtrackDebugLog.error(
      "PLAY FAILED status=\(status) entry=\(entry) expected=\(expectedTitle) time=\(time) rate=\(rate) entries=\(player.queue.entries.count) prepared=\(player.isPreparedToPlay)"
    )
  }

  private static func artworkURL(of entry: ApplicationMusicPlayer.Queue.Entry?) -> URL? {
    guard let artwork = entry?.artwork else { return nil }
    return artwork.url(width: 240, height: 240)
  }

  nonisolated private static func prepareShared() async throws {
    try await ApplicationMusicPlayer.shared.prepareToPlay()
  }

  nonisolated private static func playShared() async throws {
    try await ApplicationMusicPlayer.shared.play()
  }

  nonisolated private static func insertShared(_ songs: [Song]) async throws {
    try await ApplicationMusicPlayer.shared.queue.insert(songs, position: .tail)
  }

  nonisolated private static func skipToNextShared() async throws {
    try await ApplicationMusicPlayer.shared.skipToNextEntry()
  }

  nonisolated private static func skipToPreviousShared() async throws {
    try await ApplicationMusicPlayer.shared.skipToPreviousEntry()
  }

  private static func describe(_ error: Error) -> String {
    let nsError = error as NSError
    let info = nsError.userInfo
      .map { "\($0.key)=\($0.value)" }
      .sorted()
      .joined(separator: "; ")
    if info.isEmpty {
      return "\(nsError.domain) code=\(nsError.code) \(error.localizedDescription)"
    }
    return "\(nsError.domain) code=\(nsError.code) \(error.localizedDescription) \(info)"
  }
}
