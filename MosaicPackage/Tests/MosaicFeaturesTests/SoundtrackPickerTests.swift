import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicFeatures

@Suite(.serialized)
@MainActor
struct SoundtrackPickerTests {

  // MARK: - The header rows

  @Test
  func anUnboundPickerShowsNoNowPlayingRow() {
    let picker = makePicker(soundtrack: nil)
    #expect(picker.isNowPlayingVisibleForTesting == false)
    #expect(picker.isCrumbVisibleForTesting == false)
  }

  @Test
  func aBoundPickerNamesTheRoomsSoundtrack() {
    let song = Self.song
    let picker = makePicker(soundtrack: song)
    #expect(picker.isNowPlayingVisibleForTesting)
    #expect(picker.nowPlayingRowForTesting.titleForTesting == song.displayName)
    #expect(picker.nowPlayingRowForTesting.captionForTesting == "Now playing")
  }

  @Test
  func clearingTheBindingDropsTheNowPlayingRow() {
    var bound: RoomSoundtrack? = Self.song
    let picker = makePicker(soundtrack: Self.song, onBind: { bound = $0 })
    picker.nowPlayingRowForTesting.clearButtonForTesting.onActivate?()
    #expect(picker.isNowPlayingVisibleForTesting == false)
    #expect(bound == nil)
  }

  /// The header rows detach instead of re-anchoring: binding something makes
  /// the stack taller, and the list follows it without a second layout mode.
  @Test
  func bindingGrowsTheHeaderWithoutMovingTheListsAnchor() {
    let unbound = layOut(makePicker(soundtrack: nil))
    let bound = layOut(makePicker(soundtrack: Self.song))
    for picker in [unbound, bound] {
      let header = picker.headerStackForTesting.frame
      let list = picker.scrollViewForTesting.frame
      let flipped = picker.headerStackForTesting.superview?.isFlipped == true
      let gap = flipped ? list.minY - header.maxY : header.minY - list.maxY
      #expect(abs(gap - 10) < 0.5)
    }
    #expect(
      bound.headerStackForTesting.frame.height
        > unbound.headerStackForTesting.frame.height
    )
  }

  // MARK: - One grouped list

  @Test
  func theLibraryLandsAsOneGroupedList() {
    let picker = makePicker(soundtrack: nil)
    picker.applyBrowseForTesting([
      .albums: [Self.pick("album.1", .album, "Helplessness Blues")],
      .songs: [Self.pick("song.9", .song, "Montezuma")],
    ])
    let headers = picker.listForTesting.headersForTesting.map(\.titleForTesting)
    #expect(headers == ["ALBUMS", "SONGS"])
    #expect(picker.listItemsForTesting.count == 4)
  }

  @Test
  func recentsLeadTheListAndAreSelectedFirst() {
    let picker = makePicker(soundtrack: nil)
    picker.applyRecentsForTesting([Self.pick("song.1", .song, "Older favourite")])
    picker.applyBrowseForTesting([.albums: [Self.pick("album.1", .album, "Kind of Blue")]])
    let headers = picker.listForTesting.headersForTesting.map(\.titleForTesting)
    #expect(headers == ["RECENT", "ALBUMS"])
    #expect(picker.selectedIndexForTesting == 1)
    #expect(picker.listItemsForTesting[1].pick?.title == "Older favourite")
  }

  @Test
  func aContainerRowOffersTracksAndASongRowDoesNot() {
    let picker = makePicker(soundtrack: nil)
    picker.applyBrowseForTesting([
      .albums: [Self.pick("album.1", .album, "Kind of Blue")],
      .songs: [Self.pick("song.1", .song, "So What")],
    ])
    let rows = picker.listForTesting.pickRowsForTesting
    #expect(rows.count == 2)
    #expect(rows[0].showsChevronForTesting)
    #expect(rows[1].showsChevronForTesting == false)
  }

  /// Under "Albums" the kind column would only repeat the header; under
  /// "Recent", where kinds mix, it is the only thing telling them apart.
  @Test
  func onlyTheMixedRecentGroupNamesEachRowsKind() {
    let picker = makePicker(soundtrack: nil)
    picker.applyRecentsForTesting([Self.pick("pl.1", .playlist, "Late Shift")])
    picker.applyBrowseForTesting([.albums: [Self.pick("album.1", .album, "Kind of Blue")]])
    let rows = picker.listForTesting.pickRowsForTesting
    #expect(rows[0].kindForTesting == "Playlist")
    #expect(rows[1].kindForTesting.isEmpty)
  }

  @Test
  func aSectionWithMorePagesOffersAMoreRow() {
    let picker = makePicker(soundtrack: nil)
    picker.applyBrowseForTestingWithCursor(.albums, [Self.pick("album.1", .album, "One")], "1")
    let more = picker.listForTesting.moreRowsForTesting
    #expect(more.count == 1)
    #expect(more[0].titleForTesting == "More albums")
  }

  // MARK: - Search

  @Test
  func searchGroupsEveryKindInsteadOfFilteringToOneSegment() async {
    let hits = [
      Self.pick("album.7", .album, "Blue Train"),
      Self.pick("song.7", .song, "Blue in Green"),
      Self.pick("pl.7", .playlist, "Blue Mix"),
    ]
    let picker = makePicker(soundtrack: nil, catalog: Self.catalog(search: hits))
    picker.searchForTesting("blue")
    await picker.awaitSearchForTesting()
    let headers = picker.listForTesting.headersForTesting.map(\.titleForTesting)
    #expect(headers == ["ALBUMS", "SONGS", "MIX"])
    #expect(picker.listItemsForTesting.compactMap(\.pick).count == 3)
  }

  @Test
  func clearingTheSearchGoesBackToTheLibrary() async {
    let picker = makePicker(
      soundtrack: nil,
      catalog: Self.catalog(search: [Self.pick("song.7", .song, "Blue in Green")])
    )
    picker.applyBrowseForTesting([.albums: [Self.pick("album.1", .album, "Kind of Blue")]])
    picker.searchForTesting("blue")
    await picker.awaitSearchForTesting()
    #expect(picker.listItemsForTesting.compactMap(\.pick).map(\.id) == ["song.7"])

    picker.searchForTesting("")
    #expect(picker.listItemsForTesting.compactMap(\.pick).map(\.id) == ["album.1"])
  }

  @Test
  func anEmptySearchSaysSoWithoutPointingAtAnotherSegment() async {
    let picker = makePicker(soundtrack: nil, catalog: Self.catalog(search: []))
    picker.searchForTesting("zzzz")
    await picker.awaitSearchForTesting()
    #expect(picker.isStatusVisibleForTesting)
    #expect(picker.statusTextForTesting.contains("zzzz"))
    #expect(picker.statusTextForTesting.contains("Try") == false)
  }

  // MARK: - Keyboard

  @Test
  func arrowsWalkPastHeadersAndStopAtTheEnds() {
    let picker = makePicker(soundtrack: nil)
    picker.applyBrowseForTesting([
      .albums: [Self.pick("album.1", .album, "One"), Self.pick("album.2", .album, "Two")],
      .songs: [Self.pick("song.1", .song, "Three")],
    ])
    #expect(picker.selectedIndexForTesting == 1)

    #expect(picker.sendCommandForTesting(.moveDown))
    #expect(picker.selectedIndexForTesting == 2)
    #expect(picker.sendCommandForTesting(.moveDown))
    #expect(picker.selectedIndexForTesting == 4)
    #expect(picker.sendCommandForTesting(.moveDown) == false)
    #expect(picker.selectedIndexForTesting == 4)

    #expect(picker.sendCommandForTesting(.moveUp))
    #expect(picker.selectedIndexForTesting == 2)
    #expect(picker.sendCommandForTesting(.moveUp))
    #expect(picker.selectedIndexForTesting == 1)
    #expect(picker.sendCommandForTesting(.moveUp) == false)
  }

  @Test
  func returnOnASongBindsIt() async {
    var bound: RoomSoundtrack?
    var dismissed = 0
    let pick = Self.pick("song.1", .song, "So What")
    let picker = makePicker(
      soundtrack: nil,
      catalog: Self.catalog(resolve: Self.resolved(pick)),
      onBind: { bound = $0 },
      onDismiss: { dismissed += 1 }
    )
    picker.applyBrowseForTesting([.songs: [pick]])
    picker.activateSelectionForTesting()
    await waitUntil { dismissed == 1 }
    #expect(bound?.id == "song.1")
  }

  @Test
  func returnOnAnAlbumOpensItsTracksInsteadOfBinding() async {
    var bound: RoomSoundtrack?
    var dismissed = 0
    let album = Self.pick("album.1", .album, "Helplessness Blues")
    let picker = makePicker(
      soundtrack: nil,
      catalog: Self.catalog(resolve: Self.resolved(album), tracks: Self.tracks),
      onBind: { bound = $0 },
      onDismiss: { dismissed += 1 }
    )
    picker.applyBrowseForTesting([.albums: [album]])
    picker.activateSelectionForTesting()
    await waitUntil { picker.albumTrackCountForTesting == 2 }
    #expect(picker.isShowingRecordForTesting)
    #expect(picker.isCrumbVisibleForTesting)
    #expect(picker.crumbRowForTesting.currentForTesting == "Helplessness Blues")
    #expect(bound == nil)
    #expect(dismissed == 0)
  }

  /// Inside a record the cursor starts on the record itself, so two returns
  /// bind the whole album without ever touching the mouse.
  @Test
  func twoReturnsBindTheWholeAlbum() async {
    var bound: RoomSoundtrack?
    var dismissed = 0
    let album = Self.pick("album.1", .album, "Helplessness Blues")
    let picker = makePicker(
      soundtrack: nil,
      catalog: Self.catalog(resolve: Self.resolved(album), tracks: Self.tracks),
      onBind: { bound = $0 },
      onDismiss: { dismissed += 1 }
    )
    picker.applyBrowseForTesting([.albums: [album]])
    picker.activateSelectionForTesting()
    await waitUntil { picker.albumTrackCountForTesting == 2 }
    #expect(picker.albumPageForTesting.selectedTrackForTesting == -1)

    picker.activateSelectionForTesting()
    await waitUntil { dismissed == 1 }
    #expect(bound?.id == "album.1")
    #expect(bound?.startSongID == nil)
  }

  @Test
  func arrowsInsideARecordWalkTheTracksAndReturnStartsThere() async {
    var bound: RoomSoundtrack?
    var dismissed = 0
    let album = Self.pick("album.1", .album, "Helplessness Blues")
    let picker = makePicker(
      soundtrack: nil,
      catalog: Self.catalog(resolve: Self.resolved(album), tracks: Self.tracks),
      onBind: { bound = $0 },
      onDismiss: { dismissed += 1 }
    )
    picker.applyBrowseForTesting([.albums: [album]])
    picker.activateSelectionForTesting()
    await waitUntil { picker.albumTrackCountForTesting == 2 }

    #expect(picker.sendCommandForTesting(.moveDown))
    #expect(picker.sendCommandForTesting(.moveDown))
    #expect(picker.albumPageForTesting.selectedTrackForTesting == 1)
    #expect(picker.sendCommandForTesting(.moveDown) == false)

    picker.activateSelectionForTesting()
    await waitUntil { dismissed == 1 }
    #expect(bound?.startSongID == "s5")
    #expect(bound?.startSongTitle == "Montezuma")
  }

  @Test
  func leftLeavesARecordAndRightEntersOne() async {
    let album = Self.pick("album.1", .album, "Helplessness Blues")
    let picker = makePicker(
      soundtrack: nil,
      catalog: Self.catalog(resolve: Self.resolved(album), tracks: Self.tracks)
    )
    picker.applyBrowseForTesting([.albums: [album]])

    #expect(picker.sendCommandForTesting(.moveRight))
    await waitUntil { picker.albumTrackCountForTesting == 2 }
    #expect(picker.isShowingRecordForTesting)

    #expect(picker.sendCommandForTesting(.moveLeft))
    #expect(picker.isShowingRecordForTesting == false)
    #expect(picker.isCrumbVisibleForTesting == false)
  }

  /// While there is something to edit, left and right belong to the caret.
  @Test
  func leftAndRightStayWithTheCaretWhileSearching() async {
    let album = Self.pick("album.1", .album, "Helplessness Blues")
    let second = Self.pick("album.2", .album, "Sun Giant")
    let picker = makePicker(
      soundtrack: nil,
      catalog: Self.catalog(
        search: [album, second],
        resolve: Self.resolved(album),
        tracks: Self.tracks
      )
    )
    picker.searchForTesting("help")
    await picker.awaitSearchForTesting()
    #expect(picker.sendCommandForTesting(.moveRight) == false)
    #expect(picker.sendCommandForTesting(.moveLeft) == false)
    #expect(picker.isShowingRecordForTesting == false)
    #expect(picker.sendCommandForTesting(.moveDown))
  }

  // MARK: - Mouse

  @Test
  func hoverPlayOnTheThumbnailBindsAContainerWithoutOpeningIt() async {
    var bound: RoomSoundtrack?
    var dismissed = 0
    let album = Self.pick("album.1", .album, "Helplessness Blues")
    let picker = makePicker(
      soundtrack: nil,
      catalog: Self.catalog(resolve: Self.resolved(album), tracks: Self.tracks),
      onBind: { bound = $0 },
      onDismiss: { dismissed += 1 }
    )
    picker.applyBrowseForTesting([.albums: [album]])
    picker.playNowForTesting(1)
    await waitUntil { dismissed == 1 }
    #expect(picker.isShowingRecordForTesting == false)
    #expect(bound?.id == "album.1")
    #expect(bound?.startSongID == nil)
  }

  @Test
  func aFailedPickLeavesTheSheetOpenAndSaysWhy() async {
    var dismissed = 0
    let pick = Self.pick("song.1", .song, "So What")
    let picker = makePicker(
      soundtrack: nil,
      catalog: Self.catalog(resolveError: MusicCatalogClientError.noPlayableItem),
      onDismiss: { dismissed += 1 }
    )
    picker.applyBrowseForTesting([.songs: [pick]])
    picker.activateForTesting(1)
    await waitUntil { picker.isStatusVisibleForTesting }
    #expect(dismissed == 0)
    #expect(picker.statusTextForTesting.contains("no Music URL"))
  }

  // MARK: - Paging

  @Test
  func theMoreRowLoadsTheNextPageAndThenGoesAway() async {
    let first = [Self.pick("album.1", .album, "One")]
    let second = [Self.pick("album.2", .album, "Two")]
    let picker = makePicker(soundtrack: nil, catalog: Self.pagedCatalog([first, second]))
    picker.applyBrowseForTestingWithCursor(.albums, first, "1")
    #expect(picker.listForTesting.moreRowsForTesting.count == 1)

    await picker.revealForTesting(2)
    #expect(picker.listItemsForTesting.compactMap(\.pick).map(\.id) == ["album.1", "album.2"])
    #expect(picker.listForTesting.moreRowsForTesting.isEmpty)
  }

  // MARK: - Recents

  @Test
  func bindingFilesTheItemAwayAsRecent() async {
    var dismissed = 0
    let pick = Self.pick("song.1", .song, "So What")
    let recents = SoundtrackRecents.memory()
    let picker = makePicker(
      soundtrack: nil,
      catalog: Self.catalog(resolve: Self.resolved(pick)),
      recents: recents,
      onDismiss: { dismissed += 1 }
    )
    picker.applyBrowseForTesting([.songs: [pick]])
    picker.activateForTesting(1)
    await waitUntil { dismissed == 1 }
    #expect(recents.load().map(\.id) == ["song.1"])
  }

  @Test
  func recentsAreCappedAndMostRecentFirst() {
    let recents = SoundtrackRecents.memory()
    for index in 0..<(SoundtrackRecents.limit + 3) {
      recents.record(Self.pick("song.\(index)", .song, "Track \(index)"))
    }
    let loaded = recents.load()
    #expect(loaded.count == SoundtrackRecents.limit)
    #expect(loaded.first?.id == "song.\(SoundtrackRecents.limit + 2)")
  }

  @Test
  func rebindingTheSameItemDoesNotDuplicateIt() {
    let recents = SoundtrackRecents.memory()
    recents.record(Self.pick("song.1", .song, "So What"))
    recents.record(Self.pick("song.2", .song, "Blue in Green"))
    recents.record(Self.pick("song.1", .song, "So What"))
    #expect(recents.load().map(\.id) == ["song.1", "song.2"])
  }

  // MARK: - Chrome

  @Test
  func pickerUsesTheAppleMusicTint() {
    let picker = makePicker(soundtrack: nil)
    #expect(picker.theme.tint == MosaicBrand.appleMusicTint)
    #expect(picker.headerAccent == MosaicBrand.appleMusicTint)
    #expect(picker.headerUsesAccent)
  }

  @Test
  func maximizeOnlyChangesInsetsAndHeight() {
    let picker = makePicker(soundtrack: Self.song)
    let host = picker.view
    host.setFrameSize(NSSize(width: 1600, height: 900))
    host.layoutSubtreeIfNeeded()
    let compactHeaderOrder = picker.headerStackForTesting.arrangedSubviews.count

    picker.setMaximized(true)
    host.layoutSubtreeIfNeeded()
    #expect(picker.headerStackForTesting.arrangedSubviews.count == compactHeaderOrder)
    #expect(picker.isNowPlayingVisibleForTesting)
    #expect(picker.scrollViewForTesting.frame.height > SoundtrackPickerViewController.compactListHeightConstant)
  }

  @Test
  func loadingShowsSkeletonsUntilSomethingArrives() {
    let picker = makePicker(soundtrack: nil)
    #expect(picker.isShowingSkeletonsForTesting)
    picker.applyBrowseForTesting([.albums: [Self.pick("album.1", .album, "One")]])
    #expect(picker.isShowingSkeletonsForTesting == false)
  }

  // MARK: - Fixtures

  private static let song = RoomSoundtrack(
    id: "song.1",
    title: "Helplessness Blues",
    artistName: "Fleet Foxes",
    url: URL(string: "https://music.apple.com/us/song/song.1")!
  )

  private static let tracks = [
    SoundtrackTrack(id: "s1", title: "Montezuma", artistName: "Fleet Foxes", duration: 217, trackNumber: 1),
    SoundtrackTrack(id: "s5", title: "Montezuma", artistName: "Fleet Foxes", duration: 217, trackNumber: 5),
  ]

  private static func pick(
    _ id: String,
    _ kind: RoomSoundtrack.Kind,
    _ title: String
  ) -> SoundtrackPick {
    SoundtrackPick(id: id, kind: kind, title: title, artistName: "Fleet Foxes")
  }

  private static func resolved(_ pick: SoundtrackPick) -> RoomSoundtrack {
    RoomSoundtrack(
      kind: pick.kind,
      id: pick.id,
      title: pick.title,
      artistName: pick.artistName,
      url: URL(string: "https://music.apple.com/\(pick.kind.rawValue)/\(pick.id)")!
    )
  }

  private static func catalog(
    search: [SoundtrackPick] = [],
    resolve: RoomSoundtrack? = nil,
    resolveError: Error? = nil,
    tracks: [SoundtrackTrack] = []
  ) -> MusicCatalogClient {
    MusicCatalogClient(
      requestAuthorization: { .unavailable },
      search: { _ in search },
      resolve: { $0 },
      recentlyAdded: { [] },
      browse: { _, _ in SoundtrackBrowsePage() },
      resolvePick: { _ in
        if let resolveError { throw resolveError }
        guard let resolve else { throw MusicCatalogClientError.notFound }
        return resolve
      },
      tracks: { _ in tracks }
    )
  }

  private static func pagedCatalog(_ pages: [[SoundtrackPick]]) -> MusicCatalogClient {
    MusicCatalogClient(
      requestAuthorization: { .unavailable },
      search: { _ in [] },
      resolve: { $0 },
      recentlyAdded: { [] },
      browse: { section, cursor in
        guard section == .albums else { return SoundtrackBrowsePage() }
        let index = cursor.flatMap(Int.init) ?? 0
        let items = pages.indices.contains(index) ? pages[index] : []
        let next = index + 1 < pages.count ? String(index + 1) : nil
        return SoundtrackBrowsePage(items: items, next: next)
      },
      resolvePick: { _ in throw MusicCatalogClientError.notFound }
    )
  }

  private func makePicker(
    soundtrack: RoomSoundtrack?,
    catalog: MusicCatalogClient = .unavailable,
    recents: SoundtrackRecents = .none,
    onBind: @escaping (RoomSoundtrack?) -> Void = { _ in },
    onDismiss: @escaping () -> Void = {}
  ) -> SoundtrackPickerViewController {
    _ = NSApplication.shared
    let picker = SoundtrackPickerViewController(
      theme: .standard,
      soundtrack: soundtrack,
      catalog: catalog,
      recents: recents,
      browse: SoundtrackBrowseStore(),
      onBind: onBind,
      onDismiss: onDismiss
    )
    _ = picker.view
    return picker
  }

  @discardableResult
  private func layOut(
    _ picker: SoundtrackPickerViewController
  ) -> SoundtrackPickerViewController {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 560, height: 720),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    window.contentView = picker.view
    picker.view.layoutSubtreeIfNeeded()
    return picker
  }

  private func waitUntil(
    timeout: Duration = .seconds(2),
    _ condition: () -> Bool
  ) async {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
      if condition() { return }
      try? await Task.sleep(for: .milliseconds(10))
    }
  }

  private func colorsClose(_ lhs: NSColor, _ rhs: NSColor, epsilon: CGFloat = 0.03) -> Bool {
    guard let lhs = lhs.usingColorSpace(.sRGB), let rhs = rhs.usingColorSpace(.sRGB) else {
      return false
    }
    return abs(lhs.redComponent - rhs.redComponent) < epsilon
      && abs(lhs.greenComponent - rhs.greenComponent) < epsilon
      && abs(lhs.blueComponent - rhs.blueComponent) < epsilon
  }
}
