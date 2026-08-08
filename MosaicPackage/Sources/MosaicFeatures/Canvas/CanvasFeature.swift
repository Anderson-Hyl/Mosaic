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
    /// Workspace regions drawn on this room's single canvas.
    public var workspaces: [CanvasWorkspaceRegion]
    public var viewport: CanvasViewport
    public var selection: Set<CanvasNodeID>
    public var focusedNodeID: CanvasNodeID?
    public var backgroundStyle: CanvasBackgroundStyle

    public init(
      nodes: IdentifiedArrayOf<CanvasNode> = [],
      workspaces: [CanvasWorkspaceRegion] = [],
      viewport: CanvasViewport = .default,
      selection: Set<CanvasNodeID> = [],
      focusedNodeID: CanvasNodeID? = nil,
      backgroundStyle: CanvasBackgroundStyle = .grid
    ) {
      self.nodes = nodes
      self.workspaces = workspaces
      self.viewport = viewport
      self.selection = selection
      self.focusedNodeID = focusedNodeID
      self.backgroundStyle = backgroundStyle
    }

    public var sceneSnapshot: CanvasSceneSnapshot {
      CanvasSceneSnapshot(
        workspaces: workspaces,
        nodes: Array(nodes),
        viewport: viewport,
        selection: selection,
        focusedNodeID: focusedNodeID,
        backgroundStyle: backgroundStyle
      )
    }
  }

  public enum Action {
    case viewportSettled(CanvasViewport)
    case selectionChanged(Set<CanvasNodeID>)
    case nodesMoved([CanvasNodeFrameUpdate])
    case focusNode(CanvasNodeID?)
    /// Moves the viewport onto a workspace region.
    case focusRegion(CanvasWorkspaceRegion)
    /// Regions were placed, moved or resized on the canvas.
    case regionsChanged([CanvasWorkspaceRegion])
    /// Tiles were reordered, which is also their draw order.
    case nodesReordered([CanvasNodeID])
    /// A region's layout was picked from the context menu.
    case regionLayoutChanged(id: UUID, layout: WorkspaceLayout)
    case nodeContentChanged(CanvasNodeID, String)
    case backgroundStyleChanged(CanvasBackgroundStyle)
    case createTile(kind: CanvasNodeKind, at: CanvasPoint? = nil)
    case deleteSelection
  }

  @Dependency(\.uuid) var uuid

  public init() {}

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case let .viewportSettled(viewport):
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

      case let .regionsChanged(regions):
        state.workspaces = regions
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

      case let .regionLayoutChanged(id, layout):
        guard let index = state.workspaces.firstIndex(where: { $0.id == id }) else { return .none }
        state.workspaces[index].layout = layout
        // Existing tiles are re-flowed into the new layout's slots.
        let region = state.workspaces[index]
        guard let grid = layout.grid else { return .none }
        _ = grid
        let slots = layout.slots(in: region.frame)
        var slotIndex = 0
        for node in state.nodes where region.contains(node.frame) {
          guard slotIndex < slots.count else { break }
          state.nodes[id: node.id]?.frame = slots[slotIndex]
          slotIndex += 1
        }
        return .none

      case let .focusRegion(region):
        // One room, one canvas: focusing a workspace moves the camera, it does
        // not swap what is on the canvas.
        state.viewport = CanvasViewport(
          center: region.frame.center,
          zoom: state.viewport.zoom
        )
        .clamped()
        return .none

      case let .focusNode(id):
        state.focusedNodeID = id
        if let id {
          state.selection = [id]
        }
        return .none

      case let .nodeContentChanged(id, content):
        guard state.nodes[id: id]?.content != content else { return .none }
        state.nodes[id: id]?.content = content
        return .none

      case let .backgroundStyleChanged(style):
        state.backgroundStyle = style
        return .none

      case let .createTile(kind, point):
        let id = CanvasNodeID(rawValue: uuid())
        let size = defaultSize(for: kind)
        let center = point ?? state.viewport.center
        let frame = CanvasRect(
          origin: CanvasPoint(
            x: center.x - size.width / 2,
            y: center.y - size.height / 2
          ),
          size: size
        )
        let node = CanvasNode(
          id: id,
          kind: kind,
          title: defaultTitle(for: kind),
          frame: frame,
          content: ""
        )
        state.nodes.append(node)
        state.selection = [id]
        state.focusedNodeID = id
        return .none

      case .deleteSelection:
        guard !state.selection.isEmpty else { return .none }
        let removing = state.selection
        state.nodes.removeAll { removing.contains($0.id) }
        state.selection = []
        state.focusedNodeID = nil
        return .none
      }
    }
  }
}

private func defaultTitle(for kind: CanvasNodeKind) -> String {
  switch kind {
  case .note: "Note"
  case .terminal: "Terminal"
  case .web: "Web"
  case .agent: "Agent"
  case .placeholder: "Tile"
  }
}

private func defaultSize(for kind: CanvasNodeKind) -> CanvasSize {
  switch kind {
  case .note:
    CanvasSize(width: 240, height: 160)
  case .terminal, .agent:
    CanvasSize(width: 320, height: 200)
  case .web:
    CanvasSize(width: 280, height: 180)
  case .placeholder:
    CanvasSize(width: 220, height: 140)
  }
}
