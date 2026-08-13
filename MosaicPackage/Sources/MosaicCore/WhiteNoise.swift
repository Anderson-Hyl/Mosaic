import Foundation

public struct WhiteNoise: Sendable {
  public let sampleRate: Double

  private var rng: UInt64
  private var lowpass = 0.0
  private var brown = 0.0
  private var b0 = 0.0
  private var b1 = 0.0
  private var b2 = 0.0

  public init(sampleRate: Double = 44_100, seed: UInt64 = 1) {
    self.sampleRate = max(8_000, sampleRate)
    self.rng = seed == 0 ? 1 : seed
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
    rng = rng &* 6_364_136_223_846_793_005 &+ 1
    let white = Double(rng % 10_000) / 10_000 * 2 - 1
    b0 = 0.99886 * b0 + white * 0.0555179
    b1 = 0.99332 * b1 + white * 0.0750759
    b2 = 0.96900 * b2 + white * 0.1538520
    let pink = (b0 + b1 + b2 + white * 0.18) * 0.08
    lowpass += 0.045 * (pink - lowpass)
    brown += lowpass * 0.012
    brown *= 0.997
    brown = min(0.6, max(-0.6, brown))
    return Float(tanh(brown * 0.55 + lowpass * 0.9) * 0.07)
  }
}
