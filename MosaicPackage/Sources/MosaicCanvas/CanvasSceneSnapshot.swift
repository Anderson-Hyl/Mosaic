import MosaicCore

public struct CanvasSceneSnapshot: Equatable, Sendable {
  public var nodes: [CanvasNode]
  public var viewport: CanvasViewport
  public var selection: Set<CanvasNodeID>
  public var focusedNodeID: CanvasNodeID?
  public var backgroundStyle: CanvasBackgroundStyle

  public init(
    nodes: [CanvasNode] = [],
    viewport: CanvasViewport = .default,
    selection: Set<CanvasNodeID> = [],
    focusedNodeID: CanvasNodeID? = nil,
    backgroundStyle: CanvasBackgroundStyle = .grid
  ) {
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

  public init(
    viewportSettled: @escaping @MainActor @Sendable (CanvasViewport) -> Void = { _ in },
    selectionChanged: @escaping @MainActor @Sendable (Set<CanvasNodeID>) -> Void = { _ in },
    nodesMoved: @escaping @MainActor @Sendable ([CanvasNodeFrameUpdate]) -> Void = { _ in }
  ) {
    self.viewportSettled = viewportSettled
    self.selectionChanged = selectionChanged
    self.nodesMoved = nodesMoved
  }
}
