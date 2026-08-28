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

  @Test
  func playbackPlanPrefersIDThenTitleAndDefaultsToFirst() {
    let items = [
      MusicKitPlaybackPlan.Item(id: "one", title: "First"),
      MusicKitPlaybackPlan.Item(id: "two", title: "Second"),
      MusicKitPlaybackPlan.Item(id: "three", title: "Third"),
    ]
    let byID = MusicKitPlaybackPlan(items: items, startID: "two", startTitle: "Third")
    #expect(byID.current?.id == "two")

    let byTitle = MusicKitPlaybackPlan(items: items, startID: "missing", startTitle: "Third")
    #expect(byTitle.current?.id == "three")

    let first = MusicKitPlaybackPlan(items: items, startID: nil, startTitle: nil)
    #expect(first.current?.id == "one")
  }

  @Test
  func materializationRequiresTheExpectedCurrentEntry() {
    #expect(
      MusicKitPlaybackValidation.currentEntryMatchesExpected(
        currentID: "chosen",
        currentTitle: "Chosen",
        expectedID: "chosen",
        expectedTitle: "Chosen"
      )
    )
    #expect(
      MusicKitPlaybackValidation.currentEntryMatchesExpected(
        currentID: "tail",
        currentTitle: "Tail",
        expectedID: "chosen",
        expectedTitle: "Chosen"
      ) == false
    )
    #expect(
      MusicKitPlaybackValidation.currentEntryMatchesExpected(
        currentID: nil,
        currentTitle: nil,
        expectedID: "chosen",
        expectedTitle: "Chosen"
      ) == false
    )
    #expect(
      MusicKitPlaybackValidation.currentEntryMatchesExpected(
        currentID: "catalog-chosen",
        currentTitle: "Chosen",
        expectedID: "library-chosen",
        expectedTitle: "Chosen"
      )
    )
  }

  @Test
  func staleGenerationOrQueueAssignmentCannotCommit() {
    #expect(MusicKitPlaybackValidation.generationMatches(expected: 7, current: 7))
    #expect(MusicKitPlaybackValidation.generationMatches(expected: 6, current: 7) == false)
    #expect(MusicKitPlaybackValidation.queueAssignmentMatches(expected: 3, current: 3))
    #expect(MusicKitPlaybackValidation.queueAssignmentMatches(expected: 3, current: 4) == false)
  }

  @Test
  func onlyConfirmedUnavailableResolutionMayRemoveALogicalItem() {
    #expect(
      MusicKitPlaybackValidation.isConfirmedUnavailable(MusicCatalogClientError.notFound)
    )
    #expect(
      MusicKitPlaybackValidation.isConfirmedUnavailable(
        PlaybackTestTransientError()
      ) == false
    )
  }

  @Test
  func playbackPlanLogicalTailAdvancesAndEndsAtLastItem() {
    var plan = MusicKitPlaybackPlan(
      items: [
        MusicKitPlaybackPlan.Item(id: "one", title: "First"),
        MusicKitPlaybackPlan.Item(id: "two", title: "Second"),
        MusicKitPlaybackPlan.Item(id: "three", title: "Third"),
      ],
      startID: "two"
    )
    #expect(plan.hasNext)
    #expect(plan.next?.id == "three")
    #expect(plan.advance()?.id == "three")
    #expect(plan.hasNext == false)
    #expect(plan.advance() == nil)
  }

  @Test
  func aSingleMaterializedEntryStillUsesTheLogicalTail() {
    var plan = MusicKitPlaybackPlan(
      items: [
        MusicKitPlaybackPlan.Item(id: "one", title: "First"),
        MusicKitPlaybackPlan.Item(id: "two", title: "Second"),
        MusicKitPlaybackPlan.Item(id: "three", title: "Third"),
      ],
      startID: "one"
    )

    // The native queue has only the current entry, but its runtime plan has
    // the remaining container tracks and therefore keeps Next enabled.
    #expect(plan.canSkipNext(materializedNext: false))
    #expect(plan.advance()?.id == "two")
    #expect(plan.canSkipNext(materializedNext: false))
    #expect(plan.advance()?.id == "three")
    #expect(plan.canSkipNext(materializedNext: false) == false)
  }

  @Test
  func playbackPlanDropsUnavailableTailItemsWithoutMovingCursor() {
    var plan = MusicKitPlaybackPlan(
      items: [
        MusicKitPlaybackPlan.Item(id: "one", title: "First"),
        MusicKitPlaybackPlan.Item(id: "two", title: "Second"),
        MusicKitPlaybackPlan.Item(id: "three", title: "Third"),
      ],
      startID: "one"
    )
    plan.remove(at: 1)
    #expect(plan.current?.id == "one")
    #expect(plan.next?.id == "three")
    plan.remove(at: 1)
    #expect(plan.hasNext == false)
  }
}

private struct PlaybackTestTransientError: Error {}
