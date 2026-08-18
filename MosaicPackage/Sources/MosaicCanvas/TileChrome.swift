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
