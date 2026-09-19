import SwiftUI
import WriteFieldData

/// Resolved writing-scene theme. Surfaces follow the system appearance;
/// role marks stay configurable (defaults now, settings overrides later).
///
/// Kind color belongs on glyph / caption / wire — never as a filled card.
struct WriteFieldTheme: Hashable, Sendable {
  var isDark: Bool
  var surfaces: Surfaces
  var roles: RoleColors
  var accent: ThemeColor

  struct Surfaces: Hashable, Sendable {
    /// Desk / window field behind the sheet.
    var field: ThemeColor
    /// Manuscript sheet — warm enough to write on; never harsh pure white/black.
    var paper: ThemeColor
    /// Surround cards share the sheet language (marginalia, not CMS tiles).
    var card: ThemeColor
    var ink: ThemeColor
    var dim: ThemeColor
    var wire: ThemeColor
    var cardStroke: ThemeColor
    /// Soft highlight behind the caret paragraph on the paper.
    var currentParagraph: ThemeColor
    var paperShadow: ThemeColor
    var cardShadow: ThemeColor
  }

  struct RoleColors: Hashable, Sendable {
    var source: ThemeColor
    var open: ThemeColor
    var assist: ThemeColor
    var tension: ThemeColor

    subscript(_ role: AnnotationRole) -> ThemeColor {
      switch role {
      case .source: source
      case .open: open
      case .assist: assist
      case .tension: tension
      }
    }
  }

  /// CSS / CodeMirror payload. Keep keys stable — the editor bridge reads them.
  struct PaperEditorTokens: Hashable, Sendable {
    var paper: String
    var ink: String
    var dim: String
    var caret: String
    var dark: Bool

    var bridgeObject: [String: Any] {
      [
        "paper": paper,
        "ink": ink,
        "dim": dim,
        "caret": caret,
        "dark": dark,
      ]
    }
  }

  var paperEditorTokens: PaperEditorTokens {
    PaperEditorTokens(
      paper: surfaces.paper.cssHex,
      ink: surfaces.ink.cssHex,
      dim: surfaces.dim.cssHex,
      caret: surfaces.ink.cssHex,
      dark: isDark
    )
  }

  func mark(for role: AnnotationRole) -> ThemeColor {
    roles[role]
  }

  func mark(for kind: CardKind) -> ThemeColor {
    roles[AnnotationRole.forKind(kind)]
  }

  static func resolved(
    colorScheme: ColorScheme,
    roleOverrides: RoleColorOverrides = .empty
  ) -> WriteFieldTheme {
    let base = colorScheme == .dark ? darkDefault : lightDefault
    return base.applying(roleOverrides: roleOverrides)
  }

  func applying(roleOverrides: RoleColorOverrides) -> WriteFieldTheme {
    var next = self
    if let source = roleOverrides.source { next.roles.source = source }
    if let open = roleOverrides.open { next.roles.open = open }
    if let assist = roleOverrides.assist { next.roles.assist = assist }
    if let tension = roleOverrides.tension { next.roles.tension = tension }
    return next
  }
}

extension WriteFieldTheme {
  /// Light: warm sheet on a stone desk. Avoid plastic `#F2F2F7` and pure `#FFFFFF`.
  static let lightDefault = WriteFieldTheme(
    isDark: false,
    surfaces: Surfaces(
      field: ThemeColor(hex: 0xE4E1DA),
      paper: ThemeColor(hex: 0xFFFEFA),
      card: ThemeColor(hex: 0xFFFEFA),
      ink: ThemeColor(hex: 0x1C1C1E),
      dim: ThemeColor(hex: 0x48484A),
      wire: ThemeColor(hex: 0x8E8E93, opacity: 0.7),
      cardStroke: ThemeColor(hex: 0x000000, opacity: 0.08),
      currentParagraph: ThemeColor(hex: 0xFFF9C4, opacity: 0.55),
      paperShadow: ThemeColor(hex: 0x000000, opacity: 0.12),
      cardShadow: ThemeColor(hex: 0x000000, opacity: 0.08)
    ),
    roles: RoleColors(
      source: ThemeColor(hex: 0x007AFF),
      open: ThemeColor(hex: 0xC47B17),
      assist: ThemeColor(hex: 0x5B7C8A),
      tension: ThemeColor(hex: 0xC4474A)
    ),
    accent: ThemeColor(hex: 0x007AFF)
  )

  /// Dark: soft warm charcoal sheet — readable for long sessions, not OLED black.
  static let darkDefault = WriteFieldTheme(
    isDark: true,
    surfaces: Surfaces(
      field: ThemeColor(hex: 0x1A1917),
      paper: ThemeColor(hex: 0x2B2A28),
      card: ThemeColor(hex: 0x32312F),
      ink: ThemeColor(hex: 0xF2F0EA),
      dim: ThemeColor(hex: 0xAEAEB2),
      wire: ThemeColor(hex: 0x8E8E93, opacity: 0.55),
      cardStroke: ThemeColor(hex: 0xFFFFFF, opacity: 0.10),
      currentParagraph: ThemeColor(hex: 0x5C5330, opacity: 0.45),
      paperShadow: ThemeColor(hex: 0x000000, opacity: 0.45),
      cardShadow: ThemeColor(hex: 0x000000, opacity: 0.35)
    ),
    roles: RoleColors(
      source: ThemeColor(hex: 0x0A84FF),
      open: ThemeColor(hex: 0xE0A03A),
      assist: ThemeColor(hex: 0x7A9AAA),
      tension: ThemeColor(hex: 0xE06062)
    ),
    accent: ThemeColor(hex: 0x0A84FF)
  )
}
