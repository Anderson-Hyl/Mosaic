import SwiftUI
import WriteFieldData

struct WritingSceneLayout: Equatable {
  var sceneSize: CGSize

  var paperWidth: CGFloat { sceneSize.width * 0.40 }
  var paperVerticalInset: CGFloat { max(16, sceneSize.height * 0.045) }
  var cardWidth: CGFloat { max(132, sceneSize.width * 0.18) }
  var cardMinHeight: CGFloat { 88 }
  var cardGutter: CGFloat { sceneSize.width * 0.024 }

  var leftCardX: CGFloat { cardGutter }
  var rightCardX: CGFloat { sceneSize.width - cardGutter - cardWidth }

  func leftCardY(paragraphMidY: CGFloat) -> CGFloat {
    clampedCardY(paragraphMidY - cardMinHeight * 0.5 - 48)
  }

  func rightCardY(paragraphMidY: CGFloat) -> CGFloat {
    clampedCardY(paragraphMidY - cardMinHeight * 0.5 + 20)
  }

  func cardsVisible(paragraph: CGRect, paper: CGRect) -> Bool {
    SurroundPlacement.paragraphIsOnPaper(
      paragraphMinY: paragraph.minY,
      paragraphMaxY: paragraph.maxY,
      paperMinY: paper.minY,
      paperMaxY: paper.maxY
    )
  }

  private func clampedCardY(_ y: CGFloat) -> CGFloat {
    min(max(y, 12), max(12, sceneSize.height - cardMinHeight - 12))
  }
}

struct PaperParagraph: Identifiable, Equatable, Hashable {
  var id: Int
  var text: String
}
