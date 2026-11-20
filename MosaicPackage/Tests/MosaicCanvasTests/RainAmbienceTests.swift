import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicCanvas

@Suite(.serialized)
@MainActor
struct RainAmbienceTests {
  /// The engine has to render for a while: CoreAudio calls the source
  /// node's block on its real-time thread, and a block that inherited main
  /// actor isolation traps there (it crashed the whole canvas test run).
  @Test
  func theEngineRendersOffTheMainActorWithoutTrapping() async throws {
    let player = RainAmbiencePlayer(enabled: true)
    let lease = player.retain()
    #expect(player.isPlaying)
    try await Task.sleep(for: .milliseconds(600))
    #expect(player.isPlaying)
    _ = lease
  }

  @Test
  func aLeaseKeepsThePlayerUntilItDrops() {
    let player = RainAmbiencePlayer(enabled: true)
    #expect(player.leaseCount == 0)
    #expect(player.isPlaying == false)
    var lease: RainAmbienceLease? = player.retain()
    #expect(player.leaseCount == 1)
    #expect(player.isPlaying)
    lease = nil
    #expect(player.leaseCount == 0)
    #expect(player.isPlaying == false)
    _ = lease
  }

  @Test
  func twoLeasesShareOneEngine() {
    let player = RainAmbiencePlayer(enabled: true)
    let first = player.retain()
    let second = player.retain()
    #expect(player.leaseCount == 2)
    #expect(player.isPlaying)
    withExtendedLifetime(first) {}
    withExtendedLifetime(second) {}
  }

}
