import Foundation

/// The five sticky-note colors, Campus's swatch row.
///
/// Absolute values, deliberately not appearance-dependent — a sticky's color is
/// a label the user picked, the same in either appearance, like a workspace
/// accent. The fills are pastels light enough that one dark ink reads on all
/// of them in both modes.
public enum StickyColor: String, Equatable, Sendable, CaseIterable, Codable {
  case yellow
  case blue
  case green
  case pink
  case purple

  public static let standard = StickyColor.yellow

  /// One ink for every fill: the pastels are chosen so this stays readable.
  public static let ink = MosaicRGBA(hex: 0x2E3430)

  public var title: String {
    switch self {
    case .yellow: "Yellow"
    case .blue: "Blue"
    case .green: "Green"
    case .pink: "Pink"
    case .purple: "Purple"
    }
  }

  /// Body fill.
  public var fill: MosaicRGBA {
    switch self {
    case .yellow: MosaicRGBA(hex: 0xF6E7A2)
    case .blue: MosaicRGBA(hex: 0xCBE0F8)
    case .green: MosaicRGBA(hex: 0xDDEBCE)
    case .pink: MosaicRGBA(hex: 0xF8D3DC)
    case .purple: MosaicRGBA(hex: 0xE2D7F6)
    }
  }

  /// Border and swatch-ring tone: the fill, deepened.
  public var edge: MosaicRGBA {
    switch self {
    case .yellow: MosaicRGBA(hex: 0xD9C05E)
    case .blue: MosaicRGBA(hex: 0x8FB9E9)
    case .green: MosaicRGBA(hex: 0x93C06D)
    case .pink: MosaicRGBA(hex: 0xE59CAE)
    case .purple: MosaicRGBA(hex: 0xB79DE3)
    }
  }
}
