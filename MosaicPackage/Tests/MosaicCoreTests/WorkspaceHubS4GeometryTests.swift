import Foundation
import Testing

@testable import MosaicCore

struct WorkspaceHubS4GeometryTests {
  private let workspaceID = UUID(uuidString: "00000000-0000-4000-8000-000000000401")!
  private let otherWorkspaceID = UUID(uuidString: "00000000-0000-4000-8000-000000000402")!

  private func node(
    _ suffix: Int,
    frame: CanvasRect,
    workspaceID: UUID? = UUID(uuidString: "00000000-0000-4000-8000-000000000401")!
  ) -> CanvasNode {
    CanvasNode(
      id: CanvasNodeID(
        rawValue: UUID(
          uuidString: String(format: "00000000-0000-4000-8000-%012d", suffix)
        )!
      ),
      kind: .note,
      title: "Tile \(suffix)",
      frame: frame,
      workspaceID: workspaceID
    )
  }

  private func workspace(
    id: UUID? = nil,
    anchor: CanvasPoint? = .zero,
    isFolded: Bool = false
  ) -> CanvasWorkspace {
    CanvasWorkspace(
      id: id ?? workspaceID,
      name: "Workspace",
      anchor: anchor,
      accent: .teal,
      isFolded: isFolded
    )
  }

  @Test
  func canonicalBoundsUseExpandedHubAndOnlyCompleteExplicitMembers() throws {
    let explicit = node(
      1,
      frame: CanvasRect(x: 200, y: -30, width: 100, height: 60)
    )
    let overlappingFree = node(
      2,
      frame: CanvasRect(x: -500, y: -500, width: 1_000, height: 1_000),
      workspaceID: nil
    )
    let orphan = node(
      3,
      frame: CanvasRect(x: -800, y: 0, width: 100, height: 100),
      workspaceID: otherWorkspaceID
    )
    let incomplete = node(4, frame: .zero)
    let scene = WorkspaceHarnessGeometry.resolve(
      workspaces: [workspace()],
      nodes: [overlappingFree, orphan, incomplete, explicit]
    )

    let layout = try #require(scene.expandedLayouts[workspaceID])
    #expect(layout.frame == CanvasRect(x: -120, y: -75, width: 240, height: 150))
    #expect(scene.workspaceBounds[workspaceID] == layout.frame.union(explicit.frame))
    #expect(scene.hubs.first?.memberIDs == [explicit.id])
  }

  @Test
  func emptyAnchoredWorkspaceHasStableMinimumBoundsIndependentOfCameraAndFold() {
    let anchor = CanvasPoint(x: 75, y: -25)
    let unfolded = WorkspaceHarnessGeometry.resolve(
      workspaces: [workspace(anchor: anchor)],
      nodes: []
    )
    let folded = WorkspaceHarnessGeometry.resolve(
      workspaces: [workspace(anchor: anchor, isFolded: true)],
      nodes: []
    )
    let expected = CanvasRect(x: -45, y: -100, width: 240, height: 150)
    #expect(unfolded.workspaceBounds[workspaceID] == expected)
    #expect(folded.workspaceBounds[workspaceID] == expected)
    #expect(Hub.defaultSize == CanvasSize(width: 168, height: 28))
    #expect(ExpandedWorkspaceLayout.portPitch == 20)
    #expect(ExpandedWorkspaceLayout.minimumSize == CanvasSize(width: 240, height: 150))
  }

  @Test
  func invalidAndDuplicateWorkspaceTargetsAreRejectedWithoutCrashing() {
    let invalid = workspace(anchor: CanvasPoint(x: .nan, y: 0))
    let duplicate = workspace(anchor: CanvasPoint(x: 300, y: 300))
    let scene = WorkspaceHarnessGeometry.resolve(
      workspaces: [workspace(), duplicate, invalid],
      nodes: []
    )
    #expect(scene.hubs.count == 1)
    #expect(scene.workspaceBounds.count == 1)
  }

  @Test
  func combUsesActualSidePortsAndStableFrontOrder() throws {
    let rightLow = node(10, frame: CanvasRect(x: 200, y: -100, width: 40, height: 40))
    let rightHigh = node(11, frame: CanvasRect(x: 200, y: 80, width: 40, height: 40))
    let wouldBeTop = node(15, frame: CanvasRect(x: 200, y: -400, width: 40, height: 40))
    let bottom = node(12, frame: CanvasRect(x: -20, y: 220, width: 40, height: 40))
    let left = node(13, frame: CanvasRect(x: -240, y: -20, width: 40, height: 40))
    let top = node(14, frame: CanvasRect(x: -20, y: -260, width: 40, height: 40))
    let column = [wouldBeTop, rightLow, rightHigh]
    let surround = [top, left, rightHigh, bottom, rightLow]

    let columnScene = WorkspaceHarnessGeometry.resolve(workspaces: [workspace()], nodes: column)
    let columnLayout = try #require(columnScene.expandedLayouts[workspaceID])
    #expect(columnLayout.frontEdge == .right)
    #expect(Set(columnLayout.ports.map(\.edge)) == [.right, .top])
    #expect(columnLayout.vacantPort.edge == .right)
    #expect(columnLayout.ports.filter { $0.edge == .right }.allSatisfy {
      $0.point.x == columnLayout.frame.maxX
    })
    #expect(columnLayout.ports.first { $0.edge == .top }?.point.y == columnLayout.frame.minY)
    #expect(columnLayout.vacantPort.point.x == columnLayout.frame.maxX)
    #expect(columnLayout.ports.map(\.nodeID) == [rightLow.id, rightHigh.id, wouldBeTop.id])
    let frontPorts = columnLayout.ports.filter { $0.edge == columnLayout.frontEdge }
    #expect(frontPorts.map(\.nodeID) == [rightLow.id, rightHigh.id])
    #expect(columnLayout.vacantPort.point.y > frontPorts.map(\.point.y).max()!)

    let surroundScene = WorkspaceHarnessGeometry.resolve(workspaces: [workspace()], nodes: surround)
    let surroundLayout = try #require(surroundScene.expandedLayouts[workspaceID])
    #expect(surroundLayout.frontEdge == .right)
    #expect(Set(surroundLayout.ports.map(\.edge)) == [.right, .bottom, .left, .top])
    #expect(surroundLayout.vacantPort.edge == .right)
    #expect(surroundLayout.ports.map(\.orderIndex) == Array(0..<5))
    #expect(surroundLayout.ports.map(\.nodeID) == [rightLow.id, rightHigh.id, bottom.id, left.id, top.id])
    #expect(surroundLayout.vacantPort.point.y > surroundLayout.ports.filter {
      $0.edge == .right
    }.map(\.point.y).max()!)

    let below = [
      node(21, frame: CanvasRect(x: -40, y: 220, width: 40, height: 40)),
      node(22, frame: CanvasRect(x: 40, y: 260, width: 40, height: 40)),
    ]
    let belowLayout = try #require(
      WorkspaceHarnessGeometry.resolve(workspaces: [workspace()], nodes: below)
        .expandedLayouts[workspaceID]
    )
    #expect(belowLayout.frontEdge == .bottom)
    #expect(Set(belowLayout.ports.map(\.edge)) == [.bottom])
    #expect(belowLayout.vacantPort.edge == .bottom)

    let shuffled = WorkspaceHarnessGeometry.resolve(
      workspaces: [workspace()],
      nodes: column.reversed()
    )
    #expect(shuffled.expandedLayouts[workspaceID]?.ports == columnLayout.ports)
  }

  @Test
  func frontEdgeTieRetainsPreviousAndExpandedCurveIsAxisAligned() throws {
    let right = node(30, frame: CanvasRect(x: 200, y: -20, width: 40, height: 40))
    let bottom = node(31, frame: CanvasRect(x: -20, y: 200, width: 40, height: 40))
    let tied = [right, bottom]
    let retained = WorkspaceHarnessGeometry.resolve(
      workspaces: [workspace()],
      nodes: tied,
      previousFrontEdges: [workspaceID: .bottom]
    )
    let retainedLayout = try #require(retained.expandedLayouts[workspaceID])
    #expect(retainedLayout.frontEdge == .bottom)
    #expect(Set(retainedLayout.ports.map(\.edge)) == [.bottom, .right])

    let rightOnly = node(20, frame: CanvasRect(x: 100, y: 100, width: 40, height: 40))
    let connection = ConnectionID(workspaceID: workspaceID, nodeID: rightOnly.id)
    let first = WorkspaceHarnessGeometry.resolve(workspaces: [workspace()], nodes: [rightOnly])
    let layout = try #require(first.expandedLayouts[workspaceID])
    #expect(layout.ports.first?.edge == .right)
    let wire = try #require(first.expandedWires[connection])
    #expect(wire.curve.control1.y == wire.curve.start.y)
    #expect(wire.curve.control2.y == wire.curve.end.y)
    let firstTileEdge = try #require(first.portEdges[connection])
    #expect(
      wire.tilePoint
        == WorkspaceHarnessGeometry.tileConnectionPoint(edge: firstTileEdge, frame: rightOnly.frame)
    )
    let hysteresis = WorkspaceHarnessGeometry.resolve(
      workspaces: [workspace()],
      nodes: [rightOnly],
      previousPortEdges: [connection: firstTileEdge]
    )
    #expect(hysteresis.portEdges[connection] == firstTileEdge)
    #expect(hysteresis.wires[0].curve.start != hysteresis.expandedWires[connection]?.curve.start)
  }

  @Test
  func frontEdgeHysteresisCrossesMemberMidlineOnlyAfterQuarterTile() throws {
    let member = node(35, frame: CanvasRect(x: 100, y: -20, width: 40, height: 40))
    let first = WorkspaceHarnessGeometry.resolve(
      workspaces: [workspace(anchor: .zero)],
      nodes: [member]
    )
    let firstLayout = try #require(first.expandedLayouts[workspaceID])
    #expect(firstLayout.frontEdge == .right)

    let insideHysteresis = WorkspaceHarnessGeometry.resolve(
      workspaces: [workspace(anchor: CanvasPoint(x: 125, y: 0))],
      nodes: [member],
      previousFrontEdges: [workspaceID: .right]
    )
    #expect(insideHysteresis.expandedLayouts[workspaceID]?.frontEdge == .right)

    let crossed = WorkspaceHarnessGeometry.resolve(
      workspaces: [workspace(anchor: CanvasPoint(x: 131, y: 0))],
      nodes: [member],
      previousFrontEdges: [workspaceID: .right]
    )
    #expect(crossed.expandedLayouts[workspaceID]?.frontEdge == .left)

    let returningInside = WorkspaceHarnessGeometry.resolve(
      workspaces: [workspace(anchor: CanvasPoint(x: 125, y: 0))],
      nodes: [member],
      previousFrontEdges: [workspaceID: .left]
    )
    #expect(returningInside.expandedLayouts[workspaceID]?.frontEdge == .left)
  }

  @Test
  func expandedFrameGrowsForActualSideSlotsWithoutMovingMembers() throws {
    let rightMembers = (0..<5).map { index in
      node(
        60 + index,
        frame: CanvasRect(x: 300, y: Double(index) * 140 - 260, width: 120, height: 120)
      )
    }
    let topMember = node(70, frame: CanvasRect(x: -40, y: -300, width: 80, height: 80))
    let scene = WorkspaceHarnessGeometry.resolve(
      workspaces: [workspace()],
      nodes: rightMembers + [topMember]
    )
    let layout = try #require(scene.expandedLayouts[workspaceID])
    #expect(layout.frontEdge == .right)
    #expect(layout.frame.width == ExpandedWorkspaceLayout.minimumSize.width)
    #expect(layout.frame.height == 180)
    #expect(Set(layout.ports.map(\.edge)) == [.right, .top])
    #expect(rightMembers.allSatisfy { !$0.frame.intersects(layout.frame) })
    #expect(!topMember.frame.intersects(layout.frame))
    #expect(layout.vacantPort.edge == .right)
    #expect(layout.ports.filter { $0.edge == .right }.map(\.nodeID)
      == rightMembers.map(\.id))
  }

  @Test
  func expandedPresentationUsesExistingThumbnailResolverThresholds() {
    let frame = CanvasRect(x: -120, y: -75, width: 240, height: 150)
    #expect(
      WorkspaceHubProjection.isThumbnail(
        expandedFrame: frame,
        viewport: CanvasViewport(center: .zero, zoom: 0.25)
      )
    )
    #expect(
      WorkspaceHubProjection.isThumbnail(
        expandedFrame: frame,
        viewport: CanvasViewport(center: .zero, zoom: 0.28)
      )
    )
    #expect(
      !WorkspaceHubProjection.isThumbnail(
        expandedFrame: frame,
        viewport: CanvasViewport(center: .zero, zoom: 0.35)
      )
    )
  }

  @Test
  func revealPanIsMinimalOnEverySideAndPreservesZoom() throws {
    let viewport = CanvasViewport(center: .zero, zoom: 1)
    let viewSize = CanvasSize(width: 400, height: 300)
    let cases: [(CanvasRect, CanvasPoint)] = [
      (CanvasRect(x: -210, y: -10, width: 40, height: 20), CanvasPoint(x: -34, y: 0)),
      (CanvasRect(x: 170, y: -10, width: 40, height: 20), CanvasPoint(x: 34, y: 0)),
      (CanvasRect(x: -10, y: -160, width: 20, height: 40), CanvasPoint(x: 0, y: -34)),
      (CanvasRect(x: -10, y: 120, width: 20, height: 40), CanvasPoint(x: 0, y: 34)),
    ]
    for (frame, expectedCenter) in cases {
      let target = try #require(
        WorkspaceHubProjection.revealViewport(
          for: frame,
          viewport: viewport,
          viewSize: viewSize
        )
      )
      #expect(target.center == expectedCenter)
      #expect(target.zoom == 1)
    }
    #expect(
      WorkspaceHubProjection.revealViewport(
        for: CanvasRect(x: -20, y: -20, width: 40, height: 40),
        viewport: viewport,
        viewSize: viewSize
      ) == nil
    )
    let oversized = try #require(
      WorkspaceHubProjection.revealViewport(
        for: CanvasRect(x: 100, y: -300, width: 500, height: 600),
        viewport: viewport,
        viewSize: viewSize
      )
    )
    #expect(oversized.center == CanvasPoint(x: 350, y: 0))
    #expect(oversized.zoom == 1)
  }

  @Test
  func comfortableContainmentRequiresTheCompleteMemberFrame() {
    let comfortable = CanvasRect(x: -176, y: -126, width: 352, height: 252)
    #expect(
      WorkspaceHubProjection.containsCompleteFrame(
        CanvasRect(x: -176, y: -126, width: 352, height: 252),
        in: comfortable
      )
    )
    #expect(
      !WorkspaceHubProjection.containsCompleteFrame(
        CanvasRect(x: 150, y: -20, width: 40, height: 40),
        in: comfortable
      )
    )
    #expect(
      !WorkspaceHubProjection.containsCompleteFrame(
        CanvasRect(x: -10, y: -10, width: 0, height: 40),
        in: comfortable
      )
    )
  }

  @Test
  func activePillClampCoversEdgesCornersAndZoomDoesNotMutateAnchor() {
    let bounds = CanvasRect(x: 0, y: 0, width: 800, height: 600)
    let pill = CanvasRect(x: -100, y: -40, width: 168, height: 28)
    let clamped = WorkspaceHubProjection.clampScreenPill(pill, into: bounds, inset: 16)
    #expect(clamped == CanvasRect(x: 16, y: 16, width: 168, height: 28))
    let far = WorkspaceHubProjection.clampScreenPill(
      CanvasRect(x: 900, y: 700, width: 168, height: 28),
      into: bounds,
      inset: 16
    )
    #expect(far.maxX == 784)
    #expect(far.maxY == 584)
    let oversized = WorkspaceHubProjection.clampScreenPill(
      CanvasRect(x: -1_000, y: -1_000, width: 900, height: 700),
      into: bounds,
      inset: 16
    )
    #expect(oversized.origin == CanvasPoint(x: -50, y: -50))
  }

  @Test
  func curveViewportExitChoosesHighestCrossingAndHandlesCorners() throws {
    let bounds = CanvasRect(x: 0, y: 0, width: 100, height: 100)
    let through = CubicBezier(
      start: CanvasPoint(x: -50, y: 50),
      control1: CanvasPoint(x: 10, y: 50),
      control2: CanvasPoint(x: 90, y: 50),
      end: CanvasPoint(x: 150, y: 50)
    )
    let exit = try #require(WorkspaceHubProjection.viewportExit(for: through, viewportRect: bounds))
    #expect(exit.edge == .right)
    #expect(abs(exit.point.x - 100) < 0.5)
    #expect(abs(exit.point.y - 50) < 0.5)

    let diagonal = CubicBezier(
      start: CanvasPoint(x: -10, y: -10),
      control1: CanvasPoint(x: 30, y: 30),
      control2: CanvasPoint(x: 70, y: 70),
      end: CanvasPoint(x: 110, y: 110)
    )
    let corner = try #require(
      WorkspaceHubProjection.viewportExit(for: diagonal, viewportRect: bounds)
    )
    #expect(abs(corner.point.x - 100) < 0.5)
    #expect(abs(corner.point.y - 100) < 0.5)

    let outside = CubicBezier(
      start: CanvasPoint(x: -20, y: -20),
      control1: CanvasPoint(x: -30, y: -10),
      control2: CanvasPoint(x: -40, y: 110),
      end: CanvasPoint(x: -20, y: 120)
    )
    #expect(WorkspaceHubProjection.viewportExit(for: outside, viewportRect: bounds) == nil)
  }

  @Test
  func signpostCollisionPriorityIsDeterministic() {
    let oldWaiting = WorkspaceHubProjection.SignpostCandidate(
      workspaceID: workspaceID,
      nodeID: node(30, frame: CanvasRect(x: 0, y: 0, width: 1, height: 1)).id,
      rect: CanvasRect(x: 0, y: 0, width: 40, height: 24),
      crossing: .zero,
      isWaiting: true,
      waitingTimestamp: Date(timeIntervalSince1970: 10)
    )
    let newWaiting = WorkspaceHubProjection.SignpostCandidate(
      workspaceID: otherWorkspaceID,
      nodeID: node(31, frame: CanvasRect(x: 0, y: 0, width: 1, height: 1)).id,
      rect: CanvasRect(x: 10, y: 0, width: 40, height: 24),
      crossing: .zero,
      isWaiting: true,
      waitingTimestamp: Date(timeIntervalSince1970: 20)
    )
    let active = WorkspaceHubProjection.SignpostCandidate(
      workspaceID: workspaceID,
      nodeID: node(32, frame: CanvasRect(x: 0, y: 0, width: 1, height: 1)).id,
      rect: CanvasRect(x: 20, y: 0, width: 40, height: 24),
      crossing: .zero,
      isWaiting: false,
      isActiveExpanded: true
    )
    let resolved = WorkspaceHubProjection.resolveSignposts([active, newWaiting, oldWaiting])
    #expect(resolved == [oldWaiting])
  }

  @Test
  func hiddenPredicateTracksFoldRevealDetachAndDeleteWithoutNodeMutation() {
    let member = node(40, frame: CanvasRect(x: 0, y: 0, width: 100, height: 80))
    let free = node(41, frame: CanvasRect(x: 0, y: 0, width: 100, height: 80), workspaceID: nil)
    let folded = workspace(isFolded: true)
    #expect(
      WorkspaceHubProjection.hiddenMemberIDs(
        workspaces: [folded],
        nodes: [member, free],
        revealedIDs: []
      ) == [member.id]
    )
    #expect(
      WorkspaceHubProjection.hiddenMemberIDs(
        workspaces: [folded],
        nodes: [member, free],
        revealedIDs: [member.id]
      ).isEmpty
    )
    var detached = member
    detached.workspaceID = nil
    #expect(
      WorkspaceHubProjection.hiddenMemberIDs(
        workspaces: [folded],
        nodes: [detached],
        revealedIDs: []
      ).isEmpty
    )
    #expect(
      WorkspaceHubProjection.hiddenMemberIDs(
        workspaces: [],
        nodes: [member],
        revealedIDs: []
      ).isEmpty
    )
  }

  @Test
  func groupedOverviewUsesCardsFreeTilesAndOnlyUnfoldedFootprints() throws {
    let foldedID = otherWorkspaceID
    let unfoldedMember = node(
      50,
      frame: CanvasRect(x: 200, y: 0, width: 100, height: 80)
    )
    let foldedMember = node(
      51,
      frame: CanvasRect(x: 700, y: 0, width: 100, height: 80),
      workspaceID: foldedID
    )
    let free = node(
      52,
      frame: CanvasRect(x: -500, y: 0, width: 100, height: 80),
      workspaceID: nil
    )
    let workspaces = [
      workspace(),
      workspace(id: foldedID, anchor: CanvasPoint(x: 500, y: 0), isFolded: true),
    ]
    let scene = WorkspaceHarnessGeometry.resolve(
      workspaces: workspaces,
      nodes: [foldedMember, free, unfoldedMember]
    )
    let overview = WorkspaceHubProjection.overviewLayout(
      workspaces: workspaces,
      nodes: [foldedMember, free, unfoldedMember],
      expandedLayouts: scene.expandedLayouts
    )
    #expect(overview.cards.map(\.workspaceID) == [workspaceID, foldedID])
    #expect(overview.cards[0].memberIDs == [unfoldedMember.id])
    #expect(overview.cards[0].footprintFrames == [unfoldedMember.frame])
    #expect(overview.cards[1].memberIDs == [foldedMember.id])
    #expect(overview.cards[1].footprintFrames.isEmpty)
    #expect(overview.freeTileFrames == [free.frame])
    #expect(overview.bounds.minX == free.frame.minX)
    #expect(overview.bounds.maxX < foldedMember.frame.maxX)
  }
}
