import AppKit
import MosaicComponents
import MosaicCore

@MainActor
enum TileChrome {
  static let padding: CGFloat = 12
  static let titleToBody: CGFloat = 6

  static func titleBarHeight(theme: MosaicTheme = .standard) -> CGFloat {
    let line = ceil(theme.fontHeadline.ascender - theme.fontHeadline.descender)
    return padding + line + titleToBody
  }

  static let titleToButtons: CGFloat = 8
  static let buttonSpacing: CGFloat = 2
  static let buttonTrailing: CGFloat = 6
  static let mediaInset: CGFloat = 12
  static let resizeHandle: CGFloat = 16
  static let emptyIconPointSize: CGFloat = 22
  static let emptyStackSpacing: CGFloat = 8
  static let emptyCompactHeight: CGFloat = 92
  static let emptyCompactWidth: CGFloat = 160
  static let noteBodyLineHeightMultiple: CGFloat = 1.55
  static let textBodyLineHeightMultiple: CGFloat = TextTileMetrics.lineHeightMultiple

  static func bodyParagraphStyle(
    lineHeightMultiple: CGFloat = noteBodyLineHeightMultiple
  ) -> NSParagraphStyle {
    let style = NSMutableParagraphStyle()
    style.lineHeightMultiple = lineHeightMultiple
    return style
  }

  static func applyBodyCopy(
    _ field: NSTextField,
    string: String,
    color: NSColor,
    lineHeightMultiple: CGFloat = noteBodyLineHeightMultiple
  ) {
    field.attributedStringValue = NSAttributedString(
      string: string,
      attributes: [
        .font: field.font ?? MosaicTheme.standard.fontRegular,
        .foregroundColor: color,
        .paragraphStyle: bodyParagraphStyle(lineHeightMultiple: lineHeightMultiple),
      ]
    )
  }

  static func configureNoteEditor(_ text: NSTextView, font: NSFont, color: NSColor) {
    text.textContainer?.lineFragmentPadding = 0
    let style = bodyParagraphStyle()
    if text.defaultParagraphStyle?.lineHeightMultiple != style.lineHeightMultiple {
      text.defaultParagraphStyle = style
    }
    if text.font != font {
      text.font = font
    }
    if !sameColor(text.textColor, color, in: text) {
      text.textColor = color
    }
    var typing = text.typingAttributes
    let typingFont = typing[.font] as? NSFont
    let typingColor = typing[.foregroundColor] as? NSColor
    let typingStyle = typing[.paragraphStyle] as? NSParagraphStyle
    if typingFont != font
      || !sameColor(typingColor, color, in: text)
      || typingStyle?.lineHeightMultiple != style.lineHeightMultiple
    {
      typing[.font] = font
      typing[.foregroundColor] = color
      typing[.paragraphStyle] = text.defaultParagraphStyle ?? style
      text.typingAttributes = typing
    }
  }

  private static func sameColor(_ current: NSColor?, _ wanted: NSColor, in view: NSView) -> Bool {
    guard let current else { return false }
    if current == wanted { return true }
    var equal = false
    view.effectiveAppearance.performAsCurrentDrawingAppearance {
      let a = MosaicPalette.resolved(current)
      let b = MosaicPalette.resolved(wanted)
      equal =
        a.redComponent == b.redComponent
        && a.greenComponent == b.greenComponent
        && a.blueComponent == b.blueComponent
        && a.alphaComponent == b.alphaComponent
    }
    return equal
  }

  static func applyNoteEditorString(_ text: NSTextView, _ string: String) {
    text.string = string
    let length = (text.string as NSString).length
    guard length > 0, let storage = text.textStorage else { return }
    let range = NSRange(location: 0, length: length)
    storage.addAttribute(.paragraphStyle, value: bodyParagraphStyle(), range: range)
    if let font = text.font {
      storage.addAttribute(.font, value: font, range: range)
    }
    if let color = text.textColor {
      storage.addAttribute(.foregroundColor, value: color, range: range)
    }
  }

  static func makeShortcutBadge(theme: MosaicTheme) -> NSTextField {
    let badge = NSTextField(labelWithString: "")
    badge.font = theme.fontMonoCaptionMedium
    badge.setContentCompressionResistancePriority(.required, for: .horizontal)
    badge.translatesAutoresizingMaskIntoConstraints = false
    return badge
  }

  static func applyShortcut(
    _ badge: NSTextField,
    digit: Int?,
    hidden: Bool,
    theme: MosaicTheme
  ) {
    badge.stringValue = digit.map { "⌘\($0)" } ?? ""
    badge.isHidden = hidden || digit == nil
    badge.textColor = theme.colors.tertiaryText
  }

  static func isEmptyStateCompact(in bounds: NSRect) -> Bool {
    bounds.height < emptyCompactHeight || bounds.width < emptyCompactWidth
  }
}
