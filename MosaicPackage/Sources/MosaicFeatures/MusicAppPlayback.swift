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

  static func songQueueIDs(playedID: String, run: [String]) -> [String] {
    if let index = run.firstIndex(of: playedID) {
      return Array(run[index...])
    }
    if run.isEmpty { return [playedID] }
    return [playedID] + run.filter { $0 != playedID }
  }
}

/// The only queue state Mosaic keeps. It describes the native MusicKit queue
/// currently assigned to the shared player; it is not a second queue model.
enum ActiveQueueMode: Equatable, Sendable {
  case none
  case loading
  case song
  case container
  case fallback
  case station
  case ended
  case failed
  case stopped
  case stale
}

/// Native containers are given two complete attempts. If both attempts fail,
/// playback gets one selected/first playable song queue and no synthetic tail.
struct ContainerPlaybackPolicy: Equatable, Sendable {
  static let maxNativeAttempts = 2

  private(set) var nativeAttempts = 0

  mutating func beginNativeAttempt() -> Bool {
    guard nativeAttempts < Self.maxNativeAttempts else { return false }
    nativeAttempts += 1
    return true
  }

  var shouldUseSingleSongFallback: Bool {
    nativeAttempts >= Self.maxNativeAttempts
  }
}

struct PlaylistNativeStartTarget: Equatable, Sendable {
  var expectedID: String?
  var expectedTitle: String
}

enum PlaylistFallbackChoice: Equatable, Sendable {
  case entrySong(index: Int)
  case track(index: Int)
}

struct PlaylistEntryPlaybackCandidate: Equatable, Sendable {
  var id: String
  var itemID: String?
  var title: String
  var itemTitle: String?
  var entryPlayable: Bool
  var independentlyPlayableSong: Bool

  var isNativePlayable: Bool {
    entryPlayable || independentlyPlayableSong
  }
}

struct PlaylistTrackPlaybackCandidate: Equatable, Sendable {
  var id: String
  var title: String
  var independentlyPlayable: Bool
}

struct PlaylistPlaybackSelection: Equatable, Sendable {
  var nativeEntryIndex: Int?
  var nativeTarget: PlaylistNativeStartTarget?
  var fallback: PlaylistFallbackChoice?
}

enum PlaylistPlaybackPolicy {
  static func select(
    entries: [PlaylistEntryPlaybackCandidate],
    tracks: [PlaylistTrackPlaybackCandidate],
    startID: String?,
    startTitle: String?
  ) -> PlaylistPlaybackSelection {
    let nativeIndices = entries.indices.filter { entries[$0].isNativePlayable }
    let requestedEntryIndex = explicitEntryIndex(
      entries,
      among: Array(entries.indices),
      startID: startID,
      startTitle: startTitle
    )
    let nativeIndex: Int?
    if let requestedEntryIndex {
      // An explicit target is authoritative. If that full-list match is not
      // eligible, do not silently start a different eligible entry.
      nativeIndex = entries[requestedEntryIndex].isNativePlayable
        ? requestedEntryIndex
        : nil
    } else {
      nativeIndex = nativeIndices.first
    }
    let independentEntryIndices = entries.indices.filter {
      entries[$0].independentlyPlayableSong
    }
    let fallbackEntryIndex: Int?
    if let nativeIndex, entries[nativeIndex].independentlyPlayableSong {
      fallbackEntryIndex = nativeIndex
    } else {
      fallbackEntryIndex = preferredEntryIndex(
        entries,
        among: independentEntryIndices,
        startID: startID,
        startTitle: startTitle
      )
    }
    let playableTrackIndices = tracks.indices.filter { tracks[$0].independentlyPlayable }

    let fallback: PlaylistFallbackChoice?
    if let nativeIndex,
      entries[nativeIndex].independentlyPlayableSong
    {
      fallback = .entrySong(index: nativeIndex)
    } else if let nativeIndex,
      let itemID = entries[nativeIndex].itemID,
      let trackIndex = playableTrackIndices.first(where: { tracks[$0].id == itemID })
    {
      // Keep the selected native entry as the target, but use its independently
      // playable Song only for the one-song fallback.
      fallback = .track(index: trackIndex)
    } else if let trackIndex = preferredTrackIndex(
      tracks,
      among: playableTrackIndices,
      startID: startID,
      startTitle: startTitle
    ) {
      fallback = .track(index: trackIndex)
    } else if let trackIndex = playableTrackIndices.first {
      fallback = .track(index: trackIndex)
    } else if let fallbackEntryIndex {
      fallback = .entrySong(index: fallbackEntryIndex)
    } else {
      fallback = nil
    }

    let nativeTarget = nativeIndex.map { index in
      let entry = entries[index]
      return PlaylistNativeStartTarget(
        expectedID: entry.itemID,
        expectedTitle: entry.itemTitle ?? entry.title
      )
    }
    return PlaylistPlaybackSelection(
      nativeEntryIndex: nativeIndex,
      nativeTarget: nativeTarget,
      fallback: fallback
    )
  }

  private static func preferredEntryIndex(
    _ entries: [PlaylistEntryPlaybackCandidate],
    among indices: [Int],
    startID: String?,
    startTitle: String?
  ) -> Int? {
    if let startID,
      let match = indices.first(where: {
        entries[$0].id == startID || entries[$0].itemID == startID
      })
    {
      return match
    }
    if let startTitle {
      let needle = startTitle.trimmingCharacters(in: .whitespacesAndNewlines)
      if !needle.isEmpty,
        let match = indices.first(where: {
          entries[$0].title == needle || entries[$0].itemTitle == needle
        })
      {
        return match
      }
    }
    return indices.first
  }

  private static func explicitEntryIndex(
    _ entries: [PlaylistEntryPlaybackCandidate],
    among indices: [Int],
    startID: String?,
    startTitle: String?
  ) -> Int? {
    if let startID,
      !startID.isEmpty,
      let match = indices.first(where: {
        entries[$0].id == startID || entries[$0].itemID == startID
      })
    {
      return match
    }
    if let startTitle {
      let needle = startTitle.trimmingCharacters(in: .whitespacesAndNewlines)
      if !needle.isEmpty,
        let match = indices.first(where: {
          entries[$0].title == needle || entries[$0].itemTitle == needle
        })
      {
        return match
      }
    }
    return nil
  }

  private static func preferredTrackIndex(
    _ tracks: [PlaylistTrackPlaybackCandidate],
    among indices: [Int],
    startID: String?,
    startTitle: String?
  ) -> Int? {
    if let startID, let match = indices.first(where: { tracks[$0].id == startID }) {
      return match
    }
    if let startTitle {
      let needle = startTitle.trimmingCharacters(in: .whitespacesAndNewlines)
      if !needle.isEmpty, let match = indices.first(where: { tracks[$0].title == needle }) {
        return match
      }
    }
    return indices.first
  }
}

/// Pure checks used by the player and by policy tests. In particular, a
/// matching entry somewhere in `entries` is not enough: the target must be
/// the queue's current entry after playback has started.
enum MusicKitPlaybackValidation {
  static func generationMatches(expected: Int, current: Int) -> Bool {
    expected == current
  }

  static func queueAssignmentMatches(expected: Int, current: Int) -> Bool {
    expected == current
  }

  static func startIsValid(
    expectedGeneration: Int,
    currentGeneration: Int,
    taskIsCancelled: Bool,
    expectedQueueAssignment: Int,
    currentQueueAssignment: Int,
    queueIdentityMatches: Bool
  ) -> Bool {
    generationMatches(expected: expectedGeneration, current: currentGeneration)
      && !taskIsCancelled
      && queueAssignmentMatches(
        expected: expectedQueueAssignment,
        current: currentQueueAssignment
      )
      && queueIdentityMatches
  }

  static func currentEntryMatchesExpected(
    currentID: String?,
    currentTitle: String?,
    expectedID: String?,
    expectedTitle: String?
  ) -> Bool {
    let title = expectedTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let currentTitle = currentTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let hasExpectedID = !(expectedID?.isEmpty ?? true)
    guard hasExpectedID || !title.isEmpty else {
      return currentID != nil || !currentTitle.isEmpty
    }
    if hasExpectedID, currentID == expectedID {
      return true
    }
    guard !title.isEmpty else { return false }

    // Library and catalog representations of the same song can carry
    // different IDs. Exact title is the bounded fallback for that case (or
    // when MusicKit has not materialized an item ID yet), not a way to accept
    // two unrelated catalog IDs with the same title.
    guard currentID == nil else {
      guard let expectedID, let currentID else { return currentTitle == title }
      let expectedIsLibrary = MusicCatalogIdentity.isLibraryID(expectedID)
      let currentIsLibrary = MusicCatalogIdentity.isLibraryID(currentID)
      guard expectedIsLibrary != currentIsLibrary else { return false }
      return currentTitle == title
    }
    return currentTitle == title
  }

  static func stationQueueDidMaterialize(
    currentID: String?,
    currentTitle: String?,
    playbackStatusPlaying: Bool,
    playbackRate: Double
  ) -> Bool {
    playbackStatusPlaying
      || playbackRate > 0
      || currentEntryMatchesExpected(
        currentID: currentID,
        currentTitle: currentTitle,
        expectedID: nil,
        expectedTitle: nil
      )
  }

  static let restartCurrentEntryAfter: TimeInterval = 3

  static func navigationMode(
    activeMode: ActiveQueueMode,
    stationIsLive: Bool,
    hasCurrentTrack: Bool
  ) -> ActiveQueueMode {
    if activeMode == .station && (stationIsLive || !hasCurrentTrack) { return .none }
    return activeMode
  }

  static func trackDuration(
    current: TimeInterval?, nowPlaying: TimeInterval?, fallback: TimeInterval
  ) -> TimeInterval {
    [current, nowPlaying, fallback].compactMap { $0 }
      .first(where: { $0.isFinite && $0 > 0 }) ?? 0
  }

  static func isSkipCapable(_ activeMode: ActiveQueueMode) -> Bool {
    switch activeMode {
    case .container, .song, .fallback, .station: true
    case .none, .loading, .ended, .failed, .stopped, .stale: false
    }
  }

  static func canSkipPrevious(
    activeMode: ActiveQueueMode,
    queueIsValidated: Bool,
    currentIndex: Int?,
    entryCount: Int,
    playbackIsActive: Bool
  ) -> Bool {
    guard isSkipCapable(activeMode),
      queueIsValidated,
      playbackIsActive,
      let currentIndex,
      currentIndex >= 0,
      currentIndex < max(entryCount, 1)
    else {
      return false
    }
    return activeMode != .station || currentIndex > 0
  }

  static func canSkipNext(
    activeMode: ActiveQueueMode,
    queueIsValidated: Bool,
    currentIndex: Int?,
    entryCount: Int,
    playbackIsActive: Bool
  ) -> Bool {
    guard isSkipCapable(activeMode),
      queueIsValidated,
      playbackIsActive,
      let currentIndex,
      currentIndex >= 0,
      currentIndex < entryCount
    else {
      return false
    }
    return currentIndex + 1 < entryCount
  }

  static func shouldRestartCurrentEntry(
    elapsed: TimeInterval,
    hasPrevious: Bool
  ) -> Bool {
    !hasPrevious || elapsed > restartCurrentEntryAfter
  }
}

private enum PlaybackQueueError: Error {
  case noPlayableSong
  case notMaterialized
  case notPlaying
  case stale
}

@MainActor
public final class MusicAppPlayback: RoomMusicPlaying {
  private var playGeneration = 0
  private var queueAssignmentGeneration = 0
  private var activeQueueIdentity: ObjectIdentifier?
  private var activeQueueMode: ActiveQueueMode = .none
  private var queueIsValidated = false
  private var loadedDuration: TimeInterval = 0
  private var stationIsLive = true
  private var isWatchingPlayer = false
  private var playerObserverTask: Task<Void, Never>?
  private var pendingSongIDs: [String] = []

  public var didFailLastPlay = false
  public var onPlayerStateChange: (() -> Void)?

  public init() {}

  deinit {
    playerObserverTask?.cancel()
  }

  public func play(_ soundtrack: RoomSoundtrack) async {
    playGeneration &+= 1
    let generation = playGeneration
    didFailLastPlay = false
    loadedDuration = 0
    activeQueueIdentity = nil
    activeQueueMode = .loading
    queueIsValidated = false
    queueAssignmentGeneration &+= 1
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
      failPlay("MusicKit not authorized", generation: generation)
      return
    }

    do {
      switch soundtrack.kind {
      case .song:
        let run = MusicKitPlayableLookup.songQueueIDs(
          playedID: soundtrack.id,
          run: pendingSongIDs
        )
        pendingSongIDs = []
        try await playSongRun(run, playedID: soundtrack.id, generation: generation)
      case .album, .playlist:
        pendingSongIDs = []
        try await playContainer(soundtrack, generation: generation)
      case .station:
        pendingSongIDs = []
        let station = try await loadStation(id: soundtrack.id)
        guard isCurrent(generation) else { throw PlaybackQueueError.stale }
        stationIsLive = station.isLive
        try await playNativeItem(
          ApplicationMusicPlayer.Queue(for: [station]),
          mode: .station,
          generation: generation,
          expectedID: nil,
          expectedTitle: nil,
          duration: station.duration ?? 0
        )
      }
      guard isCurrent(generation) else { return }
      didFailLastPlay = false
      onPlayerStateChange?()
    } catch {
      if Self.isStale(error) || !isCurrent(generation) {
        return
      }
      failPlay(Self.describe(error), generation: generation)
    }
  }

  public func pause() {
    playGeneration &+= 1
    didFailLastPlay = false
    guard activeQueueMode != .none else {
      onPlayerStateChange?()
      return
    }
    ApplicationMusicPlayer.shared.pause()
    SoundtrackDebugLog.notice(
      "musickit pause status=\(ApplicationMusicPlayer.shared.state.playbackStatus)"
    )
    onPlayerStateChange?()
  }

  public func resume() {
    ensureWatchingPlayer()
    let generation = playGeneration
    let assignment = queueAssignmentGeneration
    Task { @MainActor [weak self] in
      guard let self else { return }
      guard self.isCurrentStart(generation: generation, assignment: assignment) else {
        return
      }
      do {
        // A resume is deliberately a bare player play: replacing the queue
        // here would reset the playhead and turn a pause into a replay.
        try await ApplicationMusicPlayer.shared.play()
        guard self.isCurrentStart(generation: generation, assignment: assignment) else {
          return
        }
        self.didFailLastPlay = false
        SoundtrackDebugLog.notice(
          "musickit resume ok status=\(ApplicationMusicPlayer.shared.state.playbackStatus) time=\(ApplicationMusicPlayer.shared.playbackTime)"
        )
      } catch {
        guard self.isCurrent(generation) else { return }
        self.didFailLastPlay = true
        self.activeQueueMode = .failed
        SoundtrackDebugLog.error("RESUME FAILED \(Self.describe(error))")
      }
      self.onPlayerStateChange?()
    }
  }

  public func skipToNext() {
    let generation = playGeneration
    let assignment = queueAssignmentGeneration
    Task { @MainActor [weak self] in
      guard let self else { return }
      guard self.isCurrentStart(generation: generation, assignment: assignment) else {
        return
      }
      guard self.progress.canSkipNext else { return }
      do {
        SoundtrackDebugLog.notice("queue before skip next entries=\(ApplicationMusicPlayer.shared.queue.entries.count)")
        try await ApplicationMusicPlayer.shared.skipToNextEntry()
        guard self.isCurrentStart(generation: generation, assignment: assignment) else {
          return
        }
        SoundtrackDebugLog.notice("queue after skip next entries=\(ApplicationMusicPlayer.shared.queue.entries.count)")
      } catch {
        SoundtrackDebugLog.notice("musickit skip next failed \(Self.describe(error))")
      }
      guard self.isCurrent(generation) else { return }
      self.onPlayerStateChange?()
    }
  }

  public func skipToPrevious() {
    let generation = playGeneration
    let assignment = queueAssignmentGeneration
    Task { @MainActor [weak self] in
      guard let self else { return }
      guard self.isCurrentStart(generation: generation, assignment: assignment) else {
        return
      }
      guard self.progress.canSkipPrevious else { return }
      let entries = Array(ApplicationMusicPlayer.shared.queue.entries)
      let currentIndex = Self.currentIndex(
        current: ApplicationMusicPlayer.shared.queue.currentEntry,
        entries: entries
      )
      let hasPrevious = currentIndex.map { $0 > 0 } ?? false
      let elapsed = ApplicationMusicPlayer.shared.playbackTime
      do {
        SoundtrackDebugLog.notice(
          "queue before skip previous entries=\(entries.count) elapsed=\(elapsed)"
        )
        if self.activeQueueMode != .station && MusicKitPlaybackValidation.shouldRestartCurrentEntry(
          elapsed: elapsed,
          hasPrevious: hasPrevious
        ) {
          // skipToPreviousEntry() at the first entry ends playback.
          ApplicationMusicPlayer.shared.restartCurrentEntry()
        } else {
          try await ApplicationMusicPlayer.shared.skipToPreviousEntry()
        }
        guard self.isCurrentStart(generation: generation, assignment: assignment) else {
          return
        }
        SoundtrackDebugLog.notice(
          "queue after skip previous entries=\(ApplicationMusicPlayer.shared.queue.entries.count)"
        )
      } catch {
        SoundtrackDebugLog.notice("musickit skip previous failed \(Self.describe(error))")
      }
      guard self.isCurrent(generation) else { return }
      self.onPlayerStateChange?()
    }
  }

  public func setUpNext(_ songIDs: [String]) {
    pendingSongIDs = songIDs
  }

  public func seek(to time: TimeInterval) {
    let duration = progress.duration
    guard time.isFinite, duration > 0 else { return }
    ApplicationMusicPlayer.shared.playbackTime = min(duration, max(0, time))
    onPlayerStateChange?()
  }

  public var isActuallyPlaying: Bool {
    guard activeQueueMode != .none else { return false }
    let state = ApplicationMusicPlayer.shared.state
    return state.playbackStatus == .playing && state.playbackRate > 0
  }

  public var progress: SoundtrackPlaybackProgress {
    guard activeQueueMode != .none else { return .empty }
    let player = ApplicationMusicPlayer.shared
    let queue = player.queue
    let entries = Array(queue.entries)
    let current = queue.currentEntry
    let currentIndex = Self.currentIndex(current: current, entries: entries)
    let entryCount = max(entries.count, currentIndex.map { $0 + 1 } ?? 0)
    let state = player.state
    let playbackIsActive = state.playbackStatus == .playing || state.playbackStatus == .paused
    let currentDuration: TimeInterval?
    switch current?.item {
    case .song(let song): currentDuration = song.duration
    case .musicVideo(let video): currentDuration = video.duration
    default: currentDuration = nil
    }
    let hasCurrentTrack: Bool
    switch current?.item {
    case .song, .musicVideo: hasCurrentTrack = true
    default: hasCurrentTrack = false
    }
    let navigationMode = MusicKitPlaybackValidation.navigationMode(
      activeMode: activeQueueMode, stationIsLive: stationIsLive,
      hasCurrentTrack: hasCurrentTrack
    )
    let canSkipPrevious = MusicKitPlaybackValidation.canSkipPrevious(
      activeMode: navigationMode,
      queueIsValidated: queueIsValidated,
      currentIndex: currentIndex,
      entryCount: max(entryCount, 1),
      playbackIsActive: playbackIsActive
    )
    let canSkipNext = MusicKitPlaybackValidation.canSkipNext(
      activeMode: navigationMode,
      queueIsValidated: queueIsValidated,
      currentIndex: currentIndex,
      entryCount: entryCount,
      playbackIsActive: playbackIsActive
    )
    let nowPlaying = MPNowPlayingInfoCenter.default().nowPlayingInfo
    let elapsed = player.playbackTime
    let duration = activeQueueMode == .station && stationIsLive ? 0 :
      MusicKitPlaybackValidation.trackDuration(
        current: currentDuration,
        nowPlaying: (nowPlaying?[MPMediaItemPropertyPlaybackDuration] as? NSNumber)?.doubleValue,
        fallback: loadedDuration
      )
    let title = current?.title ?? nowPlaying?[MPMediaItemPropertyTitle] as? String
    let artist = current?.subtitle ?? nowPlaying?[MPMediaItemPropertyArtist] as? String
    let artworkURL = Self.artworkURL(for: current)

    return SoundtrackPlaybackProgress(
      elapsed: elapsed.isFinite ? max(0, elapsed) : 0,
      duration: max(0, duration),
      trackTitle: title,
      trackArtist: artist,
      trackArtworkURL: artworkURL,
      canSkipPrevious: canSkipPrevious,
      canSkipNext: canSkipNext
    )
  }

  // MARK: - Native queue loading

  private enum ContainerSelection {
    case album(container: Album, track: Track, songs: [Song], startIndex: Int)
    case playlist(
      container: Playlist,
      nativeEntry: Playlist.Entry?,
      nativeTarget: PlaylistNativeStartTarget?,
      songs: [Song],
      startIndex: Int
    )

    var songs: [Song] {
      switch self {
      case .album(_, _, let songs, _): songs
      case .playlist(_, _, _, let songs, _): songs
      }
    }

    var startIndex: Int {
      switch self {
      case .album(_, _, _, let startIndex): startIndex
      case .playlist(_, _, _, _, let startIndex): startIndex
      }
    }

    var startSong: Song? {
      songs.indices.contains(startIndex) ? songs[startIndex] : songs.first
    }

    var hasNativeStart: Bool {
      switch self {
      case .album:
        return true
      case .playlist(_, let nativeEntry, let nativeTarget, _, _):
        return nativeEntry != nil && nativeTarget != nil
      }
    }
  }

  private func playContainer(
    _ soundtrack: RoomSoundtrack,
    generation: Int
  ) async throws {
    let selection = try await loadContainerSelection(
      for: soundtrack,
      generation: generation
    )
    var policy = ContainerPlaybackPolicy()

    if selection.hasNativeStart {
      while policy.beginNativeAttempt() {
        do {
          guard isCurrent(generation) else { throw PlaybackQueueError.stale }
          switch selection {
          case .album(let container, let track, let songs, let startIndex):
            let song = songs.indices.contains(startIndex) ? songs[startIndex] : songs[0]
            try await playNativeItem(
              ApplicationMusicPlayer.Queue(album: container, startingAt: track),
              mode: .container,
              generation: generation,
              expectedID: song.id.rawValue,
              expectedTitle: song.title,
              duration: song.duration ?? 0
            )
          case .playlist(
            let container,
            let nativeEntry,
            let nativeTarget,
            _,
            _
          ):
            guard let nativeEntry, let nativeTarget else {
              throw PlaybackQueueError.stale
            }
            try await playNativeItem(
              ApplicationMusicPlayer.Queue(playlist: container, startingAt: nativeEntry),
              mode: .container,
              generation: generation,
              expectedID: nativeTarget.expectedID,
              expectedTitle: nativeTarget.expectedTitle,
              duration: nativeEntry.duration ?? 0
            )
          }
          SoundtrackDebugLog.notice(
            "native container play ok attempt=\(policy.nativeAttempts) kind=\(soundtrack.kind.rawValue)"
          )
          try await appendMissingTail(
            songs: selection.songs,
            startIndex: selection.startIndex,
            generation: generation
          )
          return
        } catch {
          if Self.isStale(error) || !isCurrent(generation) {
            throw PlaybackQueueError.stale
          }
          SoundtrackDebugLog.notice(
            "native container attempt \(policy.nativeAttempts) failed \(Self.describe(error))"
          )
        }
      }
    }

    guard let fallback = selection.startSong else {
      throw PlaybackQueueError.noPlayableSong
    }
    if selection.hasNativeStart {
      guard policy.shouldUseSingleSongFallback else {
        throw PlaybackQueueError.noPlayableSong
      }
    }
    SoundtrackDebugLog.notice(
      "container fallback song queue count=\(selection.songs.count) start=\(fallback.title) afterNativeAttempts=\(policy.nativeAttempts)"
    )
    do {
      try await playSongs(
        selection.songs,
        startingAt: selection.startIndex,
        mode: .fallback,
        generation: generation
      )
    } catch {
      if Self.isStale(error) || !isCurrent(generation) {
        throw PlaybackQueueError.stale
      }
      try await playSingle(
        fallback,
        mode: .fallback,
        generation: generation
      )
    }
  }

  private func loadContainerSelection(
    for soundtrack: RoomSoundtrack,
    generation: Int
  ) async throws -> ContainerSelection {
    switch soundtrack.kind {
    case .album:
      let album = try await loadAlbum(id: soundtrack.id)
      let detailed = try await album.with([.tracks])
      guard isCurrent(generation) else { throw PlaybackQueueError.stale }
      let playable = Array(detailed.tracks ?? []).compactMap { track -> (Track, Song)? in
        guard let song = Self.playableSong(from: track) else { return nil }
        return (track, song)
      }
      guard !playable.isEmpty else { throw PlaybackQueueError.noPlayableSong }
      let index = MusicKitPlayableLookup.startIndex(
        ids: playable.map { $0.1.id.rawValue },
        titles: playable.map { $0.1.title },
        startID: soundtrack.startSongID,
        startTitle: soundtrack.startSongTitle
      )
      let selected = playable[index]
      SoundtrackDebugLog.notice(
        "album native selection tracks=\(playable.count) startIndex=\(index) title=\(selected.1.title) id=\(selected.1.id.rawValue)"
      )
      return .album(
        container: detailed,
        track: selected.0,
        songs: playable.map(\.1),
        startIndex: index
      )
    case .playlist:
      let playlist = try await loadPlaylist(id: soundtrack.id)
      let detailed = try await playlist.with([.entries, .tracks])
      guard isCurrent(generation) else { throw PlaybackQueueError.stale }
      let entries = Array(detailed.entries ?? [])
      let tracks = Array(detailed.tracks ?? [])
      let selection = PlaylistPlaybackPolicy.select(
        entries: entries.map { entry in
          PlaylistEntryPlaybackCandidate(
            id: entry.id.rawValue,
            itemID: entry.item?.id.rawValue,
            title: entry.title,
            itemTitle: entry.item?.title,
            entryPlayable: entry.playParameters != nil,
            independentlyPlayableSong: Self.playableSong(from: entry) != nil
          )
        },
        tracks: tracks.map { track in
          PlaylistTrackPlaybackCandidate(
            id: track.id.rawValue,
            title: track.title,
            independentlyPlayable: Self.playableSong(from: track) != nil
          )
        },
        startID: soundtrack.startSongID,
        startTitle: soundtrack.startSongTitle
      )
      let fallbackSong: Song?
      switch selection.fallback {
      case .entrySong(let index):
        fallbackSong = entries.indices.contains(index)
          ? Self.playableSong(from: entries[index])
          : nil
      case .track(let index):
        fallbackSong = tracks.indices.contains(index)
          ? Self.playableSong(from: tracks[index])
          : nil
      case nil:
        fallbackSong = nil
      }

      var nativeEntry: Playlist.Entry?
      var nativeTarget: PlaylistNativeStartTarget?
      if let index = selection.nativeEntryIndex,
        entries.indices.contains(index),
        let target = selection.nativeTarget
      {
        nativeEntry = entries[index]
        nativeTarget = target
      }
      var songs: [Song] = []
      var seen = Set<String>()
      for entry in entries {
        if let song = Self.playableSong(from: entry), seen.insert(song.id.rawValue).inserted {
          songs.append(song)
        }
      }
      for track in tracks {
        if let song = Self.playableSong(from: track), seen.insert(song.id.rawValue).inserted {
          songs.append(song)
        }
      }
      let startIndex = fallbackSong.flatMap { fallback in
        songs.firstIndex { $0.id.rawValue == fallback.id.rawValue }
      } ?? MusicKitPlayableLookup.startIndex(
        ids: songs.map(\.id.rawValue),
        titles: songs.map(\.title),
        startID: soundtrack.startSongID,
        startTitle: soundtrack.startSongTitle
      )
      SoundtrackDebugLog.notice(
        "playlist selection entries=\(entries.count) tracks=\(tracks.count) songs=\(songs.count) nativeEntry=\(nativeEntry?.id.rawValue ?? "nil") nativeTarget=\(nativeTarget?.expectedID ?? "nil") start=\(songs.indices.contains(startIndex) ? songs[startIndex].id.rawValue : "nil")"
      )
      return .playlist(
        container: detailed,
        nativeEntry: nativeEntry,
        nativeTarget: nativeTarget,
        songs: songs,
        startIndex: startIndex
      )
    default:
      throw PlaybackQueueError.noPlayableSong
    }
  }

  private func playSongRun(
    _ ids: [String],
    playedID: String,
    generation: Int
  ) async throws {
    let startSong = try await loadSong(id: playedID)
    guard isCurrent(generation) else { throw PlaybackQueueError.stale }
    var loaded: [String: Song] = [startSong.id.rawValue: startSong]
    for id in ids where loaded[id] == nil {
      guard isCurrent(generation) else { throw PlaybackQueueError.stale }
      if let song = try? await loadSong(id: id) {
        loaded[song.id.rawValue] = song
      }
    }
    let songs = ids.compactMap { loaded[$0] }
    let queueSongs = songs.isEmpty ? [startSong] : songs
    let startIndex = queueSongs.firstIndex { $0.id.rawValue == startSong.id.rawValue } ?? 0
    do {
      try await playSongs(
        queueSongs,
        startingAt: startIndex,
        mode: .song,
        generation: generation
      )
    } catch {
      if Self.isStale(error) || !isCurrent(generation) {
        throw PlaybackQueueError.stale
      }
      try await playSingle(
        startSong,
        mode: .song,
        generation: generation
      )
    }
  }

  private func playSongs(
    _ songs: [Song],
    startingAt index: Int,
    mode: ActiveQueueMode,
    generation: Int
  ) async throws {
    let index = songs.indices.contains(index) ? index : 0
    let start = songs[index]
    try await playNativeItem(
      ApplicationMusicPlayer.Queue(for: songs, startingAt: start),
      mode: mode,
      generation: generation,
      expectedID: start.id.rawValue,
      expectedTitle: start.title,
      duration: start.duration ?? 0
    )
  }

  private func playSingle(
    _ song: Song,
    mode: ActiveQueueMode,
    generation: Int
  ) async throws {
    try await playSongs(
      [song],
      startingAt: 0,
      mode: mode,
      generation: generation
    )
  }

  private func appendMissingTail(
    songs: [Song],
    startIndex: Int,
    generation: Int
  ) async throws {
    let assignment = queueAssignmentGeneration
    guard isCurrentStart(generation: generation, assignment: assignment) else {
      throw PlaybackQueueError.stale
    }
    guard !songs.isEmpty, startIndex < songs.count else { return }
    let entries = Array(ApplicationMusicPlayer.shared.queue.entries)
    var existing = Set(entries.compactMap { $0.item?.id.rawValue })
    if let currentID = ApplicationMusicPlayer.shared.queue.currentEntry?.item?.id.rawValue {
      existing.insert(currentID)
    }
    let tail = Array(
      songs.suffix(from: startIndex + 1).filter {
        !existing.contains($0.id.rawValue)
      }
    )
    guard !tail.isEmpty else { return }
    do {
      try await ApplicationMusicPlayer.shared.queue.insert(tail, position: .tail)
      guard isCurrentStart(generation: generation, assignment: assignment) else {
        throw PlaybackQueueError.stale
      }
      activeQueueIdentity = ObjectIdentifier(ApplicationMusicPlayer.shared.queue)
      SoundtrackDebugLog.notice(
        "queue after tail insert added=\(tail.count) entries=\(ApplicationMusicPlayer.shared.queue.entries.count)"
      )
    } catch {
      SoundtrackDebugLog.notice("queue tail insert failed \(Self.describe(error))")
    }
  }

  private func playNativeItem(
    _ queue: ApplicationMusicPlayer.Queue,
    mode: ActiveQueueMode,
    generation: Int,
    expectedID: String?,
    expectedTitle: String?,
    duration: TimeInterval
  ) async throws {
    let player = ApplicationMusicPlayer.shared
    player.stop()
    await waitForIdleQueue(generation: generation)
    guard isCurrent(generation) else { throw PlaybackQueueError.stale }
    let assignment = assign(queue, mode: mode, duration: duration)
    try await startPlayer(
      generation: generation,
      assignment: assignment,
      expectedTitle: expectedTitle ?? "",
      acceptsNonPlayingStatus: mode == .station
    )
    guard isCurrentStart(generation: generation, assignment: assignment) else {
      throw PlaybackQueueError.stale
    }
    let materialized = await waitForQueueMaterialization(
      assignment: assignment,
      generation: generation,
      expectedID: expectedID,
      expectedTitle: expectedTitle,
      station: mode == .station
    )
    if mode == .station {
      if !materialized {
        SoundtrackDebugLog.notice("station started without a materialized current entry")
      }
    } else {
      guard materialized else { throw PlaybackQueueError.notMaterialized }
    }
    guard isCurrentStart(generation: generation, assignment: assignment) else {
      throw PlaybackQueueError.stale
    }
    activeQueueIdentity = ObjectIdentifier(ApplicationMusicPlayer.shared.queue)
    queueIsValidated = true
    activeQueueMode = mode
    loadedDuration = duration
    SoundtrackDebugLog.notice(
      "PLAY OK mode=\(mode) expected=\(expectedTitle ?? "nil") duration=\(duration)"
    )
    logQueue("after play/materialize", expectedTitle: expectedTitle)
  }

  @discardableResult
  private func assign(
    _ queue: ApplicationMusicPlayer.Queue,
    mode: ActiveQueueMode,
    duration: TimeInterval
  ) -> Int {
    queueAssignmentGeneration &+= 1
    ApplicationMusicPlayer.shared.queue = queue
    activeQueueIdentity = ObjectIdentifier(ApplicationMusicPlayer.shared.queue)
    activeQueueMode = mode
    queueIsValidated = false
    loadedDuration = duration
    return queueAssignmentGeneration
  }

  private func startPlayer(
    generation: Int,
    assignment: Int,
    expectedTitle: String,
    acceptsNonPlayingStatus: Bool = false
  ) async throws {
    try requireCurrentStart(generation: generation, assignment: assignment)
    do {
      try await ApplicationMusicPlayer.shared.prepareToPlay()
    } catch {
      // prepareToPlay is useful when available, but play remains the source
      // of truth for whether MusicKit accepted the queue.
      SoundtrackDebugLog.notice("prepareToPlay \(Self.describe(error))")
    }
    try requireCurrentStart(generation: generation, assignment: assignment)
    do {
      try await ApplicationMusicPlayer.shared.play()
    } catch {
      guard isCurrentStart(generation: generation, assignment: assignment) else {
        throw PlaybackQueueError.stale
      }
      throw error
    }
    try requireCurrentStart(generation: generation, assignment: assignment)

    let state = ApplicationMusicPlayer.shared.state
    if state.playbackStatus == .paused || state.playbackRate == 0 {
      SoundtrackDebugLog.notice(
        "musickit play returned \(state.playbackStatus) rate=\(state.playbackRate); setting rate=1 and retrying play()"
      )
      try requireCurrentStart(generation: generation, assignment: assignment)
      state.playbackRate = 1
      try requireCurrentStart(generation: generation, assignment: assignment)
      do {
        try await ApplicationMusicPlayer.shared.play()
      } catch {
        guard isCurrentStart(generation: generation, assignment: assignment) else {
          throw PlaybackQueueError.stale
        }
        throw error
      }
    }
    try requireCurrentStart(generation: generation, assignment: assignment)
    try await Task.sleep(for: .milliseconds(250))
    try requireCurrentStart(generation: generation, assignment: assignment)
    let finalState = ApplicationMusicPlayer.shared.state
    let currentEntry = ApplicationMusicPlayer.shared.queue.currentEntry
    if acceptsNonPlayingStatus {
      didFailLastPlay = false
      SoundtrackDebugLog.notice(
        "station play accepted status=\(finalState.playbackStatus) rate=\(finalState.playbackRate) entry=\(currentEntry?.title ?? "nil")"
      )
      return
    }
    guard finalState.playbackStatus == .playing, finalState.playbackRate > 0 else {
      didFailLastPlay = true
      SoundtrackDebugLog.error(
        "PLAY FAILED status=\(finalState.playbackStatus) expected=\(expectedTitle) rate=\(finalState.playbackRate)"
      )
      throw PlaybackQueueError.notPlaying
    }
    didFailLastPlay = false
  }

  private func waitForQueueMaterialization(
    assignment: Int,
    generation: Int,
    expectedID: String?,
    expectedTitle: String?,
    station: Bool = false
  ) async -> Bool {
    for step in 0..<40 {
      guard isCurrentStart(generation: generation, assignment: assignment) else {
        return false
      }
      let queue = ApplicationMusicPlayer.shared.queue
      guard activeQueueIdentity == ObjectIdentifier(queue) else {
        SoundtrackDebugLog.notice("queue materialization replaced assigned queue")
        return false
      }
      let current = queue.currentEntry
      let state = ApplicationMusicPlayer.shared.state
      if station {
        if MusicKitPlaybackValidation.stationQueueDidMaterialize(
          currentID: current?.item?.id.rawValue,
          currentTitle: current?.title,
          playbackStatusPlaying: state.playbackStatus == .playing,
          playbackRate: Double(state.playbackRate)
        ) {
          return true
        }
      } else if let current,
        MusicKitPlaybackValidation.currentEntryMatchesExpected(
          currentID: current.item?.id.rawValue,
          currentTitle: current.title,
          expectedID: expectedID,
          expectedTitle: expectedTitle
        )
      {
        return true
      }
      if step == 10 || step == 25 {
        logQueue("waiting materialization step=\(step)", expectedTitle: expectedTitle)
      }
      do {
        try await Task.sleep(for: .milliseconds(50))
      } catch {
        return false
      }
    }
    return false
  }

  private func waitForIdleQueue(generation: Int) async {
    for _ in 0..<20 {
      guard isCurrent(generation) else { return }
      let queue = ApplicationMusicPlayer.shared.queue
      if queue.currentEntry == nil, queue.entries.isEmpty { return }
      do {
        try await Task.sleep(for: .milliseconds(50))
      } catch {
        return
      }
    }
    logQueue("still occupied after stop", expectedTitle: nil)
  }

  // MARK: - Player observation and fencing

  private func ensureWatchingPlayer() {
    guard !isWatchingPlayer else { return }
    isWatchingPlayer = true
    playerObserverTask = Task { @MainActor [weak self] in
      var lastStatus = ApplicationMusicPlayer.shared.state.playbackStatus
      var lastRate = ApplicationMusicPlayer.shared.state.playbackRate
      var lastEntryID = ApplicationMusicPlayer.shared.queue.currentEntry?.id
      var lastTime = ApplicationMusicPlayer.shared.playbackTime
      var lastEntryCount = ApplicationMusicPlayer.shared.queue.entries.count
      while !Task.isCancelled {
        do {
          try await Task.sleep(for: .milliseconds(250))
        } catch {
          return
        }
        guard !Task.isCancelled else { return }
        guard let self else { return }
        let player = ApplicationMusicPlayer.shared
        let status = player.state.playbackStatus
        let rate = player.state.playbackRate
        let entryID = player.queue.currentEntry?.id
        let time = player.playbackTime
        let entryCount = player.queue.entries.count
        if status != lastStatus || abs(rate - lastRate) > 0.01
          || entryID != lastEntryID || abs(time - lastTime) >= 0.2
          || entryCount != lastEntryCount
        {
          lastStatus = status
          lastRate = rate
          lastEntryID = entryID
          lastTime = time
          lastEntryCount = entryCount
          self.onPlayerStateChange?()
        }
      }
    }
  }

  private func isCurrent(_ generation: Int) -> Bool {
    MusicKitPlaybackValidation.generationMatches(
      expected: generation,
      current: playGeneration
    ) && !Task.isCancelled
  }

  private func isCurrentStart(generation: Int, assignment: Int) -> Bool {
    let queue = ApplicationMusicPlayer.shared.queue
    return MusicKitPlaybackValidation.startIsValid(
      expectedGeneration: generation,
      currentGeneration: playGeneration,
      taskIsCancelled: Task.isCancelled,
      expectedQueueAssignment: assignment,
      currentQueueAssignment: queueAssignmentGeneration,
      queueIdentityMatches: activeQueueIdentity == ObjectIdentifier(queue)
    )
  }

  private func requireCurrentStart(generation: Int, assignment: Int) throws {
    guard isCurrentStart(generation: generation, assignment: assignment) else {
      SoundtrackDebugLog.notice(
        "musickit stale start gen=\(generation) assignment=\(assignment)"
      )
      throw PlaybackQueueError.stale
    }
  }

  private static func isStale(_ error: Error) -> Bool {
    guard let error = error as? PlaybackQueueError else { return false }
    if case .stale = error { return true }
    return false
  }

  /// Entry.artwork is often empty for a beat after skipToNextEntry(). The Song
  /// on `item` usually already has its Artwork, which is what Apple's sample
  /// code falls through to when the entry itself has no cover yet.
  private static func artworkURL(for entry: ApplicationMusicPlayer.Queue.Entry?) -> URL? {
    if let url = entry?.artwork?.url(width: 240, height: 240) {
      return url
    }
    switch entry?.item {
    case .song(let song):
      return song.artwork?.url(width: 240, height: 240)
    case .musicVideo(let video):
      return video.artwork?.url(width: 240, height: 240)
    default:
      return nil
    }
  }

  private static func currentIndex(
    current: ApplicationMusicPlayer.Queue.Entry?,
    entries: [ApplicationMusicPlayer.Queue.Entry]
  ) -> Int? {
    guard let current else { return nil }
    if let index = entries.firstIndex(where: { $0.id == current.id }) {
      return index
    }
    return entries.isEmpty ? 0 : nil
  }

  private func failPlay(_ message: String, generation: Int) {
    guard isCurrent(generation) else { return }
    activeQueueMode = .failed
    queueIsValidated = false
    activeQueueIdentity = nil
    didFailLastPlay = true
    SoundtrackDebugLog.error("PLAY FAILED: \(message)")
    onPlayerStateChange?()
  }

  private func logQueue(_ label: String, expectedTitle: String?) {
    let player = ApplicationMusicPlayer.shared
    let queue = player.queue
    SoundtrackDebugLog.notice(
      "queue \(label) entry=\(queue.currentEntry?.title ?? "nil") id=\(queue.currentEntry?.id ?? "nil") entries=\(queue.entries.count) expected=\(expectedTitle ?? "nil") status=\(player.state.playbackStatus) prepared=\(player.isPreparedToPlay) rate=\(player.state.playbackRate)"
    )
  }

  // MARK: - MusicKit resolution

  private func loadSong(id: String) async throws -> Song {
    var failures: [String] = []
    var requestError: Error?
    for source in MusicKitPlayableLookup.sourceOrder(id: id) {
      do {
        switch source {
        case .catalog:
          var request = MusicCatalogResourceRequest<Song>(
            matching: \.id,
            equalTo: MusicItemID(id)
          )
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
        requestError = error
        let detail = Self.describe(error)
        failures.append("\(source)=\(detail)")
        SoundtrackDebugLog.error("LOAD \(source) song failed id=\(id) \(detail)")
      }
    }
    SoundtrackDebugLog.error("LOAD FAILED song id=\(id) \(failures.joined(separator: "; "))")
    if let requestError { throw requestError }
    throw MusicCatalogClientError.notFound
  }

  private func loadAlbum(id: String) async throws -> Album {
    var failures: [String] = []
    for source in MusicKitPlayableLookup.sourceOrder(id: id) {
      do {
        switch source {
        case .catalog:
          var request = MusicCatalogResourceRequest<Album>(
            matching: \.id,
            equalTo: MusicItemID(id)
          )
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
              SoundtrackDebugLog.notice("LOAD library album promoted to catalog id=\(catalog.id.rawValue)")
              return catalog
            }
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

  private func loadStation(id: String) async throws -> Station {
    var request = MusicCatalogResourceRequest<Station>(
      matching: \.id,
      equalTo: MusicItemID(id)
    )
    request.limit = 1
    if let station = try await request.response().items.first {
      SoundtrackDebugLog.notice("LOAD catalog station ok id=\(id)")
      return station
    }
    SoundtrackDebugLog.error("LOAD FAILED station id=\(id)")
    throw MusicCatalogClientError.notFound
  }

  private static func playableSong(from track: Track) -> Song? {
    guard case .song(let song) = track, song.playParameters != nil else { return nil }
    return song
  }

  private static func playableSong(from entry: Playlist.Entry) -> Song? {
    guard case .song(let song) = entry.item, song.playParameters != nil else { return nil }
    return song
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
