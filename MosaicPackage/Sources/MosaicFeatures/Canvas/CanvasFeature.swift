import ComposableArchitecture
import Foundation
import MosaicCanvas
import MosaicCore

@Reducer
public struct CanvasFeature {
  @ObservableState
  public struct State: Equatable {
    public var nodes: IdentifiedArrayOf<CanvasNode>
    public var viewport: CanvasViewport
    public var selection: Set<CanvasNodeID>
    public var focusedNodeID: CanvasNodeID?
    public var backgroundStyle: CanvasBackgroundStyle

    public init(
      nodes: IdentifiedArrayOf<CanvasNode> = .demo,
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

    public var sceneSnapshot: CanvasSceneSnapshot {
      CanvasSceneSnapshot(
        nodes: Array(nodes),
        viewport: viewport,
        selection: selection,
        focusedNodeID: focusedNodeID,
        backgroundStyle: backgroundStyle
      )
    }
  }

  public enum Action: Equatable {
    case viewportSettled(CanvasViewport)
    case selectionChanged(Set<CanvasNodeID>)
    case nodesMoved([CanvasNodeFrameUpdate])
    case focusNode(CanvasNodeID?)
    case backgroundStyleChanged(CanvasBackgroundStyle)
  }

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

      case let .focusNode(id):
        state.focusedNodeID = id
        if let id {
          state.selection = [id]
        }
        return .none

      case let .backgroundStyleChanged(style):
        state.backgroundStyle = style
        return .none
      }
    }
  }
}

extension IdentifiedArray where Element == CanvasNode, ID == CanvasNodeID {
  public static var demo: Self {
    [
      CanvasNode(
        kind: .note,
        title: "Vision notes",
        frame: CanvasRect(x: -220, y: -140, width: 240, height: 160)
      ),
      CanvasNode(
        kind: .terminal,
        title: "Repo shell",
        frame: CanvasRect(x: 80, y: -80, width: 320, height: 200)
      ),
      CanvasNode(
        kind: .agent,
        title: "Agent session",
        frame: CanvasRect(x: -40, y: 140, width: 280, height: 180)
      ),
      CanvasNode(
        kind: .web,
        title: "Docs",
        frame: CanvasRect(x: 320, y: 120, width: 260, height: 170)
      ),
      CanvasNode(
        kind: .placeholder,
        title: "Far tile",
        frame: CanvasRect(x: 980, y: -420, width: 220, height: 140)
      ),
    ]
  }
}
