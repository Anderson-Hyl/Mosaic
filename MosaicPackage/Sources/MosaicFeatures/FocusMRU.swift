import Foundation
import MosaicCore

extension AppFeature {
  /// Runtime focus bounce. Not persisted, not undoable, not on the agent
  /// surface — the user owns the camera.
  public enum MRUAction: Equatable, Sendable {
    /// Explicit whitelist write (pill jump, overview, palette).
    case record(CanvasNodeID)
    /// Tap ⌥Tab: swap the top two and point the camera at the new current.
    case bounce
    /// Hold ⌥Tab long enough to show the HUD. `viewport` is the live
    /// camera so Esc can restore the frame the user was actually looking at.
    case walkStart(viewport: CanvasViewport)
    case walkStep
    case walkCommit
    case walkCancel
  }
}

extension AppFeature.State {
  /// Records a whitelist focus on the loaded room. No-op during a walk
  /// (the HUD snapshot must stay still) and for tiles that are not here.
  mutating func recordFocus(_ id: CanvasNodeID) {
    guard focusWalk == nil else { return }
    guard let roomID else { return }
    guard canvas.nodes[id: id] != nil else { return }
    focusMRU.record(id, in: roomID)
  }

  /// Adopts `id` as the tile in use without moving the camera — the view
  /// layer glides, the way keyboard zoom does.
  mutating func adoptFocusedTile(_ id: CanvasNodeID) {
    guard canvas.nodes[id: id] != nil else { return }
    if let immersion = canvas.taskImmersion {
      if id == immersion.sessionTileID {
        canvas.showTaskSurface(nil)
        return
      }
      canvas.exitTaskImmersion(restoringOrigin: false)
    }
    canvas.focusedNodeID = id
    canvas.selection = [id]
    if canvas.isPresentingMaximize {
      canvas.maximizedNodeID = id
    }
  }

  mutating func pruneFocusMRU() {
    guard let roomID else { return }
    focusMRU.prune(keeping: Set(canvas.nodes.map(\.id)), in: roomID)
    if var walk = focusWalk, walk.roomID == roomID {
      walk.ids.removeAll { canvas.nodes[id: $0] == nil }
      if walk.ids.count < 2 {
        focusWalk = nil
      } else {
        walk.index = min(walk.index, walk.ids.count - 1)
        focusWalk = walk
      }
    }
  }

  mutating func cancelFocusWalk() {
    focusWalk = nil
  }

  /// Whitelist: click (`focusNode`), ⌘digit, user `focusTile` (pill / sidebar
  /// / fit), present, explicit `.mru(.record)`. Pan and marquee never arrive.
  mutating func recordFocusIfNeeded(for action: AppFeature.Action) {
    let id: CanvasNodeID?
    switch action {
    case let .canvas(.focusNode(nodeID)):
      id = nodeID
    case let .canvas(.focusTile(nodeID, _)):
      id = nodeID
    case .canvas(.shortcutTriggered):
      id = canvas.focusedNodeID
    case let .canvas(.toggleMaximized(nodeID)):
      id = canvas.maximizedNodeID == nodeID ? nodeID : nil
    case let .tileSelected(_, tileID):
      id = canvas.nodes[id: tileID] != nil ? tileID : nil
    case let .agent(.present(.tile(nodeID))):
      id = nodeID
    case let .mru(.record(nodeID)):
      id = nodeID
    default:
      id = nil
    }
    if let id {
      recordFocus(id)
    }
  }
}
