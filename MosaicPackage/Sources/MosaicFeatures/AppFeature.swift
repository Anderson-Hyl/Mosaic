import ComposableArchitecture

@Reducer
public struct AppFeature {
  @ObservableState
  public struct State: Equatable {
    public enum Phase: Equatable {
      case launching
      case ready
    }

    public var phase: Phase

    public init(phase: Phase = .launching) {
      self.phase = phase
    }
  }

  public enum Action {
    case viewAppeared
  }

  public init() {}

  public var body: some ReducerOf<Self> {
    Reduce { state, action in
      switch action {
      case .viewAppeared:
        state.phase = .ready
        return .none
      }
    }
  }
}
