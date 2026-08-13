import Testing

@testable import MosaicCore

@Suite
struct RainNoiseTests {
  @Test
  func theSameSeedReplaysTheSameSamples() {
    var first = RainNoise(sampleRate: 44_100, seed: 9)
    var second = RainNoise(sampleRate: 44_100, seed: 9)
    #expect(first.samples(256) == second.samples(256))
  }

  @Test
  func aSecondOfRainIsAudibleButNotClipping() {
    var rain = RainNoise(sampleRate: 44_100, seed: 3)
    let samples = rain.samples(44_100)
    let energy = samples.reduce(0.0) { $0 + Double($1 * $1) } / Double(samples.count)
    let peak = samples.map { abs($0) }.max() ?? 0
    #expect(energy > 0.0008)
    #expect(energy < 0.08)
    #expect(peak > 0.04)
    #expect(peak < 1)
  }

  @Test
  func dropsMakeLouderMomentsThanTheBed() {
    var rain = RainNoise(sampleRate: 8_000, seed: 17)
    let samples = rain.samples(16_000)
    let window = 80
    var windowPeaks: [Float] = []
    var index = 0
    while index + window <= samples.count {
      let peak = samples[index..<(index + window)].map { abs($0) }.max() ?? 0
      windowPeaks.append(peak)
      index += window
    }
    let loudest = windowPeaks.max() ?? 0
    let quietest = windowPeaks.min() ?? 0
    #expect(loudest > quietest * 1.6)
  }
}
