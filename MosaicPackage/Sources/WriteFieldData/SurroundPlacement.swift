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

  public static func storedOffset(
    originX: Double,
    originY: Double,
    homeX: Double,
    homeY: Double
  ) -> (x: Double, y: Double) {
    (originX - homeX, originY - homeY)
  }
}
