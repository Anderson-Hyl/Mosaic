import Foundation

public struct RainNoise: Sendable {
  public let sampleRate: Double

  private var rng: UInt64
  private var brown = 0.0
  private var pink = PinkState()
  private var prevWhite = 0.0
  private var dropGain = 0.0
  private var dropTone = 0.0
  private var samplesUntilDrop: Int

  public init(sampleRate: Double = 44_100, seed: UInt64 = 1) {
    self.sampleRate = max(8_000, sampleRate)
    self.rng = seed == 0 ? 1 : seed
    self.samplesUntilDrop = 1
    scheduleDrop()
  }

  public mutating func samples(_ count: Int) -> [Float] {
    var output = [Float](repeating: 0, count: max(0, count))
    if !output.isEmpty {
      output.withUnsafeMutableBufferPointer { fill($0) }
    }
    return output
  }

  public mutating func fill(_ buffer: UnsafeMutableBufferPointer<Float>) {
    for index in buffer.indices {
      buffer[index] = nextSample()
    }
  }

  public mutating func nextSample() -> Float {
    samplesUntilDrop -= 1
    if samplesUntilDrop <= 0 {
      dropGain = 0.28 + nextUnit() * 0.5
      scheduleDrop()
    }
    dropGain *= 0.99945

    let white = nextWhite()
    brown += white * 0.018
    brown *= 0.997
    brown = min(1.4, max(-1.4, brown))

    let hush = pink.next(white)
    let spray = white - prevWhite
    prevWhite = white

    dropTone += 0.22 * (white - dropTone)
    let drop = (white - dropTone) * dropGain

    let mixed = brown * 0.42 + hush * 0.22 + spray * 0.07 + drop * 0.38
    let sample = tanh(mixed * 0.9) * 0.32
    return Float(sample)
  }

  private mutating func scheduleDrop() {
    let seconds = 0.07 + nextUnit() * 0.42
    samplesUntilDrop = max(1, Int(sampleRate * seconds))
  }

  private mutating func nextWhite() -> Double {
    nextUnit() * 2 - 1
  }

  private mutating func nextUnit() -> Double {
    rng = rng &* 6_364_136_223_846_793_005 &+ 1
    return Double(rng % 10_000) / 10_000
  }
}

private struct PinkState: Sendable {
  var b0 = 0.0
  var b1 = 0.0
  var b2 = 0.0
  var b3 = 0.0
  var b4 = 0.0
  var b5 = 0.0
  var b6 = 0.0

  mutating func next(_ white: Double) -> Double {
    b0 = 0.99886 * b0 + white * 0.0555179
    b1 = 0.99332 * b1 + white * 0.0750759
    b2 = 0.96900 * b2 + white * 0.1538520
    b3 = 0.86650 * b3 + white * 0.3104856
    b4 = 0.55000 * b4 + white * 0.5329522
    b5 = -0.7616 * b5 - white * 0.0168980
    let pink = b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362
    b6 = white * 0.115926
    return pink * 0.11
  }
}
