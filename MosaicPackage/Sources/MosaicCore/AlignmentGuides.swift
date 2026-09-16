import Foundation
import MosaicGeometry

public struct AlignmentGuide: Equatable, Sendable {
  public enum Axis: Equatable, Sendable {
    case vertical
    case horizontal
  }

  public var axis: Axis
  public var position: Double
  public var extentMin: Double
  public var extentMax: Double

  public init(axis: Axis, position: Double, extentMin: Double, extentMax: Double) {
    self.axis = axis
    self.position = position
    self.extentMin = min(extentMin, extentMax)
    self.extentMax = max(extentMin, extentMax)
  }
}

public struct AlignmentMatch: Equatable, Sendable {
  public var origin: CanvasPoint
  public var guides: [AlignmentGuide]

  public init(origin: CanvasPoint, guides: [AlignmentGuide] = []) {
    self.origin = origin
    self.guides = guides
  }
}

public enum AlignmentGuides {
  public static let defaultThreshold: Double = 6

  public static func match(
    moving: CanvasRect,
    against others: [CanvasRect],
    threshold: Double = defaultThreshold
  ) -> AlignmentMatch {
    let targets = others.filter { !$0.isEmpty }
    guard !moving.isEmpty, !targets.isEmpty else {
      return AlignmentMatch(origin: moving.origin)
    }

    let vertical = best(
      movingEdges: [moving.minX, moving.midX, moving.maxX],
      otherEdges: targets.flatMap { [$0.minX, $0.midX, $0.maxX] },
      threshold: threshold
    )
    let horizontal = best(
      movingEdges: [moving.minY, moving.midY, moving.maxY],
      otherEdges: targets.flatMap { [$0.minY, $0.midY, $0.maxY] },
      threshold: threshold
    )

    var origin = moving.origin
    if let vertical { origin.x += vertical.delta }
    if let horizontal { origin.y += horizontal.delta }
    let snapped = CanvasRect(origin: origin, size: moving.size)

    var guides: [AlignmentGuide] = []
    if let vertical {
      let span = extent(
        moving: snapped,
        others: targets,
        axis: .vertical,
        position: vertical.position
      )
      guides.append(
        AlignmentGuide(
          axis: .vertical,
          position: vertical.position,
          extentMin: span.min,
          extentMax: span.max
        )
      )
    }
    if let horizontal {
      let span = extent(
        moving: snapped,
        others: targets,
        axis: .horizontal,
        position: horizontal.position
      )
      guides.append(
        AlignmentGuide(
          axis: .horizontal,
          position: horizontal.position,
          extentMin: span.min,
          extentMax: span.max
        )
      )
    }
    return AlignmentMatch(origin: origin, guides: guides)
  }

  private struct Candidate {
    var delta: Double
    var position: Double
  }

  private static func best(
    movingEdges: [Double],
    otherEdges: [Double],
    threshold: Double
  ) -> Candidate? {
    var winner: Candidate?
    var winnerAbs = threshold
    for moving in movingEdges {
      for other in otherEdges {
        let delta = other - moving
        let distance = abs(delta)
        if distance <= winnerAbs {
          winner = Candidate(delta: delta, position: other)
          winnerAbs = distance
        }
      }
    }
    return winner
  }

  private static func extent(
    moving: CanvasRect,
    others: [CanvasRect],
    axis: AlignmentGuide.Axis,
    position: Double
  ) -> (min: Double, max: Double) {
    let slop = 0.51
    func edges(_ rect: CanvasRect) -> [Double] {
      switch axis {
      case .vertical: [rect.minX, rect.midX, rect.maxX]
      case .horizontal: [rect.minY, rect.midY, rect.maxY]
      }
    }
    func span(_ rect: CanvasRect) -> (Double, Double) {
      switch axis {
      case .vertical: (rect.minY, rect.maxY)
      case .horizontal: (rect.minX, rect.maxX)
      }
    }
    var low = span(moving).0
    var high = span(moving).1
    for other in others where edges(other).contains(where: { abs($0 - position) <= slop }) {
      let next = span(other)
      low = min(low, next.0)
      high = max(high, next.1)
    }
    return (low, high)
  }
}
