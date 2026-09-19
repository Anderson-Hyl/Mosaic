import CoreGraphics
import MosaicGeometry
import SwiftUI

/// Orthogonal paper→card circuit (Mosaic `roundCorners`, ρ=14).
///
/// Hub `WorkspaceWireRouter` is for a circular workspace hub; it returns
/// `.invalid` for a paragraph side port (and we must not zero `detourClearance`).
/// Margin wires use the same L skeleton as the router’s `.l` family:
/// port → elbow on the card’s near edge → join.
enum CircuitWireDrawing {
  struct Style: Equatable, Sendable {
    var cornerRadius: CGFloat = 14
    var edgeInset: CGFloat = 8

    static let standard = Style()
  }

  static func segments(port: CGPoint, card: CGRect, style: Style = .standard) -> [CubicBezier] {
    let join = sideJoin(port: port, card: card, inset: style.edgeInset)
    let elbow = CGPoint(x: join.x, y: port.y)
    let waypoints: [CGPoint]
    if abs(port.y - join.y) < 0.5 || abs(port.x - join.x) < 0.5 {
      waypoints = dedupe([port, join])
    } else {
      waypoints = dedupe([port, elbow, join])
    }
    return roundCorners(waypoints, radius: style.cornerRadius)
  }

  static func sideJoin(port: CGPoint, card: CGRect, inset: CGFloat) -> CGPoint {
    let y = min(max(port.y, card.minY + inset), card.maxY - inset)
    let x = card.midX <= port.x ? card.maxX : card.minX
    return CGPoint(x: x, y: y)
  }

  static func stroke(
    port: CGPoint,
    card: CGRect,
    in context: GraphicsContext,
    color: Color,
    lineWidth: CGFloat = 1.5
  ) {
    let segs = segments(port: port, card: card)
    guard let first = segs.first else { return }
    var path = Path()
    path.move(to: CGPoint(x: first.start.x, y: first.start.y))
    for segment in segs {
      path.addCurve(
        to: CGPoint(x: segment.end.x, y: segment.end.y),
        control1: CGPoint(x: segment.control1.x, y: segment.control1.y),
        control2: CGPoint(x: segment.control2.x, y: segment.control2.y)
      )
    }
    context.stroke(path, with: .color(color), lineWidth: lineWidth)
  }
}

private func dedupe(_ points: [CGPoint]) -> [CGPoint] {
  var result: [CGPoint] = []
  for point in points {
    if let last = result.last, hypot(point.x - last.x, point.y - last.y) < 0.5 {
      continue
    }
    result.append(point)
  }
  return result
}

/// Mosaic `WorkspaceWireRouter.roundCorners` (ρ, 4/3 tan(φ/4) cubics).
private func roundCorners(_ points: [CGPoint], radius: CGFloat) -> [CubicBezier] {
  guard points.count >= 2 else { return [] }
  if points.count == 2 {
    return [line(points[0], points[1])]
  }

  var segments: [CubicBezier] = []
  var cursor = points[0]
  let minPhi = 3.0 * Double.pi / 180

  for index in 1..<(points.count - 1) {
    let pivot = points[index]
    let prev = points[index - 1]
    let next = points[index + 1]
    let inbound = normalized(CGPoint(x: pivot.x - prev.x, y: pivot.y - prev.y))
    let outbound = normalized(CGPoint(x: next.x - pivot.x, y: next.y - pivot.y))
    let dot = max(-1 as CGFloat, min(1, inbound.x * outbound.x + inbound.y * outbound.y))
    let phi = acos(Double(dot))
    let lenIn = hypot(pivot.x - prev.x, pivot.y - prev.y)
    let lenOut = hypot(next.x - pivot.x, next.y - pivot.y)
    if phi < minPhi || lenIn < 1e-6 || lenOut < 1e-6 {
      continue
    }
    let corner = min(radius, lenIn / 2, lenOut / 2)
    let trim = corner * CGFloat(tan(phi / 2))
    let arrive = CGPoint(x: pivot.x - inbound.x * trim, y: pivot.y - inbound.y * trim)
    let leave = CGPoint(x: pivot.x + outbound.x * trim, y: pivot.y + outbound.y * trim)
    let handle = CGFloat((4.0 / 3.0) * tan(phi / 4)) * corner
    if hypot(cursor.x - arrive.x, cursor.y - arrive.y) > 1e-6 {
      segments.append(line(cursor, arrive))
    }
    segments.append(
      CubicBezier(
        start: CanvasPoint(x: arrive.x, y: arrive.y),
        control1: CanvasPoint(
          x: arrive.x + inbound.x * handle, y: arrive.y + inbound.y * handle),
        control2: CanvasPoint(
          x: leave.x - outbound.x * handle, y: leave.y - outbound.y * handle),
        end: CanvasPoint(x: leave.x, y: leave.y)
      )
    )
    cursor = leave
  }

  let last = points[points.count - 1]
  if hypot(cursor.x - last.x, cursor.y - last.y) > 1e-6 {
    segments.append(line(cursor, last))
  }
  return segments
}

private func line(_ a: CGPoint, _ b: CGPoint) -> CubicBezier {
  CubicBezier(
    start: CanvasPoint(x: a.x, y: a.y),
    control1: CanvasPoint(x: a.x + (b.x - a.x) / 3, y: a.y + (b.y - a.y) / 3),
    control2: CanvasPoint(x: a.x + 2 * (b.x - a.x) / 3, y: a.y + 2 * (b.y - a.y) / 3),
    end: CanvasPoint(x: b.x, y: b.y)
  )
}

private func normalized(_ vector: CGPoint) -> CGPoint {
  let length = hypot(vector.x, vector.y)
  guard length > 1e-6 else { return .zero }
  return CGPoint(x: vector.x / length, y: vector.y / length)
}
