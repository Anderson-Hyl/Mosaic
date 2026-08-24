import Testing

@testable import MosaicFeatures

struct MusicAppPlaybackTests {
  @Test
  func catalogIdsAskTheCatalogFirst() {
    #expect(MusicKitPlayableLookup.sourceOrder(id: "210618952") == [.catalog, .library])
    #expect(MusicKitPlayableLookup.sourceOrder(id: "pl.u-abc") == [.catalog, .library])
  }

  @Test
  func libraryIdsAskTheLibraryFirst() {
    #expect(MusicKitPlayableLookup.sourceOrder(id: "i.song") == [.library, .catalog])
    #expect(MusicKitPlayableLookup.sourceOrder(id: "l.album") == [.library, .catalog])
    #expect(MusicKitPlayableLookup.sourceOrder(id: "p.playlist") == [.library, .catalog])
  }

  @Test
  func playlistQueueStartsAtTheChosenTrack() {
    let ids = ["111", "222", "333", "444"]
    #expect(MusicKitPlayableLookup.queueIDs(ids, startingAt: nil) == ids)
    #expect(MusicKitPlayableLookup.queueIDs(ids, startingAt: "333") == ["333", "444"])
    #expect(MusicKitPlayableLookup.queueIDs(ids, startingAt: "missing") == ids)
    #expect(MusicKitPlayableLookup.sourceOrder(id: "pl.pm-mix") == [.catalog, .library])
    #expect(
      MusicKitPlayableLookup.startIndex(
        ids: ids,
        titles: ["A", "B", "C", "D"],
        startID: "missing",
        startTitle: "C"
      ) == 2
    )
    #expect(
      MusicKitPlayableLookup.startIndex(
        ids: ids,
        titles: ["A", "B", "C", "D"],
        startID: nil,
        startTitle: nil
      ) == 0
    )
  }
}
