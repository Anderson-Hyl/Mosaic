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
  func vacantPortIsLastOnFrontEdgeAndOmittedFromMemberIDs() throws {
    let a = node(1, frame: CanvasRect(x: 200, y: -80, width: 40, height: 40))
    let b = node(2, frame: CanvasRect(x: 200, y: 40, width: 40, height: 40))
    let scene = WorkspaceHarnessGeometry.resolve(
      workspaces: [workspace()],
      nodes: [a, b]
    )
    let layout = try #require(scene.expandedLayouts[workspaceID])
    #expect(layout.frontEdge == .right)
    #expect(layout.memberIDs == [a.id, b.id])
    #expect(layout.ports.map(\.nodeID) == [a.id, b.id])
    #expect(Set(layout.ports.map(\.edge)) == [.right])
    #expect(layout.vacantPort.edge == .right)
    #expect(layout.vacantPort.point.y > layout.ports.map(\.point.y).max()!)
    #expect(layout.frame.height >= ExpandedWorkspaceLayout.minimumSize.height)
    let slotCount = 3.0
    let expectedHeight = max(
      ExpandedWorkspaceLayout.minimumSize.height,
      slotCount * ExpandedWorkspaceLayout.portPitch + 2 * ExpandedWorkspaceLayout.portLaneInset
    )
    #expect(layout.frame.height == expectedHeight)

    let empty = WorkspaceHarnessGeometry.resolve(workspaces: [workspace()], nodes: [])
    let emptyLayout = try #require(empty.expandedLayouts[workspaceID])
    #expect(emptyLayout.ports.isEmpty)
    #expect(emptyLayout.memberIDs.isEmpty)
    #expect(emptyLayout.vacantPort.edge == .right)
    #expect(emptyLayout.vacantPort.point == CanvasPoint(x: emptyLayout.frame.maxX, y: emptyLayout.frame.midY))
    #expect(emptyLayout.frame.size == ExpandedWorkspaceLayout.minimumSize)
  }

  @Test
  func expandedCurveKeepsAxisAlignedHandlesOnFacingEdge() throws {
    let member = node(7, frame: CanvasRect(x: 220, y: -20, width: 80, height: 60))
    let scene = WorkspaceHarnessGeometry.resolve(workspaces: [workspace()], nodes: [member])
    let connection = ConnectionID(workspaceID: workspaceID, nodeID: member.id)
    let wire = try #require(scene.expandedWires[connection])
    #expect(wire.curve.control1.y == wire.curve.start.y)
    #expect(wire.curve.control2.y == wire.curve.end.y)
    #expect(wire.hubPoint.x == scene.expandedLayouts[workspaceID]?.frame.maxX)
    #expect(wire.tilePoint.y == member.frame.minY + ExpandedWorkspaceLayout.tileTitlePortInset)
  }

  @Test
  func nextFrontColumnFrameIsDeterministicAndCollisionFree() throws {
    let member = node(1, frame: CanvasRect(x: 136, y: -40, width: 120, height: 80))
    let scene = WorkspaceHarnessGeometry.resolve(workspaces: [workspace()], nodes: [member])
    let layout = try #require(scene.expandedLayouts[workspaceID])
    let size = CanvasSize(width: 120, height: 80)
    let first = WorkspaceHarnessGeometry.nextFrontColumnFrame(
      layout: layout,
      anchor: .zero,
      members: [member],
      size: size,
      gap: 16
    )
    #expect(first.minX == layout.frame.maxX + ExpandedWorkspaceLayout.frontColumnGutter)
    #expect(first.minY == member.frame.maxY + 16)
    #expect(!first.intersects(member.frame))

    let again = WorkspaceHarnessGeometry.nextFrontColumnFrame(
      layout: layout,
      anchor: .zero,
      members: [member],
      size: size,
      gap: 16
    )
    #expect(again == first)

    let blocked = WorkspaceHarnessGeometry.nextFrontColumnFrame(
      layout: layout,
      anchor: .zero,
      members: [
        member,
        node(2, frame: first, workspaceID: workspaceID),
      ],
      size: size,
      gap: 16
    )
    #expect(!blocked.intersects(first))
    #expect(!blocked.intersects(member.frame))
    #expect(blocked.minX == first.minX)
    #expect(blocked.minY > first.maxY)
  }

  @Test
  func bezierDistanceFindsClosestPointOnCurve() {
    let curve = CubicBezier(
      start: CanvasPoint(x: 0, y: 0),
      control1: CanvasPoint(x: 0, y: 0),
      control2: CanvasPoint(x: 100, y: 0),
      end: CanvasPoint(x: 100, y: 0)
    )
    let hit = curve.closestPoint(to: CanvasPoint(x: 50, y: 8))
    #expect(abs(hit.point.x - 50) < 1)
    #expect(abs(hit.point.y) < 0.01)
    #expect(abs(hit.distance - 8) < 0.1)
    #expect(curve.distance(to: CanvasPoint(x: 50, y: 8)) == hit.distance)
  }

  @Test
  func tilePortEdgeRetainsHysteresisWhileCandidateDrags() {
    let rect = CanvasRect(x: 100, y: 100, width: 40, height: 40)
    let first = WorkspaceHarnessGeometry.tilePortEdge(
      for: rect,
      anchor: .zero,
      previous: nil
    )
    #expect(first == .left || first == .top)
    let retained = WorkspaceHarnessGeometry.tilePortEdge(
      for: rect,
      anchor: .zero,
      previous: first
    )
    #expect(retained == first)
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
