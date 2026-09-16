import Foundation

public enum WorkspaceCircleGeometry {
  public struct Endpoints: Equatable, Sendable {
    public var hub: CanvasPoint
    public var tile: CanvasPoint
    public var tileEdge: PortEdge
    /// Routing must handle this explicitly; endpoints alone are not a safe path.
    public var overlapsTile: Bool
  }

  /// A zero-length ray has no preferred direction and returns nil.
  public static func circlePoint(
    center: CanvasPoint, radius: Double, toward target: CanvasPoint
  ) -> CanvasPoint? {
    guard finite(center), finite(target), radius.isFinite, radius > 0 else { return nil }
    let dx = target.x - center.x
    let dy = target.y - center.y
    let length = hypot(dx, dy)
    guard length.isFinite, length > 0 else { return nil }
    let point = CanvasPoint(x: center.x + dx / length * radius, y: center.y + dy / length * radius)
    return finite(point) ? point : nil
  }

  /// Uses the nearest eligible title-bar boundary, never the body's bottom edge.
  /// Callers supply actual chrome metrics; 80pt diameter is not a product constant.
  public static func endpoints(
    center: CanvasPoint, radius: Double, tile: CanvasRect,
    titleBarHeight: Double, cornerInset: Double
  ) -> Endpoints? {
    guard finite(center), finite(tile.origin), tile.width.isFinite, tile.height.isFinite,
      tile.maxX.isFinite, tile.maxY.isFinite, !tile.isEmpty,
      titleBarHeight.isFinite, titleBarHeight > 0, titleBarHeight <= tile.height,
      cornerInset.isFinite, cornerInset >= 0,
      cornerInset * 2 < tile.width, cornerInset * 2 < titleBarHeight
    else { return nil }
    let candidates = anchorCandidates(
      center: center, tile: tile, titleBarHeight: titleBarHeight, cornerInset: cornerInset)
    let destination = candidates.dropFirst().reduce(candidates[0]) { best, next in
      hypot(next.0.x - center.x, next.0.y - center.y)
        < hypot(best.0.x - center.x, best.0.y - center.y) ? next : best
    }
    guard let hub = circlePoint(center: center, radius: radius, toward: destination.0) else { return nil }
    let nearest = CanvasPoint(
      x: min(max(center.x, tile.minX), tile.maxX),
      y: min(max(center.y, tile.minY), tile.maxY))
    let overlaps = hypot(nearest.x - center.x, nearest.y - center.y) <= radius
    return Endpoints(hub: hub, tile: destination.0, tileEdge: destination.1, overlapsTile: overlaps)
  }

  public static func anchorCandidates(
    center: CanvasPoint, tile: CanvasRect, titleBarHeight: Double, cornerInset: Double
  ) -> [(CanvasPoint, PortEdge)] {
    let titleBottom = tile.minY + titleBarHeight
    func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
      min(max(value, low), high)
    }
    return [
      (CanvasPoint(x: clamp(center.x, tile.minX + cornerInset, tile.maxX - cornerInset), y: tile.minY), .top),
      (CanvasPoint(x: tile.minX, y: clamp(center.y, tile.minY + cornerInset, titleBottom - cornerInset)), .left),
      (CanvasPoint(x: tile.maxX, y: clamp(center.y, tile.minY + cornerInset, titleBottom - cornerInset)), .right),
    ]
  }

  private static func finite(_ point: CanvasPoint) -> Bool {
    point.x.isFinite && point.y.isFinite
  }
}
