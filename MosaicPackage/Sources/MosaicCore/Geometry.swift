import Foundation

public struct CanvasPoint: Equatable, Hashable, Sendable {
  public var x: Double
  public var y: Double

  public init(x: Double, y: Double) {
    self.x = x
    self.y = y
  }

  public static let zero = CanvasPoint(x: 0, y: 0)

  public func offset(by delta: CanvasPoint) -> CanvasPoint {
    CanvasPoint(x: x + delta.x, y: y + delta.y)
  }

  public func distance(to other: CanvasPoint) -> Double {
    let dx = x - other.x
    let dy = y - other.y
    return (dx * dx + dy * dy).squareRoot()
  }
}

public struct CanvasSize: Equatable, Hashable, Sendable {
  public var width: Double
  public var height: Double

  public init(width: Double, height: Double) {
    self.width = width
    self.height = height
  }

  public static let zero = CanvasSize(width: 0, height: 0)

  public var isEmpty: Bool {
    width <= 0 || height <= 0
  }
}

public struct CanvasRect: Equatable, Hashable, Sendable {
  public var origin: CanvasPoint
  public var size: CanvasSize

  public init(origin: CanvasPoint, size: CanvasSize) {
    self.origin = origin
    self.size = size
  }

  public init(x: Double, y: Double, width: Double, height: Double) {
    self.origin = CanvasPoint(x: x, y: y)
    self.size = CanvasSize(width: width, height: height)
  }

  public static let zero = CanvasRect(origin: .zero, size: .zero)

  public var minX: Double { origin.x }
  public var minY: Double { origin.y }
  public var maxX: Double { origin.x + size.width }
  public var maxY: Double { origin.y + size.height }
  public var midX: Double { origin.x + size.width / 2 }
  public var midY: Double { origin.y + size.height / 2 }
  public var center: CanvasPoint { CanvasPoint(x: midX, y: midY) }
  public var width: Double { size.width }
  public var height: Double { size.height }

  public var isEmpty: Bool { size.isEmpty }

  public func inset(by amount: Double) -> CanvasRect {
    CanvasRect(
      x: origin.x + amount,
      y: origin.y + amount,
      width: max(0, size.width - amount * 2),
      height: max(0, size.height - amount * 2)
    )
  }

  /// This rectangle re-expressed against a container that moved or resized —
  /// how a tile follows the workspace region holding it.
  ///
  /// Positions scale toward the container's origin and sizes scale with it, so
  /// a region keeps wrapping what it held instead of shrinking out from under
  /// its tiles and stranding them outside. The clamp to `minimumSize` can break
  /// strict proportionality; membership still holds for any real region, since
  /// centers scale toward the fixed origin.
  public func mapped(
    from source: CanvasRect,
    to target: CanvasRect,
    minimumSize: CanvasSize
  ) -> CanvasRect {
    // A container with no area has no scale to speak of; follow the move.
    guard source.width > 0, source.height > 0 else {
      return offset(by: CanvasPoint(x: target.minX - source.minX, y: target.minY - source.minY))
    }
    let scaleX = target.width / source.width
    let scaleY = target.height / source.height
    return CanvasRect(
      x: target.minX + (minX - source.minX) * scaleX,
      y: target.minY + (minY - source.minY) * scaleY,
      width: max(minimumSize.width, width * scaleX),
      height: max(minimumSize.height, height * scaleY)
    )
  }

  public func offset(by delta: CanvasPoint) -> CanvasRect {
    CanvasRect(origin: origin.offset(by: delta), size: size)
  }

  public func contains(_ point: CanvasPoint) -> Bool {
    point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
  }

  public func intersects(_ other: CanvasRect) -> Bool {
    minX < other.maxX && maxX > other.minX && minY < other.maxY && maxY > other.minY
  }

  public func union(_ other: CanvasRect) -> CanvasRect {
    if isEmpty { return other }
    if other.isEmpty { return self }
    let minX = min(self.minX, other.minX)
    let minY = min(self.minY, other.minY)
    let maxX = max(self.maxX, other.maxX)
    let maxY = max(self.maxY, other.maxY)
    return CanvasRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
  }

  public func expanded(by margin: Double) -> CanvasRect {
    CanvasRect(
      x: origin.x - margin,
      y: origin.y - margin,
      width: size.width + margin * 2,
      height: size.height + margin * 2
    )
  }
}

public struct CanvasViewport: Equatable, Sendable {
  public var center: CanvasPoint
  public var zoom: Double

  public init(center: CanvasPoint = .zero, zoom: Double = 1) {
    self.center = center
    self.zoom = zoom
  }

  public static let `default` = CanvasViewport(center: .zero, zoom: 1)

  public static let minimumZoom: Double = 0.15
  public static let maximumZoom: Double = 4

  public func clamped() -> CanvasViewport {
    CanvasViewport(
      center: center,
      zoom: min(Self.maximumZoom, max(Self.minimumZoom, zoom))
    )
  }

  public func visibleWorldRect(viewSize: CanvasSize) -> CanvasRect {
    let width = viewSize.width / zoom
    let height = viewSize.height / zoom
    return CanvasRect(
      x: center.x - width / 2,
      y: center.y - height / 2,
      width: width,
      height: height
    )
  }
}
