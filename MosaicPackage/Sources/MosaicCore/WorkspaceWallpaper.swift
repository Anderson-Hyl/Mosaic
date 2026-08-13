import Foundation

/// A workspace plate fill. Images are the real wallpaper feature; these solids
/// stand in until drop-an-image exists. Not the room canvas floor, and not a tile.
public enum WorkspaceWallpaper: String, CaseIterable, Equatable, Sendable, Identifiable {
  case none
  case black
  case graphite
  case navy
  case forest
  case wine

  public var id: String { rawValue }

  public static let standard = WorkspaceWallpaper.none

  public var title: String {
    switch self {
    case .none: "None"
    case .black: "Black"
    case .graphite: "Graphite"
    case .navy: "Navy"
    case .forest: "Forest"
    case .wine: "Wine"
    }
  }

  /// Absolute fill, or nil for the default accent wash.
  public var rgba: MosaicRGBA? {
    switch self {
    case .none: nil
    case .black: MosaicRGBA(hex: 0x14161A)
    case .graphite: MosaicRGBA(hex: 0x2A2E35)
    case .navy: MosaicRGBA(hex: 0x1B2A4A)
    case .forest: MosaicRGBA(hex: 0x1A3328)
    case .wine: MosaicRGBA(hex: 0x3A1E28)
    }
  }

  /// Older `backgroundStyleRaw` values (`blank`, `grid`, `dots`, `rain`) read as none.
  public init(stored raw: String) {
    self = WorkspaceWallpaper(rawValue: raw) ?? .none
  }
}
