import SwiftUI
import WriteFieldData

struct ScenePalette {
  var field: Color
  var paper: Color
  var ink: Color
  var dim: Color
  var wire: Color
  var currentParagraph: Color
  var cardFill: Color
  var cardStroke: Color
  var accent: Color
  var markSource: Color
  var markOpen: Color
  var markAssist: Color
  var markTension: Color

  init(_ scheme: ColorScheme) {
    paper = Color.white
    ink = Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255)
    dim = Color(red: 72 / 255, green: 72 / 255, blue: 74 / 255)
    wire = Color(red: 142 / 255, green: 142 / 255, blue: 147 / 255).opacity(0.7)
    currentParagraph = Color(red: 255 / 255, green: 249 / 255, blue: 196 / 255)
    cardFill = Color.white
    cardStroke = Color.black.opacity(0.08)
    accent = Color(red: 0 / 255, green: 122 / 255, blue: 255 / 255)
    markSource = Color(red: 0 / 255, green: 122 / 255, blue: 255 / 255)
    markOpen = Color(red: 196 / 255, green: 123 / 255, blue: 23 / 255)
    markAssist = Color(red: 91 / 255, green: 124 / 255, blue: 138 / 255)
    markTension = Color(red: 196 / 255, green: 71 / 255, blue: 74 / 255)
    switch scheme {
    case .dark:
      field = Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255)
    default:
      field = Color(red: 232 / 255, green: 232 / 255, blue: 237 / 255)
    }
  }

  func kindMark(for kind: CardKind) -> Color {
    switch kind {
    case .clip:
      markSource
    case .question:
      markOpen
    case .annotation:
      markTension
    default:
      markAssist
    }
  }
}
