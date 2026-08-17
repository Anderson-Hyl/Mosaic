import Foundation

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
