import Foundation
import Testing

@testable import MosaicCore

@Suite
struct DigitalRainTests {
  @Test
  func aFreshSimulationFillsMostColumns() {
    var rain = DigitalRainSimulation(columns: 20, rows: 24, seed: 7)
    #expect(rain.dropCount >= 18)
    rain.tick(delta: 0)
    #expect(rain.columns == 20)
  }

  @Test
  func tickingMovesGlyphsDown() {
    var rain = DigitalRainSimulation(columns: 12, rows: 20, seed: 3)
    let before = Set(rain.glyphs.map { "\($0.column):\($0.row)" })
    rain.tick(delta: 0.2)
    let after = Set(rain.glyphs.map { "\($0.column):\($0.row)" })
    #expect(before != after)
    #expect(rain.glyphs.allSatisfy { $0.brightness >= DigitalRainSimulation.minBrightness })
  }

  @Test
  func resizeDropsColumnsThatNoLongerFit() {
    var rain = DigitalRainSimulation(columns: 16, rows: 16, seed: 11)
    rain.resize(columns: 4, rows: 10)
    #expect(rain.columns == 4)
    #expect(rain.rows == 10)
    #expect(rain.glyphs.allSatisfy { $0.column < 4 && $0.row < 10 })
  }
}
