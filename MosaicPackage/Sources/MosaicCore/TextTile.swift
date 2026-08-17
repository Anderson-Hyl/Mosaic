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
    // The unfocused tile is a wrapping label, not the editor. TextKit on the
    // live NSTextView can come in a few points short of that label, which
    // clips the last line (especially with emoji) the moment focus leaves.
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
    return ceil(label.intrinsicContentSize.height)
  }

  private static func textKitHeight(_ display: String, font: NSFont, width: Double) -> Double {
    let storage = NSTextStorage(
      string: display,
      attributes: [
        .font: font,
        .foregroundColor: NSColor.textColor,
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
