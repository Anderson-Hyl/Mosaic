public enum WorkspaceArrangement: String, CaseIterable, Sendable {
  case radial, top, left, right, bottom

  public var title: String {
    switch self {
    case .radial: "Radial"
    case .top: "All Top"
    case .left: "All Left"
    case .right: "All Right"
    case .bottom: "All Down"
    }
  }

  public var systemImage: String {
    switch self {
    case .radial: "arrow.up.and.down.and.arrow.left.and.right"
    case .top: "arrow.up.to.line"
    case .left: "arrow.left.to.line"
    case .right: "arrow.right.to.line"
    case .bottom: "arrow.down.to.line"
    }
  }
}
