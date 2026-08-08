import AppKit
import MosaicCore

public struct CanvasSceneSnapshot: Equatable, Sendable {
  /// Workspace regions drawn on this room's canvas, below the tiles.
  public var workspaces: [CanvasWorkspaceRegion]
  public var nodes: [CanvasNode]
  public var viewport: CanvasViewport
  public var selection: Set<CanvasNodeID>
  public var focusedNodeID: CanvasNodeID?
  public var backgroundStyle: CanvasBackgroundStyle

  public init(
    workspaces: [CanvasWorkspaceRegion] = [],
    nodes: [CanvasNode] = [],
    viewport: CanvasViewport = .default,
    selection: Set<CanvasNodeID> = [],
    focusedNodeID: CanvasNodeID? = nil,
    backgroundStyle: CanvasBackgroundStyle = .grid
  ) {
    self.workspaces = workspaces
    self.nodes = nodes
    self.viewport = viewport
    self.selection = selection
    self.focusedNodeID = focusedNodeID
    self.backgroundStyle = backgroundStyle
  }

  public func node(id: CanvasNodeID) -> CanvasNode? {
    nodes.first { $0.id == id }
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
  /// Draw order changed because a region was brought to the front.
  public var regionsReordered: @MainActor @Sendable ([CanvasWorkspaceRegion]) -> Void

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
    regionsReordered: @escaping @MainActor @Sendable ([CanvasWorkspaceRegion]) -> Void = { _ in }
  ) {
    self.deleteSelectionRequested = deleteSelectionRequested
    self.nodesReordered = nodesReordered
    self.regionsReordered = regionsReordered
    self.viewportSettled = viewportSettled
    self.selectionChanged = selectionChanged
    self.nodesMoved = nodesMoved
    self.emptyCanvasContextMenu = emptyCanvasContextMenu
    self.focusChanged = focusChanged
    self.nodeContentChanged = nodeContentChanged
  }
}
