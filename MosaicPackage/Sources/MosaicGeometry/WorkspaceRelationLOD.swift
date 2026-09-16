import Foundation

/// Camera-only visual density, not folding or membership. The continuous ramp
/// avoids a second discrete tier that could flicker around the tile threshold.
public enum WorkspaceRelationLOD {
  public static func opacity(
    tileHeight: Double, zoom: Double, isImportant: Bool, isOverviewing: Bool
  ) -> Double {
    guard !isOverviewing, tileHeight.isFinite, tileHeight > 0, zoom.isFinite, zoom > 0 else { return 0 }
    if isImportant { return 0.65 }
    let scale = min(zoom / NodeRenderTierResolver.previewMinimumZoom,
      tileHeight * zoom / NodeRenderTierResolver.previewMinimumScreenHeight)
    // Retain a faint relationship while the tile first becomes a thumbnail.
    // Only deep zoom-out loses ordinary wires; no single-frame 45% cutoff.
    if scale <= 1 {
      return 0.14 * smoothstep((scale - 0.55) / 0.45)
    }
    return 0.14 + 0.36 * smoothstep((scale - 1) / 0.3)
  }

  private static func smoothstep(_ value: Double) -> Double {
    let t = min(1, max(0, value))
    return t * t * (3 - 2 * t)
  }
}
