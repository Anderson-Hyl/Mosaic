import Foundation
import MosaicGeometry

/// Small room-scoped presentation value pushed from AppFeature through the
/// canvas bridge. Controller-local hover, drag, and traversal cursor state are
/// intentionally not represented here.
public struct WorkspaceHubRuntimePresentation: Equatable, Sendable {
  public var activeWorkspaceID: UUID?
  public var expandedWorkspaceID: UUID?
  public var revealedMemberIDs: Set<CanvasNodeID>
  public var laggingMemberIDs: Set<CanvasNodeID>

  public init(
    activeWorkspaceID: UUID? = nil,
    expandedWorkspaceID: UUID? = nil,
    revealedMemberIDs: Set<CanvasNodeID> = [],
    laggingMemberIDs: Set<CanvasNodeID> = []
  ) {
    self.activeWorkspaceID = activeWorkspaceID
    self.expandedWorkspaceID = expandedWorkspaceID
    self.revealedMemberIDs = revealedMemberIDs
    self.laggingMemberIDs = laggingMemberIDs
  }

  public static let empty = WorkspaceHubRuntimePresentation()
}

/// Pure, AppKit-free projection helpers for the workspace hub: fold
/// visibility, reveal panning, and the grouped Overview descriptor.
/// Everything here is deterministic and free of source-array-order dependence
/// (UUID is only ever a final tie-breaker).
public enum WorkspaceHubProjection {
  /// The comfortable screen inset for reveal panning:
  /// theme.spacingL + theme.spacingS in screen points.
  public static let comfortableInsetPoints: Double = 24

  // MARK: - Fold visibility

  /// Hidden equals: explicit member AND workspace.isFolded AND not revealed.
  /// Membership is never inferred from geometry, and nodes stay complete in
  /// feature/persistence state — this set only drives presentation.
  public static func hiddenMemberIDs(
    workspaces: [CanvasWorkspace],
    nodes: [CanvasNode],
    revealedIDs: Set<CanvasNodeID>
  ) -> Set<CanvasNodeID> {
    let workspacesByID = firstWorkspacesByID(workspaces)
    return Set(
      nodes.compactMap { node in
        guard let workspaceID = node.workspaceID,
          let workspace = workspacesByID[workspaceID],
          workspace.isFolded,
          !revealedIDs.contains(node.id)
        else { return nil }
        return node.id
      }
    )
  }

  public static func isHidden(
    node: CanvasNode,
    workspacesByID: [UUID: CanvasWorkspace],
    revealedIDs: Set<CanvasNodeID>
  ) -> Bool {
    guard let workspaceID = node.workspaceID,
      let workspace = workspacesByID[workspaceID],
      workspace.isFolded,
      !revealedIDs.contains(node.id)
    else { return false }
    return true
  }

  /// Whether a non-empty frame is completely inside the supplied rect.
  ///
  /// Reveal panning uses the same definition of "onscreen": a tile that merely
  /// touches or intersects the visible area is still eligible until its
  /// complete frame fits the comfortable rect.
  public static func containsCompleteFrame(
    _ frame: CanvasRect,
    in rect: CanvasRect
  ) -> Bool {
    guard !frame.isEmpty, !rect.isEmpty else { return false }
    return frame.minX >= rect.minX
      && frame.maxX <= rect.maxX
      && frame.minY >= rect.minY
      && frame.maxY <= rect.maxY
  }

  // MARK: - Reveal panning

  /// The comfortable visible world rect: the screen viewport inset by the
  /// comfortable inset, converted to world units at the current zoom.
  public static func comfortableWorldRect(
    viewport: CanvasViewport,
    viewSize: CanvasSize,
    insetPoints: Double = comfortableInsetPoints
  ) -> CanvasRect {
    let viewport = viewport.clamped()
    let visible = viewport.visibleWorldRect(viewSize: viewSize)
    let worldInset = insetPoints / max(viewport.zoom, Double.leastNonzeroMagnitude)
    let inset = visible.inset(by: worldInset)
    return inset.isEmpty ? visible : inset
  }

  /// The minimum pan required to contain the full member frame in the
  /// comfortable rect while preserving zoom. Nil when the frame already fits
  /// exactly; a frame larger than the comfortable rect on an axis centers that
  /// axis instead.
  public static func revealViewport(
    for frame: CanvasRect,
    viewport: CanvasViewport,
    viewSize: CanvasSize,
    insetPoints: Double = comfortableInsetPoints
  ) -> CanvasViewport? {
    let comfortable = comfortableWorldRect(
      viewport: viewport,
      viewSize: viewSize,
      insetPoints: insetPoints
    )
    guard !frame.isEmpty else { return nil }
    let fitsX = frame.width <= comfortable.width
    let fitsY = frame.height <= comfortable.height
    let contained = containsCompleteFrame(frame, in: comfortable)
    guard !contained else { return nil }

    var dx = 0.0
    var dy = 0.0
    if fitsX {
      if frame.minX < comfortable.minX {
        dx = frame.minX - comfortable.minX
      } else if frame.maxX > comfortable.maxX {
        dx = frame.maxX - comfortable.maxX
      }
    } else {
      dx = frame.midX - comfortable.midX
    }
    if fitsY {
      if frame.minY < comfortable.minY {
        dy = frame.minY - comfortable.minY
      } else if frame.maxY > comfortable.maxY {
        dy = frame.maxY - comfortable.maxY
      }
    } else {
      dy = frame.midY - comfortable.midY
    }
    guard dx != 0 || dy != 0 else { return nil }
    return CanvasViewport(
      center: CanvasPoint(x: viewport.center.x + dx, y: viewport.center.y + dy),
      zoom: viewport.zoom
    )
  }

  // MARK: - Overview

  /// One grouped Overview hub card and its passive member footprints.
  public struct OverviewHubCard: Equatable, Sendable {
    public var workspaceID: UUID
    /// World placement of the glance-sized card: the expanded hub frame.
    public var frame: CanvasRect
    /// Canonical port order — card lights render in exactly this order.
    public var memberIDs: [CanvasNodeID]
    /// Non-folded member frames drawn as passive footprints. Folded
    /// workspaces render none, even for runtime-revealed members.
    public var footprintFrames: [CanvasRect]

    public init(
      workspaceID: UUID,
      frame: CanvasRect,
      memberIDs: [CanvasNodeID],
      footprintFrames: [CanvasRect]
    ) {
      self.workspaceID = workspaceID
      self.frame = frame
      self.memberIDs = memberIDs
      self.footprintFrames = footprintFrames
    }
  }

  public struct OverviewLayout: Equatable, Sendable {
    public var cards: [OverviewHubCard]
    /// Fit bounds: free-tile frames, hub-card frames, and non-folded member
    /// footprints. Legacy Region frames and folded footprints are excluded.
    public var bounds: CanvasRect
    public var freeTileFrames: [CanvasRect]

    public init(
      cards: [OverviewHubCard],
      bounds: CanvasRect,
      freeTileFrames: [CanvasRect]
    ) {
      self.cards = cards
      self.bounds = bounds
      self.freeTileFrames = freeTileFrames
    }
  }

  /// Grouped harness Overview: exactly one card per valid anchored workspace,
  /// passive footprints for non-folded members only, and free tiles listed
  /// separately for the unchanged glance path.
  public static func overviewLayout(
    workspaces: [CanvasWorkspace],
    nodes: [CanvasNode],
    expandedLayouts: [UUID: ExpandedWorkspaceLayout]
  ) -> OverviewLayout {
    var seenWorkspaceIDs = Set<UUID>()
    let workspaceIDs = workspaces
      .compactMap { workspace -> UUID? in
        guard let anchor = workspace.anchor,
          anchor.x.isFinite,
          anchor.y.isFinite,
          seenWorkspaceIDs.insert(workspace.id).inserted
        else { return nil }
        return workspace.id
      }
      .sorted { $0.uuidString < $1.uuidString }
    let workspacesByID = firstWorkspacesByID(workspaces)

    var cards: [OverviewHubCard] = []
    var unionRects: [CanvasRect] = []
    var freeTileFrames: [CanvasRect] = []

    for workspaceID in workspaceIDs {
      guard let workspace = workspacesByID[workspaceID],
        let anchor = workspace.anchor
      else { continue }
      let layout = expandedLayouts[workspaceID]
        ?? WorkspaceHarnessGeometry.makeExpandedLayout(
          workspaceID: workspaceID,
          anchor: anchor,
          members: nodes.filter {
            $0.workspaceID == workspaceID && !$0.frame.isEmpty
          },
          previousPortEdges: [:],
          previousFrontEdge: nil
        )
      let memberFrames = layout.ports.compactMap { port -> CanvasRect? in
        nodes.first { $0.id == port.nodeID }?.frame
      }
      let footprints = workspace.isFolded ? [] : memberFrames
      cards.append(
        OverviewHubCard(
          workspaceID: workspaceID,
          frame: layout.frame,
          memberIDs: layout.memberIDs,
          footprintFrames: footprints
        )
      )
      unionRects.append(layout.frame)
      unionRects.append(contentsOf: footprints)
    }

    let workspaceMemberIDs = Set(
      cards.flatMap { Set($0.memberIDs) }
    )
    for node in nodes where isFiniteComplete(node.frame) {
      guard !workspaceMemberIDs.contains(node.id) else { continue }
      // Free tiles: explicit nil membership, or an orphan id that never
      // resolved to a card (defensive read-path parity with the store).
      if node.workspaceID == nil || !workspacesByID.keys.contains(node.workspaceID!) {
        freeTileFrames.append(node.frame)
        unionRects.append(node.frame)
      }
    }

    let bounds: CanvasRect = unionRects.dropFirst().reduce(unionRects.first ?? .zero) {
      $0.union($1)
    }
    return OverviewLayout(
      cards: cards,
      bounds: bounds,
      freeTileFrames: freeTileFrames
    )
  }

  private static func firstWorkspacesByID(
    _ workspaces: [CanvasWorkspace]
  ) -> [UUID: CanvasWorkspace] {
    workspaces.reduce(into: [:]) { result, workspace in
      if result[workspace.id] == nil {
        result[workspace.id] = workspace
      }
    }
  }

  private static func isFiniteComplete(_ rect: CanvasRect) -> Bool {
    rect.minX.isFinite && rect.minY.isFinite && rect.width.isFinite
      && rect.height.isFinite && !rect.isEmpty
  }
}

