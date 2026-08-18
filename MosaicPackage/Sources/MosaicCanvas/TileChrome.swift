import AppKit
import MosaicComponents
import MosaicCore

@MainActor
enum TileChrome {
  static let padding: CGFloat = 12
  static let titleToBody: CGFloat = 6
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
  static let textBodyLineHeightMultiple: CGFloat = 1.5

  static func bodyParagraphStyle(
    lineHeightMultiple: CGFloat = noteBodyLineHeightMultiple
  ) -> NSParagraphStyle {
    let style = NSMutableParagraphStyle()
    style.lineHeightMultiple = lineHeightMultiple
    return style
  }

  static func applyBodyCopy(_ field: NSTextField, string: String, color: NSColor) {
    field.attributedStringValue = NSAttributedString(
      string: string,
      attributes: [
        .font: field.font ?? MosaicTheme.standard.fontRegular,
        .foregroundColor: color,
        .paragraphStyle: bodyParagraphStyle(),
      ]
    )
  }

  static func configureNoteEditor(_ text: NSTextView, font: NSFont, color: NSColor) {
    text.textContainer?.lineFragmentPadding = 0
    text.font = font
    text.textColor = color
    text.defaultParagraphStyle = bodyParagraphStyle()
    var typing = text.typingAttributes
    typing[.font] = font
    typing[.foregroundColor] = color
    typing[.paragraphStyle] = bodyParagraphStyle()
    text.typingAttributes = typing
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
