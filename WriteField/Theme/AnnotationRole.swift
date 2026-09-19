import WriteFieldData

/// The four surround roles (§3.8). AI verbs do not get their own color —
/// they map onto these roles. Defaults live on `WriteFieldTheme`; per-role
/// overrides are planned for settings (`RoleColorOverrides`).
enum AnnotationRole: String, CaseIterable, Codable, Sendable, Identifiable {
  /// 资料 — clipped / retrieved sources.
  case source
  /// 待决 — questions, unmarked claims.
  case open
  /// 助手产出 — answers, critiques, charts waiting to insert.
  case assist
  /// 张力 — rebuttal / counterargument (not “AI judged false”).
  case tension

  var id: String { rawValue }

  var displayName: String {
    switch self {
    case .source: "资料"
    case .open: "待决"
    case .assist: "助手产出"
    case .tension: "张力"
    }
  }

  /// Card kinds collapse onto roles. Verification-in-progress stays `.open`;
  /// finished critique / chart / answer stay `.assist`.
  static func forKind(_ kind: CardKind) -> AnnotationRole {
    switch kind {
    case .clip:
      .source
    case .question:
      .open
    case .annotation:
      .tension
    case .answer, .snippet, .section, .discarded:
      .assist
    }
  }
}

/// Optional user overrides for the four role marks. Persistence / settings UI
/// come later; resolve through `WriteFieldTheme.resolved(…)`.
struct RoleColorOverrides: Hashable, Sendable, Codable {
  var source: ThemeColor?
  var open: ThemeColor?
  var assist: ThemeColor?
  var tension: ThemeColor?

  static let empty = RoleColorOverrides()

  func color(for role: AnnotationRole) -> ThemeColor? {
    switch role {
    case .source: source
    case .open: open
    case .assist: assist
    case .tension: tension
    }
  }

  func merging(_ color: ThemeColor, for role: AnnotationRole) -> RoleColorOverrides {
    var next = self
    switch role {
    case .source: next.source = color
    case .open: next.open = color
    case .assist: next.assist = color
    case .tension: next.tension = color
    }
    return next
  }
}
