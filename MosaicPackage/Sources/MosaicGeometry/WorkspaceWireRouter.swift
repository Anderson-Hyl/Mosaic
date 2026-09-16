import Foundation

public enum WorkspaceWireRouter {
  public enum Family: Equatable, Sendable {
    case z
    case l
    case detour
    case stub
  }

  public enum Shape: Equatable, Sendable {
    case circuit
    case curve
  }

  public struct Previous: Equatable, Sendable {
    public var edge: PortEdge
    public var family: Family

    public init(edge: PortEdge, family: Family) {
      self.edge = edge
      self.family = family
    }
  }

  public struct Parameters: Equatable, Sendable {
    public var radius: Double
    public var neck: Double
    public var entranceNeck: Double
    public var cornerRadius: Double
    public var staggerStep: Double
    public var detourClearance: Double
    public var cornerInset: Double
    public var hysteresisFloor: Double
    public var hysteresisFraction: Double
    public var minimumArcDegrees: Double
    public var titleBarHeight: Double
    public var stub: Double

    public init(
      radius: Double = 40,
      neck: Double = 16,
      entranceNeck: Double = 16,
      cornerRadius: Double = 14,
      staggerStep: Double = 12,
      detourClearance: Double = 24,
      cornerInset: Double = 10,
      hysteresisFloor: Double = 16,
      hysteresisFraction: Double = 0.08,
      minimumArcDegrees: Double = 3,
      titleBarHeight: Double = 34,
      stub: Double = 8
    ) {
      self.radius = radius
      self.neck = neck
      self.entranceNeck = entranceNeck
      self.cornerRadius = cornerRadius
      self.staggerStep = staggerStep
      self.detourClearance = detourClearance
      self.cornerInset = cornerInset
      self.hysteresisFloor = hysteresisFloor
      self.hysteresisFraction = hysteresisFraction
      self.minimumArcDegrees = minimumArcDegrees
      self.titleBarHeight = titleBarHeight
      self.stub = stub
    }

    public static let standard = Parameters()
    public static let dragging = Parameters(neck: 8, entranceNeck: 8, stub: 4)
  }

  public struct Corner: Equatable, Sendable {
    public var point: CanvasPoint
    public var radius: Double
    public var phi: Double
  }

  public struct Route: Equatable, Sendable {
    public var id: ConnectionID
    public var segments: [CubicBezier]
    public var tileEdge: PortEdge
    public var family: Family
    public var hubPoint: CanvasPoint
    public var tilePoint: CanvasPoint
    public var waypoints: [CanvasPoint]
    public var corners: [Corner]
    public var bounds: CanvasRect
  }

  public enum Result: Equatable, Sendable {
    case invalid
    case occluded
    case routed(Route)
  }

  public static func route(
    id: ConnectionID,
    center: CanvasPoint,
    tile: CanvasRect,
    siblingIndex: Int,
    siblingCount: Int,
    previous: Previous?,
    shape: Shape,
    parameters: Parameters
  ) -> Result {
    guard finite(center), finite(tile.origin), tile.width.isFinite, tile.height.isFinite,
      tile.maxX.isFinite, tile.maxY.isFinite, !tile.isEmpty,
      parameters.radius.isFinite, parameters.radius > 0,
      parameters.neck.isFinite, parameters.neck >= 0,
      parameters.entranceNeck.isFinite, parameters.entranceNeck >= 0,
      parameters.cornerRadius.isFinite, parameters.cornerRadius >= 0,
      parameters.staggerStep.isFinite,
      parameters.detourClearance.isFinite, parameters.detourClearance > 0,
      parameters.cornerInset.isFinite, parameters.cornerInset >= 0,
      parameters.hysteresisFloor.isFinite, parameters.hysteresisFraction.isFinite,
      parameters.minimumArcDegrees.isFinite,
      parameters.titleBarHeight.isFinite, parameters.titleBarHeight > 0,
      parameters.stub.isFinite, parameters.stub >= 0
    else { return .invalid }
    if occluded(center, tile, radius: parameters.radius) { return .occluded }

    let count = max(1, siblingCount)
    let index = min(max(0, siblingIndex), count - 1)
    let offset = (Double(index) - (Double(count) - 1) / 2) * parameters.staggerStep
    let bounds = rect(tile)
    var solved: Solved
    if center.y > bounds.minY + parameters.titleBarHeight,
      center.x >= bounds.minX - parameters.detourClearance,
      center.x <= bounds.maxX + parameters.detourClearance
    {
      solved = solveDetour(center, tile, parameters: parameters)
    } else {
      guard let edge = chooseEdge(center, tile, previous: previous, parameters: parameters)
      else { return .occluded }
      let prevDom: Axis? = {
        guard let previous, previous.edge == edge else { return nil }
        switch previous.family {
        case .z: return .h
        case .l: return .v
        case .detour, .stub: return nil
        }
      }()
      let lo = bounds.minY + parameters.cornerInset
      let hi = bounds.minY + parameters.titleBarHeight - parameters.cornerInset
      switch edge {
      case .left:
        solved = solveLeft(
          center, edgeX: bounds.minX, lo: lo, hi: hi,
          prevDom: prevDom, offset: offset, parameters: parameters)
      case .right:
        solved = mapSolved(
          solveLeft(
            mirrorX(center), edgeX: -bounds.maxX, lo: lo, hi: hi,
            prevDom: prevDom, offset: -offset, parameters: parameters),
          mirrorX)
      case .top:
        solved = mapSolved(
          solveLeft(
            swapXY(center), edgeX: bounds.minY,
            lo: bounds.minX + parameters.cornerInset,
            hi: bounds.maxX - parameters.cornerInset,
            prevDom: prevDom, offset: offset, parameters: parameters),
          swapXY)
      case .bottom:
        return .occluded
      }
      solved.edge = edge
    }

    let rho: Double
    if solved.family == .stub {
      rho = 0
    } else if shape == .curve {
      rho = 1e9
    } else {
      rho = solved.rho
    }
    let rounded = roundCorners(solved.pts, rho, parameters: parameters)
    guard !rounded.segs.isEmpty,
      rounded.segs.allSatisfy({ segment in
        [segment.start, segment.control1, segment.control2, segment.end]
          .allSatisfy { $0.x.isFinite && $0.y.isFinite }
      })
    else { return .invalid }
    let hull = hullBounds(rounded.segs)
    guard hull.width.isFinite, hull.height.isFinite else { return .invalid }
    return .routed(
      Route(
        id: id,
        segments: rounded.segs,
        tileEdge: solved.edge,
        family: solved.family,
        hubPoint: solved.S,
        tilePoint: solved.T,
        waypoints: solved.pts,
        corners: rounded.corners,
        bounds: hull))
  }
}

private struct Solved {
  var pts: [CanvasPoint]
  var family: WorkspaceWireRouter.Family
  var rho: Double
  var S: CanvasPoint
  var T: CanvasPoint
  var edge: PortEdge
}

private enum Axis {
  case h
  case v
}

private func finite(_ point: CanvasPoint) -> Bool {
  point.x.isFinite && point.y.isFinite
}

private func clamp(_ v: Double, _ a: Double, _ b: Double) -> Double {
  min(max(v, a), b)
}

private func hypot(_ a: CanvasPoint, _ b: CanvasPoint) -> Double {
  Foundation.hypot(a.x - b.x, a.y - b.y)
}

private func norm(_ v: CanvasPoint) -> CanvasPoint {
  let length = Foundation.hypot(v.x, v.y)
  let scale = length == 0 ? 1 : length
  return CanvasPoint(x: v.x / scale, y: v.y / scale)
}

private func add(_ a: CanvasPoint, _ b: CanvasPoint, _ s: Double = 1) -> CanvasPoint {
  CanvasPoint(x: a.x + b.x * s, y: a.y + b.y * s)
}

private func rect(_ r: CanvasRect) -> (minX: Double, minY: Double, maxX: Double, maxY: Double) {
  (r.minX, r.minY, r.maxX, r.maxY)
}

private func mirrorX(_ p: CanvasPoint) -> CanvasPoint {
  CanvasPoint(x: -p.x, y: p.y)
}

private func swapXY(_ p: CanvasPoint) -> CanvasPoint {
  CanvasPoint(x: p.y, y: p.x)
}

private func line(_ a: CanvasPoint, _ b: CanvasPoint) -> CubicBezier {
  CubicBezier(
    start: a,
    control1: CanvasPoint(x: a.x + (b.x - a.x) / 3, y: a.y + (b.y - a.y) / 3),
    control2: CanvasPoint(x: a.x + 2 * (b.x - a.x) / 3, y: a.y + 2 * (b.y - a.y) / 3),
    end: b)
}

private func occluded(_ center: CanvasPoint, _ tile: CanvasRect, radius: Double) -> Bool {
  let b = rect(tile)
  let nx = clamp(center.x, b.minX, b.maxX)
  let ny = clamp(center.y, b.minY, b.maxY)
  return Foundation.hypot(nx - center.x, ny - center.y) <= radius
}

private func dominant(_ u: CanvasPoint, _ prev: Axis?) -> Axis {
  let ratio = abs(u.x) / max(abs(u.y), 1e-9)
  switch prev {
  case .h: return ratio >= 0.85 ? .h : .v
  case .v: return ratio <= 1.18 ? .v : .h
  case nil: return ratio >= 1 ? .h : .v
  }
}

private func dedupe(_ pts: [CanvasPoint]) -> [CanvasPoint] {
  guard let first = pts.first else { return [] }
  var out = [first]
  for point in pts.dropFirst() where hypot(point, out[out.count - 1]) > 1e-6 {
    out.append(point)
  }
  return out
}

private func mapSolved(_ solved: Solved, _ f: (CanvasPoint) -> CanvasPoint) -> Solved {
  Solved(
    pts: solved.pts.map(f),
    family: solved.family,
    rho: solved.rho,
    S: f(solved.S),
    T: f(solved.T),
    edge: solved.edge)
}

private func solveLeft(
  _ center: CanvasPoint,
  edgeX: Double,
  lo: Double,
  hi: Double,
  prevDom: Axis?,
  offset: Double,
  parameters: WorkspaceWireRouter.Parameters
) -> Solved {
  let T = CanvasPoint(x: edgeX, y: clamp(center.y, lo, hi))
  let u = norm(CanvasPoint(x: T.x - center.x, y: T.y - center.y))
  let avail = hypot(center, T) - parameters.radius
  if avail <= parameters.stub {
    let S = add(center, u, parameters.radius)
    return Solved(pts: [S, T], family: .stub, rho: 0, S: S, T: T, edge: .left)
  }
  let n = min(parameters.neck, avail * 0.4)
  let e = min(parameters.entranceNeck, avail * 0.4)
  let rho = min(parameters.cornerRadius, avail * 0.25)
  let dom = dominant(u, prevDom)
  let S: CanvasPoint
  let N: CanvasPoint
  if dom == .h {
    let sign: Double = edgeX >= center.x ? 1 : -1
    S = CanvasPoint(x: center.x + sign * parameters.radius, y: center.y)
    N = CanvasPoint(x: S.x + sign * n, y: S.y)
  } else {
    let signY: Double = T.y >= center.y ? 1 : (T.y < center.y ? -1 : 1)
    S = CanvasPoint(x: center.x, y: center.y + signY * parameters.radius)
    N = CanvasPoint(x: S.x, y: S.y + signY * n)
  }
  var E = CanvasPoint(x: T.x - e, y: T.y)
  let pts: [CanvasPoint]
  let family: WorkspaceWireRouter.Family
  if dom == .h, abs(N.y - E.y) < 0.5 {
    pts = [S, N, E, T]
    family = .z
  } else if dom == .h {
    var m = (N.x + E.x) / 2 + offset
    let lo2 = min(N.x, E.x) + rho
    let hi2 = max(N.x, E.x) - rho
    m = lo2 <= hi2 ? clamp(m, lo2, hi2) : (N.x + E.x) / 2
    pts = [S, N, CanvasPoint(x: m, y: N.y), CanvasPoint(x: m, y: E.y), E, T]
    family = .z
  } else {
    if E.x < N.x { E = CanvasPoint(x: N.x, y: T.y) }
    pts = [S, N, CanvasPoint(x: N.x, y: E.y), E, T]
    family = .l
  }
  return Solved(pts: dedupe(pts), family: family, rho: rho, S: S, T: T, edge: .left)
}

private func solveDetour(
  _ center: CanvasPoint,
  _ tile: CanvasRect,
  parameters: WorkspaceWireRouter.Parameters
) -> Solved {
  let b = rect(tile)
  let left = (center.x - b.minX) <= (b.maxX - center.x)
  let s: Double = left ? -1 : 1
  let T = CanvasPoint(x: left ? b.minX : b.maxX, y: b.minY + parameters.titleBarHeight - parameters.cornerInset)
  let S = CanvasPoint(x: center.x + s * parameters.radius, y: center.y)
  let N = CanvasPoint(x: S.x + s * parameters.neck, y: center.y)
  let xs = left
    ? min(b.minX - parameters.detourClearance, N.x)
    : max(b.maxX + parameters.detourClearance, N.x)
  let E = CanvasPoint(x: T.x + s * parameters.entranceNeck, y: T.y)
  var pts = [S, N]
  if abs(xs - N.x) > 0.5 { pts.append(CanvasPoint(x: xs, y: N.y)) }
  pts.append(contentsOf: [CanvasPoint(x: xs, y: E.y), E, T])
  return Solved(
    pts: dedupe(pts), family: .detour, rho: parameters.cornerRadius, S: S, T: T,
    edge: left ? .left : .right)
}

private func chooseEdge(
  _ center: CanvasPoint,
  _ tile: CanvasRect,
  previous: WorkspaceWireRouter.Previous?,
  parameters: WorkspaceWireRouter.Parameters
) -> PortEdge? {
  let b = rect(tile)
  let i = parameters.cornerInset
  let h = parameters.titleBarHeight
  var cands: [(edge: PortEdge, T: CanvasPoint)] = []
  if center.y <= b.minY {
    cands.append(
      (edge: .top, T: CanvasPoint(x: clamp(center.x, b.minX + i, b.maxX - i), y: b.minY)))
  }
  if center.x <= b.minX {
    cands.append(
      (
        edge: .left,
        T: CanvasPoint(x: b.minX, y: clamp(center.y, b.minY + i, b.minY + h - i))
      ))
  }
  if center.x >= b.maxX {
    cands.append(
      (
        edge: .right,
        T: CanvasPoint(x: b.maxX, y: clamp(center.y, b.minY + i, b.minY + h - i))
      ))
  }
  guard var best = cands.first else { return nil }
  for cand in cands.dropFirst() where hypot(cand.T, center) < hypot(best.T, center) {
    best = cand
  }
  if let previous, let pc = cands.first(where: { $0.edge == previous.edge }), pc.edge != best.edge {
    let db = hypot(best.T, center)
    let dp = hypot(pc.T, center)
    if dp <= db + max(parameters.hysteresisFloor, db * parameters.hysteresisFraction) {
      best = pc
    }
  }
  return best.edge
}

private func roundCorners(
  _ pts: [CanvasPoint],
  _ rho: Double,
  parameters: WorkspaceWireRouter.Parameters
) -> (segs: [CubicBezier], corners: [WorkspaceWireRouter.Corner]) {
  guard pts.count >= 2 else { return ([], []) }
  var segs: [CubicBezier] = []
  var corners: [WorkspaceWireRouter.Corner] = []
  var cur = pts[0]
  let minPhi = parameters.minimumArcDegrees * .pi / 180
  for i in 1..<(pts.count - 1) {
    let P = pts[i]
    let prev = pts[i - 1]
    let next = pts[i + 1]
    let a = norm(CanvasPoint(x: P.x - prev.x, y: P.y - prev.y))
    let b = norm(CanvasPoint(x: next.x - P.x, y: next.y - P.y))
    let phi = acos(clamp(a.x * b.x + a.y * b.y, -1, 1))
    let lenIn = hypot(prev, P)
    let lenOut = hypot(P, next)
    if phi < minPhi || lenIn < 1e-6 || lenOut < 1e-6 { continue }
    let r = min(rho, lenIn / 2, lenOut / 2)
    let t = r * tan(phi / 2)
    let A = add(P, a, -t)
    let B = add(P, b, t)
    let L = (4.0 / 3.0) * tan(phi / 4) * r
    if hypot(cur, A) > 1e-6 { segs.append(line(cur, A)) }
    segs.append(CubicBezier(start: A, control1: add(A, a, L), control2: add(B, b, -L), end: B))
    corners.append(WorkspaceWireRouter.Corner(point: P, radius: r, phi: phi))
    cur = B
  }
  let last = pts[pts.count - 1]
  if hypot(cur, last) > 1e-6 { segs.append(line(cur, last)) }
  return (segs, corners)
}

private func hullBounds(_ segs: [CubicBezier]) -> CanvasRect {
  var minX = Double.infinity
  var minY = Double.infinity
  var maxX = -Double.infinity
  var maxY = -Double.infinity
  for segment in segs {
    for point in [segment.start, segment.control1, segment.control2, segment.end] {
      minX = min(minX, point.x)
      minY = min(minY, point.y)
      maxX = max(maxX, point.x)
      maxY = max(maxY, point.y)
    }
  }
  return CanvasRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
}
