import Foundation

/// Title-strip fill colors a workspace can pick from, mirroring Campus's
/// six-color picker. The first one is the brand tint (`MosaicBrand.tint`)
/// rather than Campus's purple, so the default workspace look stays on the
/// app's own accent ramp.
public enum WorkspaceAccent: String, Equatable, Sendable, CaseIterable, Codable {
  case blue
  case teal
  case orange
  case green
  case pink
  case red

  /// The default for new and pre-existing workspaces.
  public static let standard = WorkspaceAccent.blue

  // TODO: localize once a String Catalog is in place.
  public var title: String {
    switch self {
    case .blue: "Blue"
    case .teal: "Teal"
    case .orange: "Orange"
    case .green: "Green"
    case .pink: "Pink"
    case .red: "Red"
    }
  }
}
