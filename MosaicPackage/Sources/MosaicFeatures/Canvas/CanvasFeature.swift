import ComposableArchitecture
import Dependencies
import Foundation
import MosaicCanvas
import MosaicCore

@Reducer
public struct CanvasFeature {
  @ObservableState
  public struct State: Equatable {
    public var nodes: IdentifiedArrayOf<CanvasNode>
    /// Durable workspace identity used by feature state and persistence.
    public var workspaceDomains: [CanvasWorkspace]
    /// Compatibility presentation state consumed by the rectangle canvas.
    /// Geometry here never participates in membership or directory decisions.
    public var workspaces: [CanvasWorkspacePresentation] {
      didSet { workspaceDomains = workspaces.map(\.workspace) }
    }
    public var workspacePresentations: [CanvasWorkspacePresentation] {
      get { workspaces }
      set { workspaces = newValue }
    }
    public var viewport: CanvasViewport
    public var selection: Set<CanvasNodeID>
    public var focusedNodeID: CanvasNodeID?
    /// The one tile presented fullscreen over the canvas viewport. Runtime-only
    /// — like focus and selection, it does not survive a relaunch — since it is
    /// a way of looking at the tile, not a change to its position or size.
    public var maximizedNodeID: CanvasNodeID?
    /// The workspace region presented fullscreen: its tiles are reprojected to
    /// fill the viewport at 1:1. Runtime-only for the same reason — nothing
    /// about the region's canvas geometry changes while it is presented.
    public var maximizedRegionID: UUID?
    public var backgroundStyle: CanvasBackgroundStyle
    /// The canvas view's current size, reported by the view layer. Runtime-only
    /// context for camera moves that must *fit* something on screen — zoom is
    /// meaningless without knowing how much room there is.
    public var viewSize: CanvasSize
    /// Room overview: tiles draw as glance cards and the camera may sit
    /// below the 0.36 thumbnail floor. Runtime-only, like maximize.
    public var isOverviewing: Bool
    public var taskImmersion: TaskImmersion?
    public var taskSessionTileIDs: Set<CanvasNodeID> = []
    public var suspendsTaskInputFocus = false
    /// Terminal tiles shown in their own window. Mirrored from the app
    /// feature, which owns it across rooms; the canvas draws a placeholder
    /// for them. Runtime-only, like maximize.
    public var poppedOutTileIDs: Set<CanvasNodeID> = []

    public init(
      nodes: IdentifiedArrayOf<CanvasNode> = [],
      workspaces: [CanvasWorkspacePresentation] = [],
      workspaceDomains: [CanvasWorkspace]? = nil,
      workspacePresentations: [CanvasWorkspacePresentation]? = nil,
      viewport: CanvasViewport = .default,
      selection: Set<CanvasNodeID> = [],
      focusedNodeID: CanvasNodeID? = nil,
      maximizedNodeID: CanvasNodeID? = nil,
      maximizedRegionID: UUID? = nil,
      backgroundStyle: CanvasBackgroundStyle = .grid,
      viewSize: CanvasSize = .zero,
      isOverviewing: Bool = false,
      taskImmersion: TaskImmersion? = nil
    ) {
      self.nodes = nodes
      let presentations = workspacePresentations ?? workspaces
      let domains = workspaceDomains ?? presentations.map(\.workspace)
      self.workspaceDomains = domains
      self.workspaces = domains.map { workspace in
        let presentation = presentations.first { $0.id == workspace.id }
        return CanvasWorkspacePresentation(
          workspace: workspace,
          frame: presentation?.frame ?? .zero,
          layout: presentation?.layout ?? .freeform,
          wallpaper: presentation?.wallpaper ?? .none
        )
      }
      self.viewport = viewport
      self.selection = selection
      self.focusedNodeID = focusedNodeID
      self.maximizedNodeID = maximizedNodeID
      self.maximizedRegionID = maximizedRegionID
      self.backgroundStyle = backgroundStyle
      self.viewSize = viewSize
      self.isOverviewing = isOverviewing
      self.taskImmersion = taskImmersion
    }

    public var sceneSnapshot: CanvasSceneSnapshot {
      CanvasSceneSnapshot(
        workspaceDomains: workspaceDomains,
        workspacePresentations: workspaces,
        nodes: Array(nodes),
        viewport: viewport,
        selection: selection,
        focusedNodeID: focusedNodeID,
        maximizedNodeID: maximizedNodeID,
        maximizedRegionID: maximizedRegionID,
        backgroundStyle: backgroundStyle,
        isOverviewing: isOverviewing,
        taskImmersion: taskImmersion,
        taskSessionTileIDs: taskSessionTileIDs,
        suspendsTaskInputFocus: suspendsTaskInputFocus,
        poppedOutTileIDs: poppedOutTileIDs
      )
    }

    /// True while a tile or a workspace is presented fullscreen — the signal
    /// the window layer uses to move the canvas into its dedicated
    /// screen-sized window. Ids that no longer resolve (a deleted tile, an
    /// unplaced region) present nothing.
    public var isPresentingTask: Bool { taskImmersion != nil && !isOverviewing }

    public var isPresentingMaximize: Bool {
      if let id = maximizedNodeID, nodes[id: id] != nil { return true }
      if let id = maximizedRegionID,
        workspaces.contains(where: { $0.id == id && $0.frame.width > 0 && $0.frame.height > 0 })
      {
        return true
      }
      return false
    }
  }

    public enum Action {
    case viewportSettled(CanvasViewport)
    /// Live camera motion that must not be treated as a settled save point —
    /// high-frequency interpolation frames from the agent surface.
    case viewportMoved(CanvasViewport)
    case selectionChanged(Set<CanvasNodeID>)
    case nodesMoved([CanvasNodeFrameUpdate])
    case focusNode(CanvasNodeID?)
    case taskImmersionSurfaceRequested(CanvasNodeID?)
    case taskImmersionExited
    /// Centers the viewport on a workspace region. With `fit`, also zooms so
    /// the whole region fills the view — the sidebar's and the settings
    /// menu's "go to this workspace" gesture.
    case focusRegion(CanvasWorkspacePresentation, fit: Bool)
    /// The canvas view was resized; keeps `viewSize` current for `fit`.
    case viewSizeChanged(CanvasSize)
    /// Regions were placed, moved or resized on the canvas — a user edit.
    case regionsChanged([CanvasWorkspacePresentation])
    /// Regions arrived from the store (creation, refresh). Same state change
    /// as `regionsChanged`, but *not* an edit: it must never enter the undo
    /// history, or undoing a workspace creation would half-work.
    case regionsLoaded([CanvasWorkspacePresentation])
    /// Tiles were reordered, which is also their draw order.
    case nodesReordered([CanvasNodeID])
    /// A region's layout was picked from the context menu.
    case regionLayoutChanged(id: UUID, layout: WorkspaceLayout)
    /// A region's title-strip color was picked from the context menu.
    case regionAccentChanged(id: UUID, accent: WorkspaceAccent)
    case regionWallpaperChanged(id: UUID, wallpaper: WorkspaceWallpaper)
    case nodeContentChanged(CanvasNodeID, String)
    case bindHostedAgent(CanvasNodeID, AgentTileConfiguration)
    case backgroundStyleChanged(CanvasBackgroundStyle)
    case createTile(
      kind: CanvasNodeKind,
      at: CanvasPoint? = nil,
      agent: AgentTool? = nil,
      content: String = "",
      workspaceID: UUID? = nil,
      snapToWorkspaceLayout: Bool = true,
      placeInFrontColumn: Bool = false
    )
    /// Duplicate a tile to the right or below, keeping kind/title/content.
    case cloneTile(CanvasNodeID, edge: TileCloneEdge)
    /// Files dragged in from outside the app, dropped at a point on the canvas.
    case filesDropped([DroppedFile], at: CanvasPoint)
    case deleteSelection
    /// The maximize button on a tile's title bar. Toggles: the same id turns it
    /// back off.
    case toggleMaximized(CanvasNodeID)
    /// The maximize button on a region's title strip, or the fullscreen
    /// header's exit button. Fullscreen is a way of *looking at* the workspace,
    /// not an edit to it — nothing about its canvas geometry changes, which is
    /// what makes restore free and exact.
    case toggleRegionMaximized(UUID)
    /// Esc with nothing focused, or the floating canvas preview: back to the
    /// canvas entirely, from whatever level fullscreen is at.
    case exitMaximized
    /// The close button on a tile's title bar — removes just that tile,
    /// regardless of what else is selected.
    case closeNode(CanvasNodeID)
    /// Assigns (or, with nil, removes) a tile's ⌘-digit camera shortcut.
    /// One digit maps to one tile per room, so assigning steals the digit
    /// from whatever tile held it.
    case setTileShortcut(CanvasNodeID, digit: Int?)
    /// ⌘-digit pressed. On the canvas the camera jumps to the tile; while a
    /// fullscreen presentation is up, the tile is maximized instead — the
    /// camera it would move is not on screen.
    case shortcutTriggered(digit: Int)
    /// The same "go to this tile" move, addressed by id instead of by chord —
    /// how the agent surface points the camera at a tile it just wrote.
    case focusTile(CanvasNodeID, fit: Bool)
    /// Keyboard zoom (⌘±): multiply zoom by `factor`, keeping `subject` under
    /// the view center when provided so a selection stays framed. No-op while
    /// a maximize presentation is up (there is no camera to move).
    case zoomBy(factor: Double, subject: CanvasRect?)
    /// Carries a tile block or a workspace to the nearest open ground — the
    /// declutter move. One action, not a forward to `nodesMoved` +
    /// `regionsChanged`, so one ⌘Z restores everything it moved.
    case moveToOpenSpace(OpenSpaceTarget)
    /// A swatch on a sticky tile was clicked.
    case stickyColorChanged(CanvasNodeID, StickyColor)
  }

  @Dependency(\.uuid) var uuid

  /// Breathing room around a fitted region, in world units per side.
  static let fitPadding: Double = 48
  /// Fitting never zooms *in* past this — a small region filling a large
  /// window at 3–4× would be a wall of huge chrome, not "a comfortable size".
  static let maximumFitZoom: Double = 1.5
  /// Legacy multiplicative step, kept for `zoomBy`. ⌘± and the chrome
  /// − / + row walk `zoomStops` instead. Gesture zoom stays continuous.
  static let keyboardZoomFactor: Double = 1.25
  /// Discrete stops for the chrome − / + row and ⌘±. Gesture zoom stays free.
  static let zoomStops: [Double] = [0.25, 0.50, 0.75, 1.0, 1.5, 2.0]
  /// Keyboard zoom glide — shorter than sidebar focus (0.9s), still eased.
  static let keyboardZoomDuration: TimeInterval = 0.28

  public enum ZoomStepDirection: Equatable, Sendable {
    case inward
    case outward
  }

  /// Offset between tiles when several arrive in one drop, so they land as a
  /// readable stack rather than exactly on top of each other.
  static let multiDropCascade: Double = 28

  static func slotTiles(
    in region: CanvasWorkspacePresentation,
    nodes: some Sequence<CanvasNode>
  ) -> [CanvasNode] {
    nodes.filter { $0.workspaceID == region.id && $0.kind.occupiesLayoutSlot }
  }

  static func reflowSlotTiles(
    in region: CanvasWorkspacePresentation,
    nodes: inout IdentifiedArrayOf<CanvasNode>
  ) {
    let slots = region.layout.slots(in: region.frame)
    var slotIndex = 0
    for node in nodes where node.workspaceID == region.id && node.kind.occupiesLayoutSlot {
      guard slotIndex < slots.count else { break }
      nodes[id: node.id]?.frame = slots[slotIndex]
      slotIndex += 1
    }
  }

  /// First spot near `center` where a frame of `size` overlaps nothing,
  /// searched outward in a square spiral. Regions, agent-created tiles and
  /// the declutter move place through the same search: new work must never
  /// bury existing work.
  ///
  /// A small tile inside a large workspace cannot walk out in a fixed number
  /// of small steps. The search first tries the four sides of the largest
  /// overlapping blocker, then spirals far enough to clear the occupied set.
  static func freeFrame(
    size: CanvasSize,
    near center: CanvasPoint,
    avoiding occupied: [CanvasRect],
    margin: Double = 40
  ) -> CanvasRect {
    func candidate(centeredOn point: CanvasPoint) -> CanvasRect {
      CanvasRect(
        x: point.x - size.width / 2,
        y: point.y - size.height / 2,
        width: size.width,
        height: size.height
      )
    }
    func isClear(_ frame: CanvasRect) -> Bool {
      let padded = frame.expanded(by: margin / 2)
      return !occupied.contains(where: { $0.intersects(padded) })
    }

    let origin = candidate(centeredOn: center)
    if isClear(origin) { return origin }

    var searchCenter = center
    let blockers = occupied.filter { $0.intersects(origin.expanded(by: margin / 2)) }
    if let blocker = blockers.max(by: { $0.width * $0.height < $1.width * $1.height }) {
      let exits = Self.cardinalExits(
        from: blocker,
        size: size,
        margin: margin,
        toward: center
      )
      if let clear = exits.first(where: { isClear(candidate(centeredOn: $0)) }) {
        return candidate(centeredOn: clear)
      }
      if let nearest = exits.first {
        searchCenter = nearest
      }
    }

    let step = size.width + margin
    let verticalStep = size.height + margin
    let rings = Self.freeFrameRingCount(
      size: size,
      center: searchCenter,
      occupied: occupied,
      margin: margin
    )
    for ring in 0..<rings {
      for dy in -ring...ring {
        for dx in -ring...ring where abs(dx) == ring || abs(dy) == ring || ring == 0 {
          let frame = candidate(
            centeredOn: CanvasPoint(
              x: searchCenter.x + Double(dx) * step,
              y: searchCenter.y + Double(dy) * verticalStep
            )
          )
          if isClear(frame) { return frame }
        }
      }
    }
    return origin
  }

  private static let freeFrameMinimumRings = 12
  private static let freeFrameMaximumRings = 64

  static func freeFrameRingCount(
    size: CanvasSize,
    center: CanvasPoint,
    occupied: [CanvasRect],
    margin: Double
  ) -> Int {
    let step = min(size.width + margin, size.height + margin)
    guard step > 0 else { return freeFrameMinimumRings }
    var reach = step * Double(freeFrameMinimumRings)
    for rect in occupied {
      reach = max(reach, abs(rect.minX - center.x))
      reach = max(reach, abs(rect.maxX - center.x))
      reach = max(reach, abs(rect.minY - center.y))
      reach = max(reach, abs(rect.maxY - center.y))
    }
    reach += max(size.width, size.height) + margin
    return min(freeFrameMaximumRings, max(freeFrameMinimumRings, Int(reach / step) + 2))
  }

  static func cardinalExits(
    from blocker: CanvasRect,
    size: CanvasSize,
    margin: Double,
    toward center: CanvasPoint
  ) -> [CanvasPoint] {
    let pad = margin / 2
    let halfW = size.width / 2
    let halfH = size.height / 2
    let points = [
      CanvasPoint(x: blocker.minX - pad - halfW, y: center.y),
      CanvasPoint(x: blocker.maxX + pad + halfW, y: center.y),
      CanvasPoint(x: center.x, y: blocker.minY - pad - halfH),
      CanvasPoint(x: center.x, y: blocker.maxY + pad + halfH),
    ]
    return points.sorted { $0.distance(to: center) < $1.distance(to: center) }
  }

  /// Clearance kept around a relocated subject, per side.
  static let openSpaceMargin: Double = 40

  /// The move that carries `target` to the nearest open ground, or nil when
  /// there is nothing to do — the subject already sits clear, or the spiral
  /// found no clear ground within its reach.
  ///
  /// A tile block is decluttered without changing its explicit membership.
  static func openSpaceRelocation(
    nodes: IdentifiedArrayOf<CanvasNode>,
    workspaces: [CanvasWorkspacePresentation],
    target: OpenSpaceTarget
  ) -> OpenSpaceRelocation? {
    if case let .workspace(id) = target {
      return WorkspaceOpenSpace(id: id, nodes: Array(nodes), workspaces: workspaces)?.relocation()
    }
    guard
      let occupancy = Self.openSpaceOccupancy(
        nodes: nodes,
        workspaces: workspaces,
        target: target
      )
    else { return nil }
    let destination = Self.freeFrame(
      size: occupancy.subject.size,
      near: occupancy.subject.center,
      avoiding: occupancy.occupied,
      margin: openSpaceMargin
    )
    guard destination != occupancy.subject else { return nil }
    let delta = CanvasPoint(
      x: destination.minX - occupancy.subject.minX,
      y: destination.minY - occupancy.subject.minY
    )
    return OpenSpaceRelocation(
      oldBounds: occupancy.subject,
      newBounds: destination,
      nodeUpdates: nodes
        .filter { occupancy.movingIDs.contains($0.id) }
        .map { CanvasNodeFrameUpdate(id: $0.id, frame: $0.frame.offset(by: delta)) },
      regionID: occupancy.regionID,
      regionFrame: occupancy.regionID != nil ? destination : nil
    )
  }

  /// True when the subject already sits clear of every obstacle the move
  /// would route around — including, for a tile block, every workspace.
  static func isAlreadyInOpenSpace(
    nodes: IdentifiedArrayOf<CanvasNode>,
    workspaces: [CanvasWorkspacePresentation],
    target: OpenSpaceTarget
  ) -> Bool {
    if case let .workspace(id) = target {
      return WorkspaceOpenSpace(id: id, nodes: Array(nodes), workspaces: workspaces)?.isClear ?? true
    }
    guard
      let occupancy = Self.openSpaceOccupancy(
        nodes: nodes,
        workspaces: workspaces,
        target: target
      )
    else { return true }
    let padded = occupancy.subject.expanded(by: openSpaceMargin / 2)
    return !occupancy.occupied.contains { $0.intersects(padded) }
  }

  private struct OpenSpaceOccupancy {
    var movingIDs: Set<CanvasNodeID>
    var subject: CanvasRect
    var regionID: UUID?
    var occupied: [CanvasRect]
  }

  private static func openSpaceOccupancy(
    nodes: IdentifiedArrayOf<CanvasNode>,
    workspaces: [CanvasWorkspacePresentation],
    target: OpenSpaceTarget
  ) -> OpenSpaceOccupancy? {
    let movingIDs: Set<CanvasNodeID>
    let subject: CanvasRect
    var regionID: UUID?
    switch target {
    case .workspace:
      return nil
    case let .nodes(ids):
      let moving = nodes.filter { ids.contains($0.id) }
      guard let first = moving.first else { return nil }
      movingIDs = Set(moving.map(\.id))
      subject = moving.dropFirst().reduce(first.frame) { $0.union($1.frame) }
    case let .region(id):
      guard let region = workspaces.first(where: { $0.id == id }),
        region.frame.width > 0, region.frame.height > 0
      else { return nil }
      regionID = id
      movingIDs = Set(nodes.filter { $0.workspaceID == id }.map(\.id))
      subject = region.frame
    }
    let occupied =
      nodes.filter { !movingIDs.contains($0.id) }.map(\.frame)
      + workspaces
        .filter { $0.id != regionID && $0.frame.width > 0 && $0.frame.height > 0 }
        .map(\.frame)
    return OpenSpaceOccupancy(
      movingIDs: movingIDs,
      subject: subject,
      regionID: regionID,
      occupied: occupied
    )
  }

  /// A sticky names itself from its first line. Notes have a real title.
  static func newTile(id: CanvasNodeID, kind: CanvasNodeKind, frame: CanvasRect,
    agent: AgentTool? = nil, content: String = "", workspaceID: UUID? = nil) -> CanvasNode {
    let title: String
    if kind == .agent, let profile = AgentTileConfiguration.parse(content: content)?.profile {
      title = profile.name
    } else if agent == nil, !content.isEmpty, kind == .note || kind == .sticky || kind == .text {
      title = noteTitle(for: content, kind: kind)
    } else {
      title = agent?.title ?? defaultTitle(for: kind)
    }
    var storedContent = agent?.rawValue ?? content
    var profile: AgentProfile?
    if kind == .agent, var configuration = AgentTileConfiguration.parse(content: storedContent) {
      profile = configuration.profile
      if profile != nil {
        configuration.profile = nil
        storedContent = configuration.contentValue
      }
    }
    return CanvasNode(id: id, kind: kind, title: title, frame: frame,
      content: storedContent, workspaceID: workspaceID,
      stickyColor: kind == .sticky ? .standard : nil, profile: profile)
  }

  static func noteTitle(for content: String, kind: CanvasNodeKind = .note) -> String {
    let line =
      content
      .split(whereSeparator: \.isNewline)
      .first?
      .trimmingCharacters(in: .whitespaces) ?? ""
    guard !line.isEmpty else { return defaultTitle(for: kind) }
    guard line.count > noteTitleLimit else { return line }
    return line.prefix(noteTitleLimit).trimmingCharacters(in: .whitespaces) + "…"
  }

  private static let noteTitleLimit = 42

  /// The zoom at which `frame` (plus padding) exactly fits `viewSize`.
  /// Falls back when the view has no size yet — headless, or before layout.
  static func fitZoom(for frame: CanvasRect, in viewSize: CanvasSize, fallback: Double) -> Double {
    guard !viewSize.isEmpty, frame.width > 0, frame.height > 0 else { return fallback }
    let padded = frame.expanded(by: fitPadding)
    return min(
      maximumFitZoom,
      min(viewSize.width / padded.width, viewSize.height / padded.height)
    )
  }

  /// Union of every workspace plate and tile. Nil when the room is empty.
  static func roomFrame(
    nodes: some Sequence<CanvasNode>,
    workspaces: some Sequence<CanvasWorkspacePresentation>
  ) -> CanvasRect? {
    var union: CanvasRect?
    for region in workspaces where !region.frame.isEmpty {
      union = union.map { $0.union(region.frame) } ?? region.frame
    }
    for node in nodes where !node.frame.isEmpty {
      union = union.map { $0.union(node.frame) } ?? node.frame
    }
    return union
  }

  /// Fit the room for overview. No 0.36 thumbnail floor — glance rendering
  /// replaced it. Still clamped to `CanvasViewport.minimumZoom`.
  static func overviewViewport(
    fitting frame: CanvasRect,
    in viewSize: CanvasSize,
    fallback: Double
  ) -> CanvasViewport {
    CanvasViewport(
      center: frame.center,
      zoom: fitZoom(for: frame, in: viewSize, fallback: fallback)
    ).clamped()
  }

  /// Next viewport after a keyboard zoom step. When `subject` is set, the
  /// camera centers on it so the selection (or workspace) stays framed;
  /// otherwise zoom is about the current center.
  static func viewportAfterKeyboardZoom(
    current: CanvasViewport,
    factor: Double,
    subject: CanvasRect?
  ) -> CanvasViewport {
    viewportBySettingZoom(
      current: current,
      zoom: current.zoom * factor,
      subject: subject
    )
  }

  /// Next stop on `zoomStops` in `direction`. Already past the last stop
  /// keeps the current zoom — pinch can still go further.
  static func nextZoomStop(from zoom: Double, direction: ZoomStepDirection) -> Double {
    let epsilon = 0.001
    switch direction {
    case .inward:
      return zoomStops.first { $0 > zoom + epsilon } ?? zoom
    case .outward:
      return zoomStops.last { $0 < zoom - epsilon } ?? zoom
    }
  }

  static func viewportBySettingZoom(
    current: CanvasViewport,
    zoom: Double,
    subject: CanvasRect?
  ) -> CanvasViewport {
    var next = current
    next.zoom = zoom
    if let subject, subject.width > 0, subject.height > 0 {
      next.center = subject.center
    }
    return next.clamped()
  }

  /// Bounding frame of the selected tiles, if any.
  static func selectionFrame(
    nodes: IdentifiedArrayOf<CanvasNode>,
    selection: Set<CanvasNodeID>
  ) -> CanvasRect? {
    unionFrame(nodes.compactMap { selection.contains($0.id) ? $0.frame : nil })
  }

  /// Bounding frame of every tile, if any.
  static func nodesFrame(nodes: some Sequence<CanvasNode>) -> CanvasRect? {
    unionFrame(nodes.map(\.frame))
  }

  /// Selection, else the active workspace, else nil (zoom about camera center).
  static func zoomSubject(
    nodes: IdentifiedArrayOf<CanvasNode>,
    selection: Set<CanvasNodeID>,
    workspaces: [CanvasWorkspacePresentation],
    activeWorkspaceID: UUID?
  ) -> CanvasRect? {
    if let selection = selectionFrame(nodes: nodes, selection: selection) {
      return selection
    }
    if let workspaceID = activeWorkspaceID,
      let region = workspaces.first(where: { $0.id == workspaceID }),
      region.frame.width > 0,
      region.frame.height > 0
    {
      return region.frame
    }
    return nil
  }

  private static func unionFrame(_ frames: [CanvasRect]) -> CanvasRect? {
    guard let first = frames.first else { return nil }
    return frames.dropFirst().reduce(first) { $0.union($1) }
  }

  public init() {}

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case let .viewportSettled(viewport):
        state.viewport = viewport.clamped()
        return .none

      case let .viewportMoved(viewport):
        state.viewport = viewport.clamped()
        return .none

      case let .selectionChanged(selection):
        state.selection = selection
        if let focused = state.focusedNodeID, !selection.contains(focused) {
          state.focusedNodeID = selection.first
        }
        return .none

      case let .nodesMoved(updates):
        for update in updates {
          state.nodes[id: update.id]?.frame = update.frame
        }
        return .none

      case let .regionsChanged(regions), let .regionsLoaded(regions):
        state.workspaces = regions
        // The fullscreen region can be unplaced or removed from elsewhere —
        // its close button, the sidebar. A dangling id would keep presenting
        // a workspace that no longer exists on the canvas.
        if let id = state.maximizedRegionID,
          !regions.contains(where: { $0.id == id && $0.frame.width > 0 && $0.frame.height > 0 })
        {
          state.maximizedRegionID = nil
        }
        return .none

      case let .nodesReordered(order):
        // Reordering is the canvas telling us its draw order changed; mirror it
        // so the next save writes the same zIndex the user is looking at.
        var reordered: IdentifiedArrayOf<CanvasNode> = []
        for id in order {
          if let node = state.nodes[id: id] { reordered.append(node) }
        }
        for node in state.nodes where reordered[id: node.id] == nil {
          reordered.append(node)
        }
        state.nodes = reordered
        return .none

      case let .regionAccentChanged(id, accent):
        guard let index = state.workspaces.firstIndex(where: { $0.id == id }) else { return .none }
        state.workspaces[index].accent = accent
        return .none

      case let .regionWallpaperChanged(id, wallpaper):
        guard let index = state.workspaces.firstIndex(where: { $0.id == id }) else { return .none }
        state.workspaces[index].wallpaper = wallpaper
        return .none

      case let .regionLayoutChanged(id, layout):
        guard let index = state.workspaces.firstIndex(where: { $0.id == id }) else { return .none }
        let region = state.workspaces[index]
        let resolved =
          layout == .fill
          ? WorkspaceLayout.filling(tileCount: Self.slotTiles(in: region, nodes: state.nodes).count)
          : layout
        state.workspaces[index].layout = resolved
        guard resolved.grid != nil else { return .none }
        Self.reflowSlotTiles(in: state.workspaces[index], nodes: &state.nodes)
        return .none

      case let .focusRegion(region, fit):
        // One room, one canvas: focusing a workspace moves the camera, it does
        // not swap what is on the canvas.
        state.viewport = CanvasViewport(
          center: region.frame.center,
          zoom: fit
            ? Self.fitZoom(for: region.frame, in: state.viewSize, fallback: state.viewport.zoom)
            : state.viewport.zoom
        )
        .clamped()
        return .none

      case let .viewSizeChanged(size):
        state.viewSize = size
        return .none

      case let .taskImmersionSurfaceRequested(id):
        state.showTaskSurface(id)
        return .none

      case .taskImmersionExited:
        state.exitTaskImmersion(restoringOrigin: true)
        return .none

      case let .focusNode(id):
        if let immersion = state.taskImmersion {
          if id == immersion.sessionTileID {
            state.showTaskSurface(nil)
          } else if let id, id != immersion.reviewTileID {
            state.exitTaskImmersion(restoringOrigin: false)
          }
        }
        state.focusedNodeID = id
        if let id {
          state.selection = [id]
        }
        // Focus moving to a different tile — including to nothing, via Esc or
        // an empty-canvas click — ends the maximize. It must never follow focus
        // to whatever tile is clicked next; only its own button opens it.
        if let maximizedNodeID = state.maximizedNodeID, maximizedNodeID != id {
          state.maximizedNodeID = nil
        }
        return .none

      case let .nodeContentChanged(id, content):
        guard var node = state.nodes[id: id], node.content != content else { return .none }
        if node.agentConfiguration?.requiresExplicitResume == true {
          guard let updated = AgentTileConfiguration.parse(content: content),
            updated.requiresExplicitResume == true,
            updated.tool == node.agentTool,
            updated.sessionID == node.agentConfiguration?.sessionID,
            updated.workingDirectory == node.agentConfiguration?.workingDirectory
          else { return .none }
        }
        guard node.taskReview == nil else { return .none }
        node.content = content
        if node.kind.isSelfTitling {
          node.title = Self.noteTitle(for: content, kind: node.kind)
        }
        if node.kind == .text {
          node.frame.size = TextTileMetrics.fittedSize(for: content, width: node.frame.width,
            hasProfile: node.effectiveProfile != nil)
        }
        // Assign the whole node so Observation sees the mutation. Field writes
        // through `nodes[id:]?.frame` can stay invisible to the canvas observe.
        state.nodes[id: id] = node
        return .none

      case let .bindHostedAgent(id, configuration):
        guard configuration.sessionID != nil else { return .none }
        guard var node = state.nodes[id: id] else { return .none }
        guard node.agentConfiguration?.requiresExplicitResume != true else { return .none }
        guard node.kind == .terminal || node.kind == .agent else { return .none }
        if node.kind == .agent, let existing = node.agentTool, existing != configuration.tool {
          return .none
        }
        var binding = configuration
        // Discovery may finish after a picker edit. The current tile owns the
        // profile; a stale runtime callback must never restore a removed one.
        binding.profile = node.profile == nil ? node.effectiveProfile : nil
        let content = binding.contentValue
        var changed = false
        if node.kind != .agent {
          node.kind = .agent
          if node.title == defaultTitle(for: .terminal) {
            node.title = configuration.tool.title
          }
          changed = true
        }
        if node.content != content {
          node.content = content
          changed = true
        }
        guard changed else { return .none }
        state.nodes[id: id] = node
        return .none

      case let .backgroundStyleChanged(style):
        state.backgroundStyle = style
        return .none

      case let .createTile(
        kind, point, agent, content, workspaceID, snapToWorkspaceLayout, placeInFrontColumn
      ):
        if let workspaceID,
          !state.workspaces.contains(where: { $0.id == workspaceID })
        {
          return .none
        }
        let id = CanvasNodeID(rawValue: uuid())
        let size = defaultSize(for: kind)
        let frame: CanvasRect
        if placeInFrontColumn,
          let workspaceID,
          let workspace = state.workspaceDomains.first(where: { $0.id == workspaceID }),
          let anchor = workspace.anchor
        {
          let members = state.nodes.filter {
            $0.workspaceID == workspaceID && !$0.frame.isEmpty
          }
          frame = WorkspaceHarnessGeometry.nextFrontColumnFrame(
            workspaceID: workspaceID,
            anchor: anchor,
            members: Array(members),
            size: size
          )
        } else {
          let center = point ?? state.viewport.center
          frame = Self.freeFrame(
            size: size,
            near: center,
            avoiding: state.nodes.map(\.frame)
          )
        }
        let node = Self.newTile(id: id, kind: kind, frame: frame, agent: agent,
          content: content, workspaceID: workspaceID)
        state.nodes.append(node)
        state.selection = [id]
        state.focusedNodeID = id
        return .none

      case let .cloneTile(id, edge):
        guard let source = state.nodes[id: id] else { return .none }
        let gap = Self.cloneGap
        let origin: CanvasPoint =
          switch edge {
          case .right:
            CanvasPoint(x: source.frame.maxX + gap, y: source.frame.minY)
          case .bottom:
            CanvasPoint(x: source.frame.minX, y: source.frame.maxY + gap)
          }
        let cloneID = CanvasNodeID(rawValue: uuid())
        var clone = source
        clone.id = cloneID
        clone.frame = CanvasRect(origin: origin, size: source.frame.size)
        // A clone is a new tile: it does not inherit the camera chord.
        clone.shortcutDigit = nil
        clone.taskReview = nil
        if clone.kind == .agent, let configuration = clone.agentConfiguration {
          var fresh = configuration.forgettingSession()
          if clone.profile != nil { fresh.profile = nil }
          clone.content = fresh.contentValue
        }
        state.nodes.append(clone)
        state.selection = [cloneID]
        state.focusedNodeID = cloneID
        return .none

      case let .filesDropped(files, point):
        guard !files.isEmpty else { return .none }
        var claimed: [CanvasRect] = []
        var created: [CanvasNodeID] = []
        for (index, file) in files.enumerated() {
          let id = CanvasNodeID(rawValue: uuid())
          let cascade = Double(index) * Self.multiDropCascade
          let center = CanvasPoint(x: point.x + cascade, y: point.y + cascade)
          let frame = Self.freeFrame(
            size: file.kind == .image ? file.tileSize() : defaultSize(for: file.kind),
            near: center,
            avoiding: state.nodes.map(\.frame) + claimed
          )
          claimed.append(frame)
          created.append(id)
          state.nodes.append(
            CanvasNode(
              id: id,
              kind: file.kind,
              title: file.title,
              frame: frame,
              content: Self.droppedContent(for: file),
              workspaceID: nil
            )
          )
        }
        state.selection = Set(created)
        state.focusedNodeID = created.last
        return .none

      case .deleteSelection:
        guard !state.selection.isEmpty else { return .none }
        let removing = state.selection
        if let immersion = state.taskImmersion {
          if removing.contains(immersion.sessionTileID) {
            state.exitTaskImmersion(restoringOrigin: true)
          } else if let reviewID = immersion.reviewTileID, removing.contains(reviewID) {
            state.showTaskSurface(nil)
          }
        }
        state.nodes.removeAll { removing.contains($0.id) }
        state.selection = []
        state.focusedNodeID = nil
        if let maximizedNodeID = state.maximizedNodeID, removing.contains(maximizedNodeID) {
          state.maximizedNodeID = nil
        }
        return .none

      case let .toggleMaximized(id):
        // A tile in its own window has nothing on the canvas to fill the
        // viewport with.
        if state.poppedOutTileIDs.contains(id) { return .none }
        if state.taskImmersion != nil {
          state.exitTaskImmersion(restoringOrigin: true)
          return .none
        }
        if state.maximizedNodeID == id {
          // Back out one level: a tile maximized from inside a fullscreen
          // workspace restores to that workspace, still fullscreen.
          state.maximizedNodeID = nil
        } else {
          state.maximizedNodeID = id
          state.focusedNodeID = id
          state.selection = [id]
        }
        return .none

      case let .toggleRegionMaximized(id):
        state.exitTaskImmersion(restoringOrigin: false)
        if state.maximizedRegionID == id {
          state.maximizedRegionID = nil
        } else {
          state.maximizedRegionID = id
        }
        // Whichever way it went, any tile-level maximize belonged to the
        // presentation that just ended.
        state.maximizedNodeID = nil
        return .none

      case .exitMaximized:
        if state.taskImmersion != nil { return .none }
        state.maximizedNodeID = nil
        state.maximizedRegionID = nil
        return .none

      case let .closeNode(id):
        if state.taskImmersion?.sessionTileID == id {
          state.exitTaskImmersion(restoringOrigin: true)
        } else if state.taskImmersion?.reviewTileID == id {
          state.showTaskSurface(nil)
        }
        state.nodes.remove(id: id)
        state.selection.remove(id)
        if state.focusedNodeID == id { state.focusedNodeID = nil }
        if state.maximizedNodeID == id { state.maximizedNodeID = nil }
        return .none

      case let .setTileShortcut(id, digit):
        state.setShortcut(digit, forNode: id)
        return .none

      case let .zoomBy(factor, subject):
        guard !state.isPresentingMaximize, !state.isPresentingTask, factor > 0, factor != 1 else { return .none }
        state.viewport = Self.viewportAfterKeyboardZoom(
          current: state.viewport,
          factor: factor,
          subject: subject
        )
        return .none

      case let .moveToOpenSpace(target):
        guard
          let relocation = Self.openSpaceRelocation(
            nodes: state.nodes,
            workspaces: state.workspaces,
            target: target
          )
        else { return .none }
        for update in relocation.nodeUpdates {
          state.nodes[id: update.id]?.frame = update.frame
        }
        if let regionID = relocation.regionID,
          let frame = relocation.regionFrame,
          let index = state.workspaces.firstIndex(where: { $0.id == regionID })
        {
          state.workspaces[index].frame = frame
          state.workspaces[index].anchor = relocation.regionAnchor ?? frame.center
        }
        if case .nodes = target {
          state.selection = Set(relocation.nodeUpdates.map(\.id))
        }
        return .none

      case let .stickyColorChanged(id, color):
        guard state.nodes[id: id]?.kind == .sticky else { return .none }
        state.nodes[id: id]?.stickyColor = color
        return .none

      case let .shortcutTriggered(digit):
        guard let node = state.nodes.first(where: { $0.shortcutDigit == digit }) else {
          return .none
        }
        state.focusTile(node.id)
        return .none

      case let .focusTile(id, fit):
        state.focusTile(id, fit: fit)
        return .none
      }
    }
  }
}

extension CanvasFeature.State {
  /// Assigns (or, with nil, removes) a tile's ⌘-digit camera shortcut.
  ///
  /// Shared by the tile settings menu and the agent surface so the room-unique
  /// rule has exactly one implementation.
  mutating func showTaskSurface(_ reviewID: CanvasNodeID?) {
    guard var immersion = taskImmersion else { return }
    if let reviewID {
      guard nodes[id: reviewID]?.taskReview?.taskID == immersion.taskID else { return }
    }
    immersion.reviewTileID = reviewID
    taskImmersion = immersion
    if !isOverviewing {
      focusedNodeID = immersion.presentedNodeID
      selection = [immersion.presentedNodeID]
    }
  }

  mutating func exitTaskImmersion(restoringOrigin: Bool) {
    guard let immersion = taskImmersion else { return }
    taskImmersion = nil
    guard restoringOrigin else { return }
    viewport = immersion.originViewport
    let survivingIDs = Set(nodes.map(\.id))
    selection = immersion.originSelection.intersection(survivingIDs)
    focusedNodeID = immersion.originFocusedNodeID.flatMap { survivingIDs.contains($0) ? $0 : nil }
  }

  mutating func setShortcut(_ digit: Int?, forNode id: CanvasNodeID) {
    guard nodes[id: id] != nil else { return }
    if let digit {
      // One digit, one tile: the previous holder loses it silently.
      for node in nodes where node.shortcutDigit == digit && node.id != id {
        nodes[id: node.id]?.shortcutDigit = nil
      }
    }
    nodes[id: id]?.shortcutDigit = digit
  }

  /// Puts a tile in front of the user: on the canvas the camera centers on it,
  /// while a fullscreen presentation is up it is maximized instead — the
  /// camera that would move is not on screen.
  ///
  /// - Parameter fit: also size the camera to the tile, the way the sidebar
  ///   fits a workspace. An agent asking for focus keeps the user's zoom.
  mutating func focusTile(_ id: CanvasNodeID, fit: Bool = false) {
    guard let node = nodes[id: id] else { return }
    if let immersion = taskImmersion {
      if id == immersion.sessionTileID {
        showTaskSurface(nil)
        return
      }
      exitTaskImmersion(restoringOrigin: false)
    }
    // Either way the tile becomes the one being used — same as clicking it.
    selection = [node.id]
    focusedNodeID = node.id
    if isPresentingMaximize {
      maximizedNodeID = node.id
    } else {
      viewport = CanvasViewport(
        center: node.frame.center,
        zoom: fit
          ? CanvasFeature.fitZoom(for: node.frame, in: viewSize, fallback: viewport.zoom)
          : viewport.zoom
      )
      .clamped()
    }
  }
}

/// Where a cloned tile is placed relative to its source.
public enum TileCloneEdge: Equatable, Sendable {
  case right
  case bottom
}

/// What "move to open space" is asked to carry: a set of tiles moving as one
/// block, or a workspace region with everything it holds.
public enum OpenSpaceTarget: Equatable, Sendable {
  case nodes(Set<CanvasNodeID>)
  case region(UUID)
  case workspace(UUID)
}

/// A computed declutter move: where the subject sits now, where it lands, and
/// every frame that changes on the way. The view layer frames its camera from
/// the bounds; the reducer applies the updates.
struct OpenSpaceRelocation: Equatable {
  var oldBounds: CanvasRect
  var newBounds: CanvasRect
  var nodeUpdates: [CanvasNodeFrameUpdate]
  var regionID: UUID?
  var regionFrame: CanvasRect?
  var regionAnchor: CanvasPoint? = nil
}

extension CanvasFeature {
  /// Gap between a tile and its clone, in world units.
  static let cloneGap: Double = 16

  /// Durable `content` for a dropped file. Folders and worktree checkouts pin
  /// their path; images and code tiles store the path as the body.
  static func droppedContent(for file: DroppedFile) -> String {
    switch file.kind {
    case .files:
      FilesTileConfiguration(rootPath: file.path).contentValue
    case .git:
      GitTileConfiguration(rootPath: file.path).contentValue
    default:
      file.path
    }
  }
}

/// Shared with the agent surface, so an agent-made tile is named and sized
/// exactly like one made from the canvas menu.
func defaultTitle(for kind: CanvasNodeKind) -> String {
  switch kind {
  case .note: "Note"
  case .sticky: "Sticky"
  case .text: "Text"
  case .terminal: "Terminal"
  case .web: "Web"
  case .agent: "Agent"
  case .image: "Image"
  case .code: "Code"
  case .files: "Files"
  case .git: "Git"
  case .rain: "Digital Rain"
  case .drops: "Rain"
  case .noise: "White Noise"
  case .windowStream: "Window"
  case .placeholder: "Tile"
  }
}

func defaultSize(for kind: CanvasNodeKind) -> CanvasSize {
  switch kind {
  case .note:
    CanvasSize(width: 240, height: 160)
  case .sticky:
    // Wider than a note, like the physical thing it imitates.
    CanvasSize(width: 260, height: 180)
  case .text:
    TextTileMetrics.defaultSize
  case .terminal:
    CanvasSize(width: 320, height: 200)
  case .agent:
    CanvasSize(width: 380, height: 260)
  case .web:
    // Narrower than this and most sites switch to their phone layout, which is
    // not what anybody put a page on a canvas to look at.
    CanvasSize(width: 480, height: 360)
  case .image:
    CanvasSize(width: 320, height: 240)
  case .code:
    CanvasSize(width: 420, height: 320)
  case .files:
    // Two panes side by side: a tree narrower than this stops being a tree.
    CanvasSize(width: 560, height: 380)
  case .git:
    CanvasSize(width: 560, height: 380)
  case .rain, .drops:
    CanvasSize(width: 320, height: 240)
  case .noise:
    CanvasSize(width: 240, height: 160)
  case .windowStream:
    // Wider than the other kinds: it shows somebody else's window, and most
    // windows are landscape. A 16:10-ish tile letterboxes the least.
    CanvasSize(width: 360, height: 250)
  case .placeholder:
    CanvasSize(width: 220, height: 140)
  }
}
