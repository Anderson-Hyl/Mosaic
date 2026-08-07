public enum MosaicControlState: Equatable, Sendable, Hashable {
  case normal
  case hover
  case pressed
  case selected
  case disabled
  case loading
  case error

  public var isInteractive: Bool {
    switch self {
    case .disabled, .loading:
      false
    case .normal, .hover, .pressed, .selected, .error:
      true
    }
  }
}
