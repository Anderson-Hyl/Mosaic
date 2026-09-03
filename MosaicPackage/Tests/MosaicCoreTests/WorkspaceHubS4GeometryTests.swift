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
    #expect(layout.frame == CanvasRect(x: -120, y: -56, width: 240, height: 112))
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
    let expected = CanvasRect(x: -45, y: -81, width: 240, height: 112)
    #expect(unfolded.workspaceBounds[workspaceID] == expected)
    #expect(folded.workspaceBounds[workspaceID] == expected)
    #expect(Hub.defaultSize == CanvasSize(width: 168, height: 28))
    #expect(ExpandedWorkspaceLayout.portPitch == 28)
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
  func frontEdgeTieRulesAndCanonicalTraversalAreStable() throws {
    let rightLow = node(10, frame: CanvasRect(x: 200, y: -100, width: 40, height: 40))
    let rightHigh = node(11, frame: CanvasRect(x: 200, y: 80, width: 40, height: 40))
    let bottom = node(12, frame: CanvasRect(x: -20, y: 220, width: 40, height: 40))
    let left = node(13, frame: CanvasRect(x: -240, y: -20, width: 40, height: 40))
    let top = node(14, frame: CanvasRect(x: -20, y: -260, width: 40, height: 40))
    let nodes = [top, left, rightHigh, bottom, rightLow]

    let normal = WorkspaceHarnessGeometry.resolve(workspaces: [workspace()], nodes: nodes)
    let normalLayout = try #require(normal.expandedLayouts[workspaceID])
    #expect(normalLayout.frontEdge == .right)
    #expect(normalLayout.ports.map(\.edge) == [.right, .right, .bottom, .left, .top])
    #expect(normalLayout.ports.prefix(2).map(\.nodeID) == [rightLow.id, rightHigh.id])
    #expect(normalLayout.ports.map(\.orderIndex) == Array(0..<5))

    let tiedNodes = [rightLow, bottom, left, top]
    let retained = WorkspaceHarnessGeometry.resolve(
      workspaces: [workspace()],
      nodes: tiedNodes,
      previousFrontEdges: [workspaceID: .top]
    )
    let retainedLayout = try #require(retained.expandedLayouts[workspaceID])
    #expect(retainedLayout.frontEdge == .top)
    #expect(retainedLayout.ports.map(\.edge) == [.top, .right, .bottom, .left])

    let shuffled = WorkspaceHarnessGeometry.resolve(
      workspaces: [workspace()],
      nodes: nodes.reversed()
    )
    #expect(shuffled.expandedLayouts[workspaceID]?.ports == normalLayout.ports)
  }

  @Test
  func exactDominantAxisTieChoosesHorizontalAndTileEdgeKeepsHysteresis() throws {
    let tied = node(20, frame: CanvasRect(x: 100, y: 100, width: 40, height: 40))
    let connection = ConnectionID(workspaceID: workspaceID, nodeID: tied.id)
    let first = WorkspaceHarnessGeometry.resolve(workspaces: [workspace()], nodes: [tied])
    #expect(first.expandedLayouts[workspaceID]?.ports.first?.edge == .right)
    let firstTileEdge = try #require(first.portEdges[connection])
    let retained = WorkspaceHarnessGeometry.resolve(
      workspaces: [workspace()],
      nodes: [tied],
      previousPortEdges: [connection: firstTileEdge]
    )
    #expect(retained.portEdges[connection] == firstTileEdge)
    #expect(retained.wires[0].curve.start != retained.expandedWires[connection]?.curve.start)
  }

  @Test
  func expandedPresentationUsesExistingThumbnailResolverThresholds() {
    let frame = CanvasRect(x: -120, y: -56, width: 240, height: 112)
    #expect(
      WorkspaceHubProjection.isThumbnail(
        expandedFrame: frame,
        viewport: CanvasViewport(center: .zero, zoom: 0.34)
      )
    )
    #expect(
      WorkspaceHubProjection.isThumbnail(
        expandedFrame: frame,
        viewport: CanvasViewport(center: .zero, zoom: 0.42)
      )
    )
    #expect(
      !WorkspaceHubProjection.isThumbnail(
        expandedFrame: frame,
        viewport: CanvasViewport(center: .zero, zoom: 0.5)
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
