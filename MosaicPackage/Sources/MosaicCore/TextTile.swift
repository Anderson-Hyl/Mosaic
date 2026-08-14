#if canImport(AppKit)
import AppKit
#endif
import Foundation

public enum TextTileMetrics: Sendable {
  public static let fontSize: Double = 16
  public static let horizontalPadding: Double = 12
  public static let verticalPadding: Double = 8
  public static let lineHeight: Double = 22
  public static let averageCharacterWidth: Double = 9
  public static let defaultSize = CanvasSize(width: 180, height: 38)
  public static let minimumSize = CanvasSize(width: 64, height: 32)

  public static func fittedSize(for content: String, width: Double) -> CanvasSize {
    let width = max(minimumSize.width, width)
    let height = max(minimumSize.height, measuredHeight(content, at: width))
    return CanvasSize(width: width, height: height.rounded())
  }

  static func measuredHeight(_ content: String, at width: Double) -> Double {
    let display = displayText(content)
    let textWidth = max(1, width - horizontalPadding * 2)
    #if canImport(AppKit)
    let font = NSFont.systemFont(ofSize: fontSize, weight: .medium)
    let bounds = (display as NSString).boundingRect(
      with: NSSize(width: textWidth, height: 10_000),
      options: [.usesLineFragmentOrigin, .usesFontLeading],
      attributes: [.font: font]
    )
    return ceil(bounds.height) + verticalPadding * 2
    #else
    let charsPerLine = max(1, Int((textWidth / averageCharacterWidth).rounded(.down)))
    var lines = 0
    for paragraph in display.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
      let count = max(1, paragraph.count)
      lines += (count + charsPerLine - 1) / charsPerLine
    }
    return Double(max(1, lines)) * lineHeight + verticalPadding * 2
    #endif
  }

  static func displayText(_ content: String) -> String {
    let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? "Text" : content
  }
}
