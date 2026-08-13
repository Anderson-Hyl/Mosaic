import Testing

@testable import MosaicCore

@Suite
struct WhiteNoiseTests {
  @Test
  func theSameSeedReplaysTheSameSamples() {
    var first = WhiteNoise(sampleRate: 44_100, seed: 5)
    var second = WhiteNoise(sampleRate: 44_100, seed: 5)
    #expect(first.samples(256) == second.samples(256))
  }

  @Test
  func aSecondOfNoiseIsAudibleButNotClipping() {
    var noise = WhiteNoise(sampleRate: 44_100, seed: 2)
    let samples = noise.samples(44_100)
    let energy = samples.reduce(0.0) { $0 + Double($1 * $1) } / Double(samples.count)
    let peak = samples.map { abs($0) }.max() ?? 0
    #expect(energy > 0.00002)
    #expect(energy < 0.02)
    #expect(peak > 0.004)
    #expect(peak < 0.4)
  }
}
