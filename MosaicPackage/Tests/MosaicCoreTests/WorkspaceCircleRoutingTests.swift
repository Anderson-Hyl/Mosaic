import CustomDump
import Foundation
import Testing
@testable import MosaicCore

struct WorkspaceCircleRoutingTests {
  private let tile = CanvasRect(x: 100, y: 100, width: 300, height: 240)
  private let id = ConnectionID(workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000801")!,
    tileID: UUID(uuidString: "00000000-0000-4000-8000-000000000802")!)

  private func route(_ center: CanvasPoint) -> WorkspaceCircleRouting.Result {
    WorkspaceCircleRouting.route(id: id, center: center, radius: 40, tile: tile,
      titleBarHeight: 32, cornerInset: 6, clearance: 24)
  }

  @Test(arguments: Array(0..<32))
  func surroundingRoutesAvoidTileAndStayInsideBounds(index: Int) throws {
    let angle = Double(index) * .pi / 16
    let center = tile.center.offset(by: CanvasPoint(x: cos(angle) * 500, y: sin(angle) * 500))
    guard case let .routed(path) = route(center) else {
      Issue.record("Expected a route for direction \(index)")
      return
    }
    expectNoDifference(path.id, id)
    expectNoDifference(route(center), .routed(path))
    let first = try #require(path.segments.first)
    let departureDot = (first.control1.x - first.start.x) * (first.start.x - center.x)
      + (first.control1.y - first.start.y) * (first.start.y - center.y)
    #expect(departureDot >= -1e-8)
    for segment in path.segments {
      for step in 0...200 {
        let p = segment.point(at: Double(step) / 200)
        #expect(!(p.x > tile.minX + 1e-8 && p.x < tile.maxX - 1e-8
          && p.y > tile.minY + 1e-8 && p.y < tile.maxY - 1e-8))
        #expect(p.x >= path.bounds.minX - 1e-8 && p.x <= path.bounds.maxX + 1e-8)
        #expect(p.y >= path.bounds.minY - 1e-8 && p.y <= path.bounds.maxY + 1e-8)
      }
    }
  }

  @Test func belowUsesTwoContinuousSegmentsAndStableIdentity() throws {
    guard case let .routed(path) = route(CanvasPoint(x: 250, y: 500)) else {
      Issue.record("Expected lower detour")
      return
    }
    expectNoDifference(path.segments.count, 2)
    expectNoDifference(path.tileEdge, .left)
    expectNoDifference(path.segments[0].end, path.segments[1].start)
    let a = path.segments[0]
    let b = path.segments[1]
    expectNoDifference(a.end.x - a.control2.x, b.control1.x - b.start.x)
    expectNoDifference(a.end.y - a.control2.y, b.control1.y - b.start.y)
    guard case let .routed(moved) = route(CanvasPoint(x: 260, y: 500)) else {
      Issue.record("Expected moved route")
      return
    }
    expectNoDifference(moved.id, path.id)
    #expect(moved != path)
  }

  @Test func overlapAndInvalidInputsDoNotProducePaths() {
    expectNoDifference(route(tile.center), .occluded)
    expectNoDifference(route(CanvasPoint(x: .infinity, y: 0)), .invalid)
    expectNoDifference(WorkspaceCircleRouting.route(id: id, center: .zero, radius: 40,
      tile: tile, titleBarHeight: 32, cornerInset: 6, clearance: .nan), .invalid)
  }
}
