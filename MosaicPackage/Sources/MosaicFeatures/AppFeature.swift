import ComposableArchitecture
import MosaicCore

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

    public init(
      phase: Phase = .launching,
      canvas: CanvasFeature.State = CanvasFeature.State(),
      tint: MosaicRGBA = MosaicBrand.tint
    ) {
      self.phase = phase
      self.canvas = canvas
      self.tint = tint
    }
  }

  public enum Action: Equatable {
    case viewAppeared
    case tintChanged(MosaicRGBA)
    case canvas(CanvasFeature.Action)
  }

  public init() {}

  public var body: some ReducerOf<Self> {
    Scope(state: \.canvas, action: \.canvas) {
      CanvasFeature()
    }

    Reduce { state, action in
      switch action {
      case .viewAppeared:
        state.phase = .ready
        return .none

      case let .tintChanged(tint):
        state.tint = tint
        return .none

      case .canvas:
        return .none
      }
    }
  }
}
