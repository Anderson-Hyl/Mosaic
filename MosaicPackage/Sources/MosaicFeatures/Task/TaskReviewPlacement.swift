import Foundation
import MosaicCore

public enum TaskStartTarget: Equatable, Sendable {
  case tile(CanvasNodeID)
  case canvas(id: UUID, placement: CanvasPoint, viewport: CanvasViewport)

  public init(sourceTileID: CanvasNodeID) {
    self = .tile(sourceTileID)
  }

  public var sourceTileID: CanvasNodeID? {
    guard case let .tile(id) = self else { return nil }
    return id
  }
}

public enum TaskReviewPlacement {
  public static let size = CanvasSize(width: 880, height: 620)
  public static let gap = 28.0

  public static func frame(nextTo source: CanvasRect, avoiding frames: [CanvasRect]) -> CanvasRect? {
    let preferred = CanvasRect(
      x: source.maxX + gap, y: source.minY, width: size.width, height: size.height
    )
    let lower = CanvasRect(
      x: source.maxX + gap, y: source.maxY + gap, width: size.width, height: size.height
    )
    for candidate in [preferred, lower] {
      if frames.allSatisfy({ !candidate.intersects($0.expanded(by: gap)) }) { return candidate }
    }
    let candidate = CanvasFeature.freeFrame(
      size: size, near: preferred.center, avoiding: frames, margin: gap * 2
    )
    guard frames.allSatisfy({ !candidate.intersects($0.expanded(by: gap)) }) else { return nil }
    return candidate
  }
}
