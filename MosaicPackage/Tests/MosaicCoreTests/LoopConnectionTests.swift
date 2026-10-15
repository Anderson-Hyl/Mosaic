import Foundation
import MosaicCore
import Testing

@MainActor struct LoopConnectionTests {
  @Test func sessionAndTransportAreBothRequiredInEitherOrder() {
    for transportFirst in [true, false] {
      let state = LoopConnectionState(), tile = UUID(), bridge = UUID()
      state.register(tileID: tile)
      if transportFirst { state.bridgeConnected(tileID: tile, bridgeID: bridge, listed: true) }
      else { state.sessionStarted(tileID: tile, sessionID: "first", directory: "/tmp") }
      #expect(!state.isReady(tileID: tile))
      if transportFirst { state.sessionStarted(tileID: tile, sessionID: "first", directory: "/tmp") }
      else { state.bridgeConnected(tileID: tile, bridgeID: bridge, listed: true) }
      #expect(state.isReady(tileID: tile))
    }
  }

  @Test func lateHeartbeatCannotReopenClosedTransportOrEndedSession() {
    let state = LoopConnectionState(), tile = UUID(), bridge = UUID()
    state.register(tileID: tile)
    state.sessionStarted(tileID: tile, sessionID: "first", directory: "/tmp")
    state.bridgeConnected(tileID: tile, bridgeID: bridge, listed: true)
    state.bridgeClosed(tileID: tile, bridgeID: bridge)
    state.bridgeConnected(tileID: tile, bridgeID: bridge, listed: false)
    #expect(!state.isReady(tileID: tile))
    state.sessionEnded(tileID: tile, sessionID: "first")
    state.bridgeConnected(tileID: tile, bridgeID: bridge, listed: true)
    #expect(!state.isReady(tileID: tile))
  }

  @Test func anotherSessionCannotInheritATerminalsReadyBridge() {
    let state = LoopConnectionState(), tile = UUID(), bridge = UUID()
    state.register(tileID: tile)
    state.sessionStarted(tileID: tile, sessionID: "first", directory: "/tmp")
    state.bridgeConnected(tileID: tile, bridgeID: bridge, listed: true)
    #expect(!state.sessionStarted(tileID: tile, sessionID: "second", directory: "/tmp"))
    state.bridgeConnected(tileID: tile, bridgeID: UUID(), listed: true)
    #expect(!state.isReady(tileID: tile))
    state.register(tileID: tile)
    #expect(state.sessionStarted(tileID: tile, sessionID: "second", directory: "/tmp"))
    #expect(!state.isReady(tileID: tile))
  }
}
