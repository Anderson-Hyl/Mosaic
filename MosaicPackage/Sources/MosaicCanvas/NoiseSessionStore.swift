import Foundation
import MosaicCore

@MainActor
public final class NoiseSessionStore {
  private var tileIDs: Set<CanvasNodeID> = []
  private var lease: RainAmbienceLease?
  private let player: RainAmbiencePlayer
  public private(set) var isLocked = false

  public var isPlaying: Bool { lease != nil && player.isPlaying }
  public var activeIDs: Set<CanvasNodeID> { tileIDs }

  public init(player: RainAmbiencePlayer = .whiteNoise) {
    self.player = player
  }

  public func observe(_ nodes: [CanvasNode]) {
    for node in nodes where node.kind == .noise {
      tileIDs.insert(node.id)
    }
    sync()
  }

  public func restore(_ ids: [CanvasNodeID]) {
    tileIDs.formUnion(ids)
    sync()
  }

  public func close(_ id: CanvasNodeID) {
    tileIDs.remove(id)
    sync()
  }

  public func closeSessions(for ids: some Collection<CanvasNodeID>) {
    for id in ids { tileIDs.remove(id) }
    sync()
  }

  public func keepOnly(_ ids: Set<CanvasNodeID>) {
    tileIDs = tileIDs.intersection(ids)
    sync()
  }

  public func setLocked(_ locked: Bool) {
    guard isLocked != locked else { return }
    isLocked = locked
    sync()
  }

  private func sync() {
    let shouldPlay = !tileIDs.isEmpty && !isLocked
    if shouldPlay {
      if lease == nil {
        lease = player.retain()
      }
    } else {
      lease = nil
    }
  }
}
