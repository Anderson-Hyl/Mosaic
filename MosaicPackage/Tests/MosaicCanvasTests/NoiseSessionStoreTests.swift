import MosaicCore
import Testing

@testable import MosaicCanvas

@Suite(.serialized)
@MainActor
struct NoiseSessionStoreTests {
  @Test
  func leavingTheSnapshotDoesNotStopPlayback() {
    let player = RainAmbiencePlayer(kind: .white, enabled: true)
    let sessions = NoiseSessionStore(player: player)
    let id = CanvasNodeID()
    sessions.observe([
      CanvasNode(
        id: id,
        kind: .noise,
        title: "White Noise",
        frame: CanvasRect(x: 0, y: 0, width: 240, height: 160)
      )
    ])
    #expect(sessions.activeIDs == [id])
    #expect(sessions.isPlaying)
    sessions.observe([])
    #expect(sessions.activeIDs == [id])
    #expect(sessions.isPlaying)
  }

  @Test
  func lockPausesAndUnlockResumes() {
    let player = RainAmbiencePlayer(kind: .white, enabled: true)
    let sessions = NoiseSessionStore(player: player)
    let id = CanvasNodeID()
    sessions.restore([id])
    #expect(sessions.isPlaying)
    sessions.setLocked(true)
    #expect(sessions.isPlaying == false)
    #expect(sessions.activeIDs == [id])
    sessions.setLocked(false)
    #expect(sessions.isPlaying)
  }

  @Test
  func deletingTheTileStopsPlayback() {
    let player = RainAmbiencePlayer(kind: .white, enabled: true)
    let sessions = NoiseSessionStore(player: player)
    let id = CanvasNodeID()
    sessions.restore([id])
    sessions.close(id)
    #expect(sessions.activeIDs.isEmpty)
    #expect(sessions.isPlaying == false)
  }
}
