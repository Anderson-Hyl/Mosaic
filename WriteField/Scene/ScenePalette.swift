import SwiftUI
import WriteFieldData

/// SwiftUI projection of `WriteFieldTheme` for scene views.
struct ScenePalette {
  var theme: WriteFieldTheme

  var field: Color { theme.surfaces.field.color }
  var paper: Color { theme.surfaces.paper.color }
  var ink: Color { theme.surfaces.ink.color }
  var dim: Color { theme.surfaces.dim.color }
  var wire: Color { theme.surfaces.wire.color }
  var currentParagraph: Color { theme.surfaces.currentParagraph.color }
  var cardFill: Color { theme.surfaces.card.color }
  var cardStroke: Color { theme.surfaces.cardStroke.color }
  var accent: Color { theme.accent.color }
  var paperShadow: Color { theme.surfaces.paperShadow.color }
  var cardShadow: Color { theme.surfaces.cardShadow.color }

  var markSource: Color { theme.roles.source.color }
  var markOpen: Color { theme.roles.open.color }
  var markAssist: Color { theme.roles.assist.color }
  var markTension: Color { theme.roles.tension.color }

  init(
    _ scheme: ColorScheme,
    roleOverrides: RoleColorOverrides = .empty
  ) {
    theme = .resolved(colorScheme: scheme, roleOverrides: roleOverrides)
  }

  init(theme: WriteFieldTheme) {
    self.theme = theme
  }

  func kindMark(for kind: CardKind) -> Color {
    theme.mark(for: kind).color
  }

  func roleMark(for role: AnnotationRole) -> Color {
    theme.mark(for: role).color
  }
}
