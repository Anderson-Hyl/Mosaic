import Foundation
import Testing

@testable import MosaicCore

@Suite
struct TextTileMetricsTests {
  @Test
  func aFreshTileUsesAFixedWidth() {
    #expect(TextTileMetrics.defaultSize.width == 180)
    #expect(TextTileMetrics.defaultSize.height == 38)
  }

  @Test
  func fittingKeepsWidthAndGrowsHeight() {
    let wide = String(repeating: "m", count: 80)
    let fitted = TextTileMetrics.fittedSize(for: wide, width: 180)
    #expect(fitted.width == 180)
    #expect(fitted.height > TextTileMetrics.defaultSize.height)
  }

  @Test
  func newlinesGrowHeightAtTheSameWidth() {
    let one = TextTileMetrics.fittedSize(for: "Hello", width: 180)
    let three = TextTileMetrics.fittedSize(for: "Hello\nthere\nfriend", width: 180)
    #expect(one.width == three.width)
    #expect(three.height > one.height)
  }

  @Test
  func emptyContentStaysAtLeastAsTallAsTheMinimum() {
    let fitted = TextTileMetrics.fittedSize(for: "", width: 180)
    #expect(fitted.width == 180)
    #expect(fitted.height >= TextTileMetrics.minimumSize.height)
  }
}
