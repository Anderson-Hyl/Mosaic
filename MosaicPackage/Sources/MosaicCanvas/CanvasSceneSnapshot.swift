import AppKit
import MosaicCore

public struct CanvasSceneSnapshot: Equatable, Sendable {
  /// Workspace regions drawn on this room's canvas, below the tiles.
  public var workspaces: [CanvasWorkspaceRegion]
  public var nodes: [CanvasNode]
  public var viewport: CanvasViewport
  public var selection: Set<CanvasNodeID>
  public var focusedNodeID: CanvasNodeID?
  /// The one tile presented fullscreen, filling the canvas viewport.
  public var maximizedNodeID: CanvasNodeID?
  /// The workspace region presented fullscreen, its tiles reprojected to fill
  /// the viewport. Like `maximizedNodeID` this is a way of *looking at* the
  /// workspace, never a change to its canvas geometry.
  public var maximizedRegionID: UUID?
  public var backgroundStyle: CanvasBackgroundStyle
  public var isOverviewing: Bool
  public var loopTasks: [LoopTask]
  public var loopArmed: Set<UUID>

  public init(
    workspaces: [CanvasWorkspaceRegion] = [],
    nodes: [CanvasNode] = [],
    viewport: CanvasViewport = .default,
    selection: Set<CanvasNodeID> = [],
    focusedNodeID: CanvasNodeID? = nil,
    maximizedNodeID: CanvasNodeID? = nil,
    maximizedRegionID: UUID? = nil,
    backgroundStyle: CanvasBackgroundStyle = .grid,
    isOverviewing: Bool = false,
    loopTasks: [LoopTask] = [],
    loopArmed: Set<UUID> = []
  ) {
    self.workspaces = workspaces
    self.nodes = nodes
    self.viewport = viewport
    self.selection = selection
    self.focusedNodeID = focusedNodeID
    self.maximizedNodeID = maximizedNodeID
    self.maximizedRegionID = maximizedRegionID
    self.backgroundStyle = backgroundStyle
    self.isOverviewing = isOverviewing
    self.loopTasks = loopTasks
    self.loopArmed = loopArmed
  }

  /// Feature-facing initializer. Durable workspace values and compatibility
  /// presentation DTOs cross into the canvas here; only this presentation
  /// boundary constructs the legacy region adapter.
  public init(
    workspaceDomains: [CanvasWorkspace],
    workspacePresentations: [CanvasWorkspacePresentation] = [],
    nodes: [CanvasNode] = [],
    viewport: CanvasViewport = .default,
    selection: Set<CanvasNodeID> = [],
    focusedNodeID: CanvasNodeID? = nil,
    maximizedNodeID: CanvasNodeID? = nil,
    maximizedRegionID: UUID? = nil,
    backgroundStyle: CanvasBackgroundStyle = .grid,
    isOverviewing: Bool = false,
    loopTasks: [LoopTask] = [],
    loopArmed: Set<UUID> = []
  ) {
    self.workspaces = workspaceDomains.map { workspace in
      let presentation = workspacePresentations.first { $0.id == workspace.id }
      return CanvasWorkspaceRegion(
        presentation: presentation
          ?? CanvasWorkspacePresentation(workspace: workspace)
      )
    }
    self.nodes = nodes
    self.viewport = viewport
    self.selection = selection
    self.focusedNodeID = focusedNodeID
    self.maximizedNodeID = maximizedNodeID
    self.maximizedRegionID = maximizedRegionID
    self.backgroundStyle = backgroundStyle
    self.isOverviewing = isOverviewing
    self.loopTasks = loopTasks
    self.loopArmed = loopArmed
  }

  public func node(id: CanvasNodeID) -> CanvasNode? {
    nodes.first { $0.id == id }
  }

  /// The tile to present fullscreen, if the id still resolves to one.
  public var maximizedNode: CanvasNode? {
    guard let maximizedNodeID else { return nil }
    return nodes.first { $0.id == maximizedNodeID }
  }

  /// The region to present fullscreen. An unplaced region (zero frame) has
  /// nothing to show, so a lingering id simply resolves to nothing.
  public var maximizedRegion: CanvasWorkspaceRegion? {
    guard let maximizedRegionID else { return nil }
    return workspaces.first {
      $0.id == maximizedRegionID && $0.frame.width > 0 && $0.frame.height > 0
    }
  }

  /// True while a tile or a region takes over the viewport.
  public var isPresentingMaximize: Bool {
    maximizedNode != nil || maximizedRegion != nil
  }
}

public struct CanvasNodeFrameUpdate: Equatable, Sendable {
  public var id: CanvasNodeID
  public var frame: CanvasRect

  public init(id: CanvasNodeID, frame: CanvasRect) {
    self.id = id
    self.frame = frame
  }
}

@MainActor
public struct CanvasSceneCallbacks: Sendable {
  public var viewportSettled: @MainActor @Sendable (CanvasViewport) -> Void
  public var selectionChanged: @MainActor @Sendable (Set<CanvasNodeID>) -> Void
  public var nodesMoved: @MainActor @Sendable ([CanvasNodeFrameUpdate]) -> Void
  /// A tile drop's one canonical membership update, emitted once on mouse-up.
  /// The completed drop may carry its frame updates too, so one gesture cannot
  /// create separate membership and geometry history/persistence cycles.
  public var workspaceMembershipChanged:
    @MainActor @Sendable (
      _ nodeIDs: [CanvasNodeID],
      _ workspaceID: UUID?,
      _ frameUpdates: [CanvasNodeFrameUpdate]
    ) -> Void = { _, _, _ in }
  /// A completed drop whose layout promotion changed the compatibility
  /// presentation. This is the single production callback for a drop: the
  /// app applies membership, frames, and the presentation projection in one
  /// canonical edit. `workspaceMembershipChanged` remains as a narrow source
  /// compatibility callback for canvas-only clients during the transition.
  public var workspaceDropCommitted:
    @MainActor @Sendable (
      _ nodeIDs: [CanvasNodeID],
      _ workspaceID: UUID?,
      _ frameUpdates: [CanvasNodeFrameUpdate],
      _ workspaces: [CanvasWorkspaceRegion]
    ) -> Void = { _, _, _, _ in }
  /// Right-click (or equivalent) on empty canvas / background. `worldPoint` is click location.
  public var emptyCanvasContextMenu:
    @MainActor @Sendable (_ worldPoint: CanvasPoint, _ event: NSEvent) -> Void
  /// Focus entered or left a node — `nil` means nothing is being edited.
  public var focusChanged: @MainActor @Sendable (CanvasNodeID?) -> Void
  /// A node's editable body changed.
  public var nodeContentChanged: @MainActor @Sendable (CanvasNodeID, String) -> Void
  /// Delete pressed with a selection and nothing being edited.
  public var deleteSelectionRequested: @MainActor @Sendable () -> Void
  /// Draw order changed because a tile was brought to the front.
  public var nodesReordered: @MainActor @Sendable ([CanvasNodeID]) -> Void
  /// The maximize button on a tile's title bar.
  public var maximizeToggleRequested: @MainActor @Sendable (CanvasNodeID) -> Void
  /// The close button on a tile's title bar.
  public var closeNodeRequested: @MainActor @Sendable (CanvasNodeID) -> Void
  /// The gear on a tile's title bar — the tile-settings menu (camera
  /// shortcut). Presentation is the app layer's business; the click's event
  /// is `NSApp.currentEvent` at the moment this fires.
  public var nodeSettingsRequested: @MainActor @Sendable (CanvasNodeID) -> Void
  /// A window-stream tile wants the window picker. The picker is a sheet over
  /// the whole window, which is not the canvas's to present.
  public var nodeChooseWindowRequested: @MainActor @Sendable (CanvasNodeID) -> Void
  public var gitFollowContainer: @MainActor @Sendable (CanvasNodeID) -> Void = { _ in }
  public var gitMoveIntoWorkspace: @MainActor @Sendable (CanvasNodeID, UUID) -> Void = { _, _ in }
  public var gitBindContainer: @MainActor @Sendable (CanvasNodeID) -> Void = { _ in }
  /// Address-bar Return on a web tile — durable homepage rewrite.
  public var webAddressSubmitted: @MainActor @Sendable (CanvasNodeID, WebAddress) -> Void
  /// A swatch on a sticky tile was clicked — durable color rewrite.
  public var stickyColorChanged: @MainActor @Sendable (CanvasNodeID, StickyColor) -> Void
  /// A tile put text on the pasteboard — show a brief status toast.
  public var copiedToPasteboard: @MainActor @Sendable () -> Void
  /// The maximize button on a region's title strip, or the header's exit
  /// button while that region is fullscreen. Toggles, like a tile's.
  public var regionMaximizeToggleRequested: @MainActor @Sendable (UUID) -> Void
  /// The layout button on a region's title strip (canvas or fullscreen
  /// header): quick access to just the layout picker, anchored at the click.
  public var regionLayoutMenuRequested: @MainActor @Sendable (UUID, NSEvent) -> Void
  /// Esc with nothing focused, or the floating canvas preview — leave
  /// fullscreen entirely, whatever level it is at.
  public var exitMaximizedRequested: @MainActor @Sendable () -> Void
  /// A click on a glance card while the room is in overview.
  public var overviewPickRequested: @MainActor @Sendable (CanvasNodeID) -> Void
  public var pathFocused: @MainActor @Sendable (CanvasNodeID, String) -> Void
  /// A region was moved, resized, or brought to the front.
  public var regionsChanged: @MainActor @Sendable ([CanvasWorkspaceRegion]) -> Void
  /// A region was clicked — anywhere inside it, not just the title strip.
  /// Distinct from `regionsChanged`: this is "make it the active workspace,"
  /// which the sidebar reflects, not a geometry edit. Nil means the click
  /// landed on open canvas, which releases the active workspace.
  public var regionSelected: @MainActor @Sendable (UUID?) -> Void
  /// The canvas view's size changed. The feature layer keeps it so camera
  /// moves that must *fit* something (a workspace) can compute a zoom.
  public var viewSizeChanged: @MainActor @Sendable (CanvasSize) -> Void
  /// The close button on a region's title strip. Closing destroys a
  /// workspace, so it is a *request* — the app confirms before anything
  /// happens, and decides what becomes of the tiles inside.
  public var regionCloseRequested: @MainActor @Sendable (UUID) -> Void
  /// A ⌘-drag marquee finished over this world rect: the user sketched a new
  /// workspace and the app should offer the creation sheet for it.
  public var workspaceDraftRequested: @MainActor @Sendable (CanvasRect) -> Void
  /// Files were dragged in from outside the app and dropped at this point.
  public var filesDropped: @MainActor @Sendable ([DroppedFile], CanvasPoint) -> Void
  /// http(s) pages dragged in with no droppable file — bind each as a web tile.
  public var pagesDropped: @MainActor @Sendable ([WebAddress], CanvasPoint) -> Void
  public var textPasted: @MainActor @Sendable (String, CanvasPoint) -> Void = { _, _ in }
  /// Harness-only workspace chrome callbacks. They carry semantic identities
  /// or the one completed anchor edit; feature state remains the sole owner of
  /// focus, fold, reveal, and persistence decisions.
  public var workspaceHubSelected: @MainActor @Sendable (UUID) -> Void = { _ in }
  public var workspaceHubNavigationRequested: @MainActor @Sendable (UUID) -> Void = { _ in }
  public var workspaceHubAnchorCommitted:
    @MainActor @Sendable (UUID, CanvasPoint, [CanvasNodeFrameUpdate]) -> Void = { _, _, _ in }
  public var workspaceHubFocusExitRequested: @MainActor @Sendable () -> Void = {}
  public var workspaceFoldToggleRequested: @MainActor @Sendable (UUID) -> Void = { _ in }
  public var workspaceMemberNavigationRequested:
    @MainActor @Sendable (UUID, CanvasNodeID) -> Void = { _, _ in }
  public var workspaceMemberRevealToggleRequested:
    @MainActor @Sendable (UUID, CanvasNodeID) -> Void = { _, _ in }
  public var workspaceMemberMenuRequested:
    @MainActor @Sendable (UUID, CanvasNodeID, NSEvent) -> Void = { _, _, _ in }
  public var overviewWorkspacePickRequested: @MainActor @Sendable (UUID) -> Void = { _ in }
  public var circleWireCreateTileRequested:
    @MainActor @Sendable (CanvasNodeKind, AgentTool?, CanvasPoint, UUID) -> Void = { _, _, _, _ in }
  /// The circle wire was released on a free tile: connect it to the workspace.
  public var circleWireConnectTileRequested:
    @MainActor @Sendable (CanvasNodeID, UUID) -> Void = { _, _ in }
  public var circleHubDropConnectRequested:
    @MainActor @Sendable ([CanvasNodeID], UUID, [CanvasNodeFrameUpdate]) -> Void = { _, _, _ in }
  public var workspaceRadialArrangementRequested: @MainActor @Sendable (UUID) -> Void = { _ in }
  public var workspaceArrangementMenuRequested: @MainActor @Sendable (UUID, NSEvent) -> Void = { _, _ in }
  public var workspaceIdentityEditRequested: @MainActor @Sendable (UUID) -> Void = { _ in }
  public var loopRevisionSelected: @MainActor @Sendable (UUID, Int) -> Void = { _, _ in }
  public var loopRevisionHeld: @MainActor @Sendable (UUID, Int) -> Void = { _, _ in }
  public var loopCollapseToggled: @MainActor @Sendable (UUID) -> Void = { _ in }
  public var loopPinToggled: @MainActor @Sendable (UUID) -> Void = { _ in }
  public var loopReadingSelected: @MainActor @Sendable (UUID, UUID) -> Void = { _, _ in }
  public var loopNextStepOpened: @MainActor @Sendable (UUID) -> Void = { _ in }
  public var loopIssueReportRequested: @MainActor @Sendable (UUID, UUID) -> Void = { _, _ in }
  public var loopDependenciesEditRequested: @MainActor @Sendable (UUID, UUID) -> Void = { _, _ in }
  public var loopKeyEditRequested: @MainActor @Sendable (UUID, UUID) -> Void = { _, _ in }
  public var loopIssueDeferred: @MainActor @Sendable (UUID, UUID) -> Void = { _, _ in }
  public var loopStartRepair: @MainActor @Sendable (UUID, UUID) -> Void = { _, _ in }
  public var loopStartRecheck: @MainActor @Sendable (UUID, UUID) -> Void = { _, _ in }
  public var loopRepairCancelled: @MainActor @Sendable (UUID) -> Void = { _ in }
  public var loopAttemptSelected: @MainActor @Sendable (UUID, Int) -> Void = { _, _ in }
  public var loopFeedback: @MainActor @Sendable (LoopFeedbackContext, LoopFeedbackIntent, String) async throws -> Void = { _, _, _ in
    throw NSError(domain: "Mosaic.TaskLoop", code: 1, userInfo: [NSLocalizedDescriptionKey: "The original agent service is not available. Your draft is kept."])
  }
  public var loopRetry: @MainActor @Sendable (LoopDecisionContext, String) -> Void = { _, _ in }
  public var loopAbandon: @MainActor @Sendable (UUID, String) -> Void = { _, _ in }
  public var loopAdvance: @MainActor @Sendable (LoopDecisionContext) -> Void = { _ in }
  public var loopLimitedAccept: @MainActor @Sendable (LoopDecisionContext) -> Void = { _ in }
  public var loopAccept: @MainActor @Sendable (LoopDecisionContext) -> Void = { _ in }
  public var loopReuseRecord: @MainActor @Sendable (LoopDecisionContext) -> Void = { _ in }
  public var loopObserve: @MainActor @Sendable (LoopDecisionContext, String) -> Bool = { _, _ in false }
  public var loopRestore: @MainActor @Sendable (UUID) -> Void = { _ in }
  public var loopArmToggled: @MainActor @Sendable (CanvasNodeID, Bool) -> Void = { _, _ in }

  public init(
    viewportSettled: @escaping @MainActor @Sendable (CanvasViewport) -> Void = { _ in },
    selectionChanged: @escaping @MainActor @Sendable (Set<CanvasNodeID>) -> Void = { _ in },
    nodesMoved: @escaping @MainActor @Sendable ([CanvasNodeFrameUpdate]) -> Void = { _ in },
    emptyCanvasContextMenu:
      @escaping @MainActor @Sendable (_ worldPoint: CanvasPoint, _ event: NSEvent) -> Void = { _, _ in
      },
    focusChanged: @escaping @MainActor @Sendable (CanvasNodeID?) -> Void = { _ in },
    nodeContentChanged: @escaping @MainActor @Sendable (CanvasNodeID, String) -> Void = { _, _ in },
    deleteSelectionRequested: @escaping @MainActor @Sendable () -> Void = {},
    nodesReordered: @escaping @MainActor @Sendable ([CanvasNodeID]) -> Void = { _ in },
    regionsChanged: @escaping @MainActor @Sendable ([CanvasWorkspaceRegion]) -> Void = { _ in },
    regionSelected: @escaping @MainActor @Sendable (UUID?) -> Void = { _ in },
    viewSizeChanged: @escaping @MainActor @Sendable (CanvasSize) -> Void = { _ in },
    regionCloseRequested: @escaping @MainActor @Sendable (UUID) -> Void = { _ in },
    workspaceDraftRequested: @escaping @MainActor @Sendable (CanvasRect) -> Void = { _ in },
    filesDropped: @escaping @MainActor @Sendable ([DroppedFile], CanvasPoint) -> Void = { _, _ in
    },
    pagesDropped: @escaping @MainActor @Sendable ([WebAddress], CanvasPoint) -> Void = { _, _ in
    },
    textPasted: @escaping @MainActor @Sendable (String, CanvasPoint) -> Void = { _, _ in },
    maximizeToggleRequested: @escaping @MainActor @Sendable (CanvasNodeID) -> Void = { _ in },
    closeNodeRequested: @escaping @MainActor @Sendable (CanvasNodeID) -> Void = { _ in },
    nodeSettingsRequested: @escaping @MainActor @Sendable (CanvasNodeID) -> Void = { _ in },
    nodeChooseWindowRequested: @escaping @MainActor @Sendable (CanvasNodeID) -> Void = { _ in },
    webAddressSubmitted:
      @escaping @MainActor @Sendable (CanvasNodeID, WebAddress) -> Void = { _, _ in },
    stickyColorChanged:
      @escaping @MainActor @Sendable (CanvasNodeID, StickyColor) -> Void = { _, _ in },
    copiedToPasteboard: @escaping @MainActor @Sendable () -> Void = {},
    regionMaximizeToggleRequested: @escaping @MainActor @Sendable (UUID) -> Void = { _ in },
    regionLayoutMenuRequested: @escaping @MainActor @Sendable (UUID, NSEvent) -> Void = { _, _ in },
    exitMaximizedRequested: @escaping @MainActor @Sendable () -> Void = {},
    overviewPickRequested: @escaping @MainActor @Sendable (CanvasNodeID) -> Void = { _ in },
    pathFocused: @escaping @MainActor @Sendable (CanvasNodeID, String) -> Void = { _, _ in },
    workspaceDropCommitted: @escaping @MainActor @Sendable (
      _ nodeIDs: [CanvasNodeID],
      _ workspaceID: UUID?,
      _ frameUpdates: [CanvasNodeFrameUpdate],
      _ workspaces: [CanvasWorkspaceRegion]
    ) -> Void = { _, _, _, _ in }
  ) {
    self.deleteSelectionRequested = deleteSelectionRequested
    self.nodesReordered = nodesReordered
    self.regionsChanged = regionsChanged
    self.regionSelected = regionSelected
    self.viewSizeChanged = viewSizeChanged
    self.regionCloseRequested = regionCloseRequested
    self.workspaceDraftRequested = workspaceDraftRequested
    self.filesDropped = filesDropped
    self.pagesDropped = pagesDropped
    self.textPasted = textPasted
    self.maximizeToggleRequested = maximizeToggleRequested
    self.closeNodeRequested = closeNodeRequested
    self.nodeSettingsRequested = nodeSettingsRequested
    self.nodeChooseWindowRequested = nodeChooseWindowRequested
    self.webAddressSubmitted = webAddressSubmitted
    self.stickyColorChanged = stickyColorChanged
    self.copiedToPasteboard = copiedToPasteboard
    self.regionMaximizeToggleRequested = regionMaximizeToggleRequested
    self.regionLayoutMenuRequested = regionLayoutMenuRequested
    self.exitMaximizedRequested = exitMaximizedRequested
    self.overviewPickRequested = overviewPickRequested
    self.pathFocused = pathFocused
    self.workspaceDropCommitted = workspaceDropCommitted
    self.viewportSettled = viewportSettled
    self.selectionChanged = selectionChanged
    self.nodesMoved = nodesMoved
    self.emptyCanvasContextMenu = emptyCanvasContextMenu
    self.focusChanged = focusChanged
    self.nodeContentChanged = nodeContentChanged
  }
}
