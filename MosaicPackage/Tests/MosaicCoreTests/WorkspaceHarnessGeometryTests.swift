import Foundation
import Testing

@testable import MosaicCore

struct WorkspaceHarnessGeometryTests {
  private let workspaceID = UUID(uuidString: "00000000-0000-4000-8000-000000000101")!

  private func workspace(anchor: CanvasPoint? = CanvasPoint(x: 0, y: 0)) -> CanvasWorkspace {
    CanvasWorkspace(id: workspaceID, name: "Project", anchor: anchor, accent: .teal)
  }

  private func node(
    _ id: Int,
    frame: CanvasRect = CanvasRect(x: 160, y: -40, width: 120, height: 80),
    workspaceID: UUID? = UUID(uuidString: "00000000-0000-4000-8000-000000000101")
  ) -> CanvasNode {
    CanvasNode(
      id: CanvasNodeID(rawValue: UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", id))!),
      kind: .note,
      title: "Tile \(id)",
      frame: frame,
      workspaceID: workspaceID
    )
  }

  @Test
  func resolverUsesOnlyAnchoredExplicitMembers() {
    let orphanWorkspaceID = UUID(uuidString: "00000000-0000-4000-8000-000000000102")!
    let scene = WorkspaceHarnessGeometry.resolve(
      workspaces: [workspace(), workspace(anchor: nil)],
      nodes: [
        node(1),
        node(2, workspaceID: nil),
        node(3, workspaceID: orphanWorkspaceID),
        node(4, frame: .zero),
      ]
    )

    #expect(scene.hubs.map(\.id) == [workspaceID])
    #expect(scene.wires.count == 1)
    #expect(scene.wires.first?.nodeID == node(1).id)
    #expect(scene.portEdges.count == 1)
    #expect(scene.workspaceBounds[workspaceID] != nil)
  }

  @Test
  func bezierBoundsIncludeInteriorExtrema() {
    let curve = CubicBezier(
      start: CanvasPoint(x: 0, y: 0),
      control1: CanvasPoint(x: 100, y: 200),
      control2: CanvasPoint(x: 100, y: -200),
      end: CanvasPoint(x: 0, y: 0)
    )
    let bounds = curve.bounds
    #expect(bounds.minX == 0)
    #expect(bounds.maxX == 75)
    #expect(bounds.minY < -57)
    #expect(bounds.maxY > 57)
  }

  @Test
  func visibilityKeepsWaitingRelationsAndOverviewHubs() {
    let regular = node(
      1,
      frame: CanvasRect(x: 140, y: -40, width: 120, height: 80)
    )
    let tiny = node(
      2,
      frame: CanvasRect(x: 140, y: 80, width: 40, height: 30)
    )
    let scene = WorkspaceHarnessGeometry.resolve(
      workspaces: [workspace()],
      nodes: [regular, tiny]
    )
    let viewport = CanvasViewport(center: .zero, zoom: 1)
    let size = CanvasSize(width: 800, height: 600)

    let normal = WorkspaceHarnessGeometry.visible(
      in: scene,
      nodes: [regular, tiny],
      viewport: viewport,
      viewSize: size
    )
    #expect(normal.wires.map(\.nodeID) == [regular.id])
    #expect(normal.tiers[tiny.id] == .thumbnail)

    let zoomedOut = WorkspaceHarnessGeometry.visible(
      in: scene,
      nodes: [regular, tiny],
      viewport: CanvasViewport(center: .zero, zoom: 0.15),
      viewSize: size,
      waitingNodeIDs: [regular.id]
    )
    #expect(zoomedOut.wires.map(\.nodeID) == [regular.id])

    let overview = WorkspaceHarnessGeometry.visible(
      in: scene,
      nodes: [regular, tiny],
      viewport: viewport,
      viewSize: size,
      waitingNodeIDs: [tiny.id],
      isOverviewing: true
    )
    #expect(overview.hubIDs == [workspaceID])
    #expect(overview.wires.map(\.nodeID) == [tiny.id])
  }

  @Test
  func hubCullingUsesMeasuredPillWidthAtMinimumAndMaximumZoom() {
    let size = CanvasSize(width: 800, height: 600)

    let minimumViewport = CanvasViewport(
      center: .zero,
      zoom: CanvasViewport.minimumZoom
    ).clamped()
    let minimumCull = minimumViewport.visibleWorldRect(viewSize: size).expanded(by: 64)
    // This anchor is outside the fixed 168-world-unit fallback frame, but the
    // real 360-point pill still reaches the expanded viewport at minimum zoom.
    let minimumAnchor = CanvasPoint(
      x: minimumCull.maxX + Hub.defaultSize.width / 2 + 1,
      y: 0
    )
    let minimumWorkspace = CanvasWorkspace(
      id: workspaceID,
      name: "A very long workspace label",
      anchor: minimumAnchor,
      accent: .orange
    )
    let minimumScene = WorkspaceHarnessGeometry.resolve(
      workspaces: [minimumWorkspace],
      nodes: []
    )
    let minimumVisibility = WorkspaceHarnessGeometry.visible(
      in: minimumScene,
      viewport: minimumViewport,
      viewSize: size,
      hubWidths: [workspaceID: 360]
    )
    #expect(minimumVisibility.hubIDs == [workspaceID])

    let maximumViewport = CanvasViewport(
      center: .zero,
      zoom: CanvasViewport.maximumZoom
    ).clamped()
    let maximumCull = maximumViewport.visibleWorldRect(viewSize: size).expanded(by: 64)
    // At maximum zoom the measured minimum pill is only 21 world units wide;
    // a fixed 168-world-unit hub would incorrectly keep this one alive.
    let maximumAnchor = CanvasPoint(x: maximumCull.maxX + 30, y: 0)
    let maximumWorkspace = CanvasWorkspace(
      id: workspaceID,
      name: "A",
      anchor: maximumAnchor,
      accent: .teal
    )
    let maximumScene = WorkspaceHarnessGeometry.resolve(
      workspaces: [maximumWorkspace],
      nodes: []
    )
    let maximumVisibility = WorkspaceHarnessGeometry.visible(
      in: maximumScene,
      viewport: maximumViewport,
      viewSize: size,
      hubWidths: [workspaceID: 84]
    )
    #expect(maximumVisibility.hubs.isEmpty)
  }
}
