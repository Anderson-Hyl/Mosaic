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

/// Pure queue observations keep the materialization decision testable without
/// constructing a live MusicKit player. A matching item in the tail is not a
/// successful start until the matching entry is current.
enum MusicKitPlaybackValidation {
  static func generationMatches(expected: Int, current: Int) -> Bool {
    expected == current
  }

  static func queueAssignmentMatches(expected: Int, current: Int) -> Bool {
    expected == current
  }

  static func isConfirmedUnavailable(_ error: Error) -> Bool {
    (error as? MusicCatalogClientError) == .notFound
  }

  static func currentEntryMatchesExpected(
    currentID: String?,
    currentTitle: String?,
    expectedID: String?,
    expectedTitle: String?
  ) -> Bool {
    let title = expectedTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let hasExpectedID = !(expectedID?.isEmpty ?? true)
    guard hasExpectedID || !title.isEmpty else {
      return currentID != nil
        || !(currentTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }
    if hasExpectedID, currentID == expectedID {
      return true
    }
    return !title.isEmpty && currentTitle == title
  }
}

/// The ordered, in-memory view of a container that the player can fall back
/// to when MusicKit has not materialized (or cannot materialize) the native
/// container queue. This is deliberately runtime-only: the soundtrack keeps
/// the user's binding, while this plan only describes the currently loaded
/// playback attempt.
struct MusicKitPlaybackPlan: Equatable, Sendable {
  struct Item: Equatable, Sendable {
    var id: String
    var title: String

    init(id: String, title: String) {
      self.id = id
      self.title = title
    }
  }

  private(set) var items: [Item]
  private(set) var currentIndex: Int

  init(items: [Item], startID: String? = nil, startTitle: String? = nil) {
    self.items = items
    self.currentIndex = MusicKitPlayableLookup.startIndex(
      ids: items.map(\.id),
      titles: items.map(\.title),
      startID: startID,
      startTitle: startTitle
    )
  }

  var current: Item? {
    guard items.indices.contains(currentIndex) else { return nil }
    return items[currentIndex]
  }

  var next: Item? {
    let nextIndex = currentIndex + 1
    guard items.indices.contains(nextIndex) else { return nil }
    return items[nextIndex]
  }

  var hasNext: Bool { next != nil }

  /// A native queue can still expose only the current entry while its tail is
  /// being materialized. Keep Next enabled when the runtime plan knows about
  /// a logical successor in that state.
  func canSkipNext(materializedNext: Bool) -> Bool {
    materializedNext || hasNext
  }

  /// Align the logical cursor with a materialized queue entry. IDs are
  /// preferred, but catalog/library IDs can differ, so exact title is the
  /// bounded fallback.
  mutating func align(id: String?, title: String?) {
    if let id, let index = items.firstIndex(where: { $0.id == id }) {
      currentIndex = index
      return
    }
    let needle = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard !needle.isEmpty, let index = items.firstIndex(where: { $0.title == needle }) else {
      return
    }
    currentIndex = index
  }

  @discardableResult
  mutating func advance() -> Item? {
    guard items.indices.contains(currentIndex + 1) else { return nil }
    currentIndex += 1
    return current
  }

  /// Removes an item that could not be loaded. Keeping failed items out of
  /// the plan means canSkipNext reflects the remaining playable tail.
  mutating func remove(at index: Int) {
    guard items.indices.contains(index) else { return }
    items.remove(at: index)
    if items.isEmpty {
      currentIndex = 0
    } else if index < currentIndex {
      currentIndex -= 1
    } else if currentIndex >= items.count {
      currentIndex = items.count - 1
    }
  }
}

private enum PlaybackQueueError: Error {
  case startItemNotMaterialized
  case notPlaying
}

@MainActor
public final class MusicAppPlayback: RoomMusicPlaying {
  private var playGeneration = 0
  private var isWatchingPlayer = false
  private var loadedDuration: TimeInterval = 0
  private var upNextIDs: [String] = []
  private var loadedSong: Song?
  private var playbackPlan: MusicKitPlaybackPlan?
  private var activeQueue: ApplicationMusicPlayer.Queue?
  private var queueAssignmentGeneration = 0
  private var queueIsValidated = false

  public var didFailLastPlay = false
  public var onPlayerStateChange: (() -> Void)?

  public init() {}

  public func play(_ soundtrack: RoomSoundtrack) async {
    playGeneration += 1
    let generation = playGeneration
    didFailLastPlay = false
    loadedSong = nil
    playbackPlan = nil
    activeQueue = nil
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
    do {
      let queue = try await enqueue(soundtrack, on: player, generation: generation)
      guard isCurrent(generation) else {
        SoundtrackDebugLog.notice("musickit stale after load gen=\(generation)")
        return
      }
      let queueAssignment = queueAssignmentGeneration
      try await startPlayer(player, generation: generation, expectedTitle: expectedTitle)
      guard isCurrent(generation) else { return }

      // A freshly assigned container queue commonly reports no current entry
      // (and sometimes no entries at all) until play has started. Waiting and
      // validating here avoids treating that normal pre-play state as a
      // failed queue. The assigned queue identity also keeps a stale entry
      // left behind by stop() from proving that this queue loaded.
      let expectedID = playbackPlan?.current?.id ?? soundtrack.startSongID
      let expectedItemTitle = playbackPlan?.current?.title
        ?? soundtrack.startSongTitle
        ?? (soundtrack.kind == .song ? soundtrack.title : nil)
      let materialized = await waitForQueueMaterialization(
        player,
        assignedQueue: queue,
        queueAssignment: queueAssignment,
        generation: generation,
        expectedID: expectedID,
        expectedTitle: expectedItemTitle
      )
      logQueue("after play/materialize", player, expectedTitle: expectedItemTitle)
      guard isCurrent(generation) else { return }
      if !materialized {
        throw PlaybackQueueError.startItemNotMaterialized
      }
      queueIsValidated = true
      syncPlaybackPlan(with: player.queue.currentEntry)
      if soundtrack.kind == .song, let song = loadedSong {
        extendSongQueue(song, on: player, generation: generation)
      }
    } catch {
      guard isCurrent(generation) else { return }
      SoundtrackDebugLog.notice("play threw \(Self.describe(error))")
      if soundtrack.kind == .album || soundtrack.kind == .playlist {
        let recovered = await recoverContainer(
          soundtrack,
          on: player,
          generation: generation,
          expectedTitle: expectedTitle,
          failure: error
        )
        guard isCurrent(generation) else { return }
        if recovered { return }
      }
      guard isCurrent(generation) else { return }
      SoundtrackDebugLog.error("PLAY FAILED: \(Self.describe(error))")
      didFailLastPlay = true
      onPlayerStateChange?()
    }
  }

  /// Recover a failed container without changing the app-level binding. The
  /// first fallback keeps the ordered plan and inserts a tail behind the
  /// selected song; the plan remains available even if insertion itself is
  /// temporarily rejected by MusicKit.
  private func recoverContainer(
    _ soundtrack: RoomSoundtrack,
    on player: ApplicationMusicPlayer,
    generation: Int,
    expectedTitle: String,
    failure: Error
  ) async -> Bool {
    SoundtrackDebugLog.notice(
      "container fallback kind=\(soundtrack.kind.rawValue) reason=\(Self.describe(failure))"
    )
    guard isCurrent(generation) else { return true }

    // A queue initializer can fail before the plan is built. Re-fetch the
    // container's tracks/entries in that case, so a successful song fallback
    // still has a logical tail to offer.
    if playbackPlan == nil {
      await loadPlaybackPlan(for: soundtrack, generation: generation)
    }
    guard isCurrent(generation) else { return true }
    guard await enqueuePlanStart(soundtrack, on: player, generation: generation) else {
      SoundtrackDebugLog.notice("container fallback has no playable plan")
      return false
    }
    do {
      let expectedID = playbackPlan?.current?.id ?? soundtrack.startSongID
      let expectedItemTitle = playbackPlan?.current?.title ?? soundtrack.startSongTitle
        ?? soundtrack.title
      try await startPlayer(player, generation: generation, expectedTitle: expectedTitle)
      guard isCurrent(generation) else { return true }
      let assignedQueue = activeQueue
      let queueAssignment = queueAssignmentGeneration
      let materialized = await waitForQueueMaterialization(
        player,
        assignedQueue: assignedQueue,
        queueAssignment: queueAssignment,
        generation: generation,
        expectedID: expectedID,
        expectedTitle: expectedItemTitle
      )
      guard materialized else { throw PlaybackQueueError.startItemNotMaterialized }
      queueIsValidated = true
      syncPlaybackPlan(with: player.queue.currentEntry)
      appendPlaybackPlanTail(on: player, generation: generation)
      logQueue("after plan fallback", player, expectedTitle: expectedItemTitle)
      return player.state.playbackStatus == .playing && player.state.playbackRate > 0
    } catch {
      SoundtrackDebugLog.notice("container plan fallback play threw \(Self.describe(error))")
      return false
    }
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
    let generation = playGeneration
    let queueAssignment = queueAssignmentGeneration
    Task { @MainActor [weak self] in
      guard let self else { return }
      guard self.isCurrent(generation), self.isCurrentQueue(
        ApplicationMusicPlayer.shared,
        assignment: queueAssignment
      ) else { return }
      do {
        try await Self.playShared()
        guard self.isCurrent(generation), self.isCurrentQueue(
          ApplicationMusicPlayer.shared,
          assignment: queueAssignment
        ) else { return }
        SoundtrackDebugLog.notice(
          "musickit resume ok status=\(String(describing: ApplicationMusicPlayer.shared.state.playbackStatus)) time=\(ApplicationMusicPlayer.shared.playbackTime)"
        )
      } catch {
        guard self.isCurrent(generation) else { return }
        SoundtrackDebugLog.error("RESUME FAILED \(Self.describe(error))")
        self.didFailLastPlay = true
      }
      self.onPlayerStateChange?()
    }
  }

  public func skipToNext() {
    Task { @MainActor [weak self] in
      guard let self else { return }
      let generation = self.playGeneration
      let player = ApplicationMusicPlayer.shared
      let queueAssignment = self.queueAssignmentGeneration
      self.logQueue("before skip next", player, expectedTitle: nil)
      var moved = false
      if self.hasMaterializedNext(on: player, assignment: queueAssignment) {
        let before = Self.entryToken(player.queue.currentEntry)
        do {
          guard self.isCurrent(generation), self.isCurrentQueue(player, assignment: queueAssignment) else {
            return
          }
          try await Self.skipToNextShared()
          guard self.isCurrent(generation), self.isCurrentQueue(player, assignment: queueAssignment) else {
            return
          }
          moved = await self.waitForEntryChange(
            on: player,
            from: before,
            expectedID: nil,
            expectedTitle: nil,
            generation: generation,
            assignedQueue: self.activeQueue,
            queueAssignment: queueAssignment
          )
        } catch {
          SoundtrackDebugLog.notice("musickit skip next failed \(Self.describe(error))")
        }
      }
      if !moved {
        moved = await self.advanceUsingPlaybackPlan(
          on: player,
          generation: generation
        )
      }
      guard self.isCurrent(generation) else { return }
      self.syncPlaybackPlan(with: player.queue.currentEntry)
      self.logQueue("after skip next", player, expectedTitle: nil)
      self.onPlayerStateChange?()
    }
  }

  public func skipToPrevious() {
    Task { @MainActor [weak self] in
      guard let self else { return }
      let generation = self.playGeneration
      let queueAssignment = self.queueAssignmentGeneration
      self.logQueue("before skip previous", ApplicationMusicPlayer.shared, expectedTitle: nil)
      do {
        guard self.isCurrent(generation), self.isCurrentQueue(
          ApplicationMusicPlayer.shared,
          assignment: queueAssignment
        ) else { return }
        try await Self.skipToPreviousShared()
        guard self.isCurrent(generation) else { return }
        self.logQueue("after skip previous", ApplicationMusicPlayer.shared, expectedTitle: nil)
      } catch {
        SoundtrackDebugLog.notice("musickit skip previous failed \(Self.describe(error))")
      }
      guard self.isCurrent(generation) else { return }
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
    let queueIsActive = activeQueue == nil || player.queue === activeQueue
    let currentEntry = queueIsActive ? player.queue.currentEntry : nil
    let entries = queueIsActive ? Array(player.queue.entries) : []
    if queueIsActive, queueIsValidated {
      syncPlaybackPlan(with: currentEntry)
    }
    let title =
      currentEntry?.title
      ?? playbackPlan?.current?.title
      ?? info?[MPMediaItemPropertyTitle] as? String
    let artist =
      currentEntry?.subtitle
      ?? (info?[MPMediaItemPropertyArtist] as? String)
    var index: Int?
    if let current = currentEntry {
      index = entries.firstIndex { $0.id == current.id }
    }
    let queueHasNext = index.map { $0 + 1 < entries.count } ?? (entries.count > 1)
    return SoundtrackPlaybackProgress(
      elapsed: max(0, elapsed),
      duration: max(0, duration),
      trackTitle: title,
      trackArtist: artist,
      trackArtworkURL: Self.artworkURL(of: currentEntry),
      canSkipPrevious: true,
      canSkipNext: playbackPlan?.canSkipNext(materializedNext: queueHasNext)
        ?? queueHasNext
    )
  }

  public var isActuallyPlaying: Bool {
    ApplicationMusicPlayer.shared.state.playbackStatus == .playing
      && ApplicationMusicPlayer.shared.state.playbackRate > 0
  }

  private func isCurrent(_ generation: Int) -> Bool {
    MusicKitPlaybackValidation.generationMatches(
      expected: generation,
      current: playGeneration
    ) && !Task.isCancelled
  }

  /// Queue objects are reference types, so the assignment counter closes the
  /// gap between two awaits even if a future MusicKit implementation returns a
  /// fresh queue wrapper for the same underlying player queue.
  private func isCurrentQueue(
    _ player: ApplicationMusicPlayer,
    assignment: Int
  ) -> Bool {
    guard MusicKitPlaybackValidation.queueAssignmentMatches(
      expected: assignment,
      current: queueAssignmentGeneration
    ), let activeQueue else {
      return false
    }
    return player.queue === activeQueue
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
  ) async throws -> ApplicationMusicPlayer.Queue {
    switch soundtrack.kind {
    case .song:
      let song = try await loadSong(id: soundtrack.id)
      guard isCurrent(generation) else { throw CancellationError() }
      loadedDuration = song.duration ?? 0
      loadedSong = song
      SoundtrackDebugLog.notice(
        "musickit loaded song id=\(song.id.rawValue) title=\(song.title) playParams=\(song.playParameters != nil)"
      )
      let queue = ApplicationMusicPlayer.Queue(for: [song])
      assign(queue, to: player)
      return queue
    case .album:
      let album = try await loadAlbum(id: soundtrack.id)
      guard isCurrent(generation) else { throw CancellationError() }
      loadedDuration = 0
      SoundtrackDebugLog.notice(
        "musickit loaded album id=\(album.id.rawValue) title=\(album.title) playParams=\(album.playParameters != nil) start=\(soundtrack.startSongID ?? "nil")"
      )
      let queue = try await queue(
        for: album,
        startingAt: soundtrack.startSongID,
        startTitle: soundtrack.startSongTitle,
        generation: generation
      )
      assign(queue, to: player)
      return queue
    case .playlist:
      let playlist = try await loadPlaylist(id: soundtrack.id)
      guard isCurrent(generation) else { throw CancellationError() }
      SoundtrackDebugLog.notice(
        "musickit loaded playlist id=\(playlist.id.rawValue) title=\(playlist.name) kind=\(String(describing: playlist.kind)) playParams=\(playlist.playParameters != nil) start=\(soundtrack.startSongID ?? "nil") startTitle=\(soundtrack.startSongTitle ?? "nil")"
      )
      let queue = try await queue(
        for: playlist,
        startingAt: soundtrack.startSongID,
        startTitle: soundtrack.startSongTitle,
        generation: generation
      )
      assign(queue, to: player)
      return queue
    case .station:
      let station = try await loadStation(id: soundtrack.id)
      guard isCurrent(generation) else { throw CancellationError() }
      loadedDuration = station.duration ?? 0
      SoundtrackDebugLog.notice(
        "musickit loaded station id=\(station.id.rawValue) name=\(station.name) live=\(station.isLive) playParams=\(station.playParameters != nil)"
      )
      let queue = ApplicationMusicPlayer.Queue(for: [station])
      assign(queue, to: player)
      return queue
    }
  }

  @discardableResult
  private func assign(
    _ queue: ApplicationMusicPlayer.Queue,
    to player: ApplicationMusicPlayer
  ) -> Int {
    queueAssignmentGeneration &+= 1
    player.queue = queue
    activeQueue = queue
    queueIsValidated = false
    return queueAssignmentGeneration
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
    let queueAssignment = queueAssignmentGeneration
    if let start = upNextIDs.firstIndex(of: song.id.rawValue) {
      let rest = Array(upNextIDs[(start + 1)...].prefix(24))
      guard !rest.isEmpty else { return }
      Task {
        await self.appendLoading(
          rest,
          on: player,
          generation: generation,
          queueAssignment: queueAssignment
        )
      }
    } else {
      Task {
        await self.appendAlbumTail(
          after: song,
          on: player,
          generation: generation,
          queueAssignment: queueAssignment
        )
      }
    }
  }

  private func appendLoading(
    _ ids: [String],
    on player: ApplicationMusicPlayer,
    generation: Int,
    queueAssignment: Int
  ) async {
    var batch: [Song] = []
    for id in ids {
      guard isCurrent(generation), isCurrentQueue(player, assignment: queueAssignment) else { return }
      guard let next = try? await loadSong(id: id) else { continue }
      guard isCurrent(generation), isCurrentQueue(player, assignment: queueAssignment) else { return }
      guard next.playParameters != nil else { continue }
      batch.append(next)
      guard batch.count == 4 else { continue }
      await append(
        batch,
        on: player,
        generation: generation,
        queueAssignment: queueAssignment
      )
      batch = []
    }
    guard !batch.isEmpty else { return }
    await append(
      batch,
      on: player,
      generation: generation,
      queueAssignment: queueAssignment
    )
  }

  private func appendAlbumTail(
    after song: Song,
    on player: ApplicationMusicPlayer,
    generation: Int,
    queueAssignment: Int
  ) async {
    do {
      guard let album = try await song.with([.albums]).albums?.first else { return }
      guard isCurrent(generation), isCurrentQueue(player, assignment: queueAssignment) else {
        return
      }
      let songs = Self.songs(from: try await album.with([.tracks]).tracks)
      guard isCurrent(generation), isCurrentQueue(player, assignment: queueAssignment) else {
        return
      }
      guard let index = songs.firstIndex(where: { $0.id.rawValue == song.id.rawValue }) else {
        return
      }
      let tail = Array(songs.dropFirst(index + 1).prefix(24))
      guard !tail.isEmpty else { return }
      SoundtrackDebugLog.notice("song album tail album=\(album.title) tracks=\(tail.count)")
      await append(
        tail,
        on: player,
        generation: generation,
        queueAssignment: queueAssignment
      )
    } catch {
      SoundtrackDebugLog.notice("song album tail failed \(Self.describe(error))")
    }
  }

  private func append(
    _ songs: [Song],
    on player: ApplicationMusicPlayer,
    generation: Int,
    queueAssignment: Int
  ) async {
    guard isCurrent(generation), isCurrentQueue(player, assignment: queueAssignment) else {
      return
    }
    do {
      try await Self.insertShared(songs)
      guard isCurrent(generation), isCurrentQueue(player, assignment: queueAssignment) else {
        return
      }
      SoundtrackDebugLog.notice(
        "queue extended by=\(songs.count) entries=\(player.queue.entries.count)"
      )
      onPlayerStateChange?()
    } catch {
      SoundtrackDebugLog.notice("queue extend failed \(Self.describe(error))")
    }
  }

  private func queue(
    for album: Album,
    startingAt startID: String?,
    startTitle: String?,
    generation: Int
  ) async throws -> ApplicationMusicPlayer.Queue {
    let detailed = try await album.with([.tracks])
    guard isCurrent(generation) else { throw CancellationError() }
    let tracks = Array(detailed.tracks ?? [])
    let playable = tracks.compactMap(Self.playableSong(from:))
    let items = playable.map {
      MusicKitPlaybackPlan.Item(id: $0.id.rawValue, title: $0.title)
    }
    guard !items.isEmpty else {
      playbackPlan = nil
      SoundtrackDebugLog.notice(
        "album has no playable tracks id=\(album.id.rawValue) tracks=\(tracks.count)"
      )
      return ApplicationMusicPlayer.Queue(for: [album])
    }
    let plan = MusicKitPlaybackPlan(
      items: items,
      startID: startID,
      startTitle: startTitle
    )
    playbackPlan = plan
    let startTrack = playable[plan.currentIndex]
    loadedDuration = startTrack.duration ?? 0
    SoundtrackDebugLog.notice(
      "album queue tracks=\(tracks.count) playable=\(playable.count) startIndex=\(plan.currentIndex) start=\(startTrack.title) id=\(startTrack.id.rawValue)"
    )
    return ApplicationMusicPlayer.Queue(album: detailed, startingAt: .song(startTrack))
  }

  private func queue(
    for playlist: Playlist,
    startingAt startID: String?,
    startTitle: String?,
    generation: Int
  ) async throws -> ApplicationMusicPlayer.Queue {
    let detailed = try await playlist.with([.entries, .tracks])
    guard isCurrent(generation) else { throw CancellationError() }
    let entries = Array(detailed.entries ?? [])
    let tracks = Array(detailed.tracks ?? [])
    let songs = tracks.compactMap(Self.playableSong(from:))
    SoundtrackDebugLog.notice(
      "playlist entries=\(entries.count) tracks=\(tracks.count) playableTracks=\(songs.count) startID=\(startID ?? "nil") startTitle=\(startTitle ?? "nil")"
    )
    for (index, entry) in entries.prefix(5).enumerated() {
      SoundtrackDebugLog.notice(
        "playlist entry[\(index)] id=\(entry.id.rawValue) title=\(entry.title) item=\(Self.describeEntryItem(entry)) playParams=\(entry.playParameters != nil)"
      )
    }
    let playableEntries = entries.filter(Self.isPlayableEntry(_:))
    if let start = Self.matchingEntry(
      playableEntries,
      startID: startID,
      startTitle: startTitle
    ) {
      let planItems = Self.playbackPlanItems(entries: playableEntries, songs: songs)
      let startIndex = playableEntries.firstIndex(where: { $0.id == start.id }) ?? 0
      playbackPlan = MusicKitPlaybackPlan(
        items: planItems,
        startID: planItems.indices.contains(startIndex) ? planItems[startIndex].id : nil,
        startTitle: start.title
      )
      loadedDuration = start.duration ?? 0
      SoundtrackDebugLog.notice(
        "playlist queued via entries start=\(start.title) entry=\(start.id.rawValue) item=\(Self.describeEntryItem(start))"
      )
      return ApplicationMusicPlayer.Queue(playlist: detailed, startingAt: start)
    }
    if !songs.isEmpty {
      playbackPlan = MusicKitPlaybackPlan(
        items: songs.map {
          MusicKitPlaybackPlan.Item(id: $0.id.rawValue, title: $0.title)
        },
        startID: startID,
        startTitle: startTitle
      )
    } else {
      playbackPlan = nil
    }
    SoundtrackDebugLog.notice(
      "playlist falling back to container queue id=\(playlist.id.rawValue) entries=\(entries.count)"
    )
    return ApplicationMusicPlayer.Queue(for: [playlist])
  }

  private func loadPlaybackPlan(
    for soundtrack: RoomSoundtrack,
    generation: Int
  ) async {
    do {
      switch soundtrack.kind {
      case .album:
        let album = try await loadAlbum(id: soundtrack.id)
        let detailed = try await album.with([.tracks])
        let songs = Array(detailed.tracks ?? []).compactMap(Self.playableSong(from:))
        guard isCurrent(generation), !songs.isEmpty else { return }
        playbackPlan = MusicKitPlaybackPlan(
          items: songs.map {
            MusicKitPlaybackPlan.Item(id: $0.id.rawValue, title: $0.title)
          },
          startID: soundtrack.startSongID,
          startTitle: soundtrack.startSongTitle
        )
      case .playlist:
        let playlist = try await loadPlaylist(id: soundtrack.id)
        let detailed = try await playlist.with([.entries, .tracks])
        let entries = Array(detailed.entries ?? []).filter(Self.isPlayableEntry(_:))
        let tracks = Array(detailed.tracks ?? []).compactMap(Self.playableSong(from:))
        guard isCurrent(generation) else { return }
        if let start = Self.matchingEntry(
          entries,
          startID: soundtrack.startSongID,
          startTitle: soundtrack.startSongTitle
        ) {
          let items = Self.playbackPlanItems(entries: entries, songs: tracks)
          let startIndex = entries.firstIndex(where: { $0.id == start.id }) ?? 0
          playbackPlan = MusicKitPlaybackPlan(
            items: items,
            startID: items.indices.contains(startIndex) ? items[startIndex].id : nil,
            startTitle: start.title
          )
        } else if !tracks.isEmpty {
          playbackPlan = MusicKitPlaybackPlan(
            items: tracks.map {
              MusicKitPlaybackPlan.Item(id: $0.id.rawValue, title: $0.title)
            },
            startID: soundtrack.startSongID,
            startTitle: soundtrack.startSongTitle
          )
        }
      default:
        break
      }
    } catch {
      SoundtrackDebugLog.notice(
        "container plan load failed kind=\(soundtrack.kind.rawValue) \(Self.describe(error))"
      )
    }
  }

  /// Replaces a failed container with its selected song only long enough to
  /// start playback. The ordered plan is retained and its tail is inserted in
  /// batches after the player has started.
  private func enqueuePlanStart(
    _ soundtrack: RoomSoundtrack,
    on player: ApplicationMusicPlayer,
    generation: Int
  ) async -> Bool {
    guard var plan = playbackPlan, let planned = plan.current else { return false }
    var candidates = [planned.id]
    if let startID = soundtrack.startSongID, !candidates.contains(startID) {
      candidates.append(startID)
    }
    var song: Song?
    for id in candidates {
      guard isCurrent(generation) else { return false }
      do {
        let loaded = try await loadSong(id: id)
        guard isCurrent(generation) else { return false }
        if loaded.playParameters != nil {
          song = loaded
          break
        }
      } catch {
        guard isCurrent(generation) else { return false }
      }
    }
    guard let song, isCurrent(generation) else { return false }
    loadedSong = song
    loadedDuration = song.duration ?? 0
    // The resolved song may carry the catalog ID while the plan came from a
    // library entry. Aligning by exact title keeps the logical cursor stable.
    plan.align(id: song.id.rawValue, title: song.title)
    playbackPlan = plan
    queueIsValidated = false
    player.stop()
    await waitForIdleQueue(player, generation: generation)
    guard isCurrent(generation) else { return false }
    let queue = ApplicationMusicPlayer.Queue(for: [song], startingAt: song)
    assign(queue, to: player)
    SoundtrackDebugLog.notice(
      "container queued selected song fallback title=\(song.title) id=\(song.id.rawValue) planCount=\(plan.items.count)"
    )
    return true
  }
  private func appendPlaybackPlanTail(
    on player: ApplicationMusicPlayer,
    generation: Int
  ) {
    guard playbackPlan?.hasNext == true else { return }
    let queueAssignment = queueAssignmentGeneration
    Task { @MainActor [weak self] in
      await self?.loadAndAppendPlaybackPlanTail(
        on: player,
        generation: generation,
        queueAssignment: queueAssignment
      )
    }
  }

  private func loadAndAppendPlaybackPlanTail(
    on player: ApplicationMusicPlayer,
    generation: Int,
    queueAssignment: Int
  ) async {
    guard isCurrent(generation), isCurrentQueue(player, assignment: queueAssignment) else { return }
    guard let plan = playbackPlan else { return }
    let start = plan.currentIndex + 1
    guard plan.items.indices.contains(start) else { return }
    var batch: [Song] = []
    for item in plan.items.dropFirst(start).prefix(24) {
      guard isCurrent(generation), isCurrentQueue(player, assignment: queueAssignment) else {
        return
      }
      if Self.queueContains(item, queue: player.queue) { continue }
      guard let song = try? await loadSong(id: item.id) else { continue }
      guard isCurrent(generation), isCurrentQueue(player, assignment: queueAssignment) else {
        return
      }
      guard song.playParameters != nil else { continue }
      batch.append(song)
      if batch.count == 4 {
        await append(
          batch,
          on: player,
          generation: generation,
          queueAssignment: queueAssignment
        )
        batch.removeAll(keepingCapacity: true)
      }
    }
    if !batch.isEmpty {
      await append(
        batch,
        on: player,
        generation: generation,
        queueAssignment: queueAssignment
      )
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

  // Wait for MusicKit to materialize the queue after playback begins. An
  // empty queue before play is expected for container queues; only this
  // post-play check can decide whether the assigned queue actually loaded.
  private func waitForQueueMaterialization(
    _ player: ApplicationMusicPlayer,
    assignedQueue: ApplicationMusicPlayer.Queue?,
    queueAssignment: Int,
    generation: Int,
    expectedID: String?,
    expectedTitle: String?
  ) async -> Bool {
    for step in 0..<40 {
      guard isCurrent(generation) else { return false }
      guard isCurrentQueue(player, assignment: queueAssignment) else {
        SoundtrackDebugLog.notice("queue materialization replaced assigned queue")
        return false
      }
      if let assignedQueue, player.queue !== assignedQueue {
        SoundtrackDebugLog.notice("queue materialization replaced assigned queue object")
        return false
      }
      if Self.currentEntryMatchesExpected(
        player.queue,
        expectedID: expectedID,
        expectedTitle: expectedTitle
      ) {
        return true
      }
      if step == 10 || step == 25 {
        logQueue("waiting materialization step=\(step)", player, expectedTitle: expectedTitle)
      }
      try? await Task.sleep(for: .milliseconds(50))
    }
    return false
  }

  private func waitForEntryChange(
    on player: ApplicationMusicPlayer,
    from token: String?,
    expectedID: String?,
    expectedTitle: String?,
    generation: Int,
    assignedQueue: ApplicationMusicPlayer.Queue?,
    queueAssignment: Int
  ) async -> Bool {
    for _ in 0..<40 {
      guard isCurrent(generation) else { return false }
      guard isCurrentQueue(player, assignment: queueAssignment) else { return false }
      if let assignedQueue, player.queue !== assignedQueue { return false }
      if let current = player.queue.currentEntry {
        if Self.entryMatches(
          current,
          expectedID: expectedID,
          expectedTitle: expectedTitle
        ) {
          return true
        }
        // A native skip has no expected item, so any changed current entry is
        // enough there. Logical Next has a concrete target; a different entry
        // must not advance the plan or hide a failed skip.
        if expectedID == nil,
          (expectedTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true),
          Self.entryToken(current) != token
        {
          return true
        }
      }
      try? await Task.sleep(for: .milliseconds(50))
    }
    return false
  }

  private func hasMaterializedNext(
    on player: ApplicationMusicPlayer,
    assignment: Int
  ) -> Bool {
    guard isCurrentQueue(player, assignment: assignment) else { return false }
    let entries = Array(player.queue.entries)
    guard !entries.isEmpty else { return false }
    guard let current = player.queue.currentEntry else {
      return entries.count > 1
    }
    guard let index = entries.firstIndex(where: { $0.id == current.id }) else {
      return entries.count > 1
    }
    return index + 1 < entries.count
  }

  private func advanceUsingPlaybackPlan(
    on player: ApplicationMusicPlayer,
    generation: Int
  ) async -> Bool {
    guard isCurrent(generation), var plan = playbackPlan else { return false }
    var queueAssignment = queueAssignmentGeneration
    guard isCurrentQueue(player, assignment: queueAssignment) else { return false }
    syncPlaybackPlan(with: player.queue.currentEntry)
    guard let refreshed = playbackPlan else { return false }
    plan = refreshed
    while let next = plan.next {
      let nextIndex = plan.currentIndex + 1
      guard isCurrent(generation), isCurrentQueue(player, assignment: queueAssignment) else {
        return false
      }
      let song: Song
      do {
        song = try await loadSong(id: next.id)
      } catch {
        guard isCurrent(generation), isCurrentQueue(player, assignment: queueAssignment) else {
          return false
        }
        guard MusicKitPlaybackValidation.isConfirmedUnavailable(error) else {
          SoundtrackDebugLog.notice(
            "logical next resolution deferred title=\(next.title) \(Self.describe(error))"
          )
          return false
        }
        SoundtrackDebugLog.notice("logical next unavailable title=\(next.title) id=\(next.id)")
        plan.remove(at: nextIndex)
        playbackPlan = plan
        continue
      }
      guard isCurrent(generation), isCurrentQueue(player, assignment: queueAssignment) else {
        return false
      }
      guard song.playParameters != nil else {
        SoundtrackDebugLog.notice("logical next has no play parameters title=\(next.title) id=\(next.id)")
        plan.remove(at: nextIndex)
        playbackPlan = plan
        continue
      }
      let before = Self.entryToken(player.queue.currentEntry)
      do {
        if player.queue.currentEntry != nil {
          try await Self.insertAfterCurrentShared(song)
          guard isCurrent(generation), isCurrentQueue(player, assignment: queueAssignment) else {
            return false
          }
          try await Self.skipToNextShared()
          guard isCurrent(generation), isCurrentQueue(player, assignment: queueAssignment) else {
            return false
          }
        } else {
          guard isCurrent(generation), isCurrentQueue(player, assignment: queueAssignment) else {
            return false
          }
          let queue = ApplicationMusicPlayer.Queue(for: [song], startingAt: song)
          queueAssignment = assign(queue, to: player)
          try await startPlayer(player, generation: generation, expectedTitle: song.title)
          guard isCurrent(generation), isCurrentQueue(player, assignment: queueAssignment) else {
            return false
          }
        }
        let assignedQueue = activeQueue
        let moved = await waitForEntryChange(
          on: player,
          from: before,
          expectedID: song.id.rawValue,
          expectedTitle: song.title,
          generation: generation,
          assignedQueue: assignedQueue,
          queueAssignment: queueAssignment
        )
        guard isCurrent(generation), isCurrentQueue(player, assignment: queueAssignment) else {
          return false
        }
        guard moved else {
          return await recoverLogicalNext(
            song,
            plan: plan,
            on: player,
            generation: generation,
            queueAssignment: queueAssignment
          )
        }
        queueIsValidated = true
        plan.align(id: song.id.rawValue, title: song.title)
        playbackPlan = plan
        loadedSong = song
        loadedDuration = song.duration ?? 0
        SoundtrackDebugLog.notice(
          "logical next advanced title=\(song.title) id=\(song.id.rawValue)"
        )
        return true
      } catch {
        SoundtrackDebugLog.notice(
          "logical next failed title=\(next.title) \(Self.describe(error))"
        )
        return await recoverLogicalNext(
          song,
          plan: plan,
          on: player,
          generation: generation,
          queueAssignment: queueAssignment
        )
      }
    }
    return false
  }

  /// An insertion or native skip failure is not proof that the logical item
  /// is unavailable. Retry the same item through a one-song queue, retaining
  /// the plan until that item is observed as current.
  private func recoverLogicalNext(
    _ song: Song,
    plan: MusicKitPlaybackPlan,
    on player: ApplicationMusicPlayer,
    generation: Int,
    queueAssignment: Int
  ) async -> Bool {
    guard isCurrent(generation), isCurrentQueue(player, assignment: queueAssignment) else {
      return false
    }
    queueIsValidated = false
    player.stop()
    await waitForIdleQueue(player, generation: generation)
    guard isCurrent(generation), isCurrentQueue(player, assignment: queueAssignment) else {
      return false
    }
    let queue = ApplicationMusicPlayer.Queue(for: [song], startingAt: song)
    let fallbackAssignment = assign(queue, to: player)
    do {
      try await startPlayer(player, generation: generation, expectedTitle: song.title)
      guard isCurrent(generation), isCurrentQueue(player, assignment: fallbackAssignment) else {
        return false
      }
      let materialized = await waitForQueueMaterialization(
        player,
        assignedQueue: queue,
        queueAssignment: fallbackAssignment,
        generation: generation,
        expectedID: song.id.rawValue,
        expectedTitle: song.title
      )
      guard materialized,
        isCurrent(generation),
        isCurrentQueue(player, assignment: fallbackAssignment)
      else {
        return false
      }
      queueIsValidated = true
      var advancedPlan = plan
      advancedPlan.align(id: song.id.rawValue, title: song.title)
      playbackPlan = advancedPlan
      loadedSong = song
      loadedDuration = song.duration ?? 0
      appendPlaybackPlanTail(on: player, generation: generation)
      SoundtrackDebugLog.notice(
        "logical next recovered via song queue title=\(song.title) id=\(song.id.rawValue)"
      )
      return true
    } catch {
      SoundtrackDebugLog.notice(
        "logical next song queue recovery failed title=\(song.title) \(Self.describe(error))"
      )
      return false
    }
  }

  private static func currentEntryMatchesExpected(
    _ queue: ApplicationMusicPlayer.Queue,
    expectedID: String?,
    expectedTitle: String?
  ) -> Bool {
    guard let current = queue.currentEntry else { return false }
    return Self.entryMatches(current, expectedID: expectedID, expectedTitle: expectedTitle)
  }

  private static func entryMatches(
    _ entry: ApplicationMusicPlayer.Queue.Entry,
    expectedID: String?,
    expectedTitle: String?
  ) -> Bool {
    MusicKitPlaybackValidation.currentEntryMatchesExpected(
      currentID: entryItemID(entry) ?? entry.id,
      currentTitle: entry.title,
      expectedID: expectedID,
      expectedTitle: expectedTitle
    )
  }

  private static func entryToken(
    _ entry: ApplicationMusicPlayer.Queue.Entry?
  ) -> String? {
    guard let entry else { return nil }
    let id = entryItemID(entry) ?? entry.id
    return "\(id)|\(entry.title)"
  }

  private func syncPlaybackPlan(
    with entry: ApplicationMusicPlayer.Queue.Entry?
  ) {
    guard queueIsValidated, var plan = playbackPlan, let entry else { return }
    plan.align(id: Self.entryItemID(entry), title: entry.title)
    playbackPlan = plan
  }

  private static func queueContains(
    _ item: MusicKitPlaybackPlan.Item,
    queue: ApplicationMusicPlayer.Queue
  ) -> Bool {
    queue.entries.contains {
      Self.entryMatches($0, expectedID: item.id, expectedTitle: item.title)
    }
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

  private static func playbackPlanItems(
    entries: [Playlist.Entry],
    songs: [Song]
  ) -> [MusicKitPlaybackPlan.Item] {
    var unusedSongIndexes = Set(songs.indices)
    return entries.enumerated().map { index, entry in
      let id: String
      if let itemID = Self.entryItemID(entry) {
        id = itemID
        if let songIndex = songs.firstIndex(where: { $0.id.rawValue == itemID }) {
          unusedSongIndexes.remove(songIndex)
        }
      } else if let songIndex = unusedSongIndexes.first(where: {
        songs[$0].title == entry.title
      }) {
        id = songs[songIndex].id.rawValue
        unusedSongIndexes.remove(songIndex)
      } else if songs.indices.contains(index) {
        id = songs[index].id.rawValue
      } else {
        id = entry.id.rawValue
      }
      return MusicKitPlaybackPlan.Item(id: id, title: entry.title)
    }
  }

  private static func entryItemID(_ entry: ApplicationMusicPlayer.Queue.Entry) -> String? {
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
    if didFailLastPlay {
      throw PlaybackQueueError.notPlaying
    }
    onPlayerStateChange?()
  }

  private static func songs(from tracks: MusicItemCollection<Track>?) -> [Song] {
    guard let tracks else { return [] }
    return tracks.compactMap(Self.playableSong(from:))
  }

  private static func playableSong(from track: Track) -> Song? {
    guard case .song(let song) = track, song.playParameters != nil else { return nil }
    return song
  }

  private static func isPlayableEntry(_ entry: Playlist.Entry) -> Bool {
    switch entry.item {
    case .song(let song):
      return song.playParameters != nil || entry.playParameters != nil
    case .musicVideo:
      return false
    case .none:
      return entry.playParameters != nil
    @unknown default:
      return false
    }
  }

  private func loadSong(id: String) async throws -> Song {
    var failures: [String] = []
    var requestError: Error?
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

  private func loadStation(id: String) async throws -> Station {
    var request = MusicCatalogResourceRequest<Station>(matching: \.id, equalTo: MusicItemID(id))
    request.limit = 1
    if let station = try await request.response().items.first {
      SoundtrackDebugLog.notice("LOAD catalog station ok id=\(id)")
      return station
    }
    SoundtrackDebugLog.error("LOAD FAILED station id=\(id)")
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

  nonisolated private static func insertAfterCurrentShared(_ song: Song) async throws {
    try await ApplicationMusicPlayer.shared.queue.insert(song, position: .afterCurrentEntry)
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
