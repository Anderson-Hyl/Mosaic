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
}
