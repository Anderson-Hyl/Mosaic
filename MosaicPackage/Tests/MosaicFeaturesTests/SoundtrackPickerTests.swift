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
  }

  @Test
  func pickerUsesTheAppleMusicTint() {
    _ = NSApplication.shared
    let picker = makePicker(soundtrack: nil)
    #expect(picker.theme.tint == MosaicBrand.appleMusicTint)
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
  func hoverPlaySitsOnTheBottomRightOfTheCover() {
    let poster = SoundtrackPosterView(frame: NSRect(x: 0, y: 0, width: 120, height: 120))
    poster.layoutSubtreeIfNeeded()
    #expect(poster.isHoverPlayVisibleForTesting == false)

    poster.setHoveredForTesting(true)
    let badge = poster.hoverPlayFrameForTesting
    #expect(poster.isHoverPlayVisibleForTesting)
    #expect(badge.maxX > 90)
    #expect(badge.minY < 30)
    #expect(badge.width > 20)
    #expect(poster.hoverPlayHasOutlineForTesting == false)
    let center = poster.hoverPlayCentroidForTesting
    #expect(abs(center.x - badge.width / 2) < 0.5)
    #expect(abs(center.y - badge.height / 2) < 0.5)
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
  func coverPosterHitTestUsesSuperviewCoordinates() {
    let card = NSView(frame: NSRect(x: 0, y: 0, width: 140, height: 180))
    let poster = SoundtrackPosterView(frame: NSRect(x: 0, y: 40, width: 140, height: 140))
    card.addSubview(poster)
    #expect(poster.hitTest(NSPoint(x: 70, y: 160)) === poster)
    #expect(poster.hitTest(NSPoint(x: 70, y: 10)) == nil)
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
  func loadingShowsASpinnerUntilThePageArrives() async {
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
    await waitUntil { picker.pickCountForTesting == 10 }
    #expect(picker.isLoadingIndicatorVisibleForTesting == false)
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
}
