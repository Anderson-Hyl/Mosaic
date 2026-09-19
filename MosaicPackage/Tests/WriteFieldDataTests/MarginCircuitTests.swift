import Foundation
import Testing
import WriteFieldData

struct MarginCircuitTests {
  @Test
  func leftCardJoinSitsOnRightEdgeAtPortY() {
    let join = MarginCircuit.sideJoin(
      portX: 400,
      portY: 200,
      cardMinX: 100,
      cardMaxX: 300,
      cardMinY: 160,
      cardMaxY: 240
    )
    #expect(join.x == 300)
    #expect(join.y == 200)
  }

  @Test
  func neckNeverOverrunsShortGap() {
    // gap 48, radius 8 → avail 40 → neck ≤ 16
    let neck = MarginCircuit.neckLength(portX: 400, joinX: 352, radius: 8, preferredNeck: 16)
    #expect(neck == 16)
    // gap 12, radius 8 → avail 4 → neck ≤ 1.6
    let short = MarginCircuit.neckLength(portX: 400, joinX: 388, radius: 8, preferredNeck: 16)
    #expect(short == 1.6)
  }
}
