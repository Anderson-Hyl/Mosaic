import ComposableArchitecture
import Foundation
import IdentifiedCollections
import IssueReporting
import MosaicCore
import MosaicPersistence

@Reducer
public struct AppFeature {
  @ObservableState
  public struct State: Equatable {
    public enum Phase: Equatable {
      case launching
      case ready
    }

    public var phase: Phase
    public var canvas: CanvasFeature.State
    public var tint: MosaicRGBA
    /// Room → Workspace → Tile
    public var roomID: UUID?
    public var activeWorkspaceID: UUID?

    public init(
      phase: Phase = .launching,
      canvas: CanvasFeature.State = CanvasFeature.State(),
      tint: MosaicRGBA = MosaicBrand.tint,
      roomID: UUID? = nil,
      activeWorkspaceID: UUID? = nil
    ) {
      self.phase = phase
      self.canvas = canvas
      self.tint = tint
      self.roomID = roomID
      self.activeWorkspaceID = activeWorkspaceID
    }
  }

  public enum Action {
    case viewAppeared
    case roomLoaded(RoomSnapshot)
    case roomLoadFailed
    case tintChanged(MosaicRGBA)
    case persistContentDebounced
    case canvas(CanvasFeature.Action)
  }

  public enum CancelID: Hashable, Sendable {
    case persistCanvas
    case persistContent
  }

  /// Typing shouldn't hit SQLite on every keystroke.
  static let contentPersistDebounce: Duration = .milliseconds(600)

  @Dependency(\.continuousClock) var clock

  public init() {}

  public var body: some ReducerOf<Self> {
    Scope(state: \.canvas, action: \.canvas) {
      CanvasFeature()
    }

    Reduce { state, action in
      switch action {
      case .viewAppeared:
        return .run { send in
          let snapshot = await withErrorReporting {
            try await RoomStore.loadOrCreateActiveRoom()
          }
          if let snapshot {
            await send(.roomLoaded(snapshot))
          } else {
            await send(.roomLoadFailed)
          }
        }

      case let .roomLoaded(snapshot):
        state.roomID = snapshot.roomID
        state.activeWorkspaceID = snapshot.workspaceID
        state.canvas = CanvasFeature.State(
          nodes: IdentifiedArray(uniqueElements: snapshot.nodes),
          viewport: snapshot.viewport,
          selection: [],
          focusedNodeID: nil,
          backgroundStyle: snapshot.backgroundStyle
        )
        state.phase = .ready
        return .none

      case .roomLoadFailed:
        state.phase = .ready
        return .none

      case let .tintChanged(tint):
        state.tint = tint
        return .none

      case .canvas(.createTile):
        return persistCanvasEffect(state: state)

      case .canvas(.deleteSelection),
        .canvas(.viewportSettled),
        .canvas(.nodesMoved),
        .canvas(.backgroundStyleChanged):
        return persistCanvasEffect(state: state)

      case .canvas(.nodeContentChanged):
        // Debounced on its own cancel ID so a burst of typing collapses into a
        // single write, without delaying geometry saves.
        let clock = clock
        return .run { send in
          try await clock.sleep(for: Self.contentPersistDebounce)
          await send(.persistContentDebounced)
        }
        .cancellable(id: CancelID.persistContent, cancelInFlight: true)

      case .persistContentDebounced:
        return persistCanvasEffect(state: state)

      case .canvas:
        return .none
      }
    }
  }

  private func persistCanvasEffect(state: State) -> Effect<Action> {
    guard
      let roomID = state.roomID,
      let workspaceID = state.activeWorkspaceID
    else {
      return .none
    }

    let viewport = state.canvas.viewport
    let backgroundStyle = state.canvas.backgroundStyle
    let nodes = Array(state.canvas.nodes)

    return .run { _ in
      await withErrorReporting {
        try await RoomStore.persistCanvas(
          roomID: roomID,
          workspaceID: workspaceID,
          viewport: viewport,
          backgroundStyle: backgroundStyle,
          nodes: nodes
        )
      }
    }
    .cancellable(id: CancelID.persistCanvas, cancelInFlight: true)
  }
}
