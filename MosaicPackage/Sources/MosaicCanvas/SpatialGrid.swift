import MosaicCore

public struct SpatialGrid: Sendable {
  public var cellSize: Double

  public init(cellSize: Double = 512) {
    self.cellSize = max(64, cellSize)
  }

  public func cellKey(for point: CanvasPoint) -> CellKey {
    CellKey(
      x: Int((point.x / cellSize).rounded(.down)),
      y: Int((point.y / cellSize).rounded(.down))
    )
  }

  public func cellKeys(covering rect: CanvasRect) -> [CellKey] {
    guard !rect.isEmpty else { return [] }

    let minKey = cellKey(for: CanvasPoint(x: rect.minX, y: rect.minY))
    let maxKey = cellKey(
      for: CanvasPoint(x: max(rect.minX, rect.maxX - 0.000_1), y: max(rect.minY, rect.maxY - 0.000_1))
    )

    var keys: [CellKey] = []
    keys.reserveCapacity((maxKey.x - minKey.x + 1) * (maxKey.y - minKey.y + 1))
    for x in minKey.x...maxKey.x {
      for y in minKey.y...maxKey.y {
        keys.append(CellKey(x: x, y: y))
      }
    }
    return keys
  }

  public func index(nodes: [CanvasNode]) -> Index {
    var buckets: [CellKey: [CanvasNodeID]] = [:]
    var frames: [CanvasNodeID: CanvasRect] = [:]
    buckets.reserveCapacity(nodes.count)
    frames.reserveCapacity(nodes.count)

    for node in nodes {
      frames[node.id] = node.frame
      for key in cellKeys(covering: node.frame) {
        buckets[key, default: []].append(node.id)
      }
    }

    return Index(buckets: buckets, frames: frames)
  }

  public struct CellKey: Hashable, Sendable {
    public var x: Int
    public var y: Int

    public init(x: Int, y: Int) {
      self.x = x
      self.y = y
    }
  }

  public struct Index: Sendable {
    public var buckets: [CellKey: [CanvasNodeID]]
    public var frames: [CanvasNodeID: CanvasRect]

    public init(
      buckets: [CellKey: [CanvasNodeID]] = [:],
      frames: [CanvasNodeID: CanvasRect] = [:]
    ) {
      self.buckets = buckets
      self.frames = frames
    }

    public func nodeIDs(intersecting query: CanvasRect, grid: SpatialGrid) -> Set<CanvasNodeID> {
      var ids = Set<CanvasNodeID>()
      for key in grid.cellKeys(covering: query) {
        guard let bucket = buckets[key] else { continue }
        for id in bucket {
          if let frame = frames[id], frame.intersects(query) {
            ids.insert(id)
          }
        }
      }
      return ids
    }
  }
}
