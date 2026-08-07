import CoreGraphics
import MosaicCore
import Testing
@testable import MosaicCanvas

@Test
func worldAndViewPointsRoundTripAtIdentityZoom() {
  let transform = CanvasTransform(
    viewport: CanvasViewport(center: CanvasPoint(x: 100, y: 50), zoom: 1),
    viewSize: CanvasSize(width: 200, height: 100)
  )

  let world = CanvasPoint(x: 100, y: 50)
  let view = transform.viewPoint(for: world)
  #expect(view.x == 100)
  #expect(view.y == 50)

  let back = transform.worldPoint(for: view)
  #expect(back == world)
}

@Test
func zoomingKeepsAnchorWorldPointStable() {
  var transform = CanvasTransform(
    viewport: .default,
    viewSize: CanvasSize(width: 400, height: 300)
  )
  let anchor = CGPoint(x: 200, y: 150)
  let before = transform.worldPoint(for: anchor)

  transform.viewport = transform.zooming(by: 2, anchorViewPoint: anchor)
  let after = transform.worldPoint(for: anchor)

  #expect(abs(after.x - before.x) < 0.000_1)
  #expect(abs(after.y - before.y) < 0.000_1)
  #expect(transform.zoom == 2)
}

@Test
func panningMovesWorldCenterOppositeToViewDelta() {
  let transform = CanvasTransform(
    viewport: .default,
    viewSize: CanvasSize(width: 400, height: 300)
  )
  let next = transform.panning(byViewDelta: CGPoint(x: 100, y: 50))
  #expect(next.center.x == -100)
  #expect(next.center.y == -50)
}
