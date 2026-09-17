import SwiftUI
import WriteFieldData

struct ScenePalette {
  var field: Color
  var paper: Color
  var ink: Color
  var dim: Color
  var wire: Color
  var currentParagraph: Color
  var clipCard: Color
  var questionCard: Color

  init(_ scheme: ColorScheme) {
    switch scheme {
    case .dark:
      field = Color(red: 22 / 255, green: 21 / 255, blue: 19 / 255)
      paper = Color(red: 28 / 255, green: 27 / 255, blue: 24 / 255)
      ink = Color(red: 244 / 255, green: 241 / 255, blue: 234 / 255)
      dim = Color(red: 122 / 255, green: 116 / 255, blue: 104 / 255)
      wire = Color(red: 200 / 255, green: 194 / 255, blue: 182 / 255)
      currentParagraph = Color(red: 110 / 255, green: 160 / 255, blue: 240 / 255)
        .opacity(0.18)
      clipCard = Color(red: 36 / 255, green: 51 / 255, blue: 40 / 255)
      questionCard = Color(red: 51 / 255, green: 36 / 255, blue: 48 / 255)
    default:
      field = Color(red: 239 / 255, green: 235 / 255, blue: 227 / 255)
      paper = Color(red: 247 / 255, green: 244 / 255, blue: 238 / 255)
      ink = Color(red: 26 / 255, green: 26 / 255, blue: 26 / 255)
      dim = Color(red: 138 / 255, green: 132 / 255, blue: 120 / 255)
      wire = Color(red: 58 / 255, green: 58 / 255, blue: 58 / 255)
      currentParagraph = Color(red: 44 / 255, green: 107 / 255, blue: 237 / 255)
        .opacity(0.10)
      clipCard = Color(red: 216 / 255, green: 237 / 255, blue: 212 / 255)
      questionCard = Color(red: 243 / 255, green: 214 / 255, blue: 234 / 255)
    }
  }

  func cardFill(for kind: CardKind) -> Color {
    switch kind {
    case .clip:
      clipCard
    case .question:
      questionCard
    default:
      paper
    }
  }
}
