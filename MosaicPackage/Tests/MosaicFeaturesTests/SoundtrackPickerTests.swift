import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicFeatures

@Suite(.serialized)
@MainActor
struct SoundtrackPickerTests {
  @Test
  func emptyBindingHidesTheNothingPlayingPlaceholder() {
    _ = NSApplication.shared
    let picker = makePicker(soundtrack: nil)
    #expect(picker.isHeroVisibleForTesting == false)
    #expect(picker.heroTitleForTesting.isEmpty)
    #expect(!containsLabel(picker.view, "Nothing playing"))
  }

  @Test
  func boundSoundtrackShowsTheHero() {
    _ = NSApplication.shared
    let song = RoomSoundtrack(
      id: "song.1",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/song/song.1")!
    )
    let picker = makePicker(soundtrack: song)
    #expect(picker.isHeroVisibleForTesting)
    #expect(picker.heroTitleForTesting == song.title)
    #expect(
      picker.heroClusterFrameForTesting.width
        <= SoundtrackPickerViewController.heroClusterMaxWidth + 1
    )
    #expect(
      abs(picker.heroArtSizeForTesting.width - SoundtrackPickerViewController.compactArtSize) < 1
    )
  }

  @Test
  func maximizeKeepsTheNowPlayingClusterFromStretching() {
    _ = NSApplication.shared
    let song = RoomSoundtrack(
      id: "song.1",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/song/song.1")!
    )
    let picker = makePicker(soundtrack: song)
    let host = picker.view
    host.setFrameSize(NSSize(width: 1600, height: 900))
    picker.setMaximized(true)
    host.layoutSubtreeIfNeeded()

    let cluster = picker.heroClusterFrameForTesting
    let clear = picker.clearButtonFrameForTesting
    #expect(picker.isHeroVisibleForTesting)
    #expect(cluster.width > SoundtrackPickerViewController.heroClusterMaxWidth + 40)
    #expect(abs(cluster.height - SoundtrackPickerViewController.heroBarHeight) < 2)
    #expect(abs(picker.heroArtSizeForTesting.width - SoundtrackPickerViewController.heroBarArtSize) < 1)
    #expect(clear.width < 90)
    #expect(clear.maxX <= cluster.width + 0.5)
    #expect(picker.contentInset == SoundtrackPickerViewController.maximizedContentInset)
  }

  @Test
  func albumBackButtonShowsAChevron() {
    _ = NSApplication.shared
    let picker = makePicker(soundtrack: nil)
    #expect(picker.backButtonForTesting.systemImage == "chevron.left")
    #expect(picker.backButtonForTesting.title == "Back")
  }

  @Test
  func pickerUsesTheAppleMusicTint() throws {
    _ = NSApplication.shared
    let picker = makePicker(soundtrack: nil)
    #expect(picker.theme.tint == MosaicBrand.appleMusicTint)
    #expect(picker.headerAccent == MosaicBrand.appleMusicTint)
    #expect(picker.headerUsesAccent)
    let icon = try #require(picker.headerIconTintForTesting)
    #expect(colorsClose(icon, MosaicPalette.color(MosaicBrand.appleMusicTint)))
  }

  @Test
  func maximizeCollapsesTheToolbarOntoOneRow() {
    _ = NSApplication.shared
    let picker = makePicker(soundtrack: nil)
    picker.applyPicksForTesting(albumPicks(count: 12))
    let host = picker.view
    host.setFrameSize(NSSize(width: 1600, height: 900))
    host.layoutSubtreeIfNeeded()

    let compactBrowse = picker.browseControlFrameForTesting
    let compactSearch = picker.searchFieldFrameForTesting
    #expect(abs(compactBrowse.midY - compactSearch.midY) > 10)
    #expect(abs(compactBrowse.width - compactSearch.width) < 2)

    picker.setMaximized(true)
    host.layoutSubtreeIfNeeded()

    let browse = picker.browseControlFrameForTesting
    let search = picker.searchFieldFrameForTesting
    #expect(abs(browse.midY - search.midY) < 2)
    #expect(browse.maxX + 8 < search.minX)
    #expect(browse.width <= 3 * picker.browseControlForTesting.maxSegmentWidth + 8)
    #expect(abs(search.width - SoundtrackPickerViewController.maximizedSearchWidth) < 1)
    #expect(picker.browseControlForTesting.segmentWidthsForTesting.allSatisfy { width in
      width <= picker.browseControlForTesting.maxSegmentWidth + 0.5
    })
    #expect(abs(search.maxX - picker.contentView.bounds.maxX) < 2)
  }

  @Test
  func heroNamesTheRecordInsteadOfNowPlaying() {
    _ = NSApplication.shared
    let song = RoomSoundtrack(
      id: "song.1",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/song/song.1")!
    )
    let picker = makePicker(soundtrack: song)
    #expect(picker.heroCaptionForTesting == "Soundtrack")
    #expect(!containsLabel(picker.view, "Now playing"))
    #expect(containsLabel(picker.view, "Click a cover to open."))
  }

  @Test
  func maximizeGrowsTheCoverGrid() {
    _ = NSApplication.shared
    let picker = makePicker(soundtrack: nil)
    picker.applyPicksForTesting(albumPicks(count: 12))
    picker.view.setFrameSize(NSSize(width: 900, height: 620))
    picker.view.layoutSubtreeIfNeeded()
    let compactWidth = picker.coverGridForTesting.bounds.width
    #expect(SoundtrackCoverGridView.columns(forWidth: compactWidth) == 3)

    picker.setMaximized(true)
    picker.view.layoutSubtreeIfNeeded()
    let maximizedWidth = picker.coverGridForTesting.bounds.width
    #expect(maximizedWidth > compactWidth)
    #expect(SoundtrackCoverGridView.columns(forWidth: maximizedWidth) > 3)
  }

  @Test
  func aTrackRowShowsPlayOnHover() {
    let row = SoundtrackTrackRow(frame: NSRect(x: 0, y: 0, width: 400, height: 36))
    row.apply(
      track: SoundtrackTrack(
        id: "s5",
        title: "Montezuma",
        artistName: "Fleet Foxes",
        duration: 217,
        trackNumber: 5
      ),
      theme: .standard
    )
    row.layoutSubtreeIfNeeded()
    #expect(row.showsHoverPlayForTesting == false)
    #expect(row.showsTrackNumberForTesting)
    let numberFrame = row.trackNumberFrameForTesting
    row.setHoveredForTesting(true)
    #expect(row.showsHoverPlayForTesting)
    #expect(row.showsTrackNumberForTesting == false)
    #expect(row.hoverPlayFrameForTesting == numberFrame)
    row.setHoveredForTesting(false)
    #expect(row.showsHoverPlayForTesting == false)
    #expect(row.showsTrackNumberForTesting)
  }

  @Test
  func albumTrackHoverKeepsOnlyTheRowUnderTheMouse() {
    _ = NSApplication.shared
    let page = SoundtrackAlbumPageView(frame: NSRect(x: 0, y: 0, width: 400, height: 500))
    page.apply(
      pick: SoundtrackPick(
        id: "album.1",
        kind: .album,
        title: "Helplessness Blues",
        artistName: "Fleet Foxes"
      ),
      tracks: (1...6).map { index in
        SoundtrackTrack(
          id: "s\(index)",
          title: "Track \(index)",
          artistName: "Fleet Foxes",
          duration: 200,
          trackNumber: index
        )
      },
      artworkImage: nil,
      theme: .standard
    )
    page.layout()
    let rows = page.trackRowsForTesting
    #expect(rows.count == 6)
    rows[0].setHoveredForTesting(true)
    rows[1].setHoveredForTesting(true)
    #expect(rows[0].showsHoverPlayForTesting)
    #expect(rows[1].showsHoverPlayForTesting)

    page.syncRowHover(at: NSPoint(x: rows[3].frame.midX, y: rows[3].frame.midY))
    #expect(rows[0].showsHoverPlayForTesting == false)
    #expect(rows[1].showsHoverPlayForTesting == false)
    #expect(rows[3].showsHoverPlayForTesting)
    #expect(rows.filter(\.showsHoverPlayForTesting).count == 1)
  }

  @Test
  func hoverPlaySitsOnTheBottomRightOfTheCover() {
    let poster = SoundtrackPosterView(frame: NSRect(x: 0, y: 0, width: 120, height: 120))
    poster.onPlay = {}
    poster.layoutSubtreeIfNeeded()
    #expect(poster.isHoverPlayVisibleForTesting == false)

    poster.setHoveredForTesting(true)
    let badge = poster.hoverPlayFrameForTesting
    #expect(poster.isHoverPlayVisibleForTesting)
    #expect(badge.maxX > 90)
    #expect(badge.minY < 30)
    #expect(badge.width > 20)
  }

  @Test
  func aCoverCardOwnsClicksOnTheArtwork() {
    let card = SoundtrackCoverCard(frame: NSRect(x: 0, y: 0, width: 140, height: 180))
    card.layoutSubtreeIfNeeded()
    let onArt = NSPoint(x: 70, y: 160)
    #expect(card.hitTest(onArt) === card)
    let onTitle = NSPoint(x: 70, y: 10)
    #expect(card.hitTest(onTitle) === card)
  }

  @Test
  func loadedPicksHideTheHintUnderTheSearchField() {
    _ = NSApplication.shared
    let picker = makePicker(soundtrack: nil)
    picker.applyPicksForTesting([
      SoundtrackPick(id: "s1", kind: .album, title: "First", artistName: "A"),
    ])
    #expect(picker.isStatusVisibleForTesting == false)
    #expect(picker.statusTextForTesting.isEmpty)
  }

  @Test
  func songsUseTheCoverGrid() {
    _ = NSApplication.shared
    let picker = makePicker(soundtrack: nil)
    picker.applyPicksForTesting([
      SoundtrackPick(id: "s1", kind: .song, title: "First", artistName: "A"),
      SoundtrackPick(id: "s2", kind: .song, title: "Second", artistName: "A"),
      SoundtrackPick(id: "s3", kind: .song, title: "Third", artistName: "B"),
    ])
    picker.view.layoutSubtreeIfNeeded()
    #expect(picker.coverCardsForTesting.count == 3)
  }

  @Test
  func coverHitsStayInsideTheSheet() throws {
    _ = NSApplication.shared
    let picker = makePicker(soundtrack: nil)
    picker.applyPicksForTesting(albumPicks(count: 6))
    let host = picker.view as! MosaicSheetHostView
    host.setFrameSize(NSSize(width: 900, height: 720))
    host.layoutSubtreeIfNeeded()

    let card = try #require(picker.coverCardsForTesting.first)
    let onCover = host.convert(
      NSPoint(x: card.bounds.midX, y: card.bounds.maxY - 12),
      from: card
    )
    let hit = host.hitTest(onCover)
    #expect(hit !== host)
    #expect(hit === card || hit?.isDescendant(of: card) == true)
  }

  @Test
  func pickingASecondCoverCancelsTheFirstResolve() async {
    _ = NSApplication.shared
    let first = SoundtrackPick(id: "song.1", kind: .song, title: "First", artistName: "A")
    let second = SoundtrackPick(id: "song.2", kind: .song, title: "Second", artistName: "B")
    let slow = RoomSoundtrack(
      id: first.id,
      title: first.title,
      artistName: first.artistName,
      url: URL(string: "https://music.apple.com/us/song/song.1")!
    )
    let fast = RoomSoundtrack(
      id: second.id,
      title: second.title,
      artistName: second.artistName,
      url: URL(string: "https://music.apple.com/us/song/song.2")!
    )
    var bound: RoomSoundtrack?
    var dismissed = 0
    let catalog = MusicCatalogClient(
      requestAuthorization: { .unavailable },
      search: { _ in [] },
      resolve: { $0 },
      recentlyAdded: { [] },
      browse: { _, _ in SoundtrackBrowsePage() },
      resolvePick: { pick in
        if pick.id == first.id {
          try await Task.sleep(for: .milliseconds(120))
          return slow
        }
        return fast
      }
    )
    let picker = SoundtrackPickerViewController(
      theme: .standard,
      soundtrack: nil,
      catalog: catalog,
      onBind: { bound = $0 },
      onDismiss: { dismissed += 1 }
    )
    _ = picker.view
    picker.applyPicksForTesting([first, second])
    picker.selectPickForTesting(0)
    picker.selectPickForTesting(1)
    await waitUntil { dismissed == 1 }
    #expect(bound == fast)
    #expect(dismissed == 1)
  }

  @Test
  func coverGridGrowsTallerThanTheViewport() {
    let grid = SoundtrackCoverGridView(frame: .zero)
    grid.apply(picks: albumPicks(count: 10))
    #expect(grid.contentHeight(forWidth: 480) > 280)
  }

  @Test
  func widerGridUsesMoreColumns() {
    let grid = SoundtrackCoverGridView(frame: .zero)
    grid.apply(picks: albumPicks(count: 12))
    let tall = grid.contentHeight(forWidth: 480)
    let wide = grid.contentHeight(forWidth: 980)
    #expect(SoundtrackCoverGridView.columns(forWidth: 480) == 3)
    #expect(SoundtrackCoverGridView.columns(forWidth: 980) >= 5)
    #expect(wide < tall)
  }

  @Test
  func coverGridDoesNotAskForTheNextPageUntilACardIsLaidOut() {
    let grid = SoundtrackCoverGridView(frame: .zero)
    var revealed: [Int] = []
    grid.onReveal = { revealed.append($0) }
    grid.apply(picks: albumPicks(count: 10))
    #expect(revealed.isEmpty)

    grid.setFrameSize(NSSize(width: 480, height: grid.contentHeight(forWidth: 480)))
    grid.layoutSubtreeIfNeeded()
    let firstScreen = grid.visibleIndices(in: NSRect(x: 0, y: 0, width: 480, height: 280))
    #expect(firstScreen.contains(0))
    #expect(firstScreen.contains(9) == false)
  }

  @Test
  func loadingShowsSkeletonsUntilThePageArrives() async {
    _ = NSApplication.shared
    let page = albumPicks(count: 10)
    let catalog = MusicCatalogClient(
      requestAuthorization: { .authorized },
      search: { _ in [] },
      resolve: { $0 },
      recentlyAdded: { [] },
      browse: { _, _ in
        try await Task.sleep(for: .milliseconds(80))
        return SoundtrackBrowsePage(items: page, next: nil)
      },
      resolvePick: { _ in throw MusicCatalogClientError.notFound }
    )
    let picker = makePicker(soundtrack: nil, catalog: catalog)
    #expect(picker.isLoadingIndicatorVisibleForTesting)
    #expect(picker.isShowingSkeletonsForTesting)
    #expect(picker.isStatusVisibleForTesting)
    await waitUntil { picker.pickCountForTesting == 10 }
    #expect(picker.isLoadingIndicatorVisibleForTesting == false)
    #expect(picker.isShowingSkeletonsForTesting == false)
  }

  @Test
  func selectingAnAlbumOpensTracksInsteadOfPlaying() async {
    _ = NSApplication.shared
    let album = SoundtrackPick(id: "album.1", kind: .album, title: "Helplessness Blues", artistName: "Fleet Foxes")
    let tracks = [
      SoundtrackTrack(id: "s1", title: "The Plains / Bitter Dancer", artistName: "Fleet Foxes", duration: 321, trackNumber: 1),
      SoundtrackTrack(id: "s5", title: "Montezuma", artistName: "Fleet Foxes", duration: 217, trackNumber: 5),
    ]
    var bound: RoomSoundtrack?
    var dismissed = 0
    let catalog = MusicCatalogClient(
      requestAuthorization: { .unavailable },
      search: { _ in [] },
      resolve: { $0 },
      recentlyAdded: { [] },
      browse: { _, _ in SoundtrackBrowsePage() },
      resolvePick: { pick in
        RoomSoundtrack(
          kind: pick.kind,
          id: pick.id,
          title: pick.title,
          artistName: pick.artistName,
          url: URL(string: "https://music.apple.com/album/\(pick.id)")!
        )
      },
      tracks: { _ in tracks }
    )
    let picker = SoundtrackPickerViewController(
      theme: .standard,
      soundtrack: nil,
      catalog: catalog,
      onBind: { bound = $0 },
      onDismiss: { dismissed += 1 }
    )
    _ = picker.view
    picker.applyPicksForTesting([album])
    picker.selectPickForTesting(0)
    await waitUntil { picker.isShowingRecordForTesting && picker.albumTrackCountForTesting == 2 }
    #expect(picker.isShowingRecordForTesting)
    #expect(dismissed == 0)
    #expect(bound == nil)
    #expect(picker.albumTrackCountForTesting == 2)

    picker.playOpenedTrackForTesting(1)
    await waitUntil { dismissed == 1 }
    #expect(bound?.id == album.id)
    #expect(bound?.startSongID == "s5")
    #expect(bound?.startSongTitle == "Montezuma")
    #expect(bound?.displayName == "Montezuma  ·  Fleet Foxes")
  }

  @Test
  func hoverPlayStartsTheAlbumWithoutOpeningIt() async {
    _ = NSApplication.shared
    let album = SoundtrackPick(id: "album.1", kind: .album, title: "Helplessness Blues", artistName: "Fleet Foxes")
    let soundtrack = RoomSoundtrack(
      kind: .album,
      id: album.id,
      title: album.title,
      artistName: album.artistName,
      url: URL(string: "https://music.apple.com/album/album.1")!
    )
    var bound: RoomSoundtrack?
    var dismissed = 0
    let catalog = MusicCatalogClient(
      requestAuthorization: { .unavailable },
      search: { _ in [] },
      resolve: { $0 },
      recentlyAdded: { [] },
      browse: { _, _ in SoundtrackBrowsePage() },
      resolvePick: { _ in soundtrack },
      tracks: { _ in [] }
    )
    let picker = SoundtrackPickerViewController(
      theme: .standard,
      soundtrack: nil,
      catalog: catalog,
      onBind: { bound = $0 },
      onDismiss: { dismissed += 1 }
    )
    _ = picker.view
    picker.applyPicksForTesting([album])
    picker.playPickForTesting(0)
    await waitUntil { dismissed == 1 }
    #expect(picker.isShowingRecordForTesting == false)
    #expect(bound == soundtrack)
    #expect(bound?.startSongID == nil)
  }

  @Test
  func selectingACoverDismissesAfterItResolves() async {
    _ = NSApplication.shared
    let pick = SoundtrackPick(id: "song.1", kind: .song, title: "First", artistName: "A")
    let soundtrack = RoomSoundtrack(
      id: pick.id,
      title: pick.title,
      artistName: pick.artistName,
      url: URL(string: "https://music.apple.com/us/song/song.1")!
    )
    var bound: RoomSoundtrack?
    var dismissed = 0
    let catalog = MusicCatalogClient(
      requestAuthorization: { .unavailable },
      search: { _ in [] },
      resolve: { $0 },
      recentlyAdded: { [] },
      browse: { _, _ in SoundtrackBrowsePage() },
      resolvePick: { _ in soundtrack }
    )
    let picker = SoundtrackPickerViewController(
      theme: .standard,
      soundtrack: nil,
      catalog: catalog,
      onBind: { bound = $0 },
      onDismiss: { dismissed += 1 }
    )
    _ = picker.view
    picker.applyPicksForTesting([pick])
    picker.selectPickForTesting(0)
    await waitUntil { dismissed == 1 }
    #expect(bound == soundtrack)
    #expect(dismissed == 1)
  }

  @Test
  func aFailedCoverPickLeavesTheSheetOpen() async {
    _ = NSApplication.shared
    var dismissed = 0
    let catalog = MusicCatalogClient(
      requestAuthorization: { .unavailable },
      search: { _ in [] },
      resolve: { $0 },
      recentlyAdded: { [] },
      browse: { _, _ in SoundtrackBrowsePage() },
      resolvePick: { _ in throw MusicCatalogClientError.notFound }
    )
    let picker = SoundtrackPickerViewController(
      theme: .standard,
      soundtrack: nil,
      catalog: catalog,
      onBind: { _ in },
      onDismiss: { dismissed += 1 }
    )
    _ = picker.view
    picker.applyPicksForTesting([
      SoundtrackPick(id: "song.1", kind: .song, title: "First", artistName: "A"),
    ])
    picker.selectPickForTesting(0)
    await waitUntil { picker.isStatusVisibleForTesting }
    #expect(dismissed == 0)
    #expect(picker.isStatusVisibleForTesting)
  }

  @Test
  func revealingTheLastCoverLoadsTheNextPage() async {
    _ = NSApplication.shared
    let page1 = albumPicks(count: 10)
    let page2 = albumPicks(count: 10, start: 10)
    let catalog = pagingCatalog(pages: [page1, page2])
    let picker = makePicker(soundtrack: nil, catalog: catalog)
    await waitUntil { picker.pickCountForTesting == 10 }
    #expect(picker.coverCardsForTesting.count == 10)

    await picker.revealForTesting(0)
    #expect(picker.pickCountForTesting == 10)

    await picker.revealForTesting(9)
    #expect(picker.pickCountForTesting == 20)
    #expect(picker.coverCardsForTesting.count == 20)
  }

  private func makePicker(
    soundtrack: RoomSoundtrack?,
    catalog: MusicCatalogClient = .unavailable
  ) -> SoundtrackPickerViewController {
    let picker = SoundtrackPickerViewController(
      theme: .standard,
      soundtrack: soundtrack,
      catalog: catalog,
      onBind: { _ in },
      onDismiss: {}
    )
    _ = picker.view
    picker.view.layoutSubtreeIfNeeded()
    return picker
  }

  private func albumPicks(count: Int, start: Int = 0) -> [SoundtrackPick] {
    (start..<(start + count)).map { index in
      SoundtrackPick(id: "album.\(index)", kind: .album, title: "Album \(index)", artistName: "A")
    }
  }

  private func pagingCatalog(pages: [[SoundtrackPick]]) -> MusicCatalogClient {
    MusicCatalogClient(
      requestAuthorization: { .authorized },
      search: { _ in [] },
      resolve: { $0 },
      recentlyAdded: { [] },
      browse: { _, cursor in
        let pageIndex = cursor.flatMap(Int.init) ?? 0
        let items = pages.indices.contains(pageIndex) ? pages[pageIndex] : []
        let next = pageIndex + 1 < pages.count ? String(pageIndex + 1) : nil
        return SoundtrackBrowsePage(items: items, next: next)
      },
      resolvePick: { _ in throw MusicCatalogClientError.notFound }
    )
  }

  private func waitUntil(
    timeout: Duration = .seconds(1),
    _ condition: () -> Bool
  ) async {
    let deadline = ContinuousClock.now + timeout
    while ContinuousClock.now < deadline {
      if condition() { return }
      try? await Task.sleep(for: .milliseconds(10))
    }
  }

  private func containsLabel(_ view: NSView, _ needle: String) -> Bool {
    if let label = view as? NSTextField, label.stringValue.contains(needle), !label.isHidden {
      return true
    }
    return view.subviews.contains { containsLabel($0, needle) }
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
