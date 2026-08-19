import AppKit
import Foundation
import Testing

@testable import MosaicCore

@Suite
struct TextTileMetricsTests {
  @Test
  func aFreshTileUsesAFixedWidth() {
    #expect(TextTileMetrics.defaultSize.width == 180)
    #expect(
      TextTileMetrics.defaultSize.height
        == TextTileMetrics.fittedSize(for: "", width: 180).height
    )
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
    let style = NSMutableParagraphStyle()
    style.lineHeightMultiple = TextTileMetrics.lineHeightMultiple
    field.attributedStringValue = NSAttributedString(
      string: body,
      attributes: [
        .font: field.font as Any,
        .paragraphStyle: style,
      ]
    )
    let needed = ceil(field.intrinsicContentSize.height) + TextTileMetrics.verticalPadding * 2
    #expect(fitted.height >= needed)
  }

  @Test @MainActor
  func fittedHeightCoversALiveEditorWithDesignLineHeight() {
    let body = "Saturday, 6:42 AM ☕️\nRain on the window. Easy morning."
    let width = 180.0
    let textWidth = width - TextTileMetrics.horizontalPadding * 2
    let font = NSFont.systemFont(ofSize: TextTileMetrics.fontSize, weight: .medium)
    let style = NSMutableParagraphStyle()
    style.lineHeightMultiple = TextTileMetrics.lineHeightMultiple
    let storage = NSTextStorage(
      string: body,
      attributes: [.font: font, .paragraphStyle: style]
    )
    let manager = NSLayoutManager()
    let container = NSTextContainer(size: NSSize(width: textWidth, height: 10_000))
    container.lineFragmentPadding = 0
    manager.addTextContainer(container)
    storage.addLayoutManager(manager)
    manager.ensureLayout(for: container)
    let used = ceil(manager.usedRect(for: container).height)
    let fitted = TextTileMetrics.fittedSize(for: body, width: width)
    #expect(fitted.height >= used + TextTileMetrics.verticalPadding * 2)
  }
}
