import Foundation

public enum NodeRenderTier: Equatable, Sendable {
  case thumbnail
  case preview
  case live
}

public enum NodeRenderTierResolver {
  public static let previewMinimumZoom = 0.35
  public static let previewMinimumScreenHeight = 48.0

  public static func tier(
    frameHeight: Double,
    viewport: CanvasViewport,
    isFocused: Bool
  ) -> NodeRenderTier {
    if isFocused {
      return .live
    }

    let screenHeight = frameHeight * viewport.zoom
    if viewport.zoom < previewMinimumZoom || screenHeight < previewMinimumScreenHeight {
      return .thumbnail
    }
    return .preview
  }
}
