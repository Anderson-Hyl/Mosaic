import Foundation
import MosaicGeometry

/// In-flight room overview. The origin viewport is snapshotted at enter so
/// Esc can restore the frame the user was actually looking at.
///
/// Runtime only — not persisted, not undoable, not on the agent surface.
public struct TileOverview: Equatable, Sendable {
  public var originViewport: CanvasViewport
  public var originFocused: CanvasNodeID?
  public var originSelection: Set<CanvasNodeID>

  public init(
    originViewport: CanvasViewport,
    originFocused: CanvasNodeID? = nil,
    originSelection: Set<CanvasNodeID> = []
  ) {
    self.originViewport = originViewport
    self.originFocused = originFocused
    self.originSelection = originSelection
  }
}
