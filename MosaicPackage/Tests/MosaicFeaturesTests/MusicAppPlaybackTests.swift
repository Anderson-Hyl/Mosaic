import Testing

@testable import MosaicFeatures

@MainActor
struct MusicAppPlaybackTests {
  @Test
  func pauseAndProgressStayQuietUntilAQueueIsAssigned() {
    let player = MusicAppPlayback()
    player.pause()
    #expect(player.isActuallyPlaying == false)
    #expect(player.progress == .empty)
  }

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
  func songQueueIDsStartAtThePlayedSongAndKeepTheFollowingRun() {
    #expect(MusicKitPlayableLookup.songQueueIDs(playedID: "a", run: []) == ["a"])
    #expect(MusicKitPlayableLookup.songQueueIDs(playedID: "b", run: ["a", "b", "c"]) == ["b", "c"])
    #expect(MusicKitPlayableLookup.songQueueIDs(playedID: "z", run: ["a", "b"]) == ["z", "a", "b"])
  }

  @Test
  func startingSelectionPrefersIDThenExactTitleAndDefaultsToFirst() {
    let ids = ["111", "222", "333", "444"]
    let titles = ["A", "B", "C", "D"]
    #expect(MusicKitPlayableLookup.startIndex(ids: ids, titles: titles, startID: "333") == 2)
    #expect(
      MusicKitPlayableLookup.startIndex(
        ids: ids,
        titles: titles,
        startID: "missing",
        startTitle: "C"
      ) == 2
    )
    #expect(
      MusicKitPlayableLookup.startIndex(
        ids: ids,
        titles: titles,
        startID: "missing",
        startTitle: "  missing  "
      ) == 0
    )
  }

  @Test
  func nativeContainerPolicyAllowsExactlyTwoCompleteAttemptsThenFallback() {
    var policy = ContainerPlaybackPolicy()
    #expect(policy.nativeAttempts == 0)
    let firstAttempt = policy.beginNativeAttempt()
    let secondAttempt = policy.beginNativeAttempt()
    #expect(firstAttempt)
    #expect(secondAttempt)
    #expect(policy.nativeAttempts == ContainerPlaybackPolicy.maxNativeAttempts)
    #expect(policy.shouldUseSingleSongFallback)
    let thirdAttempt = policy.beginNativeAttempt()
    #expect(thirdAttempt == false)
    #expect(policy.nativeAttempts == ContainerPlaybackPolicy.maxNativeAttempts)
  }

  @Test
  func nativeContainerPolicyDoesNotRequestFallbackBeforeItsBudget() {
    var policy = ContainerPlaybackPolicy()
    let firstAttempt = policy.beginNativeAttempt()
    #expect(firstAttempt)
    #expect(policy.shouldUseSingleSongFallback == false)
  }

  @Test
  func playlistNativeTargetStaysWithSelectedEntryWhenFallbackUsesAnotherSong() {
    let selection = PlaylistPlaybackPolicy.select(
      entries: [
        PlaylistEntryPlaybackCandidate(
          id: "entry.selected",
          itemID: "song.selected",
          title: "Selected",
          itemTitle: "Selected",
          entryPlayable: true,
          independentlyPlayableSong: false
        ),
        PlaylistEntryPlaybackCandidate(
          id: "entry.later",
          itemID: "song.later",
          title: "Later",
          itemTitle: "Later",
          entryPlayable: true,
          independentlyPlayableSong: true
        ),
      ],
      tracks: [
        PlaylistTrackPlaybackCandidate(
          id: "song.later",
          title: "Later",
          independentlyPlayable: true
        ),
      ],
      startID: "song.selected",
      startTitle: nil
    )

    #expect(selection.nativeEntryIndex == 0)
    #expect(
      selection.nativeTarget
        == PlaylistNativeStartTarget(expectedID: "song.selected", expectedTitle: "Selected")
    )
    #expect(selection.fallback == .track(index: 0))
  }

  @Test
  func embeddedSongOnlyEntryRemainsTheExplicitNativeSelection() {
    let selection = PlaylistPlaybackPolicy.select(
      entries: [
        PlaylistEntryPlaybackCandidate(
          id: "entry.selected",
          itemID: "song.selected",
          title: "Selected",
          itemTitle: "Selected",
          entryPlayable: false,
          independentlyPlayableSong: true
        ),
        PlaylistEntryPlaybackCandidate(
          id: "entry.other",
          itemID: "song.other",
          title: "Other",
          itemTitle: "Other",
          entryPlayable: true,
          independentlyPlayableSong: false
        ),
      ],
      tracks: [],
      startID: "song.selected",
      startTitle: nil
    )

    #expect(selection.nativeEntryIndex == 0)
    #expect(
      selection.nativeTarget
        == PlaylistNativeStartTarget(expectedID: "song.selected", expectedTitle: "Selected")
    )
  }

  @Test
  func explicitIneligibleEntryDoesNotSubstituteAnUnrelatedNativeEntry() {
    let selection = PlaylistPlaybackPolicy.select(
      entries: [
        PlaylistEntryPlaybackCandidate(
          id: "entry.selected",
          itemID: "song.selected",
          title: "Selected",
          itemTitle: "Selected",
          entryPlayable: false,
          independentlyPlayableSong: false
        ),
        PlaylistEntryPlaybackCandidate(
          id: "entry.other",
          itemID: "song.other",
          title: "Other",
          itemTitle: "Other",
          entryPlayable: true,
          independentlyPlayableSong: false
        ),
      ],
      tracks: [],
      startID: "song.selected",
      startTitle: nil
    )

    #expect(selection.nativeEntryIndex == nil)
    #expect(selection.nativeTarget == nil)
  }

  @Test
  func nativeTargetWithoutItemUsesTitleInsteadOfEntryIDAsSongIdentity() {
    let selection = PlaylistPlaybackPolicy.select(
      entries: [
        PlaylistEntryPlaybackCandidate(
          id: "entry.only",
          itemID: nil,
          title: "Entry title",
          itemTitle: nil,
          entryPlayable: true,
          independentlyPlayableSong: false
        ),
      ],
      tracks: [],
      startID: "entry.only",
      startTitle: nil
    )

    #expect(selection.nativeEntryIndex == 0)
    #expect(
      selection.nativeTarget
        == PlaylistNativeStartTarget(expectedID: nil, expectedTitle: "Entry title")
    )
  }

  @Test
  func nativeSelectionSurvivesWithoutAnIndependentFallbackSong() {
    let selection = PlaylistPlaybackPolicy.select(
      entries: [
        PlaylistEntryPlaybackCandidate(
          id: "entry.native",
          itemID: "song.native",
          title: "Native only",
          itemTitle: "Native only",
          entryPlayable: true,
          independentlyPlayableSong: false
        ),
      ],
      tracks: [],
      startID: "song.native",
      startTitle: nil
    )

    #expect(selection.nativeEntryIndex == 0)
    #expect(selection.nativeTarget != nil)
    #expect(selection.fallback == nil)
  }

  @Test
  func playlistTracksProvideFallbackWhenEntriesCannotStartANativeQueue() {
    let selection = PlaylistPlaybackPolicy.select(
      entries: [
        PlaylistEntryPlaybackCandidate(
          id: "entry.unusable",
          itemID: "song.unusable",
          title: "Unavailable",
          itemTitle: "Unavailable",
          entryPlayable: false,
          independentlyPlayableSong: false
        ),
      ],
      tracks: [
        PlaylistTrackPlaybackCandidate(
          id: "song.first",
          title: "First",
          independentlyPlayable: true
        ),
        PlaylistTrackPlaybackCandidate(
          id: "song.second",
          title: "Second",
          independentlyPlayable: true
        ),
      ],
      startID: "song.second",
      startTitle: nil
    )

    #expect(selection.nativeEntryIndex == nil)
    #expect(selection.nativeTarget == nil)
    #expect(selection.fallback == .track(index: 1))
  }

  @Test
  func playlistWithoutEntriesStillSelectsTheFirstPlayableTrack() {
    let selection = PlaylistPlaybackPolicy.select(
      entries: [],
      tracks: [
        PlaylistTrackPlaybackCandidate(
          id: "song.unavailable",
          title: "Unavailable",
          independentlyPlayable: false
        ),
        PlaylistTrackPlaybackCandidate(
          id: "song.playable",
          title: "Playable",
          independentlyPlayable: true
        ),
      ],
      startID: nil,
      startTitle: nil
    )

    #expect(selection.nativeEntryIndex == nil)
    #expect(selection.fallback == .track(index: 1))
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
    // A matching item in a native queue's tail is never passed as current by
    // the player, so it cannot satisfy this post-play check.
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
  }

  @Test
  func materializationUsesExactTitleOnlyForLibraryCatalogIdentityOrMissingItemID() {
    #expect(
      MusicKitPlaybackValidation.currentEntryMatchesExpected(
        currentID: "i.chosen",
        currentTitle: "Chosen",
        expectedID: "catalog-chosen",
        expectedTitle: "Chosen"
      )
    )
    #expect(
      MusicKitPlaybackValidation.currentEntryMatchesExpected(
        currentID: "different-catalog-id",
        currentTitle: "Chosen",
        expectedID: "catalog-chosen",
        expectedTitle: "Chosen"
      ) == false
    )
    #expect(
      MusicKitPlaybackValidation.currentEntryMatchesExpected(
        currentID: nil,
        currentTitle: "Chosen",
        expectedID: "catalog-chosen",
        expectedTitle: "Chosen"
      )
    )
  }

  @Test
  func stationMaterializationAcceptsThePlayingSongInsteadOfTheStationName() {
    #expect(
      MusicKitPlaybackValidation.stationQueueDidMaterialize(
        currentID: "song.now",
        currentTitle: "Now Playing",
        playbackStatusPlaying: false,
        playbackRate: 0
      )
    )
    #expect(
      MusicKitPlaybackValidation.stationQueueDidMaterialize(
        currentID: nil,
        currentTitle: nil,
        playbackStatusPlaying: true,
        playbackRate: 0
      )
    )
    #expect(
      MusicKitPlaybackValidation.stationQueueDidMaterialize(
        currentID: nil,
        currentTitle: nil,
        playbackStatusPlaying: false,
        playbackRate: 1
      )
    )
    #expect(
      MusicKitPlaybackValidation.stationQueueDidMaterialize(
        currentID: nil,
        currentTitle: nil,
        playbackStatusPlaying: false,
        playbackRate: 0
      ) == false
    )
    #expect(
      MusicKitPlaybackValidation.currentEntryMatchesExpected(
        currentID: "song.now",
        currentTitle: "Now Playing",
        expectedID: nil,
        expectedTitle: "Apple Music 1"
      ) == false
    )
  }

  @Test
  func staleGenerationOrQueueAssignmentCannotCommit() {
    #expect(MusicKitPlaybackValidation.generationMatches(expected: 7, current: 7))
    #expect(MusicKitPlaybackValidation.generationMatches(expected: 6, current: 7) == false)
    #expect(MusicKitPlaybackValidation.queueAssignmentMatches(expected: 3, current: 3))
    #expect(MusicKitPlaybackValidation.queueAssignmentMatches(expected: 3, current: 4) == false)
    #expect(
      MusicKitPlaybackValidation.startIsValid(
        expectedGeneration: 7,
        currentGeneration: 7,
        taskIsCancelled: false,
        expectedQueueAssignment: 3,
        currentQueueAssignment: 3,
        queueIdentityMatches: true
      )
    )
  }

  @Test
  func preparedStartDoesNotPlayAfterCancellationGenerationOrQueueReplacement() {
    let common = (
      expectedGeneration: 7,
      currentGeneration: 7,
      taskIsCancelled: false,
      expectedQueueAssignment: 3,
      currentQueueAssignment: 3,
      queueIdentityMatches: true
    )
    #expect(
      MusicKitPlaybackValidation.startIsValid(
        expectedGeneration: common.expectedGeneration,
        currentGeneration: common.currentGeneration,
        taskIsCancelled: true,
        expectedQueueAssignment: common.expectedQueueAssignment,
        currentQueueAssignment: common.currentQueueAssignment,
        queueIdentityMatches: common.queueIdentityMatches
      ) == false
    )
    #expect(
      MusicKitPlaybackValidation.startIsValid(
        expectedGeneration: common.expectedGeneration,
        currentGeneration: 8,
        taskIsCancelled: common.taskIsCancelled,
        expectedQueueAssignment: common.expectedQueueAssignment,
        currentQueueAssignment: common.currentQueueAssignment,
        queueIdentityMatches: common.queueIdentityMatches
      ) == false
    )
    #expect(
      MusicKitPlaybackValidation.startIsValid(
        expectedGeneration: common.expectedGeneration,
        currentGeneration: common.currentGeneration,
        taskIsCancelled: common.taskIsCancelled,
        expectedQueueAssignment: common.expectedQueueAssignment,
        currentQueueAssignment: 4,
        queueIdentityMatches: false
      ) == false
    )
  }

  @Test
  func aValidatedQueueCanRestartPreviousAndSkipWhenItHasASuccessor() {
    let first = MusicKitPlaybackValidation.canSkipNext(
      activeMode: .container,
      queueIsValidated: true,
      currentIndex: 0,
      entryCount: 3,
      playbackIsActive: true
    )
    let firstPrevious = MusicKitPlaybackValidation.canSkipPrevious(
      activeMode: .container,
      queueIsValidated: true,
      currentIndex: 0,
      entryCount: 3,
      playbackIsActive: true
    )
    #expect(first)
    #expect(firstPrevious)

    #expect(
      MusicKitPlaybackValidation.canSkipPrevious(
        activeMode: .song,
        queueIsValidated: true,
        currentIndex: 1,
        entryCount: 3,
        playbackIsActive: true
      )
    )
    #expect(
      MusicKitPlaybackValidation.canSkipNext(
        activeMode: .fallback,
        queueIsValidated: true,
        currentIndex: 1,
        entryCount: 3,
        playbackIsActive: true
      )
    )
    #expect(
      MusicKitPlaybackValidation.canSkipNext(
        activeMode: .container,
        queueIsValidated: true,
        currentIndex: 2,
        entryCount: 3,
        playbackIsActive: true
      ) == false
    )
  }

  @Test
  func pausedPlaybackKeepsMaterializedNeighbors() {
    #expect(
      MusicKitPlaybackValidation.canSkipPrevious(
        activeMode: .container,
        queueIsValidated: true,
        currentIndex: 1,
        entryCount: 3,
        playbackIsActive: true
      )
    )
    #expect(
      MusicKitPlaybackValidation.canSkipNext(
        activeMode: .container,
        queueIsValidated: true,
        currentIndex: 1,
        entryCount: 3,
        playbackIsActive: true
      )
    )
  }

  @Test
  func inactiveAndUnvalidatedQueuesDisableBothDirections() {
    let blocked: [ActiveQueueMode] = [
      .none, .loading, .ended, .failed, .stopped, .stale,
    ]
    for mode in blocked {
      #expect(
        MusicKitPlaybackValidation.canSkipPrevious(
          activeMode: mode,
          queueIsValidated: true,
          currentIndex: 1,
          entryCount: 3,
          playbackIsActive: true
        ) == false
      )
      #expect(
        MusicKitPlaybackValidation.canSkipNext(
          activeMode: mode,
          queueIsValidated: true,
          currentIndex: 1,
          entryCount: 3,
          playbackIsActive: true
        ) == false
      )
    }
    #expect(
      MusicKitPlaybackValidation.canSkipNext(
        activeMode: .container,
        queueIsValidated: false,
        currentIndex: 1,
        entryCount: 3,
        playbackIsActive: true
      ) == false
    )
    #expect(
      MusicKitPlaybackValidation.canSkipNext(
        activeMode: .container,
        queueIsValidated: true,
        currentIndex: 1,
        entryCount: 3,
        playbackIsActive: false
      ) == false
    )
  }

  @Test
  func programmedStationUsesOnlyMaterializedNeighbors() {
    for index in 0..<3 {
      #expect(MusicKitPlaybackValidation.canSkipNext(
        activeMode: .station, queueIsValidated: true, currentIndex: index,
        entryCount: 3, playbackIsActive: true
      ) == (index < 2))
      #expect(MusicKitPlaybackValidation.canSkipPrevious(
        activeMode: .station, queueIsValidated: true, currentIndex: index,
        entryCount: 3, playbackIsActive: true
      ) == (index > 0))
    }
    for validated in [false, true] {
      for active in [false, true] where !validated || !active {
        #expect(!MusicKitPlaybackValidation.canSkipNext(
          activeMode: .station, queueIsValidated: validated, currentIndex: 1,
          entryCount: 3, playbackIsActive: active
        ))
        #expect(!MusicKitPlaybackValidation.canSkipPrevious(
          activeMode: .station, queueIsValidated: validated, currentIndex: 1,
          entryCount: 3, playbackIsActive: active
        ))
      }
    }
  }

  @Test
  func liveOrUnmaterializedStationsCannotNavigate() {
    for live in [false, true] {
      for hasTrack in [false, true] {
        #expect(MusicKitPlaybackValidation.navigationMode(
          activeMode: .station, stationIsLive: live, hasCurrentTrack: hasTrack
        ) == (!live && hasTrack ? .station : .none))
      }
    }
  }

  @Test
  func durationFollowsTheCurrentSongAndIgnoresInvalidValues() {
    #expect(MusicKitPlaybackValidation.trackDuration(
      current: 245, nowPlaying: 180, fallback: 0
    ) == 245)
    #expect(MusicKitPlaybackValidation.trackDuration(
      current: 172, nowPlaying: 245, fallback: 0
    ) == 172)
    #expect(MusicKitPlaybackValidation.trackDuration(
      current: nil, nowPlaying: 0, fallback: 200
    ) == 200)
    #expect(MusicKitPlaybackValidation.trackDuration(
      current: .nan, nowPlaying: .infinity, fallback: 0
    ) == 0)
  }

  @Test
  func previousRestartsWhenThereIsNoPredecessorOrThePlayheadHasMoved() {
    #expect(
      MusicKitPlaybackValidation.shouldRestartCurrentEntry(elapsed: 0, hasPrevious: false)
    )
    #expect(
      MusicKitPlaybackValidation.shouldRestartCurrentEntry(elapsed: 4, hasPrevious: true)
    )
    #expect(
      MusicKitPlaybackValidation.shouldRestartCurrentEntry(elapsed: 1, hasPrevious: true)
        == false
    )
  }
}
