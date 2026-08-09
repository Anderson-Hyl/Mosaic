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

  /// Absolute color — deliberately not appearance-dependent, so a workspace
  /// looks the same in light and dark mode, like a physical label would.
  public var rgba: MosaicRGBA {
    switch self {
    case .blue: MosaicBrand.tint
    case .teal: MosaicRGBA(hex: 0x3E9294)
    case .orange: MosaicRGBA(hex: 0xD29752)
    case .green: MosaicRGBA(hex: 0x7CB878)
    case .pink: MosaicRGBA(hex: 0xC98BC4)
    case .red: MosaicRGBA(hex: 0xD96B66)
    }
  }
}
