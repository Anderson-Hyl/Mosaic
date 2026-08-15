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
    #expect(player.played == [song, song])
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
    #expect(player.played == [song, song])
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
}

@MainActor
private final class RecordingRoomMusicPlayer: RoomMusicPlaying {
  private(set) var played: [RoomSoundtrack] = []
  private(set) var pauseCount = 0

  var isActuallyPlaying = false

  func play(_ soundtrack: RoomSoundtrack) async {
    played.append(soundtrack)
    isActuallyPlaying = true
  }

  func pause() {
    pauseCount += 1
    isActuallyPlaying = false
  }
}

extension RoomSoundtrack {
  fileprivate static func fixture(
    id: String = "song.1",
    title: String = "Helplessness Blues",
    artistName: String = "Fleet Foxes"
  ) -> RoomSoundtrack {
    RoomSoundtrack(
      id: id,
      title: title,
      artistName: artistName,
      url: URL(string: "https://music.apple.com/us/song/\(id)")!
    )
  }
}
