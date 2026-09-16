import Foundation
import MosaicGeometry

extension WorkspaceHarnessGeometry {
  public static func resolve(
    workspaces: [CanvasWorkspace],
    nodes: [CanvasNode],
    previousPortEdges: [ConnectionID: PortEdge] = [:],
    previousFrontEdges: [UUID: PortEdge] = [:]
  ) -> Scene {
    resolveHarness(
      workspaces: workspaces,
      nodes: nodes,
      previousPortEdges: previousPortEdges,
      previousFrontEdges: previousFrontEdges
    )
  }

  public static func resolve(
    workspaces: [CanvasWorkspacePresentation],
    nodes: [CanvasNode],
    previousPortEdges: [ConnectionID: PortEdge] = [:],
    previousFrontEdges: [UUID: PortEdge] = [:]
  ) -> Scene {
    resolveHarness(
      workspaces: workspaces,
      nodes: nodes,
      previousPortEdges: previousPortEdges,
      previousFrontEdges: previousFrontEdges
    )
  }

  public static func makeExpandedLayout(
    workspaceID: UUID,
    anchor: CanvasPoint,
    members: [CanvasNode],
    previousPortEdges: [ConnectionID: PortEdge],
    previousFrontEdge: PortEdge?
  ) -> ExpandedWorkspaceLayout {
    makeExpandedLayoutHarness(
      workspaceID: workspaceID,
      anchor: anchor,
      members: members,
      previousPortEdges: previousPortEdges,
      previousFrontEdge: previousFrontEdge
    )
  }

  public static func nextFrontColumnFrame(
    workspaceID: UUID,
    anchor: CanvasPoint,
    members: [CanvasNode],
    size: CanvasSize,
    gap: Double = 16
  ) -> CanvasRect {
    nextFrontColumnFrameHarness(
      workspaceID: workspaceID,
      anchor: anchor,
      members: members,
      size: size,
      gap: gap
    )
  }

  public static func nextFrontColumnFrame(
    layout: ExpandedWorkspaceLayout,
    anchor: CanvasPoint,
    members: [CanvasNode],
    size: CanvasSize,
    gap: Double = 16
  ) -> CanvasRect {
    nextFrontColumnFrameHarness(
      layout: layout,
      anchor: anchor,
      members: members,
      size: size,
      gap: gap
    )
  }

  public static func visible(
    in scene: Scene,
    nodes: [CanvasNode],
    viewport: CanvasViewport,
    viewSize: CanvasSize,
    selection: Set<CanvasNodeID> = [],
    focusedNodeID: CanvasNodeID? = nil,
    waitingNodeIDs: Set<CanvasNodeID> = [],
    isOverviewing: Bool = false,
    cullMargin: Double = 64,
    hubWidths: [UUID: Double] = [:]
  ) -> Visibility {
    visibleHarness(
      in: scene,
      nodes: nodes,
      viewport: viewport,
      viewSize: viewSize,
      selection: selection,
      focusedNodeID: focusedNodeID,
      waitingNodeIDs: waitingNodeIDs,
      isOverviewing: isOverviewing,
      cullMargin: cullMargin,
      hubWidths: hubWidths
    )
  }
}
