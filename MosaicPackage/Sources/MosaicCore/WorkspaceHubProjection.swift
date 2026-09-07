import Foundation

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

/// Pure, AppKit-free projection helpers for the S4 workspace hub: fold
/// visibility, presentation level of detail, reveal panning, active-pill
/// clamping, curve/viewport crossings, signpost collision resolution, and the
/// grouped Overview descriptor. Everything here is deterministic and free of
/// source-array-order dependence (UUID is only ever a final tie-breaker).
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
  /// Navigation and signpost projection use the same definition of
  /// "onscreen": a tile that merely touches or intersects the visible area is
  /// still eligible until its complete frame fits the comfortable rect.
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

  // MARK: - Presentation level of detail

  /// The expanded hub collapses to the screen-space pill presentation when the
  /// existing render-tier semantics resolve its projected frame to
  /// `.thumbnail`. Logical expansion is untouched; this is presentation only.
  public static func isThumbnail(
    expandedFrame: CanvasRect,
    viewport: CanvasViewport
  ) -> Bool {
    let node = CanvasNode(
      id: CanvasNodeID(
        rawValue: UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
      ),
      kind: .placeholder,
      title: "",
      frame: expandedFrame
    )
    return NodeRenderTierResolver.tier(
      for: node,
      viewport: viewport.clamped(),
      isSelected: false,
      isFocused: false
    ) == .thumbnail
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

  // MARK: - Active pill clamping

  /// Clamps a measured screen-space pill into the canvas screen bounds with
  /// the given edge inset. Projection-only: the anchor and every world value
  /// stay untouched. A pill larger than the available inset rect centers on
  /// the oversized axis.
  public static func clampScreenPill(
    _ rect: CanvasRect,
    into bounds: CanvasRect,
    inset: Double
  ) -> CanvasRect {
    func clampedAxis(
      length: Double,
      origin: Double,
      boundsOrigin: Double,
      boundsLength: Double
    ) -> Double {
      let available = boundsLength - inset * 2
      if length <= available {
        return min(max(origin, boundsOrigin + inset), boundsOrigin + inset + available - length)
      }
      return boundsOrigin + (boundsLength - length) / 2
    }
    return CanvasRect(
      x: clampedAxis(
        length: rect.width,
        origin: rect.minX,
        boundsOrigin: bounds.minX,
        boundsLength: bounds.width
      ),
      y: clampedAxis(
        length: rect.height,
        origin: rect.minY,
        boundsOrigin: bounds.minY,
        boundsLength: bounds.height
      ),
      width: rect.width,
      height: rect.height
    )
  }

  // MARK: - Curve / viewport crossings

  /// Where a projected curve leaves a rectangular viewport, if anywhere.
  /// `t` is the cubic parameter so crossings stay comparable across
  /// flattening detail. Nil when the curve never crosses the viewport — no
  /// invented radial signpost.
  public struct CurveViewportExit: Equatable, Sendable {
    public var point: CanvasPoint
    public var t: Double
    public var edge: PortEdge

    public init(point: CanvasPoint, t: Double, edge: PortEdge) {
      self.point = point
      self.t = t
      self.edge = edge
    }
  }

  /// Flattens the projected cubic deterministically to at most `maxError`
  /// screen-point error, intersects the polyline with all four viewport
  /// edges, de-duplicates corner/tangent crossings, and returns the
  /// highest-`t` boundary crossing — the exit on the path toward the tile.
  public static func viewportExit(
    for curve: CubicBezier,
    viewportRect: CanvasRect,
    maxError: Double = 0.5
  ) -> CurveViewportExit? {
    guard !viewportRect.isEmpty else { return nil }
    let polyline = flatten(curve, maxError: maxError)
    var crossings: [CurveViewportExit] = []
    for segment in polyline.segments {
      let candidates: [(PortEdge, Double?)] = [
        (.left, crossingT(
          from: segment,
          coordinate: \.x,
          boundary: viewportRect.minX
        )),
        (.right, crossingT(
          from: segment,
          coordinate: \.x,
          boundary: viewportRect.maxX
        )),
        (.top, crossingT(
          from: segment,
          coordinate: \.y,
          boundary: viewportRect.minY
        )),
        (.bottom, crossingT(
          from: segment,
          coordinate: \.y,
          boundary: viewportRect.maxY
        )),
      ]
      for (edge, localT) in candidates {
        guard let localT else { continue }
        let point = segment.point(at: localT)
        guard viewportRect.contains(point) else { continue }
        let t = segment.t0 + (segment.t1 - segment.t0) * localT
        crossings.append(CurveViewportExit(point: point, t: t, edge: edge))
      }
    }
    guard let highest = crossings.max(by: { $0.t < $1.t }) else { return nil }
    // Corner/tangent intersections can report the same crossing point from
    // two edges at (nearly) the same t. Deduplicate by proximity and prefer
    // the highest t; on an exact tie keep the smallest edge order.
    let deduplicated = crossings.filter { candidate in
      candidate == highest || candidate.point.distance(to: highest.point) > maxError
    }
    guard let exit = deduplicated.max(by: { lhs, rhs in
      if lhs.t != rhs.t { return lhs.t < rhs.t }
      return lhs.edge.order > rhs.edge.order
    }) else { return highest }
    return exit
  }

  private struct FlattenedSegment {
    var p0: CanvasPoint
    var p1: CanvasPoint
    var t0: Double
    var t1: Double

    func point(at t: Double) -> CanvasPoint {
      CanvasPoint(
        x: p0.x + (p1.x - p0.x) * t,
        y: p0.y + (p1.y - p0.y) * t
      )
    }
  }

  private struct FlattenedPolyline {
    var segments: [FlattenedSegment]
  }

  private static func crossingT(
    from segment: FlattenedSegment,
    coordinate: KeyPath<CanvasPoint, Double>,
    boundary: Double
  ) -> Double? {
    let p0 = segment.p0[keyPath: coordinate]
    let p1 = segment.p1[keyPath: coordinate]
    let delta = p1 - p0
    guard delta != 0 else { return nil }
    // Strict straddle on one side plus closed on the other so a polyline
    // vertex exactly on the boundary reports once per adjacent segment with
    // the same t; the deduplication pass above merges those.
    guard (p0 <= boundary && p1 >= boundary) || (p0 >= boundary && p1 <= boundary) else {
      return nil
    }
    return (boundary - p0) / delta
  }

  /// Deterministic adaptive flattening: subdivide at the parameter midpoint
  /// until the control polygon deviates from the chord by at most `maxError`.
  private static func flatten(_ curve: CubicBezier, maxError: Double) -> FlattenedPolyline {
    struct Frame {
      var curve: CubicBezier
      var t0: Double
      var t1: Double
      var depth: Int
    }

    var pending: [Frame] = [Frame(curve: curve, t0: 0, t1: 1, depth: 0)]
    var segments: [FlattenedSegment] = []
    while !pending.isEmpty {
      let frame = pending.removeLast()
      if flatness(frame.curve) <= max(0.001, maxError) || frame.depth >= 24 {
        segments.append(
          FlattenedSegment(
            p0: frame.curve.start,
            p1: frame.curve.end,
            t0: frame.t0,
            t1: frame.t1
          )
        )
        continue
      }
      let (left, right) = frame.curve.split(at: 0.5)
      let mid = frame.t0 + (frame.t1 - frame.t0) / 2
      pending.append(Frame(curve: right, t0: mid, t1: frame.t1, depth: frame.depth + 1))
      pending.append(Frame(curve: left, t0: frame.t0, t1: mid, depth: frame.depth + 1))
    }
    return FlattenedPolyline(segments: segments)
  }

  private static func flatness(_ curve: CubicBezier) -> Double {
    let chordDX = curve.end.x - curve.start.x
    let chordDY = curve.end.y - curve.start.y
    let chordLengthSquared = chordDX * chordDX + chordDY * chordDY
    func distanceFromChord(_ point: CanvasPoint) -> Double {
      guard chordLengthSquared > 0 else {
        return point.distance(to: curve.start)
      }
      let t = ((point.x - curve.start.x) * chordDX + (point.y - curve.start.y) * chordDY)
        / chordLengthSquared
      let clamped = min(1, max(0, t))
      let projected = CanvasPoint(
        x: curve.start.x + chordDX * clamped,
        y: curve.start.y + chordDY * clamped
      )
      return point.distance(to: projected)
    }
    return max(distanceFromChord(curve.control1), distanceFromChord(curve.control2))
  }

  // MARK: - Signposts

  /// One signpost candidate before collision resolution. Rect and crossing are
  /// screen-space measurements supplied by the caller.
  public struct SignpostCandidate: Equatable, Sendable {
    public var workspaceID: UUID
    public var nodeID: CanvasNodeID
    public var rect: CanvasRect
    public var crossing: CanvasPoint
    public var edge: PortEdge?
    public var isWaiting: Bool
    public var waitingTimestamp: Date?
    public var isActiveExpanded: Bool

    public init(
      workspaceID: UUID,
      nodeID: CanvasNodeID,
      rect: CanvasRect,
      crossing: CanvasPoint,
      edge: PortEdge? = nil,
      isWaiting: Bool,
      waitingTimestamp: Date? = nil,
      isActiveExpanded: Bool = false
    ) {
      self.workspaceID = workspaceID
      self.nodeID = nodeID
      self.rect = rect
      self.crossing = crossing
      self.edge = edge
      self.isWaiting = isWaiting
      self.waitingTimestamp = waitingTimestamp
      self.isActiveExpanded = isActiveExpanded
    }
  }

  /// Deterministic greedy suppression: waiting first (oldest attention
  /// timestamp first), then active-expanded ordinary items, then workspace
  /// UUID and node UUID. A kept candidate holds its true crossing; any
  /// lower-priority candidate whose control rect overlaps a kept one is
  /// suppressed. No stacking or random offsets.
  public static func resolveSignposts(
    _ candidates: [SignpostCandidate]
  ) -> [SignpostCandidate] {
    let ordered = candidates.sorted { lhs, rhs in
      if lhs.isWaiting != rhs.isWaiting { return lhs.isWaiting }
      if lhs.isWaiting {
        let lhsTime = lhs.waitingTimestamp ?? .distantPast
        let rhsTime = rhs.waitingTimestamp ?? .distantPast
        if lhsTime != rhsTime { return lhsTime < rhsTime }
      } else if lhs.isActiveExpanded != rhs.isActiveExpanded {
        return lhs.isActiveExpanded
      }
      if lhs.workspaceID != rhs.workspaceID {
        return lhs.workspaceID.uuidString < rhs.workspaceID.uuidString
      }
      return lhs.nodeID.rawValue.uuidString < rhs.nodeID.rawValue.uuidString
    }

    var kept: [SignpostCandidate] = []
    for candidate in ordered {
      guard !kept.contains(where: { $0.rect.intersects(candidate.rect) }) else { continue }
      kept.append(candidate)
    }
    return kept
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

private extension PortEdge {
  var order: Int {
    switch self {
    case .top: 0
    case .right: 1
    case .bottom: 2
    case .left: 3
    }
  }
}

private extension CubicBezier {
  /// de Casteljau split at t, returning (left, right) subcurves.
  func split(at t: Double) -> (CubicBezier, CubicBezier) {
    let u = 1 - t
    let p01 = CanvasPoint(
      x: u * start.x + t * control1.x,
      y: u * start.y + t * control1.y
    )
    let p12 = CanvasPoint(
      x: u * control1.x + t * control2.x,
      y: u * control1.y + t * control2.y
    )
    let p23 = CanvasPoint(
      x: u * control2.x + t * end.x,
      y: u * control2.y + t * end.y
    )
    let p012 = CanvasPoint(
      x: u * p01.x + t * p12.x,
      y: u * p01.y + t * p12.y
    )
    let p123 = CanvasPoint(
      x: u * p12.x + t * p23.x,
      y: u * p12.y + t * p23.y
    )
    let p0123 = CanvasPoint(
      x: u * p012.x + t * p123.x,
      y: u * p012.y + t * p123.y
    )
    return (
      CubicBezier(start: start, control1: p01, control2: p012, end: p0123),
      CubicBezier(start: p0123, control1: p123, control2: p23, end: end)
    )
  }
}
