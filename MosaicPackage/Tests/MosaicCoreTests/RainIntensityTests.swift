import Foundation
import Testing

@testable import MosaicCore

@Suite
struct RainIntensityTests {
  @Test
  func emptyAndUnknownContentReadAsMedium() {
    #expect(RainIntensity.parse(content: "") == .medium)
    #expect(RainIntensity.parse(content: "  ") == .medium)
    #expect(RainIntensity.parse(content: "anything") == .medium)
    #expect(RainIntensity.parse(content: "HEAVY") == .heavy)
    #expect(RainIntensity.parse(content: " light ") == .light)
  }

  @Test
  func mediumCollapsesBackToEmptyContent() {
    #expect(RainIntensity.medium.contentValue == "")
    #expect(RainIntensity.standard.contentValue == "")
    #expect(RainIntensity.light.contentValue == "light")
    #expect(RainIntensity.heavy.contentValue == "heavy")
  }

  @Test
  func heavierRainUsesMoreDropsAndFasterFall() {
    for keyPath in [
      \RainIntensity.densityScale,
      \RainIntensity.speedScale,
      \RainIntensity.windScale,
      \RainIntensity.sizeScale,
      \RainIntensity.opacityScale,
    ] {
      #expect(RainIntensity.light[keyPath: keyPath] < RainIntensity.medium[keyPath: keyPath])
      #expect(RainIntensity.medium[keyPath: keyPath] < RainIntensity.heavy[keyPath: keyPath])
    }
  }

  @Test
  func tileConfigurationKeepsLegacyIntensityAndAddsStorm() {
    #expect(RainTileConfiguration.parse(content: "").intensity == .medium)
    #expect(RainTileConfiguration.parse(content: "heavy").thunderstorm == false)
    #expect(RainTileConfiguration.parse(content: "heavy").intensity == .heavy)
    #expect(RainTileConfiguration(intensity: .heavy).contentValue == "heavy")

    let storm = RainTileConfiguration(intensity: .heavy, thunderstorm: true)
    let parsed = RainTileConfiguration.parse(content: storm.contentValue)
    #expect(parsed.intensity == .heavy)
    #expect(parsed.thunderstorm)
    #expect(parsed.contentValue.contains("thunderstorm"))
    #expect(RainTileConfiguration.standard.contentValue == "")
  }

  @Test
  func segmentTagsRoundTrip() {
    for intensity in RainIntensity.allCases {
      #expect(RainIntensity(tag: intensity.segmentTag) == intensity)
    }
    #expect(RainIntensity(tag: 9) == nil)
  }
}
