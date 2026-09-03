import Foundation

/// The stable identity of one workspace-to-tile relationship.
///
/// Wires do not have a persisted identity. This value is only a convenient,
/// deterministic key for runtime geometry and port state.
public struct ConnectionID: Hashable, Equatable, Sendable {
  public var workspaceID: UUID
  public var nodeID: CanvasNodeID

  public init(workspaceID: UUID, nodeID: CanvasNodeID) {
    self.workspaceID = workspaceID
    self.nodeID = nodeID
  }

  public init(workspaceID: UUID, tileID: UUID) {
    self.init(workspaceID: workspaceID, nodeID: CanvasNodeID(rawValue: tileID))
  }

  public var tileID: UUID { nodeID.rawValue }
}

/// The side of a tile at which a workspace port is drawn.
public enum PortEdge: String, CaseIterable, Equatable, Hashable, Sendable {
  case top
  case right
  case bottom
  case left

  public var isHorizontal: Bool {
    self == .top || self == .bottom
  }

  /// The midpoint of this edge, inset very slightly so a stroke stays inside
  /// the tile's visual bounds.
  public func midpoint(in rect: CanvasRect, inset: Double = 0) -> CanvasPoint {
    switch self {
    case .top:
      return CanvasPoint(x: rect.midX, y: rect.minY + inset)
    case .right:
      return CanvasPoint(x: rect.maxX - inset, y: rect.midY)
    case .bottom:
      return CanvasPoint(x: rect.midX, y: rect.maxY - inset)
    case .left:
      return CanvasPoint(x: rect.minX + inset, y: rect.midY)
    }
  }

  /// A unit vector pointing from the edge into the tile.
  public var inwardVector: CanvasPoint {
    switch self {
    case .top: CanvasPoint(x: 0, y: 1)
    case .right: CanvasPoint(x: -1, y: 0)
    case .bottom: CanvasPoint(x: 0, y: -1)
    case .left: CanvasPoint(x: 1, y: 0)
    }
  }

  /// A unit vector pointing out of the tile through this edge.
  public var outwardVector: CanvasPoint {
    CanvasPoint(x: -inwardVector.x, y: -inwardVector.y)
  }
}

/// A cubic Bezier in world coordinates.
public struct CubicBezier: Equatable, Hashable, Sendable {
  public var start: CanvasPoint
  public var control1: CanvasPoint
  public var control2: CanvasPoint
  public var end: CanvasPoint

  public init(
    start: CanvasPoint,
    control1: CanvasPoint,
    control2: CanvasPoint,
    end: CanvasPoint
  ) {
    self.start = start
    self.control1 = control1
    self.control2 = control2
    self.end = end
  }

  /// Alternate names useful at call sites that speak in terms of points.
  public var p0: CanvasPoint {
    get { start }
    set { start = newValue }
  }

  public var p1: CanvasPoint {
    get { control1 }
    set { control1 = newValue }
  }

  public var p2: CanvasPoint {
    get { control2 }
    set { control2 = newValue }
  }

  public var p3: CanvasPoint {
    get { end }
    set { end = newValue }
  }

  public func point(at t: Double) -> CanvasPoint {
    let t = min(1, max(0, t))
    let u = 1 - t
    let a = u * u * u
    let b = 3 * u * u * t
    let c = 3 * u * t * t
    let d = t * t * t
    return CanvasPoint(
      x: a * start.x + b * control1.x + c * control2.x + d * end.x,
      y: a * start.y + b * control1.y + c * control2.y + d * end.y
    )
  }

  /// Exact axis-aligned bounds, including extrema between endpoints.
  public var bounds: CanvasRect {
    var points = [start, end]
    points.append(contentsOf: extrema(for: .x))
    points.append(contentsOf: extrema(for: .y))
    let minX = points.map(\.x).min() ?? 0
    let maxX = points.map(\.x).max() ?? 0
    let minY = points.map(\.y).min() ?? 0
    let maxY = points.map(\.y).max() ?? 0
    return CanvasRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
  }

  public var pathBounds: CanvasRect { bounds }

  private enum Axis { case x, y }

  private func extrema(for axis: Axis) -> [CanvasPoint] {
    let value: (CanvasPoint) -> Double = axis == .x ? { $0.x } : { $0.y }
    let p0 = value(start)
    let p1 = value(control1)
    let p2 = value(control2)
    let p3 = value(end)
    let a = -p0 + 3 * p1 - 3 * p2 + p3
    let b = 2 * (p0 - 2 * p1 + p2)
    let c = p1 - p0

    var roots: [Double] = []
    if abs(a) < 1e-12 {
      if abs(b) >= 1e-12 {
        roots.append(-c / b)
      }
    } else {
      let discriminant = b * b - 4 * a * c
      if discriminant >= 0 {
        let root = discriminant.squareRoot()
        roots.append((-b + root) / (2 * a))
        roots.append((-b - root) / (2 * a))
      }
    }
    return roots
      .filter { $0 > 0 && $0 < 1 && $0.isFinite }
      .map { point(at: $0) }
  }
}

/// A collapsed, non-interactive workspace hub in world geometry.
public struct Hub: Equatable, Hashable, Sendable {
  public static let defaultSize = CanvasSize(width: 168, height: 28)

  public var id: UUID
  public var name: String
  public var accent: WorkspaceAccent
  public var anchor: CanvasPoint
  public var memberIDs: [CanvasNodeID]
  /// World-space culling bounds for the collapsed hub. The view itself keeps a
  /// 28-point screen height at every zoom.
  public var frame: CanvasRect

  public init(
    id: UUID,
    name: String,
    accent: WorkspaceAccent = .standard,
    anchor: CanvasPoint,
    memberIDs: [CanvasNodeID] = [],
    frame: CanvasRect? = nil
  ) {
    self.id = id
    self.name = name
    self.accent = accent
    self.anchor = anchor
    self.memberIDs = memberIDs
    let size = Self.defaultSize
    self.frame = frame ?? CanvasRect(
      x: anchor.x - size.width / 2,
      y: anchor.y - size.height / 2,
      width: size.width,
      height: size.height
    )
  }

  public var bounds: CanvasRect { frame }
  public var memberCount: Int { memberIDs.count }
  public var workspaceID: UUID { id }
}

/// One derived relationship between a hub and an explicit member tile.
public struct Wire: Equatable, Hashable, Sendable {
  public var id: ConnectionID
  public var workspaceID: UUID
  public var nodeID: CanvasNodeID
  public var edge: PortEdge
  public var hubPoint: CanvasPoint
  public var tilePoint: CanvasPoint
  public var curve: CubicBezier
  public var bounds: CanvasRect

  public init(
    id: ConnectionID,
    workspaceID: UUID,
    nodeID: CanvasNodeID,
    edge: PortEdge,
    hubPoint: CanvasPoint,
    tilePoint: CanvasPoint,
    curve: CubicBezier
  ) {
    self.id = id
    self.workspaceID = workspaceID
    self.nodeID = nodeID
    self.edge = edge
    self.hubPoint = hubPoint
    self.tilePoint = tilePoint
    self.curve = curve
    self.bounds = curve.bounds
  }

  public init(
    id: ConnectionID,
    edge: PortEdge,
    curve: CubicBezier
  ) {
    self.init(
      id: id,
      workspaceID: id.workspaceID,
      nodeID: id.nodeID,
      edge: edge,
      hubPoint: curve.start,
      tilePoint: curve.end,
      curve: curve
    )
  }

  public var connectionID: ConnectionID { id }
  public var path: CubicBezier { curve }
  public var pathBounds: CanvasRect { bounds }
  public var from: CanvasPoint { hubPoint }
  public var to: CanvasPoint { tilePoint }
}

/// The complete cached world-space harness geometry for one canvas scene.
public struct Scene: Equatable, Sendable {
  public var hubs: [Hub]
  public var wires: [Wire]
  public var portEdges: [ConnectionID: PortEdge]
  /// Hub/member unions used by future focus-fit work and by diagnostics.
  public var workspaceBounds: [UUID: CanvasRect]
  /// Source frames retained so visibility can resolve render tiers without
  /// asking AppKit for the current host views.
  public var nodeFrames: [CanvasNodeID: CanvasRect]

  public init(
    hubs: [Hub] = [],
    wires: [Wire] = [],
    portEdges: [ConnectionID: PortEdge] = [:],
    workspaceBounds: [UUID: CanvasRect] = [:],
    nodeFrames: [CanvasNodeID: CanvasRect] = [:]
  ) {
    self.hubs = hubs
    self.wires = wires
    self.portEdges = portEdges
    self.workspaceBounds = workspaceBounds
    self.nodeFrames = nodeFrames
  }

  public static let empty = Scene()

  public var hubByID: [UUID: Hub] {
    Dictionary(uniqueKeysWithValues: hubs.map { ($0.id, $0) })
  }

  public var wireByID: [ConnectionID: Wire] {
    Dictionary(uniqueKeysWithValues: wires.map { ($0.id, $0) })
  }

  public var worldBounds: CanvasRect? {
    let all = Array(workspaceBounds.values)
    return all.dropFirst().reduce(all.first) { $0?.union($1) }
  }
}

/// The visible projection of cached harness geometry for one camera frame.
public struct Visibility: Equatable, Sendable {
  public var hubs: [Hub]
  public var wires: [Wire]
  public var portIDs: Set<ConnectionID>
  public var tiers: [CanvasNodeID: NodeRenderTier]
  public var viewportWorldRect: CanvasRect

  public init(
    hubs: [Hub] = [],
    wires: [Wire] = [],
    portIDs: Set<ConnectionID> = [],
    tiers: [CanvasNodeID: NodeRenderTier] = [:],
    viewportWorldRect: CanvasRect = .zero
  ) {
    self.hubs = hubs
    self.wires = wires
    self.portIDs = portIDs
    self.tiers = tiers
    self.viewportWorldRect = viewportWorldRect
  }

  public var hubIDs: Set<UUID> { Set(hubs.map(\.id)) }
  public var wireIDs: Set<ConnectionID> { Set(wires.map(\.id)) }
  public var visibleHubIDs: Set<UUID> { hubIDs }
  public var visibleWireIDs: Set<ConnectionID> { wireIDs }
  public var visiblePortIDs: Set<ConnectionID> { portIDs }
}

/// Pure geometry and culling for the opt-in Workspace harness renderer.
public enum WorkspaceHarnessGeometry {
  public static func resolve(
    workspaces: [CanvasWorkspacePresentation],
    nodes: [CanvasNode],
    previousPortEdges: [ConnectionID: PortEdge] = [:]
  ) -> Scene {
    resolve(
      workspaces: workspaces.map(\.workspace),
      nodes: nodes,
      previousPortEdges: previousPortEdges
    )
  }

  public static func resolve(
    workspaces: [CanvasWorkspace],
    nodes: [CanvasNode],
    previousPortEdges: [ConnectionID: PortEdge] = [:]
  ) -> Scene {
    var hubs: [Hub] = []
    var wires: [Wire] = []
    var portEdges: [ConnectionID: PortEdge] = [:]
    var workspaceBounds: [UUID: CanvasRect] = [:]
    var nodeFrames: [CanvasNodeID: CanvasRect] = [:]
    hubs.reserveCapacity(workspaces.count)

    for workspace in workspaces {
      guard let anchor = workspace.anchor else { continue }
      guard anchor.x.isFinite, anchor.y.isFinite else { continue }
      // Membership order follows the scene's draw order, making geometry and
      // snapshots stable even when UUIDs are random.
      var seenMemberIDs = Set<CanvasNodeID>()
      let members = nodes.filter { node in
        guard node.workspaceID == workspace.id,
          isFinite(node.frame),
          !node.frame.isEmpty,
          seenMemberIDs.insert(node.id).inserted
        else { return false }
        return true
      }
      let hub = Hub(
        id: workspace.id,
        name: workspace.name,
        accent: workspace.accent,
        anchor: anchor,
        memberIDs: members.map(\.id)
      )
      hubs.append(hub)

      var union = hub.frame
      for node in members {
        nodeFrames[node.id] = node.frame
        let connection = ConnectionID(workspaceID: workspace.id, nodeID: node.id)
        let edge = chooseEdge(
          for: node.frame,
          anchor: anchor,
          previous: previousPortEdges[connection]
        )
        let tilePoint = edge.midpoint(in: node.frame)
        let curve = makeCurve(from: anchor, to: tilePoint, edge: edge)
        let wire = Wire(
          id: connection,
          workspaceID: workspace.id,
          nodeID: node.id,
          edge: edge,
          hubPoint: anchor,
          tilePoint: tilePoint,
          curve: curve
        )
        wires.append(wire)
        portEdges[connection] = edge
        union = union.union(node.frame)
      }
      workspaceBounds[workspace.id] = union
    }

    return Scene(
      hubs: hubs,
      wires: wires,
      portEdges: portEdges,
      workspaceBounds: workspaceBounds,
      nodeFrames: nodeFrames
    )
  }

  public static func visible(
    in scene: Scene,
    viewport: CanvasViewport,
    viewSize: CanvasSize,
    selection: Set<CanvasNodeID> = [],
    focusedNodeID: CanvasNodeID? = nil,
    waitingNodeIDs: Set<CanvasNodeID> = [],
    isOverviewing: Bool = false,
    cullMargin: Double = 64,
    hubWidths: [UUID: Double] = [:]
  ) -> Visibility {
    let clampedViewport = viewport.clamped()
    let visible = clampedViewport.visibleWorldRect(viewSize: viewSize)
    let cullRect = visible.expanded(by: cullMargin)
    let hubs = scene.hubs.filter {
      projectedHubBounds(
        for: $0,
        viewport: clampedViewport,
        screenWidth: hubWidths[$0.id] ?? Hub.defaultSize.width
      ).intersects(cullRect)
    }

    var tiers: [CanvasNodeID: NodeRenderTier] = [:]
    tiers.reserveCapacity(scene.wires.count)
    var wires: [Wire] = []
    wires.reserveCapacity(scene.wires.count)
    for wire in scene.wires {
      let isWaiting = waitingNodeIDs.contains(wire.nodeID)
      guard let frame = scene.nodeFrames[wire.nodeID] else { continue }
      let node = CanvasNode(
        id: wire.nodeID,
        kind: .placeholder,
        title: "",
        frame: frame
      )
      let tier = NodeRenderTierResolver.tier(
        for: node,
        viewport: clampedViewport,
        isSelected: selection.contains(wire.nodeID),
        isFocused: focusedNodeID == wire.nodeID
      )
      tiers[wire.nodeID] = tier
      guard !isOverviewing || isWaiting else { continue }
      guard isWaiting || tier != .thumbnail else { continue }
      guard wire.bounds.intersects(cullRect) else { continue }
      wires.append(wire)
    }

    return Visibility(
      hubs: hubs,
      wires: wires,
      portIDs: Set(wires.map(\.id)),
      tiers: tiers,
      viewportWorldRect: visible
    )
  }

  /// Convenience overload used by callers that already have the source nodes.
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
    let clampedViewport = viewport.clamped()
    let visible = clampedViewport.visibleWorldRect(viewSize: viewSize)
    let cullRect = visible.expanded(by: cullMargin)
    let hubs = scene.hubs.filter {
      projectedHubBounds(
        for: $0,
        viewport: clampedViewport,
        screenWidth: hubWidths[$0.id] ?? Hub.defaultSize.width
      ).intersects(cullRect)
    }
    let nodesByID = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
    var tiers: [CanvasNodeID: NodeRenderTier] = [:]
    var wires: [Wire] = []
    for wire in scene.wires {
      guard let node = nodesByID[wire.nodeID] else { continue }
      let isWaiting = waitingNodeIDs.contains(wire.nodeID)
      let tier = NodeRenderTierResolver.tier(
        for: node,
        viewport: clampedViewport,
        isSelected: selection.contains(node.id),
        isFocused: focusedNodeID == node.id
      )
      tiers[node.id] = tier
      guard (!isOverviewing || isWaiting), (isWaiting || tier != .thumbnail) else {
        continue
      }
      guard wire.bounds.intersects(cullRect) else { continue }
      wires.append(wire)
    }
    return Visibility(
      hubs: hubs,
      wires: wires,
      portIDs: Set(wires.map(\.id)),
      tiers: tiers,
      viewportWorldRect: visible
    )
  }

  /// Hub frames are authored in world units only as a stable identity/bounds
  /// fallback. The collapsed pill is a screen-space control whose measured
  /// width can be much narrower or wider than that fallback at different zoom
  /// levels. Convert that measured width back to world units before culling so
  /// the same 64-world-unit margin applies to the actual projected pill.
  private static func projectedHubBounds(
    for hub: Hub,
    viewport: CanvasViewport,
    screenWidth: Double
  ) -> CanvasRect {
    let zoom = max(viewport.zoom, Double.leastNonzeroMagnitude)
    let width = max(0, screenWidth) / zoom
    let height = Hub.defaultSize.height / zoom
    return CanvasRect(
      x: hub.anchor.x - width / 2,
      y: hub.anchor.y - height / 2,
      width: width,
      height: height
    )
  }

  private static func chooseEdge(
    for rect: CanvasRect,
    anchor: CanvasPoint,
    previous: PortEdge?
  ) -> PortEdge {
    let candidates = PortEdge.allCases
    let distances = Dictionary(uniqueKeysWithValues: candidates.map { edge in
      let point = edge.midpoint(in: rect)
      let dx = point.x - anchor.x
      let dy = point.y - anchor.y
      return (edge, dx * dx + dy * dy)
    })
    let nearest = candidates.min { lhs, rhs in
      let left = distances[lhs] ?? .greatestFiniteMagnitude
      let right = distances[rhs] ?? .greatestFiniteMagnitude
      if abs(left - right) < 1e-9 {
        return lhs.order < rhs.order
      }
      return left < right
    } ?? .left

    guard let previous, let nearestDistance = distances[nearest],
      let previousDistance = distances[previous]
    else { return nearest }

    // Retain the previous edge while the nearest edge is only marginally
    // better. This keeps a port from flipping at a diagonal tie while a tile
    // is dragged, and the fixed order above makes the initial choice stable.
    let hysteresis = max(16, nearestDistance * 0.08)
    return previousDistance <= nearestDistance + hysteresis ? previous : nearest
  }

  private static func isFinite(_ rect: CanvasRect) -> Bool {
    rect.minX.isFinite && rect.minY.isFinite
      && rect.width.isFinite && rect.height.isFinite
  }

  private static func makeCurve(
    from start: CanvasPoint,
    to end: CanvasPoint,
    edge: PortEdge
  ) -> CubicBezier {
    let dx = end.x - start.x
    let dy = end.y - start.y
    let distance = (dx * dx + dy * dy).squareRoot()
    let handle = min(180, max(28, distance * 0.35))
    let direction = distance > 0.001
      ? CanvasPoint(x: dx / distance, y: dy / distance)
      : edge.outwardVector
    let control1 = start.offset(by: CanvasPoint(x: direction.x * handle, y: direction.y * handle))
    let inward = edge.inwardVector
    let control2 = end.offset(by: CanvasPoint(x: -inward.x * handle, y: -inward.y * handle))
    return CubicBezier(start: start, control1: control1, control2: control2, end: end)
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
