#if canImport(AppKit)
import AppKit
#endif
import Foundation
import MosaicGeometry

public enum TextTileMetrics: Sendable {
  public static let fontSize: Double = 16
  public static let horizontalPadding: Double = 12
  public static let verticalPadding: Double = 8
  public static let lineHeight: Double = 22
  public static let lineHeightMultiple: Double = 1.5
  public static let averageCharacterWidth: Double = 9
  public static let minimumSize = CanvasSize(width: 64, height: 32)
  public static let profileHeaderHeight: Double = 28
  public static var defaultSize: CanvasSize {
    CanvasSize(width: 180, height: fittedSize(for: "", width: 180).height)
  }

  public static func fittedSize(for content: String, width: Double, hasProfile: Bool = false) -> CanvasSize {
    let width = max(hasProfile ? CanvasNode.minimumSize.width : minimumSize.width, width)
    let height = max(minimumSize.height, measuredHeight(content, at: width))
    return CanvasSize(width: width, height: height.rounded() + (hasProfile ? profileHeaderHeight : 0))
  }

  static func measuredHeight(_ content: String, at width: Double) -> Double {
    let display = displayText(content)
    let textWidth = max(1, width - horizontalPadding * 2)
    #if canImport(AppKit)
    let font = NSFont.systemFont(ofSize: fontSize, weight: .medium)
    // Editor and unfocused label share lineHeightMultiple. Measure both so
    // leaving focus cannot clip the last line.
    let editor = textKitHeight(display, font: font, width: textWidth)
    let field: Double
    if Thread.isMainThread {
      field = MainActor.assumeIsolated {
        wrappingLabelHeight(display, font: font, width: textWidth)
      }
    } else {
      field = editor
    }
    return max(editor, field) + verticalPadding * 2 + 4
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

  #if canImport(AppKit)
  @MainActor
  private static func wrappingLabelHeight(_ display: String, font: NSFont, width: Double) -> Double {
    let label = NSTextField(wrappingLabelWithString: display)
    label.font = font
    label.maximumNumberOfLines = 0
    label.preferredMaxLayoutWidth = width
    label.attributedStringValue = NSAttributedString(
      string: display,
      attributes: [
        .font: font,
        .paragraphStyle: paragraphStyle(),
      ]
    )
    return ceil(label.intrinsicContentSize.height)
  }

  private static func paragraphStyle() -> NSParagraphStyle {
    let style = NSMutableParagraphStyle()
    style.lineHeightMultiple = lineHeightMultiple
    return style
  }

  private static func textKitHeight(_ display: String, font: NSFont, width: Double) -> Double {
    let storage = NSTextStorage(
      string: display,
      attributes: [
        .font: font,
        .foregroundColor: NSColor.textColor,
        .paragraphStyle: paragraphStyle(),
      ]
    )
    let manager = NSLayoutManager()
    let container = NSTextContainer(size: NSSize(width: width, height: 10_000))
    container.lineFragmentPadding = 0
    container.lineBreakMode = .byWordWrapping
    container.widthTracksTextView = false
    manager.addTextContainer(container)
    storage.addLayoutManager(manager)
    manager.ensureLayout(for: container)
    _ = manager.glyphRange(for: container)
    return ceil(manager.usedRect(for: container).height)
  }
  #endif

  static func displayText(_ content: String) -> String {
    let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? "Text" : content
  }
}
