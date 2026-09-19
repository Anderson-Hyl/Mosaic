import Foundation

public enum SurroundSide: Equatable, Sendable {
  case left
  case right
}

public enum SurroundPlacement {
  public static func paragraphIsOnPaper(
    paragraphMinY: Double,
    paragraphMaxY: Double,
    paperMinY: Double,
    paperMaxY: Double
  ) -> Bool {
    paragraphMinY < paperMaxY && paragraphMaxY > paperMinY
  }

  public static func originX(
    homeX: Double,
    storedX: Double?,
    translationX: Double
  ) -> Double {
    homeX + (storedX ?? 0) + translationX
  }

  public static func originY(
    homeY: Double,
    storedY: Double?,
    translationY: Double
  ) -> Double {
    homeY + (storedY ?? 0) + translationY
  }

  public static func clampX(
    x: Double,
    width: Double,
    side: SurroundSide,
    sceneWidth: Double,
    paperMinX: Double,
    paperMaxX: Double,
    gutter: Double
  ) -> Double {
    let minX: Double
    let maxX: Double
    switch side {
    case .left:
      minX = gutter
      maxX = paperMinX - width
    case .right:
      minX = paperMaxX
      maxX = sceneWidth - gutter - width
    }
    if maxX < minX {
      return minX
    }
    return min(max(x, minX), maxX)
  }

  public static func clampY(
    y: Double,
    height: Double,
    sceneHeight: Double
  ) -> Double {
    let maxY = max(0, sceneHeight - height)
    return min(max(y, 0), maxY)
  }

  /// Keep `portY` on the card’s vertical side, inset past the rounded corner
  /// so the wire join sits on the visible edge (not in the corner void).
  public static func clampYKeepingPortOnSide(
    y: Double,
    height: Double,
    portY: Double,
    cornerInset: Double,
    sceneHeight: Double
  ) -> Double {
    let inset = min(max(cornerInset, 0), height / 2)
    let minY = portY - height + inset
    let maxY = portY - inset
    let lo = min(minY, maxY)
    let hi = max(minY, maxY)
    let kept = min(max(y, lo), hi)
    return clampY(y: kept, height: height, sceneHeight: sceneHeight)
  }

  public static func storedOffset(
    originX: Double,
    originY: Double,
    homeX: Double,
    homeY: Double
  ) -> (x: Double, y: Double) {
    (originX - homeX, originY - homeY)
  }
}
