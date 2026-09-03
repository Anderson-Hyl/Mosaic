import Foundation
import MosaicCore

extension AppFeature {
  /// Runtime room overview. Not persisted, not undoable, not on the agent
  /// surface — the user owns the camera.
  public enum OverviewAction: Equatable, Sendable {
    /// `viewport` is the live camera so Esc restores the frame on screen.
    case enter(viewport: CanvasViewport)
    case exitRestore
    case pick(CanvasNodeID)
    case pickWorkspace(UUID)
    case toggle(viewport: CanvasViewport)
  }
}

extension AppFeature.State {
  mutating func cancelOverview() {
    overview = nil
    canvas.isOverviewing = false
  }
}
