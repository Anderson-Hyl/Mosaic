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

  public func closestPoint(
    to point: CanvasPoint,
    samples: Int = 48
  ) -> (point: CanvasPoint, t: Double, distance: Double) {
    let count = max(8, samples)
    var bestT = 0.0
    var bestPoint = start
    var bestDistance = point.distance(to: start)
    for i in 0...count {
      let t = Double(i) / Double(count)
      let candidate = self.point(at: t)
      let distance = point.distance(to: candidate)
      if distance < bestDistance {
        bestDistance = distance
        bestPoint = candidate
        bestT = t
      }
    }
    let step = 1.0 / Double(count)
    var low = max(0, bestT - step)
    var high = min(1, bestT + step)
    for _ in 0..<8 {
      let mid1 = low + (high - low) / 3
      let mid2 = high - (high - low) / 3
      let p1 = self.point(at: mid1)
      let p2 = self.point(at: mid2)
      let d1 = point.distance(to: p1)
      let d2 = point.distance(to: p2)
      if d1 < d2 {
        high = mid2
        if d1 < bestDistance {
          bestDistance = d1
          bestPoint = p1
          bestT = mid1
        }
      } else {
        low = mid1
        if d2 < bestDistance {
          bestDistance = d2
          bestPoint = p2
          bestT = mid2
        }
      }
    }
    return (bestPoint, bestT, bestDistance)
  }

  public func distance(to point: CanvasPoint, samples: Int = 48) -> Double {
    closestPoint(to: point, samples: samples).distance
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
  public var subtitle: String?
  public var accent: WorkspaceAccent
  public var shortcutDigit: Int?
  public var anchor: CanvasPoint
  public var memberIDs: [CanvasNodeID]
  public var frame: CanvasRect

  public init(
    id: UUID,
    name: String,
    subtitle: String? = nil,
    accent: WorkspaceAccent = .standard,
    shortcutDigit: Int? = nil,
    anchor: CanvasPoint,
    memberIDs: [CanvasNodeID] = [],
    frame: CanvasRect? = nil
  ) {
    self.id = id
    self.name = name
    self.subtitle = subtitle
    self.accent = accent
    self.shortcutDigit = shortcutDigit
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

public struct WorkspacePort: Equatable, Hashable, Sendable {
  public var connectionID: ConnectionID
  public var nodeID: CanvasNodeID
  public var edge: PortEdge
  public var point: CanvasPoint
  public var tileEdge: PortEdge
  public var orderIndex: Int

  public init(
    connectionID: ConnectionID,
    nodeID: CanvasNodeID,
    edge: PortEdge,
    point: CanvasPoint,
    tileEdge: PortEdge,
    orderIndex: Int
  ) {
    self.connectionID = connectionID
    self.nodeID = nodeID
    self.edge = edge
    self.point = point
    self.tileEdge = tileEdge
    self.orderIndex = orderIndex
  }
}

/// The durable empty connect seat on an expanded hub's front edge.
public struct VacantWorkspacePort: Equatable, Hashable, Sendable {
  public var edge: PortEdge
  public var point: CanvasPoint

  public init(edge: PortEdge, point: CanvasPoint) {
    self.edge = edge
    self.point = point
  }
}

/// The stable expanded layout of one workspace hub. World units only.
public struct ExpandedWorkspaceLayout: Equatable, Hashable, Sendable {
  public static let minimumSize = CanvasSize(width: 240, height: 150)
  public static let portPitch: Double = 20
  public static let portLaneInset: Double = 30
  public static let frontColumnGutter: Double = 32
  public static let tileTitlePortInset: Double = 16

  public var workspaceID: UUID
  public var frame: CanvasRect
  public var frontEdge: PortEdge
  public var ports: [WorkspacePort]
  public var vacantPort: VacantWorkspacePort

  public init(
    workspaceID: UUID,
    frame: CanvasRect,
    frontEdge: PortEdge,
    ports: [WorkspacePort],
    vacantPort: VacantWorkspacePort
  ) {
    self.workspaceID = workspaceID
    self.frame = frame
    self.frontEdge = frontEdge
    self.ports = ports
    self.vacantPort = vacantPort
  }

  public var memberIDs: [CanvasNodeID] { ports.map(\.nodeID) }

  public var portByConnectionID: [ConnectionID: WorkspacePort] {
    Dictionary(uniqueKeysWithValues: ports.map { ($0.connectionID, $0) })
  }
}

/// The complete cached world-space harness geometry for one canvas scene.
public struct Scene: Equatable, Sendable {
  public var hubs: [Hub]
  public var wires: [Wire]
  public var portEdges: [ConnectionID: PortEdge]
  /// Canonical workspace-focus bounds: the stable expanded hub frame unioned
  /// with every explicit member frame, including folded/hidden members. This
  /// is the only value allowed into fit math.
  public var workspaceBounds: [UUID: CanvasRect]
  /// Expanded per-workspace layouts and their wires. Collapsed wires converge
  /// on the pill connection point; expanded wires start at distinct ports.
  public var expandedLayouts: [UUID: ExpandedWorkspaceLayout]
  public var expandedWires: [ConnectionID: Wire]
  /// The pre-S4 collapsed fallback union (pill frame ∪ member frames). Kept
  /// for culling and diagnostics only; callers must never use it for fit.
  public var collapsedFallbackBounds: [UUID: CanvasRect]
  /// Source frames retained so visibility can resolve render tiers without
  /// asking AppKit for the current host views.
  public var nodeFrames: [CanvasNodeID: CanvasRect]

  public init(
    hubs: [Hub] = [],
    wires: [Wire] = [],
    portEdges: [ConnectionID: PortEdge] = [:],
    workspaceBounds: [UUID: CanvasRect] = [:],
    expandedLayouts: [UUID: ExpandedWorkspaceLayout] = [:],
    expandedWires: [ConnectionID: Wire] = [:],
    collapsedFallbackBounds: [UUID: CanvasRect] = [:],
    nodeFrames: [CanvasNodeID: CanvasRect] = [:]
  ) {
    self.hubs = hubs
    self.wires = wires
    self.portEdges = portEdges
    self.workspaceBounds = workspaceBounds
    self.expandedLayouts = expandedLayouts
    self.expandedWires = expandedWires
    self.collapsedFallbackBounds = collapsedFallbackBounds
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

public protocol WorkspaceHarnessMember: Equatable, Sendable {
  var id: CanvasNodeID { get }
  var workspaceID: UUID? { get }
  var frame: CanvasRect { get }
}

public protocol WorkspaceHarnessAnchor: Equatable, Sendable {
  var id: UUID { get }
  var name: String { get }
  var directoryPath: String? { get }
  var summary: String { get }
  var accent: WorkspaceAccent { get }
  var shortcutDigit: Int? { get }
  var anchor: CanvasPoint? { get }
}

/// Pure geometry and culling for the opt-in Workspace harness renderer.
public enum WorkspaceHarnessGeometry {
  public static func resolve<Workspace: WorkspaceHarnessAnchor, Node: WorkspaceHarnessMember>(
    workspaces: [Workspace],
    nodes: [Node],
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

  package static func resolveHarness<Workspace: WorkspaceHarnessAnchor, Node: WorkspaceHarnessMember>(
    workspaces: [Workspace],
    nodes: [Node],
    previousPortEdges: [ConnectionID: PortEdge] = [:],
    previousFrontEdges: [UUID: PortEdge] = [:]
  ) -> Scene {
    var hubs: [Hub] = []
    var wires: [Wire] = []
    var expandedWires: [ConnectionID: Wire] = [:]
    var portEdges: [ConnectionID: PortEdge] = [:]
    var workspaceBounds: [UUID: CanvasRect] = [:]
    var expandedLayouts: [UUID: ExpandedWorkspaceLayout] = [:]
    var collapsedFallbackBounds: [UUID: CanvasRect] = [:]
    var nodeFrames: [CanvasNodeID: CanvasRect] = [:]
    hubs.reserveCapacity(workspaces.count)

    var seenWorkspaceIDs = Set<UUID>()
    for workspace in workspaces.sorted(by: { $0.id.uuidString < $1.id.uuidString }) {
      guard let anchor = workspace.anchor else { continue }
      guard anchor.x.isFinite, anchor.y.isFinite,
        seenWorkspaceIDs.insert(workspace.id).inserted
      else { continue }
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
        subtitle: {
          let value = workspace.directoryPath ?? workspace.summary
          return value.isEmpty ? nil : String(value.prefix(120))
        }(),
        accent: workspace.accent,
        shortcutDigit: workspace.shortcutDigit,
        anchor: anchor,
        memberIDs: members.map(\.id)
      )
      hubs.append(hub)

      let layout = makeExpandedLayout(
        workspaceID: workspace.id,
        anchor: anchor,
        members: members,
        previousPortEdges: previousPortEdges,
        previousFrontEdge: previousFrontEdges[workspace.id]
      )
      expandedLayouts[workspace.id] = layout
      portEdges = portEdges.merging(
        Dictionary(uniqueKeysWithValues: layout.ports.map { ($0.connectionID, $0.tileEdge) })
      ) { _, new in new }

      var collapsedUnion = hub.frame
      var focusUnion = layout.frame
      for node in members {
        nodeFrames[node.id] = node.frame
        let connection = ConnectionID(workspaceID: workspace.id, nodeID: node.id)
        guard let port = layout.portByConnectionID[connection] else { continue }
        let tilePoint = tileConnectionPoint(edge: port.tileEdge, frame: node.frame)
        let collapsedCurve = makeCurve(from: anchor, to: tilePoint, edge: port.tileEdge)
        wires.append(
          Wire(
            id: connection,
            workspaceID: workspace.id,
            nodeID: node.id,
            edge: port.tileEdge,
            hubPoint: anchor,
            tilePoint: tilePoint,
            curve: collapsedCurve
          )
        )
        let expandedCurve = makeExpandedCurve(from: port, to: tilePoint)
        expandedWires[connection] = Wire(
          id: connection,
          workspaceID: workspace.id,
          nodeID: node.id,
          edge: port.tileEdge,
          hubPoint: port.point,
          tilePoint: tilePoint,
          curve: expandedCurve
        )
        collapsedUnion = collapsedUnion.union(node.frame)
        focusUnion = focusUnion.union(node.frame)
      }
      collapsedFallbackBounds[workspace.id] = collapsedUnion
      workspaceBounds[workspace.id] = focusUnion
    }

    return Scene(
      hubs: hubs,
      wires: wires,
      portEdges: portEdges,
      workspaceBounds: workspaceBounds,
      expandedLayouts: expandedLayouts,
      expandedWires: expandedWires,
      collapsedFallbackBounds: collapsedFallbackBounds,
      nodeFrames: nodeFrames
    )
  }

  public static func makeExpandedLayout<Node: WorkspaceHarnessMember>(
    workspaceID: UUID,
    anchor: CanvasPoint,
    members: [Node],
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

  package static func makeExpandedLayoutHarness<Node: WorkspaceHarnessMember>(
    workspaceID: UUID,
    anchor: CanvasPoint,
    members: [Node],
    previousPortEdges: [ConnectionID: PortEdge],
    previousFrontEdge: PortEdge?
  ) -> ExpandedWorkspaceLayout {
    var counts: [PortEdge: Int] = [:]
    var hubEdges: [CanvasNodeID: PortEdge] = [:]
    for member in members {
      let edge = dominantHubEdge(for: member.frame, anchor: anchor)
      hubEdges[member.id] = edge
      counts[edge, default: 0] += 1
    }
    let front = frontEdge(
      counts: counts,
      members: members,
      anchor: anchor,
      previous: previousFrontEdge
    )
    let frame = expandedFrame(anchor: anchor, frontEdge: front, counts: counts)
    let traversal = traversalOrder(from: front)

    var ports: [WorkspacePort] = []
    ports.reserveCapacity(members.count)
    var vacantPort = VacantWorkspacePort(
      edge: front,
      point: portPoint(on: front, frame: frame, index: 0, count: 1)
    )

    for edge in traversal {
      let edgeMembers = members
        .filter { hubEdges[$0.id] == edge }
        .sorted { lhs, rhs in
          let lhsProjection = edge.isHorizontal ? lhs.frame.midX : lhs.frame.midY
          let rhsProjection = edge.isHorizontal ? rhs.frame.midX : rhs.frame.midY
          if lhsProjection != rhsProjection { return lhsProjection < rhsProjection }
          return lhs.id.rawValue.uuidString < rhs.id.rawValue.uuidString
        }
      let slotCount = edgeMembers.count + (edge == front ? 1 : 0)
      guard slotCount > 0 else { continue }

      for (index, member) in edgeMembers.enumerated() {
        let connection = ConnectionID(workspaceID: workspaceID, nodeID: member.id)
        let tileEdge = chooseEdge(
          for: member.frame,
          anchor: anchor,
          previous: previousPortEdges[connection]
        )
        ports.append(
          WorkspacePort(
            connectionID: connection,
            nodeID: member.id,
            edge: edge,
            point: portPoint(on: edge, frame: frame, index: index, count: slotCount),
            tileEdge: tileEdge,
            orderIndex: ports.count
          )
        )
      }

      if edge == front {
        vacantPort = VacantWorkspacePort(
          edge: edge,
          point: portPoint(
            on: edge,
            frame: frame,
            index: edgeMembers.count,
            count: slotCount
          )
        )
      }
    }

    return ExpandedWorkspaceLayout(
      workspaceID: workspaceID,
      frame: frame,
      frontEdge: front,
      ports: ports,
      vacantPort: vacantPort
    )
  }

  public static func tileConnectionPoint(edge: PortEdge, frame: CanvasRect) -> CanvasPoint {
    switch edge {
    case .left:
      return CanvasPoint(x: frame.minX, y: frame.minY + ExpandedWorkspaceLayout.tileTitlePortInset)
    case .right:
      return CanvasPoint(x: frame.maxX, y: frame.minY + ExpandedWorkspaceLayout.tileTitlePortInset)
    case .top, .bottom:
      return edge.midpoint(in: frame)
    }
  }

  public static func tilePortEdge(
    for rect: CanvasRect,
    anchor: CanvasPoint,
    previous: PortEdge?
  ) -> PortEdge {
    chooseEdge(for: rect, anchor: anchor, previous: previous)
  }

  public static func nextFrontColumnFrame<Node: WorkspaceHarnessMember>(
    workspaceID: UUID,
    anchor: CanvasPoint,
    members: [Node],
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

  package static func nextFrontColumnFrameHarness<Node: WorkspaceHarnessMember>(
    workspaceID: UUID,
    anchor: CanvasPoint,
    members: [Node],
    size: CanvasSize,
    gap: Double = 16
  ) -> CanvasRect {
    let layout = makeExpandedLayoutHarness(
      workspaceID: workspaceID,
      anchor: anchor,
      members: members,
      previousPortEdges: [:],
      previousFrontEdge: nil
    )
    return nextFrontColumnFrameHarness(
      layout: layout,
      anchor: anchor,
      members: members,
      size: size,
      gap: gap
    )
  }

  public static func nextFrontColumnFrame<Node: WorkspaceHarnessMember>(
    layout: ExpandedWorkspaceLayout,
    anchor: CanvasPoint,
    members: [Node],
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

  package static func nextFrontColumnFrameHarness<Node: WorkspaceHarnessMember>(
    layout: ExpandedWorkspaceLayout,
    anchor: CanvasPoint,
    members: [Node],
    size: CanvasSize,
    gap: Double = 16
  ) -> CanvasRect {
    let edge = layout.frontEdge
    let gutter = ExpandedWorkspaceLayout.frontColumnGutter
    let occupied = members.map(\.frame).filter { !$0.isEmpty }
    let pitch = max(gap, size.height > 0 && !edge.isHorizontal ? size.height + gap : size.width + gap)

    let seedOrigin: CanvasPoint
    switch edge {
    case .right:
      let y = nextFrontColumnSeed(
        along: occupied.map(\.maxY),
        fallback: (members.isEmpty ? anchor.y : layout.vacantPort.point.y) - size.height / 2,
        gap: gap
      )
      seedOrigin = CanvasPoint(x: layout.frame.maxX + gutter, y: y)
    case .left:
      let y = nextFrontColumnSeed(
        along: occupied.map(\.maxY),
        fallback: (members.isEmpty ? anchor.y : layout.vacantPort.point.y) - size.height / 2,
        gap: gap
      )
      seedOrigin = CanvasPoint(x: layout.frame.minX - gutter - size.width, y: y)
    case .bottom:
      let x = nextFrontColumnSeed(
        along: occupied.map(\.maxX),
        fallback: (members.isEmpty ? anchor.x : layout.vacantPort.point.x) - size.width / 2,
        gap: gap
      )
      seedOrigin = CanvasPoint(x: x, y: layout.frame.maxY + gutter)
    case .top:
      let x = nextFrontColumnSeed(
        along: occupied.map(\.maxX),
        fallback: (members.isEmpty ? anchor.x : layout.vacantPort.point.x) - size.width / 2,
        gap: gap
      )
      seedOrigin = CanvasPoint(x: x, y: layout.frame.minY - gutter - size.height)
    }

    var candidate = CanvasRect(origin: seedOrigin, size: size)
    let tangent = edge.isHorizontal
      ? CanvasPoint(x: 1, y: 0)
      : CanvasPoint(x: 0, y: 1)
    var steps = 0
    while occupied.contains(where: { $0.intersects(candidate) }), steps < 64 {
      candidate = candidate.offset(
        by: CanvasPoint(x: tangent.x * pitch, y: tangent.y * pitch)
      )
      steps += 1
    }
    return candidate
  }

  private static func nextFrontColumnSeed(
    along ends: [Double],
    fallback: Double,
    gap: Double
  ) -> Double {
    guard let last = ends.max() else { return fallback }
    return last + gap
  }

  static func dominantHubEdge(for frame: CanvasRect, anchor: CanvasPoint) -> PortEdge {
    let dx = frame.midX - anchor.x
    let dy = frame.midY - anchor.y
    if abs(dx) >= abs(dy) {
      return dx >= 0 ? .right : .left
    }
    return dy >= 0 ? .bottom : .top
  }

  static func frontEdge(
    counts: [PortEdge: Int],
    previous: PortEdge?
  ) -> PortEdge {
    guard let maximum = counts.values.max(), maximum > 0 else { return .right }
    let winners = counts.compactMap { edge, count -> PortEdge? in
      count == maximum ? edge : nil
    }
    if let previous, winners.contains(previous) {
      return previous
    }
    return winners.min { frontPriority($0) < frontPriority($1) } ?? .right
  }

  static func frontEdge<Node: WorkspaceHarnessMember>(
    counts: [PortEdge: Int],
    members: [Node],
    anchor: CanvasPoint,
    previous: PortEdge?
  ) -> PortEdge {
    if let previous,
      let maximum = counts.values.max(),
      maximum > 0,
      counts[previous, default: 0] == maximum
    {
      return previous
    }
    let candidate = frontEdge(counts: counts, previous: nil)
    guard let previous, candidate != previous, !members.isEmpty else {
      return candidate
    }

    let memberBounds = members
      .dropFirst()
      .reduce(members[0].frame) { $0.union($1.frame) }
    let representativeWidth = representativeSize(
      members.map { $0.frame.width },
      fallback: memberBounds.width
    )
    let representativeHeight = representativeSize(
      members.map { $0.frame.height },
      fallback: memberBounds.height
    )
    let horizontalHysteresis = max(1, representativeWidth * 0.25)
    let verticalHysteresis = max(1, representativeHeight * 0.25)

    let crossedMidline: Bool
    switch previous {
    case .right:
      crossedMidline = anchor.x > memberBounds.midX + horizontalHysteresis
    case .left:
      crossedMidline = anchor.x < memberBounds.midX - horizontalHysteresis
    case .bottom:
      crossedMidline = anchor.y < memberBounds.midY - verticalHysteresis
    case .top:
      crossedMidline = anchor.y > memberBounds.midY + verticalHysteresis
    }
    return crossedMidline ? candidate : previous
  }

  private static func representativeSize(_ values: [Double], fallback: Double) -> Double {
    let sorted = values.filter { $0.isFinite && $0 > 0 }.sorted()
    guard !sorted.isEmpty else { return max(1, fallback) }
    return sorted[sorted.count / 2]
  }

  private static func traversalOrder(from front: PortEdge) -> [PortEdge] {
    switch front {
    case .right:
      return [.right, .bottom, .left, .top]
    case .bottom:
      return [.bottom, .left, .top, .right]
    case .left:
      return [.left, .top, .right, .bottom]
    case .top:
      return [.top, .right, .bottom, .left]
    }
  }

  private static func frontPriority(_ edge: PortEdge) -> Int {
    switch edge {
    case .right: 0
    case .bottom: 1
    case .left: 2
    case .top: 3
    }
  }

  static func expandedFrame(
    anchor: CanvasPoint,
    frontEdge: PortEdge,
    counts: [PortEdge: Int]
  ) -> CanvasRect {
    let horizontalSlots = max(
      counts[.top, default: 0],
      counts[.bottom, default: 0]
    )
    let verticalSlots = max(
      counts[.left, default: 0],
      counts[.right, default: 0]
    )
    let frontSlots = counts[frontEdge, default: 0] + 1
    let requiredHorizontalSlots = frontEdge.isHorizontal
      ? max(horizontalSlots, frontSlots)
      : horizontalSlots
    let requiredVerticalSlots = frontEdge.isHorizontal
      ? verticalSlots
      : max(verticalSlots, frontSlots)
    let width = max(
      ExpandedWorkspaceLayout.minimumSize.width,
      Double(requiredHorizontalSlots) * ExpandedWorkspaceLayout.portPitch
        + 2 * ExpandedWorkspaceLayout.portLaneInset
    )
    let height = max(
      ExpandedWorkspaceLayout.minimumSize.height,
      Double(requiredVerticalSlots) * ExpandedWorkspaceLayout.portPitch
        + 2 * ExpandedWorkspaceLayout.portLaneInset
    )
    return CanvasRect(
      x: anchor.x - width / 2,
      y: anchor.y - height / 2,
      width: width,
      height: height
    )
  }

  static func expandedFrame(
    anchor: CanvasPoint,
    frontEdge: PortEdge,
    slotCount: Int
  ) -> CanvasRect {
    expandedFrame(
      anchor: anchor,
      frontEdge: frontEdge,
      counts: [frontEdge: max(0, slotCount - 1)]
    )
  }

  static func portPoint(
    on edge: PortEdge,
    frame: CanvasRect,
    index: Int,
    count: Int
  ) -> CanvasPoint {
    let offset = (Double(index) - (Double(count) - 1) / 2)
      * ExpandedWorkspaceLayout.portPitch
    switch edge {
    case .top:
      return CanvasPoint(x: frame.midX + offset, y: frame.minY)
    case .bottom:
      return CanvasPoint(x: frame.midX + offset, y: frame.maxY)
    case .left:
      return CanvasPoint(x: frame.minX, y: frame.midY + offset)
    case .right:
      return CanvasPoint(x: frame.maxX, y: frame.midY + offset)
    }
  }

  private static func makeExpandedCurve(
    from port: WorkspacePort,
    to end: CanvasPoint
  ) -> CubicBezier {
    let start = port.point
    let outward = port.edge.outwardVector
    let tileOutward = port.tileEdge.outwardVector
    if port.edge == .left || port.edge == .right {
      let k = min(180, max(28, abs(end.x - start.x) * 0.45))
      let control1 = CanvasPoint(x: start.x + outward.x * k, y: start.y)
      let control2 = CanvasPoint(x: end.x + tileOutward.x * k, y: end.y)
      return CubicBezier(start: start, control1: control1, control2: control2, end: end)
    }
    let k = min(180, max(28, abs(end.y - start.y) * 0.45))
    let control1 = CanvasPoint(x: start.x, y: start.y + outward.y * k)
    let control2 = CanvasPoint(x: end.x, y: end.y + tileOutward.y * k)
    return CubicBezier(start: start, control1: control1, control2: control2, end: end)
  }

  public static func visible(
    in scene: Scene,
    viewport: CanvasViewport,
    viewSize: CanvasSize,
    selection _: Set<CanvasNodeID> = [],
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
      let tier = NodeRenderTierResolver.tier(
        frameHeight: frame.height,
        viewport: clampedViewport,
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
  public static func visible<Node: WorkspaceHarnessMember>(
    in scene: Scene,
    nodes: [Node],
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

  package static func visibleHarness<Node: WorkspaceHarnessMember>(
    in scene: Scene,
    nodes: [Node],
    viewport: CanvasViewport,
    viewSize: CanvasSize,
    selection _: Set<CanvasNodeID> = [],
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
        frameHeight: node.frame.height,
        viewport: clampedViewport,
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
