public enum CanvasBackgroundStyle: String, CaseIterable, Equatable, Sendable, Identifiable {
  case grid
  case dots
  case blank
  case rain

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .grid: "Grid"
    case .dots: "Dots"
    case .blank: "Blank"
    case .rain: "Digital Rain"
    }
  }

  public var systemImage: String {
    switch self {
    case .grid: "grid"
    case .dots: "circle.grid.3x3"
    case .blank: "rectangle"
    case .rain: "cloud.heavyrain"
    }
  }
}
