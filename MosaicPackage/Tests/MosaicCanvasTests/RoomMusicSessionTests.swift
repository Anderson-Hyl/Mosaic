import Foundation
import MosaicCore
import Testing

@testable import MosaicCanvas

@Suite(.serialized)
@MainActor
struct RoomMusicSessionTests {
  @Test
  func replayRestartsTheSameBinding() async {
    let player = RecordingRoomMusicPlayer()
    let session = RoomMusicSession(player: player)
    let song = RoomSoundtrack.fixture()

    session.observe(song)
    await Task.yield()
    session.replay()
    await Task.yield()
    #expect(player.played == [song, song])
    #expect(session.wantsPlayback)
  }

  @Test
  func observePlaysTheOpenRoomAndSkipsRepeats() async {
    let player = RecordingRoomMusicPlayer()
    let session = RoomMusicSession(player: player)
    let song = RoomSoundtrack.fixture()

    session.observe(song)
    await Task.yield()
    #expect(player.played == [song])
    #expect(session.wantsPlayback)

    session.observe(song)
    await Task.yield()
    #expect(player.played == [song])
  }

  @Test
  func switchingToNoSongPauses() async {
    let player = RecordingRoomMusicPlayer()
    let session = RoomMusicSession(player: player)
    session.observe(RoomSoundtrack.fixture())
    await Task.yield()

    session.observe(nil)
    #expect(player.pauseCount == 1)
    #expect(session.wantsPlayback == false)
  }

  @Test
  func lockPausesAndUnlockResumes() async {
    let player = RecordingRoomMusicPlayer()
    let session = RoomMusicSession(player: player)
    let song = RoomSoundtrack.fixture()
    session.observe(song)
    await Task.yield()

    session.setLocked(true)
    #expect(player.pauseCount == 1)
    #expect(session.wantsPlayback == false)

    session.setLocked(false)
    await Task.yield()
    #expect(player.played == [song])
    #expect(player.resumeCount == 1)
    #expect(session.wantsPlayback)
  }

  @Test
  func togglePausesAndResumesTheSameSong() async {
    let player = RecordingRoomMusicPlayer()
    let session = RoomMusicSession(player: player)
    let song = RoomSoundtrack.fixture()
    session.observe(song)
    await Task.yield()
    #expect(session.isPlaying)

    session.togglePlayback()
    #expect(player.pauseCount == 1)
    #expect(session.isPlaying == false)
    #expect(session.wantsPlayback == false)

    session.togglePlayback()
    await Task.yield()
    #expect(player.played == [song])
    #expect(player.resumeCount == 1)
    #expect(session.isPlaying)
  }

  @Test
  func unlockDoesNotResumeAfterUserPause() async {
    let player = RecordingRoomMusicPlayer()
    let session = RoomMusicSession(player: player)
    let song = RoomSoundtrack.fixture()
    session.observe(song)
    await Task.yield()

    session.togglePlayback()
    session.setLocked(true)
    session.setLocked(false)
    await Task.yield()
    #expect(player.played == [song])
    #expect(session.isPlaying == false)
  }

  @Test
  func switchingSongsStopsThePreviousPlay() async {
    let player = RecordingRoomMusicPlayer()
    let session = RoomMusicSession(player: player)
    session.observe(RoomSoundtrack.fixture(id: "a", title: "A"))
    await Task.yield()
    session.observe(RoomSoundtrack.fixture(id: "b", title: "B"))
    await Task.yield()
    #expect(player.pauseCount == 1)
    #expect(player.played.map(\.id) == ["a", "b"])
    #expect(session.isPlaying)
  }

  @Test
  func aNewBindingClearsUserPause() async {
    let player = RecordingRoomMusicPlayer()
    let session = RoomMusicSession(player: player)
    let first = RoomSoundtrack.fixture(id: "a", title: "A")
    let second = RoomSoundtrack.fixture(id: "b", title: "B")
    session.observe(first)
    await Task.yield()
    session.togglePlayback()

    session.observe(second)
    await Task.yield()
    #expect(player.played == [first, second])
    #expect(session.isPlaying)
  }

  @Test
  func toggleDoesNothingWhileLockedOrEmpty() async {
    let player = RecordingRoomMusicPlayer()
    let session = RoomMusicSession(player: player)
    session.togglePlayback()
    #expect(player.pauseCount == 0)

    let song = RoomSoundtrack.fixture()
    session.observe(song)
    await Task.yield()
    session.setLocked(true)
    session.togglePlayback()
    #expect(player.played == [song])
    #expect(session.isPlaying == false)
  }

  @Test
  func lockRemembersANewBindingUntilUnlock() async {
    let player = RecordingRoomMusicPlayer()
    let session = RoomMusicSession(player: player)
    let first = RoomSoundtrack.fixture(id: "a", title: "A")
    let second = RoomSoundtrack.fixture(id: "b", title: "B")
    session.observe(first)
    await Task.yield()

    session.setLocked(true)
    session.observe(second)
    #expect(player.played == [first])

    session.setLocked(false)
    await Task.yield()
    #expect(player.played == [first, second])
  }

  @Test
  func toggleWhileLoadingPausesInsteadOfRestarting() async {
    let player = SlowRoomMusicPlayer()
    let session = RoomMusicSession(player: player)
    let song = RoomSoundtrack.fixture()

    session.observe(song)
    for _ in 0..<40 {
      if player.playStarts == 1 { break }
      await Task.yield()
    }
    #expect(session.phase == .loading)
    #expect(session.showsPauseControl)
    #expect(player.playStarts == 1)

    session.togglePlayback()
    #expect(session.phase == .paused)
    #expect(session.showsPauseControl == false)
    #expect(session.isPlaying == false)

    await Task.yield()
    #expect(player.playStarts == 1)
    #expect(session.phase == .paused)
  }

  @Test
  func aStoppedPlayerMarksTheTrackEnded() async {
    let player = RecordingRoomMusicPlayer()
    let session = RoomMusicSession(player: player)
    session.observe(RoomSoundtrack.fixture())
    await Task.yield()
    #expect(session.phase == .playing)

    player.isActuallyPlaying = false
    player.onPlayerStateChange?()
    #expect(session.phase == .ended)
    #expect(session.showsPauseControl == false)

    session.togglePlayback()
    await Task.yield()
    #expect(session.phase == .playing)
  }

  @Test
  func aFailedPlayShowsRetry() async {
    let player = RecordingRoomMusicPlayer()
    player.shouldFail = true
    let session = RoomMusicSession(player: player)
    session.observe(RoomSoundtrack.fixture())
    await Task.yield()
    #expect(session.phase == .failed)
    #expect(session.showsPauseControl == false)

    player.shouldFail = false
    session.togglePlayback()
    await Task.yield()
    #expect(session.phase == .playing)
  }

  @Test
  func aSteadyPlayerTickStillRepaintsTheCard() async {
    let player = RecordingRoomMusicPlayer()
    let session = RoomMusicSession(player: player)
    session.observe(RoomSoundtrack.fixture(kind: .playlist, id: "pl.1", title: "Chill"))
    await Task.yield()
    #expect(session.phase == .playing)

    var repaints = 0
    session.onPlaybackStateChange = { repaints += 1 }
    player.progress = SoundtrackPlaybackProgress(elapsed: 12, duration: 200)
    player.onPlayerStateChange?()
    #expect(session.phase == .playing)
    #expect(repaints == 1)
    #expect(session.progress.elapsed == 12)
  }

  @Test
  func skippingInsideAMixMovesTheCardToTheNextTrack() async {
    let player = RecordingRoomMusicPlayer()
    player.progress = SoundtrackPlaybackProgress(
      elapsed: 30,
      duration: 200,
      trackTitle: "安靜的美好",
      trackArtist: "Lambert",
      canSkipPrevious: true,
      canSkipNext: true
    )
    let session = RoomMusicSession(player: player)
    session.observe(RoomSoundtrack.fixture(kind: .playlist, id: "pl.1", title: "Chill"))
    await Task.yield()
    #expect(session.progress.trackTitle == "安靜的美好")

    var repaints = 0
    session.onPlaybackStateChange = { repaints += 1 }
    session.skipNext()
    player.progress = SoundtrackPlaybackProgress(
      elapsed: 0,
      duration: 180,
      trackTitle: "風的季節",
      trackArtist: "Lambert",
      canSkipPrevious: true,
      canSkipNext: true
    )
    player.onPlayerStateChange?()
    #expect(player.skipNextCount == 1)
    #expect(session.progress.trackTitle == "風的季節")
    #expect(repaints == 2)
  }

  @Test
  func aOneEntryQueueCannotSkipForward() async {
    let player = RecordingRoomMusicPlayer()
    player.progress = SoundtrackPlaybackProgress(
      elapsed: 5,
      duration: 200,
      trackTitle: "安靜的美好",
      trackArtist: "Lambert",
      canSkipPrevious: true,
      canSkipNext: false
    )
    let session = RoomMusicSession(player: player)
    session.observe(RoomSoundtrack.fixture(kind: .playlist, id: "pl.1", title: "Chill"))
    await Task.yield()
    #expect(session.progress.canSkipNext == false)
    #expect(session.progress.canSkipPrevious)
  }

  @Test
  func aFailedFlagDoesNotHideAudioThatIsAlreadyPlaying() async {
    let player = RecordingRoomMusicPlayer()
    player.shouldFailWhilePlaying = true
    let session = RoomMusicSession(player: player)
    session.observe(
      RoomSoundtrack.fixture(
        kind: .station,
        id: "ra.1",
        title: "Apple Music 1"
      )
    )
    await Task.yield()
    #expect(session.phase == .playing)
    #expect(player.isActuallyPlaying)
    #expect(player.didFailLastPlay)
  }

  @Test
  func stationUsesPlayerCapabilitiesAndEndedSessionDisablesThem() async {
    let player = RecordingRoomMusicPlayer()
    player.progress = SoundtrackPlaybackProgress(
      trackTitle: "Apple Music 1",
      trackArtist: "Apple Music",
      canSkipPrevious: true,
      canSkipNext: true
    )
    let session = RoomMusicSession(player: player)
    session.observe(
      RoomSoundtrack.fixture(
        kind: .station,
        id: "ra.1",
        title: "Apple Music 1"
      )
    )
    await Task.yield()
    #expect(session.phase == .playing)
    #expect(session.progress.canSkipNext)
    #expect(session.progress.canSkipPrevious)
    session.skipNext()
    session.skipPrevious()
    #expect(player.skipNextCount == 1)
    #expect(player.skipPreviousCount == 1)

    player.progress = SoundtrackPlaybackProgress(duration: 210, canSkipNext: false)
    #expect(session.progress.duration == 210)
    session.skipNext()
    #expect(player.skipNextCount == 1)

    player.progress.canSkipNext = true
    player.isActuallyPlaying = false
    player.onPlayerStateChange?()
    #expect(session.phase == .ended)
    #expect(session.progress.canSkipNext == false)
  }

  @Test
  func pausedContainerKeepsAValidatedNext() async {
    let player = RecordingRoomMusicPlayer()
    player.progress = SoundtrackPlaybackProgress(
      trackTitle: "First",
      trackArtist: "Artist",
      canSkipNext: true
    )
    let session = RoomMusicSession(player: player)
    session.observe(RoomSoundtrack.fixture(kind: .playlist, id: "pl.1", title: "Mix"))
    await Task.yield()
    #expect(session.phase == .playing)
    #expect(session.progress.canSkipNext)

    session.togglePlayback()
    #expect(session.phase == .paused)
    #expect(session.progress.canSkipNext)
  }

  @Test
  func resumingAPauseKeepsTheLoadedQueue() async {
    let player = RecordingRoomMusicPlayer()
    let session = RoomMusicSession(player: player)
    session.observe(RoomSoundtrack.fixture(kind: .playlist, id: "pl.1", title: "Chill"))
    await Task.yield()
    #expect(session.phase == .playing)
    #expect(player.played.count == 1)

    session.togglePlayback()
    #expect(session.phase == .paused)

    session.togglePlayback()
    #expect(player.resumeCount == 1)
    #expect(player.played.count == 1)
    #expect(session.phase == .playing)
  }

  @Test
  func unlockingResumesInsteadOfReloading() async {
    let player = RecordingRoomMusicPlayer()
    let session = RoomMusicSession(player: player)
    session.observe(RoomSoundtrack.fixture())
    await Task.yield()
    #expect(player.played.count == 1)

    session.setLocked(true)
    #expect(session.phase == .paused)
    session.setLocked(false)
    #expect(player.resumeCount == 1)
    #expect(player.played.count == 1)
  }

  @Test
  func aNewBindingReloadsRatherThanResumes() async {
    let player = RecordingRoomMusicPlayer()
    let session = RoomMusicSession(player: player)
    session.observe(RoomSoundtrack.fixture(id: "song.1"))
    await Task.yield()
    session.togglePlayback()
    #expect(session.phase == .paused)

    session.observe(RoomSoundtrack.fixture(id: "song.2", title: "Blue Ridge"))
    await Task.yield()
    #expect(player.resumeCount == 0)
    #expect(player.played.count == 2)
    #expect(session.phase == .playing)
  }

  @Test
  func aFinishedTrackReloadsRatherThanResumes() async {
    let player = RecordingRoomMusicPlayer()
    let session = RoomMusicSession(player: player)
    session.observe(RoomSoundtrack.fixture())
    await Task.yield()
    player.isActuallyPlaying = false
    player.onPlayerStateChange?()
    #expect(session.phase == .ended)

    session.togglePlayback()
    await Task.yield()
    #expect(player.resumeCount == 0)
    #expect(player.played.count == 2)
  }

  @Test
  func skipAndSeekForwardToThePlayer() async {
    let player = RecordingRoomMusicPlayer()
    player.progress = SoundtrackPlaybackProgress(
      canSkipPrevious: true,
      canSkipNext: true
    )
    let session = RoomMusicSession(player: player)
    session.observe(RoomSoundtrack.fixture(kind: .album))
    await Task.yield()
    session.skipNext()
    session.skipPrevious()
    session.seek(to: 24)
    #expect(player.skipNextCount == 1)
    #expect(player.skipPreviousCount == 1)
    #expect(player.seekTimes == [24])
  }

  @Test
  func aPlayingSongKeepsAValidatedNext() async {
    let player = RecordingRoomMusicPlayer()
    player.progress = SoundtrackPlaybackProgress(
      trackTitle: "First",
      trackArtist: "Artist",
      canSkipPrevious: true,
      canSkipNext: true
    )
    let session = RoomMusicSession(player: player)
    session.observe(RoomSoundtrack.fixture(kind: .song, id: "111", title: "First"))
    await Task.yield()
    #expect(session.phase == .playing)
    #expect(session.progress.canSkipNext)
    #expect(session.progress.canSkipPrevious)
  }

  @Test
  func skipActionsRequireThePlayerCapability() {
    let player = RecordingRoomMusicPlayer()
    let session = RoomMusicSession(player: player)
    session.observe(RoomSoundtrack.fixture(kind: .playlist))

    session.skipNext()
    session.skipPrevious()

    #expect(player.skipNextCount == 0)
    #expect(player.skipPreviousCount == 0)
  }
}

@MainActor
private final class RecordingRoomMusicPlayer: RoomMusicPlaying {
  private(set) var played: [RoomSoundtrack] = []
  private(set) var pauseCount = 0
  private(set) var resumeCount = 0
  private(set) var skipNextCount = 0
  private(set) var skipPreviousCount = 0
  private(set) var seekTimes: [TimeInterval] = []

  var isActuallyPlaying = false
  var didFailLastPlay = false
  var shouldFail = false
  var shouldFailWhilePlaying = false
  var progress = SoundtrackPlaybackProgress.empty
  var onPlayerStateChange: (() -> Void)?

  func play(_ soundtrack: RoomSoundtrack) async {
    played.append(soundtrack)
    if shouldFailWhilePlaying {
      didFailLastPlay = true
      isActuallyPlaying = true
      onPlayerStateChange?()
      return
    }
    if shouldFail {
      didFailLastPlay = true
      isActuallyPlaying = false
      onPlayerStateChange?()
      return
    }
    didFailLastPlay = false
    isActuallyPlaying = true
    onPlayerStateChange?()
  }

  func pause() {
    pauseCount += 1
    isActuallyPlaying = false
  }

  func resume() {
    resumeCount += 1
    isActuallyPlaying = true
    onPlayerStateChange?()
  }

  func skipToNext() {
    skipNextCount += 1
  }

  func skipToPrevious() {
    skipPreviousCount += 1
  }

  func seek(to time: TimeInterval) {
    seekTimes.append(time)
  }
}

@MainActor
private final class SlowRoomMusicPlayer: RoomMusicPlaying {
  private(set) var playStarts = 0

  var isActuallyPlaying = false
  var didFailLastPlay = false
  var onPlayerStateChange: (() -> Void)?

  func play(_ soundtrack: RoomSoundtrack) async {
    playStarts += 1
    try? await Task.sleep(for: .seconds(30))
    guard !Task.isCancelled else { return }
    isActuallyPlaying = true
    onPlayerStateChange?()
  }

  func pause() {
    isActuallyPlaying = false
  }
}

extension RoomSoundtrack {
  fileprivate static func fixture(
    kind: Kind = .song,
    id: String = "song.1",
    title: String = "Helplessness Blues",
    artistName: String = "Fleet Foxes"
  ) -> RoomSoundtrack {
    RoomSoundtrack(
      kind: kind,
      id: id,
      title: title,
      artistName: artistName,
      url: URL(string: "https://music.apple.com/us/song/\(id)")!
    )
  }
}
