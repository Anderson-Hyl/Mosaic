import Foundation
import MosaicCore
import Testing

@testable import MosaicFeatures

struct MusicAppPlaybackTests {
  @Test
  func albumsWaitLongerThanSongsBeforeSpace() {
    let coldSong = MusicAppPlayTiming.plan(kind: .song, musicAlreadyRunning: false)
    let coldAlbum = MusicAppPlayTiming.plan(kind: .album, musicAlreadyRunning: false)
    #expect(coldAlbum.waitBeforeSpace > coldSong.waitBeforeSpace)
    #expect(coldAlbum.waitAfterSpace > coldSong.waitAfterSpace)
    #expect(
      MusicAppPlayTiming.plan(kind: .playlist, musicAlreadyRunning: false)
        == coldAlbum
    )
  }

  @Test
  func aWarmMusicAppWaitsLessThanAColdLaunch() {
    let cold = MusicAppPlayTiming.plan(kind: .album, musicAlreadyRunning: false)
    let warm = MusicAppPlayTiming.plan(kind: .album, musicAlreadyRunning: true)
    #expect(warm.waitBeforeSpace < cold.waitBeforeSpace)
    #expect(warm.waitAfterSpace == cold.waitAfterSpace)
  }
}
