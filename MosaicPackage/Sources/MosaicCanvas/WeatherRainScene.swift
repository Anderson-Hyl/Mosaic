import Foundation
import MosaicCore

struct WeatherScene: Codable, Equatable, Sendable {
  var background: WeatherBackground
  var randomSeed: UInt64
  var emitters: [WeatherEmitter]

  func validate() throws {
    guard !emitters.isEmpty else { throw WeatherSceneResourceError.invalidScene("no emitters") }
    guard background.vignetteIntensity >= 0, background.vignetteIntensity <= 1 else {
      throw WeatherSceneResourceError.invalidScene("vignette intensity is outside 0...1")
    }
    for emitter in emitters {
      try emitter.validate()
    }
  }
}

struct WeatherBackground: Codable, Equatable, Sendable {
  var top: WeatherColor
  var bottom: WeatherColor
  var vignetteIntensity: Float
}

struct WeatherEmitter: Codable, Equatable, Sendable {
  var region: WeatherRegion
  var cell: WeatherCell

  func validate() throws {
    guard region.width > 0, region.height > 0 else {
      throw WeatherSceneResourceError.invalidScene("emitter region has no area")
    }
    try cell.validate()
  }
}

struct WeatherCell: Codable, Equatable, Sendable {
  var name: String
  var densityPerTenThousandPoints: Float
  var minimumCount: Int
  var maximumCount: Int
  var lifetime: WeatherRange
  var speed: WeatherRange
  var wind: WeatherRange
  var width: WeatherRange
  var length: WeatherRange
  var opacity: WeatherRange
  var color: WeatherColor
  var randomSeed: UInt64

  func validate() throws {
    guard !name.isEmpty else { throw WeatherSceneResourceError.invalidScene("unnamed cell") }
    guard densityPerTenThousandPoints >= 0 else {
      throw WeatherSceneResourceError.invalidScene("negative density")
    }
    guard minimumCount >= 0, maximumCount >= minimumCount else {
      throw WeatherSceneResourceError.invalidScene("invalid particle count bounds")
    }
    for (label, range) in [
      ("lifetime", lifetime),
      ("speed", speed),
      ("wind", wind),
      ("width", width),
      ("length", length),
      ("opacity", opacity),
    ] {
      guard range.minimum <= range.maximum else {
        throw WeatherSceneResourceError.invalidScene("invalid \(label) range")
      }
    }
    guard lifetime.minimum > 0, speed.minimum > 0, width.minimum > 0, length.minimum > 0 else {
      throw WeatherSceneResourceError.invalidScene("non-positive particle dynamics")
    }
    guard opacity.minimum >= 0, opacity.maximum <= 1 else {
      throw WeatherSceneResourceError.invalidScene("opacity is outside 0...1")
    }
  }
}

struct WeatherRegion: Codable, Equatable, Sendable {
  var x: Float
  var y: Float
  var width: Float
  var height: Float
}

struct WeatherRange: Codable, Equatable, Sendable {
  var minimum: Float
  var maximum: Float

  func value(at unit: Float) -> Float {
    minimum + (maximum - minimum) * unit
  }
}

struct WeatherColor: Codable, Equatable, Sendable {
  var red: Float
  var green: Float
  var blue: Float
  var alpha: Float

  var vector: SIMD4<Float> {
    SIMD4(red, green, blue, alpha)
  }
}

enum WeatherSceneResourceError: Error, Equatable, Sendable {
  case missingResource
  case unreadableResource
  case undecodableResource
  case invalidScene(String)
}

enum WeatherSceneResources {
  static let builtInResult: Result<WeatherScene, WeatherSceneResourceError> = {
    guard let url = Bundle.module.url(forResource: "WeatherRainScene", withExtension: "json") else {
      return .failure(.missingResource)
    }
    guard let data = try? Data(contentsOf: url) else {
      return .failure(.unreadableResource)
    }
    guard let scene = try? JSONDecoder().decode(WeatherScene.self, from: data) else {
      return .failure(.undecodableResource)
    }
    do {
      try scene.validate()
      return .success(scene)
    } catch let error as WeatherSceneResourceError {
      return .failure(error)
    } catch {
      return .failure(.invalidScene("unknown validation failure"))
    }
  }()

  static func loadBuiltIn() throws -> WeatherScene {
    try builtInResult.get()
  }
}

enum WeatherRenderQuality: Equatable, Sendable {
  case preview
  case live

  var densityScale: Float {
    switch self {
    case .preview: 0.5
    case .live: 1
    }
  }
}

/// Sky, cloud, and drop grade for a rain intensity. The scene JSON still
/// names a fallback night plate; the live look is this atmosphere.
struct WeatherAtmosphere: Equatable, Sendable {
  var zenith: SIMD4<Float>
  var horizon: SIMD4<Float>
  var cloud: SIMD4<Float>
  var drop: SIMD4<Float>
  var coverage: Float
  var thickness: Float
  var cloudHeight: Float
  var vignette: Float
  var mist: Float

  static func look(
    for intensity: RainIntensity,
    thunderstorm: Bool = false
  ) -> WeatherAtmosphere {
    let storm = WeatherLightning.isActive(intensity: intensity, thunderstorm: thunderstorm)
    switch intensity {
    case .light:
      return WeatherAtmosphere(
        zenith: SIMD4(0.58, 0.70, 0.84, 1),
        horizon: SIMD4(0.86, 0.89, 0.92, 1),
        cloud: SIMD4(0.96, 0.97, 0.98, 0.78),
        drop: SIMD4(0.28, 0.34, 0.44, 1),
        coverage: 0.30,
        thickness: 0.42,
        cloudHeight: 0.58,
        vignette: 0.10,
        mist: 0.02
      )
    case .medium:
      return WeatherAtmosphere(
        zenith: SIMD4(0.36, 0.44, 0.55, 1),
        horizon: SIMD4(0.62, 0.67, 0.73, 1),
        cloud: SIMD4(0.72, 0.75, 0.78, 0.88),
        drop: SIMD4(0.42, 0.50, 0.62, 1),
        coverage: 0.58,
        thickness: 0.70,
        cloudHeight: 0.68,
        vignette: 0.18,
        mist: 0.07
      )
    case .heavy:
      return WeatherAtmosphere(
        zenith: storm ? SIMD4(0.045, 0.055, 0.08, 1) : SIMD4(0.10, 0.13, 0.18, 1),
        horizon: storm ? SIMD4(0.12, 0.14, 0.18, 1) : SIMD4(0.22, 0.26, 0.32, 1),
        cloud: storm ? SIMD4(0.11, 0.12, 0.15, 0.96) : SIMD4(0.18, 0.20, 0.24, 0.94),
        drop: SIMD4(0.80, 0.86, 0.94, 1),
        coverage: storm ? 0.94 : 0.86,
        thickness: 1.0,
        cloudHeight: storm ? 0.90 : 0.82,
        vignette: storm ? 0.40 : 0.32,
        mist: storm ? 0.26 : 0.16
      )
    }
  }

  func tintedDrop(base: SIMD4<Float>) -> SIMD4<Float> {
    SIMD4(
      base.x * 0.28 + drop.x * 0.72,
      base.y * 0.28 + drop.y * 0.72,
      base.z * 0.28 + drop.z * 0.72,
      base.w
    )
  }
}

enum WeatherLightning {
  struct Flash: Equatable, Sendable {
    var intensity: Float
    var originX: Float
    var boltSeed: Float
  }

  static let period: Float = 6.5

  static func isActive(intensity: RainIntensity, thunderstorm: Bool) -> Bool {
    intensity == .heavy && thunderstorm
  }

  static func flash(at time: Float, tileSeed: UInt64, active: Bool) -> Flash {
    guard active, time.isFinite else {
      return Flash(intensity: 0, originX: 0.5, boltSeed: 0)
    }
    let offset = unit(tileSeed, lane: 1) * period
    let shifted = max(0, time) + offset
    let strike = floor(shifted / period)
    let phase = shifted - strike * period
    let strikeSeed = tileSeed &+ UInt64(max(0, strike))
    return Flash(
      intensity: envelope(phase),
      originX: 0.16 + unit(strikeSeed, lane: 2) * 0.68,
      boltSeed: unit(strikeSeed, lane: 3)
    )
  }

  static func envelope(_ phase: Float) -> Float {
    if phase < 0.035 { return phase / 0.035 }
    if phase < 0.07 { return 1 - (phase - 0.035) / 0.035 * 0.82 }
    if phase < 0.105 { return 0.06 }
    if phase < 0.15 { return 0.12 + (phase - 0.105) / 0.045 * 0.86 }
    if phase < 0.46 {
      let unit = (phase - 0.15) / 0.31
      return (1 - unit) * (1 - unit) * 0.94
    }
    return 0
  }

  private static func unit(_ seed: UInt64, lane: UInt64) -> Float {
    var value = seed &+ lane &* 0x9E37_79B9_7F4A_7C15
    value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
    value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
    value = value ^ (value >> 31)
    let mantissa = UInt32(truncatingIfNeeded: value >> 40)
    return Float(mantissa) / Float(1 << 24)
  }
}

struct WeatherDropInstance: Equatable, Sendable {
  var position: SIMD2<Float>
  var size: SIMD2<Float>
  var opacity: Float
  var slant: Float
  var shimmer: Float
  var padding: Float = 0
}

struct WeatherParticleSample: Equatable, Sendable {
  var instance: WeatherDropInstance
  var lifetime: Float
  var normalizedAge: Float
}

enum WeatherRainSimulation {
  static func particleCount(
    for cell: WeatherCell,
    pointSize: SIMD2<Float>,
    quality: WeatherRenderQuality,
    intensity: RainIntensity = .standard,
    thunderstorm: Bool = false
  ) -> Int {
    let area = max(0, pointSize.x) * max(0, pointSize.y)
    let scale =
      intensity.densityScale
      * (WeatherLightning.isActive(intensity: intensity, thunderstorm: thunderstorm) ? 1.18 : 1)
    let minimumCount = max(0, Int((Float(cell.minimumCount) * scale).rounded()))
    let maximumCount = max(minimumCount, Int((Float(cell.maximumCount) * scale).rounded()))
    let fullQualityCount = min(
      maximumCount,
      max(
        minimumCount,
        Int((area / 10_000 * cell.densityPerTenThousandPoints * scale).rounded())
      )
    )
    return max(0, Int((Float(fullQualityCount) * quality.densityScale).rounded()))
  }

  static func sample(
    particleIndex: Int,
    emitter: WeatherEmitter,
    sceneSeed: UInt64,
    tileSeed: UInt64,
    time: Float,
    pointSize: SIMD2<Float>,
    intensity: RainIntensity = .standard,
    thunderstorm: Bool = false
  ) -> WeatherParticleSample {
    let cell = emitter.cell
    let seed = mixedSeed(
      sceneSeed: sceneSeed,
      cellSeed: cell.randomSeed,
      tileSeed: tileSeed,
      particleIndex: particleIndex
    )
    let lifetime = cell.lifetime.value(at: random(seed, lane: 0))
    let initialPhase = random(seed, lane: 1)
    let age = positiveRemainder(max(0, time) + initialPhase * lifetime, lifetime)
    let normalizedAge = age / lifetime
    let originX =
      (emitter.region.x + random(seed, lane: 2) * emitter.region.width) * pointSize.x
    let originY =
      (emitter.region.y + random(seed, lane: 3) * emitter.region.height) * pointSize.y
    let storm = WeatherLightning.isActive(intensity: intensity, thunderstorm: thunderstorm)
    let speed = cell.speed.value(at: random(seed, lane: 4)) * intensity.speedScale
    let wind =
      cell.wind.value(at: random(seed, lane: 5)) * intensity.windScale * (storm ? 1.18 : 1)
    let width = cell.width.value(at: random(seed, lane: 6)) * intensity.sizeScale
    let length = cell.length.value(at: random(seed, lane: 7)) * intensity.sizeScale
    let baseOpacity = cell.opacity.value(at: random(seed, lane: 8)) * intensity.opacityScale
    let opacity = min(1, max(0, baseOpacity * opacityEnvelope(normalizedAge: normalizedAge)))

    return WeatherParticleSample(
      instance: WeatherDropInstance(
        position: SIMD2(originX + wind * age, originY + speed * age),
        size: SIMD2(width, length),
        opacity: opacity,
        slant: wind / speed * length,
        shimmer: 0.55 + random(seed, lane: 9) * 0.45
      ),
      lifetime: lifetime,
      normalizedAge: normalizedAge
    )
  }

  static func writeInstances(
    to destination: UnsafeMutablePointer<WeatherDropInstance>,
    count: Int,
    emitter: WeatherEmitter,
    sceneSeed: UInt64,
    tileSeed: UInt64,
    time: Float,
    pointSize: SIMD2<Float>,
    intensity: RainIntensity = .standard,
    thunderstorm: Bool = false
  ) {
    guard count > 0 else { return }
    for particleIndex in 0..<count {
      destination[particleIndex] =
        sample(
          particleIndex: particleIndex,
          emitter: emitter,
          sceneSeed: sceneSeed,
          tileSeed: tileSeed,
          time: time,
          pointSize: pointSize,
          intensity: intensity,
          thunderstorm: thunderstorm
        ).instance
    }
  }

  static func opacityEnvelope(normalizedAge: Float) -> Float {
    let fadeIn = smoothstep(edge0: 0, edge1: 0.08, value: normalizedAge)
    let fadeOut = 1 - smoothstep(edge0: 0.78, edge1: 1, value: normalizedAge)
    return min(1, max(0, fadeIn * fadeOut))
  }

  private static func mixedSeed(
    sceneSeed: UInt64,
    cellSeed: UInt64,
    tileSeed: UInt64,
    particleIndex: Int
  ) -> UInt64 {
    splitMix64(
      sceneSeed
        ^ cellSeed.multipliedReportingOverflow(by: 0x9E37_79B9_7F4A_7C15).partialValue
        ^ tileSeed
        ^ UInt64(truncatingIfNeeded: particleIndex).multipliedReportingOverflow(
          by: 0xD1B5_4A32_D192_ED03
        ).partialValue
    )
  }

  private static func random(_ seed: UInt64, lane: UInt64) -> Float {
    let value = splitMix64(seed &+ lane &* 0x9E37_79B9_7F4A_7C15)
    let mantissa = UInt32(truncatingIfNeeded: value >> 40)
    return Float(mantissa) / Float(1 << 24)
  }

  private static func splitMix64(_ input: UInt64) -> UInt64 {
    var value = input &+ 0x9E37_79B9_7F4A_7C15
    value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
    value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
    return value ^ (value >> 31)
  }

  private static func positiveRemainder(_ value: Float, _ modulus: Float) -> Float {
    let remainder = value.truncatingRemainder(dividingBy: modulus)
    return remainder >= 0 ? remainder : remainder + modulus
  }

  private static func smoothstep(edge0: Float, edge1: Float, value: Float) -> Float {
    let unit = min(1, max(0, (value - edge0) / (edge1 - edge0)))
    return unit * unit * (3 - 2 * unit)
  }
}

enum WeatherSeed {
  static func stable(for nodeID: CanvasNodeID) -> UInt64 {
    let bytes = nodeID.rawValue.uuid
    var result: UInt64 = 0xCBF2_9CE4_8422_2325
    result = fold(bytes.0, into: result)
    result = fold(bytes.1, into: result)
    result = fold(bytes.2, into: result)
    result = fold(bytes.3, into: result)
    result = fold(bytes.4, into: result)
    result = fold(bytes.5, into: result)
    result = fold(bytes.6, into: result)
    result = fold(bytes.7, into: result)
    result = fold(bytes.8, into: result)
    result = fold(bytes.9, into: result)
    result = fold(bytes.10, into: result)
    result = fold(bytes.11, into: result)
    result = fold(bytes.12, into: result)
    result = fold(bytes.13, into: result)
    result = fold(bytes.14, into: result)
    result = fold(bytes.15, into: result)
    return result
  }

  private static func fold(_ byte: UInt8, into value: UInt64) -> UInt64 {
    (value ^ UInt64(byte)) &* 0x0000_0100_0000_01B3
  }
}
