import Foundation
import MosaicGeometry

public struct MosaicRGBA: Equatable, Sendable, Hashable {
  public var red: Double
  public var green: Double
  public var blue: Double
  public var alpha: Double

  public init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
    self.red = red
    self.green = green
    self.blue = blue
    self.alpha = alpha
  }

  public init(hex: UInt32, alpha: Double = 1) {
    self.red = Double((hex >> 16) & 0xFF) / 255
    self.green = Double((hex >> 8) & 0xFF) / 255
    self.blue = Double(hex & 0xFF) / 255
    self.alpha = alpha
  }

  public func withAlpha(_ alpha: Double) -> MosaicRGBA {
    MosaicRGBA(red: red, green: green, blue: blue, alpha: alpha)
  }
}

public enum MosaicBrand {
  /// `MosaicPalette.accent500` — the slate ramp's hue (215°) turned up to full
  /// strength, so the accent belongs to the surface family rather than sitting
  /// beside it. Kept as a literal because MosaicCore sits below MosaicComponents.
  public static let tint = MosaicRGBA(hex: 0x2D74CC)
  public static let appleMusicTint = MosaicRGBA(hex: 0xEA4359)
}

extension WorkspaceAccent {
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
