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
  var maxCardHeight: CGFloat { max(cardMinHeight, sceneSize.height - paperVerticalInset * 2) }

  /// Keep card midY near the side port so circuit joins the near edge, not a corner.
  func leftCardY(paragraphMidY: CGFloat) -> CGFloat {
    paragraphMidY - cardMinHeight * 0.5
  }

  func rightCardY(paragraphMidY: CGFloat) -> CGFloat {
    paragraphMidY - cardMinHeight * 0.5
  }

  func homeOrigin(side: SurroundSide, paragraphMidY: CGFloat) -> CGPoint {
    switch side {
    case .left:
      CGPoint(x: leftCardX, y: leftCardY(paragraphMidY: paragraphMidY))
    case .right:
      CGPoint(x: rightCardX, y: rightCardY(paragraphMidY: paragraphMidY))
    }
  }

  func cardFrame(
    side: SurroundSide,
    paragraphMidY: CGFloat,
    storedX: Double?,
    storedY: Double?,
    translation: CGSize,
    paper: CGRect,
    clampVertically: Bool
  ) -> CGRect {
    let home = homeOrigin(side: side, paragraphMidY: paragraphMidY)
    let x = SurroundPlacement.originX(
      homeX: Double(home.x),
      storedX: storedX,
      translationX: Double(translation.width)
    )
    let y = SurroundPlacement.originY(
      homeY: Double(home.y),
      storedY: storedY,
      translationY: Double(translation.height)
    )
    // Keep the card off the paper; the rest of the margin is free so a drag
    // can lengthen the wire (Mosaic: tile frame is unconstrained except peers).
    let paperGap = 8.0
    let clampedX = SurroundPlacement.clampX(
      x: x,
      width: Double(cardWidth),
      side: side,
      sceneWidth: Double(sceneSize.width),
      paperMinX: Double(paper.minX) - paperGap,
      paperMaxX: Double(paper.maxX) + paperGap,
      gutter: Double(cardGutter)
    )
    let displayY = SurroundPlacement.clampY(
      y: y,
      height: Double(cardMinHeight),
      sceneHeight: Double(sceneSize.height)
    )
    return CGRect(
      x: CGFloat(clampedX),
      y: CGFloat(displayY),
      width: cardWidth,
      height: cardMinHeight
    )
  }

  func storedOffset(
    side: SurroundSide,
    paragraphMidY: CGFloat,
    storedX: Double?,
    storedY: Double?,
    translation: CGSize,
    paper: CGRect
  ) -> (x: Double, y: Double) {
    let home = homeOrigin(side: side, paragraphMidY: paragraphMidY)
    let frame = cardFrame(
      side: side,
      paragraphMidY: paragraphMidY,
      storedX: storedX,
      storedY: storedY,
      translation: translation,
      paper: paper,
      clampVertically: true
    )
    return SurroundPlacement.storedOffset(
      originX: Double(frame.minX),
      originY: Double(frame.minY),
      homeX: Double(home.x),
      homeY: Double(home.y)
    )
  }

  func cardsVisible(paragraph: CGRect, paper: CGRect) -> Bool {
    SurroundPlacement.paragraphIsOnPaper(
      paragraphMinY: paragraph.minY,
      paragraphMaxY: paragraph.maxY,
      paperMinY: paper.minY,
      paperMaxY: paper.maxY
    )
  }
}
