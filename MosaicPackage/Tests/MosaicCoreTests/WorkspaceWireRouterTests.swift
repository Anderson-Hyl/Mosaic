import CustomDump
import Foundation
import Testing
@testable import MosaicCore

struct WorkspaceWireRouterTests {
  private let tile = CanvasRect(x: 100, y: 100, width: 300, height: 240)
  private let id = ConnectionID(
    workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000801")!,
    tileID: UUID(uuidString: "00000000-0000-4000-8000-000000000802")!)
  private let parameters = WorkspaceWireRouter.Parameters.standard

  private func route(
    _ center: CanvasPoint,
    shape: WorkspaceWireRouter.Shape = .circuit,
    siblingIndex: Int = 0,
    siblingCount: Int = 1,
    previous: WorkspaceWireRouter.Previous? = nil,
    parameters: WorkspaceWireRouter.Parameters? = nil
  ) -> WorkspaceWireRouter.Result {
    WorkspaceWireRouter.route(
      id: id, center: center, tile: tile, siblingIndex: siblingIndex, siblingCount: siblingCount,
      previous: previous, shape: shape, parameters: parameters ?? self.parameters)
  }

  private func routed(
    _ center: CanvasPoint,
    shape: WorkspaceWireRouter.Shape = .circuit,
    siblingIndex: Int = 0,
    siblingCount: Int = 1,
    previous: WorkspaceWireRouter.Previous? = nil
  ) throws -> WorkspaceWireRouter.Route {
    guard case let .routed(path) = route(
      center, shape: shape, siblingIndex: siblingIndex, siblingCount: siblingCount, previous: previous)
    else {
      Issue.record("Expected a route")
      throw GuardError()
    }
    return path
  }

  private struct GuardError: Error {}

  @Test(arguments: [WorkspaceWireRouter.Shape.circuit, .curve])
  func surroundingRoutesMatchHtmlSelfTest(shape: WorkspaceWireRouter.Shape) throws {
    let center = tile.center
    for radius: Double in [500, 120] {
      for index in 0..<32 {
        let angle = Double(index) * .pi / 16
        let hub = CanvasPoint(
          x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
        let nearest = CanvasPoint(
          x: min(max(hub.x, tile.minX), tile.maxX),
          y: min(max(hub.y, tile.minY), tile.maxY))
        let overlapping = hypot(nearest.x - hub.x, nearest.y - hub.y) <= 40
        let result = route(hub, shape: shape)
        if overlapping {
          expectNoDifference(result, .occluded)
          continue
        }
        let path = try routed(hub, shape: shape)
        expectNoDifference(path.id, id)
        expectNoDifference(route(hub, shape: shape), .routed(path))
        let first = try #require(path.segments.first)
        let departureDot =
          (first.control1.x - first.start.x) * (first.start.x - hub.x)
          + (first.control1.y - first.start.y) * (first.start.y - hub.y)
        #expect(departureDot >= -1e-6)
        for segment in path.segments {
          for step in 0...200 {
            let point = segment.point(at: Double(step) / 200)
            #expect(
              !(point.x > tile.minX + 1e-6 && point.x < tile.maxX - 1e-6
                && point.y > tile.minY + 1e-6 && point.y < tile.maxY - 1e-6))
            #expect(point.x >= path.bounds.minX - 1e-6 && point.x <= path.bounds.maxX + 1e-6)
            #expect(point.y >= path.bounds.minY - 1e-6 && point.y <= path.bounds.maxY + 1e-6)
          }
        }
        let rightAngles = path.corners.filter { abs($0.phi - .pi / 2) < 1e-6 }.count
        #expect(rightAngles <= 3)
        if shape == .circuit {
          #expect(path.corners.allSatisfy { $0.radius <= parameters.cornerRadius + 1e-6 })
        }
        for index in 1..<path.segments.count {
          #expect(path.segments[index - 1].end.distance(to: path.segments[index].start) <= 1e-6)
        }
        #expect(path.segments.last?.end.distance(to: path.tilePoint) ?? 1 <= 1e-6)
      }
    }
  }

  @Test func belowUsesDetourLeft() throws {
    let path = try routed(CanvasPoint(x: 250, y: 500))
    expectNoDifference(path.family, .detour)
    expectNoDifference(path.tileEdge, .left)
    expectNoDifference(path.hubPoint, CanvasPoint(x: 210, y: 500))
    expectNoDifference(path.tilePoint, CanvasPoint(x: 100, y: 124))
    #expect(path.corners.filter { abs($0.phi - .pi / 2) < 1e-6 }.count <= 3)
  }

  @Test func overlapAndInvalidInputsDoNotProducePaths() {
    expectNoDifference(route(tile.center), .occluded)
    expectNoDifference(route(CanvasPoint(x: .infinity, y: 0)), .invalid)
    var broken = parameters
    broken.detourClearance = .nan
    expectNoDifference(
      WorkspaceWireRouter.route(
        id: id, center: .zero, tile: tile, siblingIndex: 0, siblingCount: 1, previous: nil,
        shape: .circuit, parameters: broken),
      .invalid)
  }

  @Test func hysteresisKeepsLeftWhenPreviousEdgeStillEligible() throws {
    let hub = CanvasPoint(x: 60, y: 60)
    let withMemory = try routed(hub, previous: .init(edge: .left, family: .z))
    let fresh = try routed(hub)
    expectNoDifference(withMemory.tileEdge, .left)
    expectNoDifference(fresh.tileEdge, .top)
  }

  @Test func hysteresisDropsEdgeThatIsNoLongerEligible() throws {
    let kept = try routed(
      CanvasPoint(x: 0, y: 117), previous: .init(edge: .left, family: .z))
    expectNoDifference(kept.tileEdge, .left)
    let moved = try routed(
      CanvasPoint(x: 500, y: 117), previous: .init(edge: .left, family: .z))
    expectNoDifference(moved.tileEdge, .right)
  }

  @Test func staggerOffsetsSplitByTwelve() throws {
    let hub = CanvasPoint(x: -200, y: 150)
    let first = try routed(hub, siblingIndex: 0, siblingCount: 2)
    let second = try routed(hub, siblingIndex: 1, siblingCount: 2)
    #expect(first.waypoints.count > 2)
    #expect(abs(first.waypoints[2].x - second.waypoints[2].x - (-12)) < 1e-6)
  }

  @Test func circuitWaypointsStayAxisAligned() throws {
    let center = tile.center
    for index in 0..<32 {
      let angle = Double(index) * .pi / 16
      let hub = CanvasPoint(x: center.x + cos(angle) * 500, y: center.y + sin(angle) * 500)
      let nearest = CanvasPoint(
        x: min(max(hub.x, tile.minX), tile.maxX),
        y: min(max(hub.y, tile.minY), tile.maxY))
      if hypot(nearest.x - hub.x, nearest.y - hub.y) <= 40 { continue }
      let path = try routed(hub)
      if path.family == .stub { continue }
      for i in 1..<path.waypoints.count {
        let dx = path.waypoints[i].x - path.waypoints[i - 1].x
        let dy = path.waypoints[i].y - path.waypoints[i - 1].y
        #expect(abs(dx) < 1e-6 || abs(dy) < 1e-6)
      }
      #expect(path.corners.allSatisfy { abs($0.phi - .pi / 2) < 1e-3 })
    }
  }

  @Test func sameHeightLeftIsAStraightPlug() throws {
    let path = try routed(CanvasPoint(x: 40, y: 117))
    expectNoDifference(path.family, .z)
    expectNoDifference(path.tileEdge, .left)
    expectNoDifference(path.segments.count, 1)
    expectNoDifference(path.corners.count, 0)
  }

  @Test func nearFieldUsesShortNeckNotOccluded() throws {
    let path = try routed(CanvasPoint(x: 50, y: 117))
    expectNoDifference(path.tileEdge, .left)
    #expect(path.family == .z || path.family == .stub)
    #expect(path.segments.last?.end.distance(to: path.tilePoint) ?? 1 <= 1e-6)
  }

  @Test func curveSharesCircuitWaypointsAndCanExceedFourteen() throws {
    let hub = CanvasPoint(x: 750, y: 220)
    let circuit = try routed(hub, shape: .circuit)
    let curve = try routed(hub, shape: .curve)
    expectNoDifference(circuit.waypoints, curve.waypoints)
    expectNoDifference(circuit.family, curve.family)
    #expect((curve.corners.map(\.radius).max() ?? 0) >= (circuit.corners.map(\.radius).max() ?? 0))
    if let circuitMax = circuit.corners.map(\.radius).max(), circuitMax >= 14 - 1e-6 {
      #expect((curve.corners.map(\.radius).max() ?? 0) > 14 + 1e-6)
    }
  }

  @Test func draggingParametersTightenNecks() throws {
    let hub = CanvasPoint(x: -200, y: 150)
    let resting = try routed(hub)
    guard case let .routed(dragging) = WorkspaceWireRouter.route(
      id: id, center: hub, tile: tile, siblingIndex: 0, siblingCount: 1, previous: nil,
      shape: .circuit, parameters: .dragging)
    else {
      Issue.record("Expected dragging route")
      return
    }
    #expect(resting.waypoints[1].distance(to: resting.hubPoint) > dragging.waypoints[1].distance(to: dragging.hubPoint))
  }
}
