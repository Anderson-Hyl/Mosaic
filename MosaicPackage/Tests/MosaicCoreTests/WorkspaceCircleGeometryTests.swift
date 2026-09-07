import CustomDump
import Foundation
import Testing
@testable import MosaicCore

struct WorkspaceCircleGeometryTests {
  @Test(arguments: Array(0..<16))
  func circleRayLandsOnRadiusInEveryDirection(index: Int) throws {
    let angle = Double(index) * .pi / 8
    let center = CanvasPoint(x: -123, y: 456)
    let target = center.offset(by: CanvasPoint(x: cos(angle) * 500, y: sin(angle) * 500))
    let point = try #require(WorkspaceCircleGeometry.circlePoint(center: center, radius: 40, toward: target))
    #expect(abs(hypot(point.x - center.x, point.y - center.y) - 40) < 1e-9)
    #expect(abs(point.x - center.x - cos(angle) * 40) < 1e-9)
    #expect(abs(point.y - center.y - sin(angle) * 40) < 1e-9)
  }

  @Test func titleAnchorsAvoidBodyAndFlagOverlap() throws {
    let tile = CanvasRect(x: 100, y: 100, width: 300, height: 240)
    func endpoints(_ center: CanvasPoint) throws -> WorkspaceCircleGeometry.Endpoints {
      try #require(WorkspaceCircleGeometry.endpoints(center: center, radius: 40,
        tile: tile, titleBarHeight: 32, cornerInset: 6))
    }
    let left = try endpoints(CanvasPoint(x: 0, y: 116))
    expectNoDifference(left.tile, CanvasPoint(x: 100, y: 116))
    expectNoDifference(left.tileEdge, .left)
    #expect(!left.overlapsTile)
    let top = try endpoints(CanvasPoint(x: 250, y: 0))
    expectNoDifference(top.tile, CanvasPoint(x: 250, y: 100))
    expectNoDifference(top.tileEdge, .top)
    let right = try endpoints(CanvasPoint(x: 500, y: 116))
    expectNoDifference(right.tileEdge, .right)
    let below = try endpoints(CanvasPoint(x: 250, y: 500))
    #expect(below.tile.y <= 132)
    #expect(below.tileEdge != .bottom)
    let overlap = try endpoints(CanvasPoint(x: 250, y: 200))
    #expect(overlap.overlapsTile)
    expectNoDifference(try endpoints(CanvasPoint(x: 250, y: 200)), overlap)
    let candidates = WorkspaceCircleGeometry.anchorCandidates(
      center: CanvasPoint(x: 0, y: 116), tile: tile, titleBarHeight: 32, cornerInset: 6)
    expectNoDifference(candidates.map(\.1), [PortEdge.top, .left, .right])
    expectNoDifference(try endpoints(CanvasPoint(x: 0, y: 116)).tile, candidates[1].0)
  }

  @Test func rejectsDegenerateAndNonFiniteInputs() {
    #expect(WorkspaceCircleGeometry.circlePoint(center: .zero, radius: 40, toward: .zero) == nil)
    for radius in [0, -1, Double.infinity, .nan] {
      #expect(WorkspaceCircleGeometry.circlePoint(center: .zero, radius: radius,
        toward: CanvasPoint(x: 1, y: 0)) == nil)
    }
    #expect(WorkspaceCircleGeometry.circlePoint(center: CanvasPoint(x: .nan, y: 0),
      radius: 40, toward: CanvasPoint(x: 1, y: 0)) == nil)
    #expect(WorkspaceCircleGeometry.endpoints(center: .zero, radius: 40, tile: .zero,
      titleBarHeight: 32, cornerInset: 6) == nil)
    #expect(WorkspaceCircleGeometry.endpoints(center: .zero, radius: 40,
      tile: CanvasRect(x: 100, y: 100, width: 100, height: 100),
      titleBarHeight: 12, cornerInset: 6) == nil)
  }
}
