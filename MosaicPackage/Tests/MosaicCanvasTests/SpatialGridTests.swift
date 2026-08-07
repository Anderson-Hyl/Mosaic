import MosaicCore
import Testing
@testable import MosaicCanvas

@Test
func spatialIndexReturnsOnlyIntersectingNodes() {
  let nodes = [
    CanvasNode(
      title: "A",
      frame: CanvasRect(x: 0, y: 0, width: 100, height: 100)
    ),
    CanvasNode(
      title: "B",
      frame: CanvasRect(x: 1000, y: 1000, width: 100, height: 100)
    ),
    CanvasNode(
      title: "C",
      frame: CanvasRect(x: 80, y: 80, width: 50, height: 50)
    ),
  ]

  let grid = SpatialGrid(cellSize: 256)
  let index = grid.index(nodes: nodes)
  let hits = index.nodeIDs(
    intersecting: CanvasRect(x: -10, y: -10, width: 150, height: 150),
    grid: grid
  )

  #expect(hits.contains(nodes[0].id))
  #expect(hits.contains(nodes[2].id))
  #expect(!hits.contains(nodes[1].id))
}

@Test
func renderTierPrefersLiveForSelection() {
  let node = CanvasNode(
    title: "Note",
    frame: CanvasRect(x: 0, y: 0, width: 200, height: 120)
  )
  let tier = NodeRenderTierResolver.tier(
    for: node,
    viewport: CanvasViewport(center: .zero, zoom: 1),
    isSelected: true,
    isFocused: false
  )
  #expect(tier == .live)
}

@Test
func renderTierUsesThumbnailWhenZoomedOut() {
  let node = CanvasNode(
    title: "Note",
    frame: CanvasRect(x: 0, y: 0, width: 200, height: 120)
  )
  let tier = NodeRenderTierResolver.tier(
    for: node,
    viewport: CanvasViewport(center: .zero, zoom: 0.2),
    isSelected: false,
    isFocused: false
  )
  #expect(tier == .thumbnail)
}
