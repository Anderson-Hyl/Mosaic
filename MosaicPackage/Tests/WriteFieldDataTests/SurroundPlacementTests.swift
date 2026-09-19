import Foundation
import Testing
import WriteFieldData

struct SurroundPlacementTests {
  @Test
  func nilOffsetStaysAtHome() {
    #expect(SurroundPlacement.originX(homeX: 40, storedX: nil, translationX: 0) == 40)
    #expect(SurroundPlacement.originY(homeY: 120, storedY: nil, translationY: 0) == 120)
  }

  @Test
  func storedOffsetAndLiveTranslationStack() {
    #expect(SurroundPlacement.originX(homeX: 40, storedX: 12, translationX: 8) == 60)
    #expect(SurroundPlacement.originY(homeY: 120, storedY: -30, translationY: 10) == 100)
  }

  @Test
  func originFollowsParagraphWhenHomeMoves() {
    let storedY = 24.0
    let y1 = SurroundPlacement.originY(homeY: 200, storedY: storedY, translationY: 0)
    let y2 = SurroundPlacement.originY(homeY: 280, storedY: storedY, translationY: 0)
    #expect(y1 == 224)
    #expect(y2 - y1 == 80)
  }

  @Test
  func clampKeepsLeftCardInMargin() {
    let clamped = SurroundPlacement.clampX(
      x: 280,
      width: 160,
      side: .left,
      sceneWidth: 1000,
      paperMinX: 300,
      paperMaxX: 700,
      gutter: 20
    )
    #expect(clamped == 140)
    let tooLeft = SurroundPlacement.clampX(
      x: -40,
      width: 160,
      side: .left,
      sceneWidth: 1000,
      paperMinX: 300,
      paperMaxX: 700,
      gutter: 20
    )
    #expect(tooLeft == 20)
  }

  @Test
  func clampKeepsRightCardInMargin() {
    let clamped = SurroundPlacement.clampX(
      x: 500,
      width: 160,
      side: .right,
      sceneWidth: 1000,
      paperMinX: 300,
      paperMaxX: 700,
      gutter: 20
    )
    #expect(clamped == 700)
    let tooRight = SurroundPlacement.clampX(
      x: 900,
      width: 160,
      side: .right,
      sceneWidth: 1000,
      paperMinX: 300,
      paperMaxX: 700,
      gutter: 20
    )
    #expect(tooRight == 820)
  }

  @Test
  func clampYStaysOnSceneDuringDrag() {
    #expect(SurroundPlacement.clampY(y: -20, height: 72, sceneHeight: 800) == 0)
    #expect(SurroundPlacement.clampY(y: 790, height: 72, sceneHeight: 800) == 728)
  }

  @Test
  func clampYKeepsParagraphPortOnCardSide() {
    let portY = 537.8
    let height = 72.0
    let inset = 8.0
    let draggedUp = SurroundPlacement.clampYKeepingPortOnSide(
      y: 360.3,
      height: height,
      portY: portY,
      cornerInset: inset,
      sceneHeight: 900
    )
    #expect(draggedUp == portY - height + inset)
    #expect(draggedUp + inset <= portY)
    #expect(portY <= draggedUp + height - inset)
    let centered = SurroundPlacement.clampYKeepingPortOnSide(
      y: portY - height / 2,
      height: height,
      portY: portY,
      cornerInset: inset,
      sceneHeight: 900
    )
    #expect(centered == portY - height / 2)
  }

  @Test
  func storedOffsetIsRelativeToHomeNotWorld() {
    let stored = SurroundPlacement.storedOffset(
      originX: 92,
      originY: 160,
      homeX: 40,
      homeY: 200
    )
    #expect(stored.x == 52)
    #expect(stored.y == -40)
    let followed = SurroundPlacement.originY(
      homeY: 260,
      storedY: stored.y,
      translationY: 0
    )
    #expect(followed == 220)
  }
}
