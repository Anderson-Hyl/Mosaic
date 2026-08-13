/// The room canvas floor — grid, dots, or a blank plate. Not a workspace
/// wallpaper, and not the Digital Rain tile.
public enum CanvasBackgroundStyle: String, CaseIterable, Equatable, Sendable, Identifiable {
  case grid
  case dots
  case blank

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .grid: "Grid"
    case .dots: "Dots"
    case .blank: "Blank"
    }
  }

  public var systemImage: String {
    switch self {
    case .grid: "grid"
    case .dots: "circle.grid.3x3"
    case .blank: "rectangle"
    }
  }
}
