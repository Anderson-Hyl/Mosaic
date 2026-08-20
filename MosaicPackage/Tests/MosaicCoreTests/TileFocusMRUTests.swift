import Foundation
import Testing

@testable import MosaicCore

@Suite
struct TileFocusMRUTests {
  @Test func missingStackIsEmpty() {
    let mru = TileFocusMRU()
    #expect(mru.ids(in: UUID()) == [])
  }

  @Test func recordPutsNewestFirstAndDedupsAdjacent() {
    var mru = TileFocusMRU()
    let room = UUID()
    let a = CanvasNodeID()
    let b = CanvasNodeID()
    mru.record(a, in: room)
    mru.record(a, in: room)
    mru.record(b, in: room)
    mru.record(b, in: room)
    #expect(mru.ids(in: room) == [b, a])
  }

  @Test func recordingAnOlderTileMovesItToTheFront() {
    var mru = TileFocusMRU()
    let room = UUID()
    let a = CanvasNodeID()
    let b = CanvasNodeID()
    let c = CanvasNodeID()
    mru.record(a, in: room)
    mru.record(b, in: room)
    mru.record(c, in: room)
    mru.record(a, in: room)
    #expect(mru.ids(in: room) == [a, c, b])
  }

  @Test func theStackCapsAtTen() {
    var mru = TileFocusMRU()
    let room = UUID()
    let ids = (0..<12).map { _ in CanvasNodeID() }
    for id in ids {
      mru.record(id, in: room)
    }
    #expect(mru.ids(in: room).count == TileFocusMRU.capacity)
    #expect(mru.ids(in: room).first == ids.last)
    #expect(!mru.ids(in: room).contains(ids[0]))
    #expect(!mru.ids(in: room).contains(ids[1]))
  }

  @Test func bounceSwapsTheTopTwo() {
    var mru = TileFocusMRU()
    let room = UUID()
    let a = CanvasNodeID()
    let b = CanvasNodeID()
    let c = CanvasNodeID()
    mru.record(a, in: room)
    mru.record(b, in: room)
    mru.record(c, in: room)
    #expect(mru.bounce(in: room) == b)
    #expect(mru.ids(in: room) == [b, c, a])
  }

  @Test func bounceNeedsTwoTiles() {
    var mru = TileFocusMRU()
    let room = UUID()
    #expect(mru.bounce(in: room) == nil)
    mru.record(CanvasNodeID(), in: room)
    #expect(mru.bounce(in: room) == nil)
    #expect(mru.ids(in: room).count == 1)
  }

  @Test func roomsKeepSeparateStacks() {
    var mru = TileFocusMRU()
    let one = UUID()
    let two = UUID()
    let a = CanvasNodeID()
    let b = CanvasNodeID()
    mru.record(a, in: one)
    mru.record(b, in: two)
    #expect(mru.ids(in: one) == [a])
    #expect(mru.ids(in: two) == [b])
  }

  @Test func pruneDropsUnknownIds() {
    var mru = TileFocusMRU()
    let room = UUID()
    let keep = CanvasNodeID()
    let drop = CanvasNodeID()
    mru.record(keep, in: room)
    mru.record(drop, in: room)
    mru.prune(keeping: [keep], in: room)
    #expect(mru.ids(in: room) == [keep])
  }

  @Test func removeDropsAnIdFromEveryRoom() {
    var mru = TileFocusMRU()
    let one = UUID()
    let two = UUID()
    let shared = CanvasNodeID()
    let other = CanvasNodeID()
    mru.record(shared, in: one)
    mru.record(other, in: one)
    mru.record(shared, in: two)
    mru.remove(shared)
    #expect(mru.ids(in: one) == [other])
    #expect(mru.ids(in: two) == [])
  }

  @Test func walkStepsWrapAround() {
    var walk = TileFocusWalk(
      roomID: UUID(),
      originViewport: .default,
      originFocused: nil,
      ids: [CanvasNodeID(), CanvasNodeID(), CanvasNodeID()],
      index: 1
    )
    #expect(walk.highlightedID == walk.ids[1])
    walk.step()
    #expect(walk.highlightedID == walk.ids[2])
    walk.step()
    #expect(walk.highlightedID == walk.ids[0])
  }
}
