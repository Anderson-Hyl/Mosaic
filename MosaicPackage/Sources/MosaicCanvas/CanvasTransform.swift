import CoreGraphics
import MosaicCore

public struct CanvasTransform: Equatable, Sendable {
  public var viewport: CanvasViewport
  public var viewSize: CanvasSize

  public init(viewport: CanvasViewport = .default, viewSize: CanvasSize = .zero) {
    self.viewport = viewport
    self.viewSize = viewSize
  }

  public var zoom: Double { viewport.zoom }

  public func viewPoint(for world: CanvasPoint) -> CGPoint {
    let visible = viewport.visibleWorldRect(viewSize: viewSize)
    return CGPoint(
      x: (world.x - visible.minX) * viewport.zoom,
      y: (world.y - visible.minY) * viewport.zoom
    )
  }

  public func worldPoint(for view: CGPoint) -> CanvasPoint {
    let visible = viewport.visibleWorldRect(viewSize: viewSize)
    return CanvasPoint(
      x: visible.minX + Double(view.x) / viewport.zoom,
      y: visible.minY + Double(view.y) / viewport.zoom
    )
  }

  public func viewRect(for world: CanvasRect) -> CGRect {
    let origin = viewPoint(for: world.origin)
    return CGRect(
      x: origin.x,
      y: origin.y,
      width: world.width * viewport.zoom,
      height: world.height * viewport.zoom
    )
  }

  public func worldRect(for view: CGRect) -> CanvasRect {
    let origin = worldPoint(for: view.origin)
    return CanvasRect(
      x: origin.x,
      y: origin.y,
      width: Double(view.width) / viewport.zoom,
      height: Double(view.height) / viewport.zoom
    )
  }

  public func zooming(
    by factor: Double,
    anchorViewPoint: CGPoint
  ) -> CanvasViewport {
    let before = worldPoint(for: anchorViewPoint)
    var next = viewport
    next.zoom = min(
      CanvasViewport.maximumZoom,
      max(CanvasViewport.minimumZoom, viewport.zoom * factor)
    )
    let updated = CanvasTransform(viewport: next, viewSize: viewSize)
    let after = updated.worldPoint(for: anchorViewPoint)
    next.center = CanvasPoint(
      x: next.center.x + (before.x - after.x),
      y: next.center.y + (before.y - after.y)
    )
    return next.clamped()
  }

  public func panning(byViewDelta delta: CGPoint) -> CanvasViewport {
    var next = viewport
    next.center = CanvasPoint(
      x: next.center.x - Double(delta.x) / next.zoom,
      y: next.center.y - Double(delta.y) / next.zoom
    )
    return next
  }
}
