import Foundation

/// How hard the particle rain tile is coming down.
///
/// Rides in the tile's `content` column as the raw value. Empty content is
/// medium — existing rain tiles keep the look they already have.
public enum RainIntensity: String, Equatable, Sendable, Codable, CaseIterable {
  case light
  case medium
  case heavy

  public static let standard = RainIntensity.medium

  public var title: String {
    switch self {
    case .light: "Light"
    case .medium: "Medium"
    case .heavy: "Heavy"
    }
  }

  public var densityScale: Float {
    switch self {
    case .light: 0.18
    case .medium: 1
    case .heavy: 2.2
    }
  }

  public var speedScale: Float {
    switch self {
    case .light: 0.58
    case .medium: 1
    case .heavy: 1.55
    }
  }

  public var windScale: Float {
    switch self {
    case .light: 0.45
    case .medium: 1
    case .heavy: 1.65
    }
  }

  public var sizeScale: Float {
    switch self {
    case .light: 0.68
    case .medium: 1
    case .heavy: 1.42
    }
  }

  public var opacityScale: Float {
    switch self {
    case .light: 0.48
    case .medium: 1
    case .heavy: 1.22
    }
  }

  public var segmentTag: Int {
    switch self {
    case .light: 0
    case .medium: 1
    case .heavy: 2
    }
  }

  public init?(tag: Int) {
    switch tag {
    case 0: self = .light
    case 1: self = .medium
    case 2: self = .heavy
    default: return nil
    }
  }

  /// Never fails: unknown or empty content is a medium shower, not an error.
  public static func parse(content: String) -> RainIntensity {
    RainIntensity(rawValue: content.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
      ?? .standard
  }

  public var contentValue: String {
    self == .standard ? "" : rawValue
  }
}

/// Durable weather on a rain tile: intensity plus an optional thunderstorm
/// that only plays while intensity is heavy.
///
/// Empty content is medium rain and no storm. A bare `light` / `heavy` string
/// is the older intensity-only form and stays valid.
public struct RainTileConfiguration: Equatable, Sendable, Codable {
  public var intensity: RainIntensity
  public var thunderstorm: Bool

  public static let standard = RainTileConfiguration()

  public init(intensity: RainIntensity = .standard, thunderstorm: Bool = false) {
    self.intensity = intensity
    self.thunderstorm = thunderstorm
  }

  public static func parse(content: String) -> RainTileConfiguration {
    let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return .standard }
    if trimmed.hasPrefix("{"),
      let data = trimmed.data(using: .utf8),
      let decoded = try? JSONDecoder().decode(RainTileConfiguration.self, from: data)
    {
      return decoded
    }
    return RainTileConfiguration(intensity: RainIntensity.parse(content: trimmed))
  }

  public var contentValue: String {
    if !thunderstorm { return intensity.contentValue }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    guard let data = try? encoder.encode(self) else { return intensity.contentValue }
    return String(decoding: data, as: UTF8.self)
  }
}
