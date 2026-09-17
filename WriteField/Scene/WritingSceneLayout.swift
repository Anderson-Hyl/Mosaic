import SwiftUI
import WriteFieldData

struct WritingSceneLayout: Equatable {
  var sceneSize: CGSize

  var paperWidth: CGFloat { min(640, sceneSize.width * 0.52) }
  var paperVerticalInset: CGFloat { max(24, sceneSize.height * 0.06) }
  var cardWidth: CGFloat { min(220, max(168, sceneSize.width * 0.17)) }
  var cardMinHeight: CGFloat { 72 }
  var cardGutter: CGFloat { max(16, sceneSize.width * 0.03) }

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
