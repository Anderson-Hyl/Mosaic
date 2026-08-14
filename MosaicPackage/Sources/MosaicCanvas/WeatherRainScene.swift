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
    quality: WeatherRenderQuality
  ) -> Int {
    let area = max(0, pointSize.x) * max(0, pointSize.y)
    let fullQualityCount = min(
      cell.maximumCount,
      max(
        cell.minimumCount,
        Int((area / 10_000 * cell.densityPerTenThousandPoints).rounded())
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
    pointSize: SIMD2<Float>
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
    let speed = cell.speed.value(at: random(seed, lane: 4))
    let wind = cell.wind.value(at: random(seed, lane: 5))
    let width = cell.width.value(at: random(seed, lane: 6))
    let length = cell.length.value(at: random(seed, lane: 7))
    let baseOpacity = cell.opacity.value(at: random(seed, lane: 8))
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
    pointSize: SIMD2<Float>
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
          pointSize: pointSize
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
