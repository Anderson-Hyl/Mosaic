import Foundation

/// Experimental v3 routing, independent of the current harness and hit testing.
public enum WorkspaceCircleRouting {
  public enum Result: Equatable, Sendable {
    case invalid
    case occluded
    case routed(Route)
  }

  public struct Route: Equatable, Sendable {
    public var id: ConnectionID
    public var segments: [CubicBezier]
    public var tileEdge: PortEdge
    /// Conservative control-hull bounds, without screen-space stroke inflation.
    public var bounds: CanvasRect
  }

  public static func route(
    id: ConnectionID, center: CanvasPoint, radius: Double, tile: CanvasRect,
    titleBarHeight: Double, cornerInset: Double, clearance: Double
  ) -> Result {
    guard clearance.isFinite, clearance > 0,
      let endpoints = WorkspaceCircleGeometry.endpoints(center: center, radius: radius,
        tile: tile, titleBarHeight: titleBarHeight, cornerInset: cornerInset)
    else { return .invalid }
    guard !endpoints.overlapsTile else { return .occluded }

    let segments: [CubicBezier]
    let edge: PortEdge
    if center.y >= tile.maxY, center.x > tile.minX, center.x < tile.maxX {
      // A direct ray from below would cross the body. Choose the nearer side;
      // exact ties go left. Each segment's control hull stays in an exterior
      // half-plane (below the tile, then beside it), so the whole path is safe.
      let left = center.x - tile.minX <= tile.maxX - center.x
      edge = left ? .left : .right
      let end = CanvasPoint(x: left ? tile.minX : tile.maxX,
        y: tile.minY + titleBarHeight - cornerInset)
      guard let start = WorkspaceCircleGeometry.circlePoint(center: center, radius: radius, toward: end)
      else { return .invalid }
      let corner = CanvasPoint(x: left ? tile.minX - clearance : tile.maxX + clearance,
        y: max(start.y, tile.maxY + clearance))
      let handle = min(clearance, (corner.y - end.y) / 3)
      let rayLength = hypot(end.x - start.x, end.y - start.y)
      // Leave the circle along its outward ray, not back through the hub.
      // The vertical budget also keeps this control below the tile's body.
      let departure = min(clearance, max(0, start.y - tile.maxY) / 2)
      segments = [
        CubicBezier(start: start,
          control1: CanvasPoint(x: start.x + (end.x - start.x) / rayLength * departure,
            y: start.y + (end.y - start.y) / rayLength * departure),
          control2: CanvasPoint(x: corner.x, y: corner.y + handle), end: corner),
        CubicBezier(start: corner,
          control1: CanvasPoint(x: corner.x, y: corner.y - handle),
          control2: CanvasPoint(x: corner.x, y: end.y), end: end),
      ]
    } else {
      edge = endpoints.tileEdge
      let start = endpoints.hub
      let end = endpoints.tile
      let dx = end.x - start.x
      let dy = end.y - start.y
      let handle = min(hypot(dx, dy) / 3, clearance * 2)
      let outward = edge.outwardVector
      segments = [CubicBezier(start: start,
        control1: CanvasPoint(x: start.x + dx / 3, y: start.y + dy / 3),
        control2: CanvasPoint(x: end.x + outward.x * handle, y: end.y + outward.y * handle),
        end: end)]
      // Do not infer safety from sampling. Bezier curves stay within their
      // control hull; require every control to be outside the receiving edge.
      guard points(segments).allSatisfy({ point in
        switch edge {
        case .top: point.y <= tile.minY
        case .left: point.x <= tile.minX
        case .right: point.x >= tile.maxX
        case .bottom: false
        }
      }) else { return .occluded }
    }
    let controls = points(segments)
    guard controls.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return .invalid }
    let xs = controls.map(\.x)
    let ys = controls.map(\.y)
    let bounds = CanvasRect(x: xs.min()!, y: ys.min()!,
      width: xs.max()! - xs.min()!, height: ys.max()! - ys.min()!)
    guard bounds.width.isFinite, bounds.height.isFinite else { return .invalid }
    return .routed(Route(id: id, segments: segments, tileEdge: edge, bounds: bounds))
  }

  private static func points(_ segments: [CubicBezier]) -> [CanvasPoint] {
    segments.flatMap { [$0.start, $0.control1, $0.control2, $0.end] }
  }
}
