import Foundation
import MosaicGeometry

/// How a workspace arranges the tiles inside it.
///
/// Everything except `freeform` is a grid; the cases differ only in how many
/// columns and rows. A tile dropped into the region snaps to a slot.
public enum WorkspaceLayout: String, Equatable, Sendable, CaseIterable, Codable {
  case freeform
  case fill
  case halves
  case halvesVertical
  case thirds
  case thirdsVertical
  case quadrants
  case grid3x2
  case grid2x3
  case grid3x3

  public var title: String {
    switch self {
    case .freeform: "Freeform"
    case .fill: "Fill"
    case .halves: "Halves"
    case .halvesVertical: "Halves (vertical)"
    case .thirds: "Thirds"
    case .thirdsVertical: "Thirds (vertical)"
    case .quadrants: "Quadrants"
    case .grid3x2: "Grid 3×2"
    case .grid2x3: "Grid 2×3"
    case .grid3x3: "Grid 3×3"
    }
  }

  public var systemImage: String {
    switch self {
    case .freeform: "square.dashed"
    case .fill: "rectangle.fill"
    default: "square.grid.2x2"
    }
  }

  /// Columns × rows, or nil for freeform, which imposes nothing.
  public var grid: (columns: Int, rows: Int)? {
    switch self {
    case .freeform: nil
    case .fill: (1, 1)
    case .halves: (2, 1)
    case .halvesVertical: (1, 2)
    case .thirds: (3, 1)
    case .thirdsVertical: (1, 3)
    case .quadrants: (2, 2)
    case .grid3x2: (3, 2)
    case .grid2x3: (2, 3)
    case .grid3x3: (3, 3)
    }
  }

  public var slotCount: Int {
    guard let grid else { return 0 }
    return grid.columns * grid.rows
  }

  /// Strip at the top of a region, left clear for its name. Slots start below
  /// it, and the canvas uses the same band as the region's drag handle — what
  /// you grab is exactly the part no tile can occupy.
  public static let titleInset: Double = 34

  /// Slot rectangles in reading order, inset from the region's edges.
  ///
  /// - Parameter titleInset: room left at the top for the region's name.
  public func slots(
    in frame: CanvasRect,
    padding: Double = 12,
    gutter: Double = 12,
    titleInset: Double = WorkspaceLayout.titleInset
  ) -> [CanvasRect] {
    guard let grid else { return [] }

    let contentX = frame.minX + padding
    let contentY = frame.minY + padding + titleInset
    let contentWidth = frame.width - padding * 2
    let contentHeight = frame.height - padding * 2 - titleInset
    guard contentWidth > 0, contentHeight > 0 else { return [] }

    let columns = Double(grid.columns)
    let rows = Double(grid.rows)
    let slotWidth = (contentWidth - gutter * (columns - 1)) / columns
    let slotHeight = (contentHeight - gutter * (rows - 1)) / rows
    guard slotWidth > 0, slotHeight > 0 else { return [] }

    return (0..<grid.rows).flatMap { row in
      (0..<grid.columns).map { column in
        CanvasRect(
          x: contentX + Double(column) * (slotWidth + gutter),
          y: contentY + Double(row) * (slotHeight + gutter),
          width: slotWidth,
          height: slotHeight
        )
      }
    }
  }

  /// The slot a tile should take when it lands in the region.
  ///
  /// Prefers the slot nearest where it was dropped, then falls back to any slot
  /// no other tile already occupies, so dropping into a busy region doesn't
  /// silently stack tiles.
  public func slot(
    forDropAt tileFrame: CanvasRect,
    in frame: CanvasRect,
    occupied: [CanvasRect],
    padding: Double = 12,
    gutter: Double = 12,
    titleInset: Double = WorkspaceLayout.titleInset
  ) -> CanvasRect? {
    let all = slots(
      in: frame,
      padding: padding,
      gutter: gutter,
      titleInset: titleInset
    )
    guard !all.isEmpty else { return nil }

    func distance(_ slot: CanvasRect) -> Double {
      let dx = slot.center.x - tileFrame.center.x
      let dy = slot.center.y - tileFrame.center.y
      return dx * dx + dy * dy
    }

    let free = all.filter { slot in
      !occupied.contains { $0.center.distanceSquared(to: slot.center) < 1 }
    }
    let candidates = free.isEmpty ? all : free
    return candidates.min { distance($0) < distance($1) }
  }

  public static func filling(tileCount: Int) -> WorkspaceLayout {
    switch tileCount {
    case ...1: .fill
    case 2: .halves
    case 3: .thirds
    case 4: .quadrants
    case 5, 6: .grid3x2
    default: .grid3x3
    }
  }

  public func adopting(occupied: Int, incoming: Int) -> WorkspaceLayout {
    guard self == .fill, occupied + incoming > 1 else { return self }
    return .filling(tileCount: occupied + incoming)
  }
}

extension CanvasPoint {
  public func distanceSquared(to other: CanvasPoint) -> Double {
    let dx = x - other.x
    let dy = y - other.y
    return dx * dx + dy * dy
  }
}
