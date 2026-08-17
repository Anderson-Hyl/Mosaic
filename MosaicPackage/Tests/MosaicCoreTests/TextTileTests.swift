import AppKit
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

  @Test
  func wrappingALongLineGrowsTallerThanAShortOne() {
    let short = TextTileMetrics.fittedSize(for: "Hi", width: 180)
    let wrapped = TextTileMetrics.fittedSize(
      for: "Saturday morning coffee and a quiet MusicKit check before breakfast",
      width: 180
    )
    #expect(wrapped.width == 180)
    #expect(wrapped.height > short.height)
  }

  @Test @MainActor
  func aTwoLineCaptionIsAtLeastAsTallAsTheUnfocusedLabel() {
    let body = "Saturday, 6:42 AM ☕️\nRain on the window. Easy morning."
    let fitted = TextTileMetrics.fittedSize(for: body, width: 180)
    let field = NSTextField(wrappingLabelWithString: body)
    field.font = .systemFont(ofSize: TextTileMetrics.fontSize, weight: .medium)
    field.maximumNumberOfLines = 0
    field.preferredMaxLayoutWidth = 180 - TextTileMetrics.horizontalPadding * 2
    let needed = ceil(field.intrinsicContentSize.height) + TextTileMetrics.verticalPadding * 2
    #expect(fitted.height >= needed)
  }
}
