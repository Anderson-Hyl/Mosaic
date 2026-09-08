import AppKit
import MosaicCanvas
import MosaicComponents
import MosaicCore
import os

/// The room's soundtrack picker: one search field over four source tabs.
///
/// Every state — source shelves, search hits, recents, loading, an opened
/// record — is the same column in the same place. Nothing re-anchors when the
/// content changes: a bound soundtrack occupies the sheet title (song, artist,
/// artwork) instead of the idle "Soundtrack" copy, the crumb leaves the header
/// stack when it has nothing to say, and the list swaps its items.
@MainActor
public final class SoundtrackPickerViewController: MosaicSheetViewController {
  private let searchField = MosaicTextField(frame: .zero)
  private let sourceControl = MosaicSegmentedControl(frame: .zero)
  private let clearButton = MosaicButton(title: "Clear", style: .plain)
  private let crumbRow = SoundtrackCrumbRow(frame: .zero)
  private let headerStack = NSStackView()
  private let scrollView = NSScrollView()
  private let list = SoundtrackResultListView(frame: .zero)
  private let albumPage = SoundtrackAlbumPageView(frame: .zero)
  private let statusPill = NSView(frame: .zero)
  private let statusLabel = NSTextField(wrappingLabelWithString: "")

  private var bound: RoomSoundtrack?
  private var playbackProgress = SoundtrackPlaybackProgress.empty
  private var openedRecord: SoundtrackPick?
  private var browseMemory: SoundtrackBrowseSession {
    get { browseStore.session }
    set { browseStore.session = newValue }
  }
  private var searchResults: [SoundtrackPick] = []
  private var searchIsLoading = false
  private var recents: [SoundtrackPick] = []
  private var destination: SoundtrackDestination = .forYou
  private var activeFeed: SoundtrackFeed?
  private var loadingFeeds: Set<SoundtrackFeed> = []
  private var pagingFeeds: Set<SoundtrackFeed> = []
  private var legacyPresentation = false
  private struct ListRouteState: Equatable {
    var selected: SoundtrackListItem?
    var scrollY: CGFloat
  }
  private struct SearchOrigin {
    var state: ListRouteState
    var destination: SoundtrackDestination
    var activeFeed: SoundtrackFeed?
  }
  private var overviewStates: [SoundtrackDestination: ListRouteState] = [:]
  private var feedStates: [SoundtrackFeed: ListRouteState] = [:]
  private var pendingRouteState: ListRouteState?
  private var searchOrigin: SearchOrigin?
  private var routeGeneration = 0
  private var loadingSections: Set<SoundtrackBrowse> = []
  private var pagingSections: Set<SoundtrackBrowse> = []
  private var hasAnyLibrary = false
  private var searchTask: Task<Void, Never>?
  private var searchGeneration = 0
  private var resolveGeneration = 0
  private var tracksGeneration = 0
  private var artworkByURL: [URL: NSImage] {
    get { browseStore.artwork }
    set { browseStore.artwork = newValue }
  }
  private var artworkLoads: [URL: Task<Void, Never>] = [:]
  private var heroArtworkTask: Task<Void, Never>?
  private var heroArtworkURL: URL?
  private var compactListHeight: NSLayoutConstraint?
  private var documentWidth: NSLayoutConstraint?

  private var controlTheme: MosaicTheme { theme.replacingTint(MosaicBrand.tint) }

  private let catalog: MusicCatalogClient
  private let recentStore: SoundtrackRecents
  private let browseStore: SoundtrackBrowseStore
  private let onBind: (RoomSoundtrack?) -> Void
  private let onUpNext: ([String]) -> Void
  private let onDismiss: () -> Void

  static let compactListHeightConstant: CGFloat = 320
  static let maximizedContentInset: CGFloat = 28

  public init(
    theme: MosaicTheme,
    soundtrack: RoomSoundtrack?,
    catalog: MusicCatalogClient = .unavailable,
    recents: SoundtrackRecents = .file,
    browse: SoundtrackBrowseStore = .shared,
    onBind: @escaping (RoomSoundtrack?) -> Void,
    onUpNext: @escaping ([String]) -> Void = { _ in },
    onDismiss: @escaping () -> Void
  ) {
    self.bound = soundtrack
    self.catalog = catalog
    self.recentStore = recents
    self.browseStore = browse
    self.onBind = onBind
    self.onUpNext = onUpNext
    self.onDismiss = onDismiss
    super.init(
      title: "Soundtrack",
      subtitle: "Plays while you work.",
      systemImage: "music.note",
      width: 520,
      allowsMaximize: true,
      theme: theme.replacingTint(MosaicBrand.appleMusicTint)
    )
    headerUsesAccent = true
    headerAccent = MosaicBrand.appleMusicTint
    usesMediaHeaderBadge = true
    contentBottomInset = 0
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override func viewDidLoad() {
    super.viewDidLoad()
    buildContent()
    setDismissAction(
      .init(title: "Done", style: .primary) { [weak self] in
        self?.onDismiss()
      }
    )
    confirmButton?.theme = controlTheme
    recents = recentStore.load()
    setLoading(false)
    // A cached page is settled even when it has zero rows. Only feeds that
    // have never produced a page should show loading skeletons on reopen.
    loadingFeeds = Set(
      destination.feeds.filter { !$0.isLocal && !browseMemory.hasLoaded($0) }
    )
    refreshNowPlaying()
    refreshCrumb()
    refreshList()
    Task { await self.start() }
  }

  public override func viewDidAppear() {
    super.viewDidAppear()
    _ = searchField.focus()
  }

  // MARK: - Build

  private func buildContent() {
    searchField.placeholder = "Search Apple Music"
    searchField.leadingSystemImage = "magnifyingglass"
    searchField.theme = controlTheme
    searchField.onChange = { [weak self] term in self?.search(term) }
    searchField.onCommit = { [weak self] _ in self?.activateSelection() }
    searchField.onCommand = { [weak self] command in
      self?.handle(command) ?? false
    }

    sourceControl.items = SoundtrackDestination.allCases.enumerated().map { index, destination in
      MosaicSegmentItem(title: destination.title, tag: index)
    }
    sourceControl.fillsAvailableWidth = true
    sourceControl.selectedTag = SoundtrackDestination.allCases.firstIndex(of: destination) ?? 0
    sourceControl.theme = controlTheme
    sourceControl.onSelectionChange = { [weak self] tag in
      guard let destination = SoundtrackDestination.allCases[safe: tag] else { return }
      self?.selectDestination(destination)
    }

    clearButton.theme = controlTheme
    clearButton.onActivate = { [weak self] in self?.clearSoundtrack() }
    crumbRow.onBack = { [weak self] in _ = self?.navigateBack() }

    headerStack.orientation = .vertical
    headerStack.alignment = .leading
    headerStack.distribution = .fill
    headerStack.spacing = 10
    headerStack.translatesAutoresizingMaskIntoConstraints = false
    headerStack.addArrangedSubview(searchField)
    headerStack.addArrangedSubview(sourceControl)
    headerStack.addArrangedSubview(crumbRow)
    setHeaderAccessory(clearButton)

    list.theme = controlTheme
    list.onActivate = { [weak self] index in self?.activate(at: index) }
    list.onOpen = { [weak self] index in self?.openRecord(at: index) }
    list.onPlayNow = { [weak self] index in self?.playNow(at: index) }
    list.onReveal = { [weak self] index in self?.loadMoreIfNeeded(revealing: index) }
    list.onSeeAll = { [weak self] index in self?.openFeed(at: index) }
    list.onRetry = { [weak self] index in self?.retryFeed(at: index) }

    albumPage.onPlayContainer = { [weak self] in
      guard let pick = self?.openedRecord else { return }
      self?.resolveAndPlay(pick)
    }
    albumPage.onSelectTrack = { [weak self] index in self?.playOpenedTrack(at: index) }

    scrollView.hasVerticalScroller = true
    scrollView.hasHorizontalScroller = false
    scrollView.autohidesScrollers = true
    scrollView.borderType = .noBorder
    scrollView.drawsBackground = false
    scrollView.translatesAutoresizingMaskIntoConstraints = false
    scrollView.contentView.postsBoundsChangedNotifications = true

    statusPill.wantsLayer = true
    statusPill.translatesAutoresizingMaskIntoConstraints = false
    statusPill.isHidden = true
    statusLabel.alignment = .center
    statusLabel.maximumNumberOfLines = 3
    statusLabel.preferredMaxLayoutWidth = 360
    statusLabel.translatesAutoresizingMaskIntoConstraints = false

    contentView.addSubview(headerStack)
    contentView.addSubview(scrollView)
    contentView.addSubview(statusPill)
    statusPill.addSubview(statusLabel)

    let listHeight = scrollView.heightAnchor.constraint(
      equalToConstant: Self.compactListHeightConstant
    )
    compactListHeight = listHeight
    listHeight.isActive = !isMaximized

    NSLayoutConstraint.activate([
      headerStack.topAnchor.constraint(equalTo: contentView.topAnchor),
      headerStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      headerStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

      searchField.leadingAnchor.constraint(equalTo: headerStack.leadingAnchor),
      searchField.trailingAnchor.constraint(equalTo: headerStack.trailingAnchor),
      sourceControl.leadingAnchor.constraint(equalTo: headerStack.leadingAnchor),
      sourceControl.trailingAnchor.constraint(equalTo: headerStack.trailingAnchor),
      crumbRow.leadingAnchor.constraint(equalTo: headerStack.leadingAnchor),
      crumbRow.trailingAnchor.constraint(equalTo: headerStack.trailingAnchor),

      scrollView.topAnchor.constraint(equalTo: headerStack.bottomAnchor, constant: 10),
      scrollView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      scrollView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      scrollView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

      statusPill.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
      statusPill.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),
      statusLabel.leadingAnchor.constraint(equalTo: statusPill.leadingAnchor, constant: 14),
      statusLabel.trailingAnchor.constraint(equalTo: statusPill.trailingAnchor, constant: -14),
      statusLabel.topAnchor.constraint(equalTo: statusPill.topAnchor, constant: 5),
      statusLabel.bottomAnchor.constraint(equalTo: statusPill.bottomAnchor, constant: -5),
    ])
    show(document: list)
    applySheetColors()
    refreshFooterHint()
  }

  /// A document view only gets its width from the clip view once it is in the
  /// hierarchy, so the constraint travels with whichever page is on stage.
  private func show(document: NSView) {
    guard scrollView.documentView !== document else { return }
    documentWidth?.isActive = false
    scrollView.documentView = document
    let width = document.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor)
    width.isActive = true
    documentWidth = width
  }

  public override func applyTheme() {
    super.applyTheme()
    guard isViewLoaded else { return }
    confirmButton?.theme = controlTheme
    applySheetColors()
  }

  public override func sheetDidChangeMaximized(_ isMaximized: Bool) {
    compactListHeight?.isActive = !isMaximized
    contentInset = isMaximized ? Self.maximizedContentInset : 20
    footerInset = isMaximized ? Self.maximizedContentInset : 20
  }

  private func applySheetColors() {
    searchField.theme = controlTheme
    sourceControl.theme = controlTheme
    clearButton.theme = controlTheme
    list.theme = controlTheme
    statusLabel.font = theme.fontRegular
    statusLabel.textColor = theme.colors.grayText
    statusPill.withEffectiveAppearance {
      statusPill.layer?.backgroundColor = theme.colors.sheetBackground.withAlphaComponent(0.88)
        .cgColor
      statusPill.layer?.cornerRadius = 15
      statusPill.layer?.borderWidth = 1
      statusPill.layer?.borderColor = theme.colors.sheetHairline.cgColor
    }
    refreshNowPlaying()
    if openedRecord == nil { refreshList() }
  }

  // MARK: - Header rows

  /// Live queue updates from the in-process player. The picker stays open
  /// across skips, so the sheet title has to follow `currentEntry` rather
  /// than the binding that opened it.
  public func applyPlayback(progress: SoundtrackPlaybackProgress, artwork: NSImage?) {
    let trackChanged =
      progress.trackTitle != playbackProgress.trackTitle
      || progress.trackArtist != playbackProgress.trackArtist
    playbackProgress = progress
    if trackChanged {
      refreshNowPlaying()
    }
    if let artwork {
      setHeaderArtwork(artwork)
      heroArtworkURL = progress.trackArtworkURL ?? bound?.artworkURL
      return
    }
    guard let bound else { return }
    loadHeroArtwork(progress.trackArtworkURL ?? bound.artworkURL)
  }

  private func refreshNowPlaying() {
    guard let bound else {
      setHeaderCopy(title: "Soundtrack", subtitle: "Plays while you work.")
      setHeaderArtwork(nil)
      setHeaderAccessoryHidden(true)
      heroArtworkTask?.cancel()
      heroArtworkURL = nil
      return
    }
    setHeaderCopy(
      title: playbackProgress.nowPlayingHeadline(for: bound),
      subtitle: playbackProgress.nowPlayingCaption(for: bound)
    )
    setHeaderAccessoryHidden(false)
  }

  private func refreshCrumb() {
    guard let openedRecord else {
      guard let activeFeed else {
        crumbRow.isHidden = true
        return
      }
      crumbRow.isHidden = false
      crumbRow.apply(current: activeFeed.title, theme: controlTheme)
      return
    }
    crumbRow.isHidden = false
    crumbRow.apply(current: openedRecord.title, theme: controlTheme)
  }

  private func refreshFooterHint() {
    if openedRecord != nil {
      setFooterNote("↑↓ move · ⏎ play from here · ← back")
    } else if activeFeed != nil {
      setFooterNote("↑↓ move · ⏎ play · ← all \(destination.title)")
    } else {
      setFooterNote("↑↓ move · ⏎ play · → open · esc close")
    }
  }

  @discardableResult
  private func navigateBack() -> Bool {
    if openedRecord != nil {
      closeRecord()
      return true
    }
    guard activeFeed != nil else { return false }
    saveCurrentListState()
    routeGeneration += 1
    pendingRouteState = overviewStates[destination]
    activeFeed = nil
    refreshCrumb()
    refreshFooterHint()
    setStatus("")
    refreshList()
    _ = searchField.focus()
    return true
  }

  private func selectDestination(_ next: SoundtrackDestination) {
    guard next != destination || activeFeed != nil else { return }
    saveCurrentListState()
    routeGeneration += 1
    pendingRouteState = overviewStates[next]
    if openedRecord != nil {
      openedRecord = nil
      tracksGeneration += 1
      show(document: list)
    }
    destination = next
    activeFeed = nil
    sourceControl.selectedTag = SoundtrackDestination.allCases.firstIndex(of: next) ?? 0
    loadingFeeds = Set(next.feeds.filter { !$0.isLocal && !browseMemory.hasLoaded($0) })
    refreshCrumb()
    refreshFooterHint()
    setStatus("")
    refreshList()
    Task { await self.startDestination(next) }
  }

  private func openFeed(at index: Int) {
    guard list.items.indices.contains(index), case .seeAll(let feed) = list.items[index] else {
      return
    }
    openFeed(feed)
  }

  private func openFeed(_ feed: SoundtrackFeed) {
    guard !feed.isLocal else { return }
    saveCurrentListState()
    routeGeneration += 1
    pendingRouteState = feedStates[feed]
    if openedRecord != nil {
      openedRecord = nil
      tracksGeneration += 1
      show(document: list)
    }
    activeFeed = feed
    destination = feed.destination
    sourceControl.selectedTag = SoundtrackDestination.allCases.firstIndex(of: destination) ?? 0
    refreshCrumb()
    refreshFooterHint()
    setStatus("")
    refreshList()
    if !browseMemory.hasLoaded(feed) {
      Task { await self.loadFirstFeed(feed) }
    }
  }

  private func retryFeed(at index: Int) {
    guard list.items.indices.contains(index), case .retry(let feed) = list.items[index] else {
      return
    }
    retryFeed(feed)
  }

  /// Mouse and Return share this path so a failed next-page request retries
  /// the retained cursor instead of silently restarting page one.
  private func retryFeed(_ feed: SoundtrackFeed) {
    if browseMemory.hasLoaded(feed), browseMemory.next(for: feed) != nil {
      Task { await self.loadMoreFeed(feed, allowInactive: true) }
    } else {
      Task { await self.loadFirstFeed(feed, force: true) }
    }
  }

  // MARK: - The list

  private var isSearching: Bool {
    !searchField.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  /// The visible document is either the source overview, one scoped shelf, or
  /// a cross-source search. Legacy test fixtures still use the old grouped
  /// list so callers can migrate without changing the binding contract.
  private func buildItems() -> [SoundtrackListItem] {
    if legacyPresentation { return buildLegacyItems() }
    if isSearching { return buildSearchItems() }
    if let activeFeed { return buildFeedItems(activeFeed) }
    return buildOverviewItems()
  }

  private func buildLegacyItems() -> [SoundtrackListItem] {
    if isSearching {
      var items: [SoundtrackListItem] = []
      for section in SoundtrackBrowse.allCases {
        let matches = searchResults.filter { Self.belongs($0, to: section) }
        guard !matches.isEmpty else { continue }
        items.append(.header(section.title))
        items.append(contentsOf: matches.map { .pick($0, namesKind: false) })
      }
      return items
    }
    var items: [SoundtrackListItem] = []
    if !recents.isEmpty {
      items.append(.header("Recent"))
      items.append(contentsOf: recents.map { .pick($0, namesKind: true) })
    }
    for section in SoundtrackBrowse.allCases {
      let picks = browseMemory.items(for: section)
      guard !picks.isEmpty else { continue }
      items.append(.header(section.title))
      items.append(contentsOf: picks.map { .pick($0, namesKind: false) })
      if browseMemory.next(for: section) != nil {
        items.append(.more(section))
      }
    }
    if items.isEmpty, !loadingSections.isEmpty {
      return Array(repeating: .skeleton, count: 6)
    }
    return items
  }

  private func buildSearchItems() -> [SoundtrackListItem] {
    if searchResults.isEmpty, searchIsLoading {
      return Array(repeating: .skeleton, count: 4)
    }
    var items: [SoundtrackListItem] = []
    for kind in [RoomSoundtrack.Kind.album, .song, .playlist, .station] {
      let matches = searchResults.filter { $0.kind == kind }
      guard !matches.isEmpty else { continue }
      items.append(.header(Self.kindLabel(for: kind)))
      items.append(contentsOf: matches.map { .pick($0, namesKind: false) })
    }
    return items
  }

  private func buildOverviewItems() -> [SoundtrackListItem] {
    let feeds = destination.feeds
    let hasSettledFeed = feeds.contains { feed in
      if feed == .mosaicRecent { return true }
      return browseMemory.hasLoaded(feed) || browseMemory.error(for: feed) != nil
    }
    if !hasSettledFeed, !loadingFeeds.isEmpty {
      return Array(repeating: .skeleton, count: 6)
    }

    var items: [SoundtrackListItem] = []
    for feed in feeds {
      let picks = feed == .mosaicRecent ? recents : browseMemory.items(for: feed)
      let error = browseMemory.error(for: feed)
      guard !picks.isEmpty || error != nil || loadingFeeds.contains(feed) else { continue }
      items.append(.header(feed.title))
      if picks.isEmpty, loadingFeeds.contains(feed) {
        items.append(contentsOf: Array(repeating: .skeleton, count: 2))
      } else {
        let mixed = feed == .recentlyPlayed || feed == .recentStations
        let limit = feed == .mosaicRecent ? SoundtrackRecents.limit : Self.previewLimit
        let namesKind = mixed || feed == .mosaicRecent
        items.append(contentsOf: picks.prefix(limit).map { .pick($0, namesKind: namesKind) })
      }
      if error != nil {
        items.append(.retry(feed))
      } else if !feed.isLocal,
        picks.count > Self.previewLimit || browseMemory.next(for: feed) != nil
      {
        items.append(.seeAll(feed))
      }
    }
    return items
  }

  private func buildFeedItems(_ feed: SoundtrackFeed) -> [SoundtrackListItem] {
    var items: [SoundtrackListItem] = [.header(feed.title)]
    let picks = browseMemory.items(for: feed)
    let mixed = feed == .recentlyPlayed || feed == .recentStations
    items.append(contentsOf: picks.map { .pick($0, namesKind: mixed) })
    if picks.isEmpty, loadingFeeds.contains(feed) {
      items.append(contentsOf: Array(repeating: .skeleton, count: 4))
    }
    if browseMemory.error(for: feed) != nil {
      items.append(.retry(feed))
    } else if browseMemory.isLoading(feed) {
      // Keep existing rows in place while the active feed appends its next
      // page. The sentinel disappears for the duration of the request, so
      // visible-row reveals cannot start a second request.
      items.append(contentsOf: Array(repeating: .skeleton, count: 2))
    } else if browseMemory.next(for: feed) != nil {
      items.append(.moreFeed(feed))
    }
    return items
  }

  private static let previewLimit = 4

  private static func kindLabel(for kind: RoomSoundtrack.Kind) -> String {
    switch kind {
    case .album: "Albums"
    case .song: "Songs"
    case .playlist: "Playlists"
    case .station: "Stations"
    }
  }

  private static func belongs(_ pick: SoundtrackPick, to section: SoundtrackBrowse) -> Bool {
    switch section {
    case .albums: pick.kind == .album
    case .songs: pick.kind == .song
    case .mix: pick.kind == .playlist
    }
  }

  private func refreshList() {
    let previous = list.selectedItem()
    let items = buildItems()
    let state = pendingRouteState
    pendingRouteState = nil
    let selected = state?.selected ?? previous
    let restored = selected.flatMap { items.firstIndex(of: $0) }
    list.theme = controlTheme
    list.apply(items: items, selecting: restored)
    for (index, item) in items.enumerated() {
      guard let pick = item.pick, let host = list.host(at: index) else { continue }
      loadRowArtwork(pick.artworkURL, into: host)
    }
    if let state {
      restoreListPosition(state.scrollY, generation: routeGeneration)
    }
    presentEmptyStatus()
  }

  private func saveCurrentListState() {
    let state = ListRouteState(
      selected: list.selectedItem(),
      scrollY: max(0, scrollView.contentView.bounds.origin.y)
    )
    if let activeFeed {
      feedStates[activeFeed] = state
    } else {
      overviewStates[destination] = state
    }
  }

  private func restoreListPosition(_ y: CGFloat, generation: Int) {
    guard y > 0 else { return }
    DispatchQueue.main.async { [weak self] in
      guard let self, generation == self.routeGeneration else { return }
      let clip = self.scrollView.contentView
      let documentHeight = self.scrollView.documentView?.bounds.height ?? 0
      let maxY = max(0, documentHeight - clip.bounds.height)
      let origin = NSPoint(x: clip.bounds.origin.x, y: min(max(0, y), maxY))
      clip.setBoundsOrigin(origin)
      self.scrollView.reflectScrolledClipView(clip)
    }
  }

  private func presentEmptyStatus() {
    guard openedRecord == nil else { return }
    if isSearching {
      let isLoadingSearch = legacyPresentation ? loadingSections.contains(.albums) : searchIsLoading
      if searchResults.isEmpty, !isLoadingSearch {
        let term = searchField.text.trimmingCharacters(in: .whitespacesAndNewlines)
        setStatus("Nothing in Apple Music for “\(term)”.")
      } else {
        setStatus("")
      }
      return
    }
    if !legacyPresentation, let activeFeed, let error = browseMemory.error(for: activeFeed) {
      setStatus(error)
    } else if !legacyPresentation, let activeFeed,
      browseMemory.hasLoaded(activeFeed), browseMemory.items(for: activeFeed).isEmpty
    {
      setStatus("No " + activeFeed.title.lowercased() + " available right now.")
    } else if !legacyPresentation,
      list.items.isEmpty,
      loadingFeeds.isEmpty,
      destination.feeds.allSatisfy({ feed in
        feed.isLocal || browseMemory.hasLoaded(feed) || browseMemory.error(for: feed) != nil
      })
    {
      let copy = destination == .library
        ? "Nothing in your library yet. Search Apple Music above."
        : "Nothing available in " + destination.title + " right now."
      setStatus(copy)
    } else if list.items.isEmpty, loadingSections.isEmpty, loadingFeeds.isEmpty, hasAnyLibrary {
      setStatus("Nothing in your library yet. Search Apple Music above.")
    } else if !list.items.isEmpty {
      setStatus("")
    }
  }

  private func setLoading(_ loading: Bool) {
    if loading {
      loadingSections = Set(SoundtrackBrowse.allCases)
    } else {
      loadingSections.removeAll()
    }
  }

  private func setStatus(_ text: String) {
    let show = !text.isEmpty
    statusLabel.stringValue = text
    statusPill.isHidden = !show
    statusLabel.isHidden = !show
  }

  // MARK: - Keyboard

  private func handle(_ command: MosaicTextFieldCommand) -> Bool {
    switch command {
    case .moveDown:
      return move(by: 1)
    case .moveUp:
      return move(by: -1)
    case .moveRight:
      // The caret owns left/right while there is text to move through.
      guard !isSearching, openedRecord == nil else { return false }
      return openSelection()
    case .moveLeft:
      guard !isSearching else { return false }
      return navigateBack()
    }
  }

  private func move(by step: Int) -> Bool {
    if openedRecord != nil {
      return albumPage.moveSelection(by: step)
    }
    return list.moveSelection(by: step)
  }

  private func activateSelection() {
    if openedRecord != nil {
      albumPage.activateSelection()
      return
    }
    guard let index = list.selectedIndex else { return }
    activate(at: index)
  }

  @discardableResult
  private func openSelection() -> Bool {
    guard let index = list.selectedIndex, list.items.indices.contains(index) else { return false }
    switch list.items[index] {
    case .pick(let pick, _):
      guard pick.kind != .song, pick.kind != .station else { return false }
      openRecord(pick)
      return true
    case .seeAll(let feed):
      openFeed(feed)
      return true
    case .moreFeed(let feed):
      Task { await self.loadMoreFeed(feed) }
      return true
    case .more(let section):
      Task { await self.loadMore(section) }
      return true
    case .header, .retry, .skeleton:
      return false
    }
  }

  public override func cancelOperation(_ sender: Any?) {
    if openedRecord != nil {
      closeRecord()
      return
    }
    if isSearching {
      searchField.text = ""
      search("")
      return
    }
    if navigateBack() { return }
    super.cancelOperation(sender)
  }

  // MARK: - Activation

  private func activate(at index: Int) {
    guard list.items.indices.contains(index) else { return }
    list.select(index)
    switch list.items[index] {
    case .pick(let pick, _):
      SoundtrackDebugLog.notice(
        "row activate kind=\(pick.kind.rawValue) title=\(pick.displayName)"
      )
      if pick.kind == .song || pick.kind == .station {
        onUpNext(Self.songRun(in: list.items, from: index))
        resolveAndPlay(pick)
      } else {
        openRecord(pick)
      }
    case .more(let section):
      Task { await self.loadMore(section) }
    case .moreFeed(let feed):
      Task { await self.loadMoreFeed(feed) }
    case .seeAll(let feed):
      openFeed(feed)
    case .retry(let feed):
      retryFeed(feed)
    case .header, .skeleton:
      break
    }
  }

  private func openRecord(at index: Int) {
    guard let pick = list.items[safe: index]?.pick,
      pick.kind == .album || pick.kind == .playlist
    else { return }
    list.select(index)
    openRecord(pick)
  }

  private func playNow(at index: Int) {
    guard let pick = list.items[safe: index]?.pick else { return }
    list.select(index)
    onUpNext(pick.kind == .song ? Self.songRun(in: list.items, from: index) : [])
    resolveAndPlay(pick)
  }

  /// The unbroken run of songs from the played row to the end of its section,
  /// so Next walks the list the reader is looking at.
  private static func songRun(in items: [SoundtrackListItem], from index: Int) -> [String] {
    var ids: [String] = []
    for item in items.dropFirst(index) {
      guard case .pick(let pick, _) = item, pick.kind == .song else { break }
      ids.append(pick.id)
    }
    return ids
  }

  // MARK: - Record page

  private func openRecord(_ pick: SoundtrackPick) {
    saveCurrentListState()
    onUpNext([])
    openedRecord = pick
    tracksGeneration += 1
    let generation = tracksGeneration
    show(document: albumPage)
    refreshCrumb()
    refreshFooterHint()
    setStatus("")
    let image = pick.artworkURL.flatMap { artworkByURL[$0] }
    albumPage.apply(pick: pick, tracks: [], artworkImage: image, theme: theme)
    Task {
      do {
        let tracks = try await self.recordTracks(pick)
        guard generation == self.tracksGeneration, self.openedRecord?.id == pick.id else { return }
        let art = pick.artworkURL.flatMap { self.artworkByURL[$0] } ?? image
        self.albumPage.apply(pick: pick, tracks: tracks, artworkImage: art, theme: self.theme)
        if tracks.isEmpty {
          self.setStatus("No tracks for this record.")
        }
      } catch {
        guard generation == self.tracksGeneration else { return }
        self.setStatus("Could not load tracks: \(error.localizedDescription)")
      }
    }
  }

  private func closeRecord() {
    routeGeneration += 1
    pendingRouteState = activeFeed.flatMap { feedStates[$0] } ?? overviewStates[destination]
    openedRecord = nil
    tracksGeneration += 1
    show(document: list)
    refreshCrumb()
    refreshFooterHint()
    setStatus("")
    refreshList()
    _ = searchField.focus()
  }

  private func playOpenedTrack(at index: Int) {
    guard let pick = openedRecord, albumPage.tracks.indices.contains(index) else { return }
    resolveAndPlay(pick, startingAt: albumPage.tracks[index])
  }

  private func recordTracks(_ pick: SoundtrackPick) async throws -> [SoundtrackTrack] {
    let catalog = catalog
    return try await Task.detached { try await catalog.tracks(pick) }.value
  }

  // MARK: - Loading

  private func start() async {
    if legacyPresentation {
      await startLegacy()
    } else {
      await startDestination(destination)
    }
  }

  private func startLegacy() async {
    if browseStore.hasAnySection {
      hasAnyLibrary = true
      refreshList()
    }
    let pending = browseStore.pending()
    guard !pending.isEmpty else {
      setLoading(false)
      refreshList()
      return
    }
    setLoading(true)
    let status = await authorizedStatus()
    guard status == .authorized else {
      setLoading(false)
      refreshList()
      setStatus(Self.authorizationMessage(status))
      return
    }
    setStatus("")
    let loads = pending.map { section in
      Task { await self.loadFirstPage(section) }
    }
    for load in loads { await load.value }
  }

  private func startDestination(_ destination: SoundtrackDestination) async {
    let pending = browseStore.pending(for: destination)
    if pending.isEmpty {
      loadingFeeds.subtract(destination.feeds)
      refreshList()
      return
    }
    let status = await authorizedStatus()
    guard status == .authorized else {
      loadingFeeds.subtract(destination.feeds)
      refreshList()
      setStatus(Self.authorizationMessage(status))
      return
    }
    setStatus("")
    let loads = pending.map { feed in
      Task { await self.loadFirstFeed(feed) }
    }
    for load in loads { await load.value }
  }

  private static func authorizationMessage(_ status: MusicCatalogStatus) -> String {
    switch status {
    case .authorized: ""
    case .denied:
      "Denied. Enable Media & Apple Music for Mosaic in System Settings › Privacy & Security."
    case .restricted: "Restricted. This Mac cannot authorize Apple Music."
    case .notDetermined: "Authorization not determined."
    case .privacyAcknowledgementRequired:
      "Open the Music app, sign in to Apple Music, and accept the latest privacy policy."
    case .unavailable: "Apple Music is unavailable."
    }
  }

  private func loadFirstPage(_ section: SoundtrackBrowse) async {
    loadingSections.insert(section)
    defer {
      loadingSections.remove(section)
      refreshList()
    }
    do {
      let page = try await browsePage(section, nil)
      browseMemory.apply(page, to: section)
      hasAnyLibrary = true
      refreshList()
    } catch {
      SoundtrackDebugLog.notice(
        "browse \(section.rawValue) failed \(error.localizedDescription)"
      )
    }
  }

  private func loadFirstFeed(_ feed: SoundtrackFeed, force: Bool = false) async {
    guard !feed.isLocal else { return }
    guard !browseMemory.isLoading(feed) else { return }
    guard force || !browseMemory.hasLoaded(feed) else {
      loadingFeeds.remove(feed)
      return
    }
    loadingFeeds.insert(feed)
    browseMemory.beginLoading(feed)
    defer {
      loadingFeeds.remove(feed)
      refreshList()
    }
    do {
      let page = try await browseFeedPage(feed, nil)
      browseMemory.apply(page, to: feed)
      refreshList()
    } catch {
      browseMemory.fail(feed, message: Self.feedFailureMessage(feed, error: error))
      refreshList()
    }
  }

  private func loadMoreIfNeeded(revealing row: Int) {
    guard !isSearching, openedRecord == nil else { return }
    if legacyPresentation {
      guard case .more(let section) = list.items[safe: row] else { return }
      guard !pagingSections.contains(section) else { return }
      Task { await self.loadMore(section) }
      return
    }
    guard let activeFeed, case .moreFeed(let feed) = list.items[safe: row], feed == activeFeed else {
      return
    }
    guard !pagingFeeds.contains(feed) else { return }
    Task { await self.loadMoreFeed(feed) }
  }

  private func loadMoreFeed(_ feed: SoundtrackFeed, allowInactive: Bool = false) async {
    guard (allowInactive || activeFeed == feed), !pagingFeeds.contains(feed) else { return }
    guard let cursor = browseMemory.next(for: feed) else { return }
    pagingFeeds.insert(feed)
    browseMemory.beginLoading(feed)
    defer {
      pagingFeeds.remove(feed)
      refreshList()
    }
    let before = browseMemory.items(for: feed).count
    do {
      let page = try await browseFeedPage(feed, cursor)
      browseMemory.apply(page, to: feed)
      if browseMemory.items(for: feed).count == before {
        browseMemory.finish(feed)
      }
    } catch {
      browseMemory.fail(feed, message: Self.feedFailureMessage(feed, error: error))
    }
    refreshList()
  }

  private static func feedFailureMessage(_ feed: SoundtrackFeed, error: Error) -> String {
    "Could not load \(feed.title.lowercased()): \(error.localizedDescription)"
  }

  private func loadMore(_ section: SoundtrackBrowse) async {
    guard !pagingSections.contains(section) else { return }
    guard let cursor = browseMemory.next(for: section) else { return }
    pagingSections.insert(section)
    defer { pagingSections.remove(section) }
    do {
      let page = try await browsePage(section, cursor)
      let before = browseMemory.items(for: section).count
      browseMemory.apply(page, to: section)
      if browseMemory.items(for: section).count == before {
        browseMemory.finish(section)
      }
      refreshList()
    } catch {
      browseMemory.finish(section)
      refreshList()
      setStatus(
        "Could not load more \(section.title.lowercased()): \(error.localizedDescription)"
      )
    }
  }

  private func search(_ raw: String) {
    if openedRecord != nil { closeRecord() }
    let term = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    searchTask?.cancel()
    searchGeneration += 1
    let generation = searchGeneration
    guard !term.isEmpty else {
      if let searchOrigin {
        // Search is global, so a tab click while it is active must not change
        // the route we return to when the query is cleared.
        destination = searchOrigin.destination
        activeFeed = searchOrigin.activeFeed
        sourceControl.selectedTag =
          SoundtrackDestination.allCases.firstIndex(of: destination) ?? 0
        loadingFeeds = Set(
          destination.feeds.filter { !$0.isLocal && !browseMemory.hasLoaded($0) }
        )
        pendingRouteState = searchOrigin.state
        self.searchOrigin = nil
        routeGeneration += 1
        refreshCrumb()
        refreshFooterHint()
      }
      searchIsLoading = false
      searchResults = []
      setStatus("")
      refreshList()
      if !legacyPresentation {
        Task { await self.startDestination(destination) }
      }
      return
    }
    if searchOrigin == nil {
      searchOrigin = SearchOrigin(
        state: ListRouteState(
          selected: list.selectedItem(),
          scrollY: max(0, scrollView.contentView.bounds.origin.y)
        ),
        destination: destination,
        activeFeed: activeFeed
      )
    }
    searchIsLoading = !legacyPresentation
    refreshList()
    searchTask = Task {
      defer {
        if generation == searchGeneration {
          searchIsLoading = false
        }
      }
      try? await Task.sleep(for: .milliseconds(220))
      guard !Task.isCancelled, isSearching else { return }
      do {
        let results = try await self.searchPicks(term)
        guard !Task.isCancelled, isSearching else { return }
        searchResults = results
        searchIsLoading = false
        refreshList()
      } catch {
        guard !Task.isCancelled, isSearching else { return }
        searchResults = []
        searchIsLoading = false
        refreshList()
        setStatus("Search failed: \(error.localizedDescription)")
      }
    }
  }

  private func authorizedStatus() async -> MusicCatalogStatus {
    let catalog = catalog
    return await Task.detached { await catalog.requestAuthorization() }.value
  }

  private func browsePage(
    _ section: SoundtrackBrowse,
    _ cursor: String?
  ) async throws -> SoundtrackBrowsePage {
    let catalog = catalog
    return try await Task.detached { try await catalog.browse(section, cursor) }.value
  }

  private func browseFeedPage(
    _ feed: SoundtrackFeed,
    _ cursor: String?
  ) async throws -> SoundtrackBrowsePage {
    let catalog = catalog
    return try await Task.detached { try await catalog.browseFeed(feed, cursor) }.value
  }

  private func searchPicks(_ term: String) async throws -> [SoundtrackPick] {
    let catalog = catalog
    return try await Task.detached { try await catalog.search(term) }.value
  }

  // MARK: - Binding

  private func applyBound(_ next: RoomSoundtrack?) {
    bound = next
    playbackProgress = .empty
    refreshNowPlaying()
    onBind(next)
  }

  private func clearSoundtrack() {
    applyBound(nil)
    setStatus("")
    _ = searchField.focus()
  }

  private func resolveAndPlay(
    _ pick: SoundtrackPick,
    startingAt track: SoundtrackTrack? = nil
  ) {
    resolveGeneration += 1
    let generation = resolveGeneration
    SoundtrackDebugLog.notice(
      "resolve begin gen=\(generation) title=\(pick.displayName) id=\(pick.id)"
    )
    Task {
      do {
        let catalog = self.catalog
        var soundtrack = try await Self.resolveRacingTimeout(catalog: catalog, pick: pick)
        if let track {
          soundtrack = soundtrack.startingAt(songID: track.id, title: track.title)
        }
        guard generation == self.resolveGeneration else { return }
        SoundtrackDebugLog.notice(
          "resolved kind=\(soundtrack.kind.rawValue) id=\(soundtrack.id) start=\(soundtrack.startSongID ?? "nil")"
        )
        self.recentStore.record(soundtrack.recentPick)
        self.recents = self.recentStore.load()
        applyBound(soundtrack)
        setStatus("")
        onDismiss()
      } catch {
        guard generation == self.resolveGeneration else { return }
        SoundtrackDebugLog.error(
          "resolve failed title=\(pick.displayName) \(error.localizedDescription)"
        )
        setStatus(Self.resolveFailureMessage(for: pick, error: error))
      }
    }
  }

  private static func resolveRacingTimeout(
    catalog: MusicCatalogClient,
    pick: SoundtrackPick,
    seconds: Double = 10
  ) async throws -> RoomSoundtrack {
    try await withCheckedThrowingContinuation { continuation in
      let resumed = OSAllocatedUnfairLock(initialState: false)
      func resumeOnce(_ body: () -> Void) {
        let first = resumed.withLock { state in
          if state { return false }
          state = true
          return true
        }
        if first { body() }
      }
      Task.detached {
        do {
          let soundtrack = try await catalog.resolvePick(pick)
          resumeOnce { continuation.resume(returning: soundtrack) }
        } catch {
          resumeOnce { continuation.resume(throwing: error) }
        }
      }
      Task.detached {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        resumeOnce { continuation.resume(throwing: ResolveTimeout(seconds: seconds)) }
      }
    }
  }

  private struct ResolveTimeout: Error {
    var seconds: Double
  }

  private static func resolveFailureMessage(for pick: SoundtrackPick, error: Error) -> String {
    if let catalogError = error as? MusicCatalogClientError {
      switch catalogError {
      case .noPlayableItem:
        return "“\(pick.title)” has no Music URL or playable item."
      case .notFound:
        return "Could not find “\(pick.title)” in Apple Music."
      }
    }
    if error is ResolveTimeout {
      return "Apple Music did not answer in time. Check the network, then click the item again."
    }
    return "Could not resolve that item: \(error.localizedDescription)"
  }

  // MARK: - Artwork

  private func loadHeroArtwork(_ url: URL?) {
    guard let url else { return }
    guard url != heroArtworkURL else { return }
    heroArtworkURL = url
    heroArtworkTask?.cancel()
    if let cached = artworkByURL[url] {
      setHeaderArtwork(cached)
      return
    }
    heroArtworkTask = Task {
      guard let image = await Self.fetch(url) else { return }
      guard !Task.isCancelled else { return }
      artworkByURL[url] = image
      setHeaderArtwork(image)
    }
  }

  private func loadRowArtwork(_ url: URL?, into host: SoundtrackArtworkHost) {
    host.artworkURL = url
    guard let url else {
      host.setArtwork(nil)
      return
    }
    if let cached = artworkByURL[url] {
      host.setArtwork(cached)
      return
    }
    host.setArtwork(nil)
    guard artworkLoads[url] == nil else { return }
    artworkLoads[url] = Task { [weak self] in
      guard let image = await Self.fetch(url), !Task.isCancelled else { return }
      self?.artworkByURL[url] = image
      self?.list.hosts(matching: url).forEach { $0.setArtwork(image) }
      if self?.openedRecord?.artworkURL == url {
        self?.albumPage.setArtwork(image)
      }
    }
  }

  private static func fetch(_ url: URL) async -> NSImage? {
    guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
    return NSImage(data: data)
  }
}

extension Array {
  fileprivate subscript(safe index: Int) -> Element? {
    indices.contains(index) ? self[index] : nil
  }
}

extension SoundtrackPickerViewController {
  var searchFieldForTesting: MosaicTextField { searchField }
  var listForTesting: SoundtrackResultListView { list }
  var listItemsForTesting: [SoundtrackListItem] { list.items }
  var selectedIndexForTesting: Int? { list.selectedIndex }
  var isNowPlayingVisibleForTesting: Bool { !clearButton.isHidden }
  var nowPlayingTitleForTesting: String { headerTitle }
  var nowPlayingSubtitleForTesting: String { headerSubtitle }
  var clearButtonForTesting: MosaicButton { clearButton }
  var isCrumbVisibleForTesting: Bool { !crumbRow.isHidden }
  var crumbRowForTesting: SoundtrackCrumbRow { crumbRow }
  var isStatusVisibleForTesting: Bool { !statusPill.isHidden }
  var statusTextForTesting: String { statusLabel.stringValue }
  var isShowingSkeletonsForTesting: Bool { list.isShowingSkeletons }
  var isShowingRecordForTesting: Bool { openedRecord != nil }
  var albumPageForTesting: SoundtrackAlbumPageView { albumPage }
  var albumTrackCountForTesting: Int { albumPage.tracks.count }
  var scrollViewForTesting: NSScrollView { scrollView }
  var headerStackForTesting: NSStackView { headerStack }
  var sourceControlForTesting: MosaicSegmentedControl { sourceControl }
  var destinationForTesting: SoundtrackDestination { destination }

  func applyBrowseForTesting(_ pages: [SoundtrackBrowse: [SoundtrackPick]]) {
    legacyPresentation = true
    for (section, picks) in pages {
      browseMemory.apply(SoundtrackBrowsePage(items: picks), to: section)
    }
    hasAnyLibrary = true
    loadingSections.removeAll()
    refreshList()
  }

  func applyBrowseForTestingWithCursor(
    _ section: SoundtrackBrowse,
    _ picks: [SoundtrackPick],
    _ next: String?
  ) {
    legacyPresentation = true
    browseMemory.apply(SoundtrackBrowsePage(items: picks, next: next), to: section)
    hasAnyLibrary = true
    loadingSections.removeAll()
    refreshList()
  }

  func applyRecentsForTesting(_ picks: [SoundtrackPick]) {
    legacyPresentation = true
    recents = picks
    refreshList()
  }

  func useSourcePresentationForTesting() {
    legacyPresentation = false
    refreshList()
  }

  func applyFeedForTesting(
    _ feed: SoundtrackFeed,
    _ picks: [SoundtrackPick],
    _ next: String? = nil
  ) {
    legacyPresentation = false
    browseMemory.apply(SoundtrackBrowsePage(items: picks, next: next), to: feed)
    loadingFeeds.removeAll()
    refreshList()
  }

  func selectDestinationForTesting(_ next: SoundtrackDestination) {
    legacyPresentation = false
    selectDestination(next)
  }

  func openFeedForTesting(_ feed: SoundtrackFeed) {
    legacyPresentation = false
    openFeed(feed)
  }

  func searchForTesting(_ term: String) {
    legacyPresentation = true
    searchField.text = term
    search(term)
  }

  func searchInSourceForTesting(_ term: String) {
    legacyPresentation = false
    searchField.text = term
    search(term)
  }

  func awaitSearchForTesting() async {
    await searchTask?.value
  }

  @discardableResult
  func sendCommandForTesting(_ command: MosaicTextFieldCommand) -> Bool {
    handle(command)
  }

  func activateSelectionForTesting() {
    activateSelection()
  }

  func activateForTesting(_ index: Int) {
    activate(at: index)
  }

  func playNowForTesting(_ index: Int) {
    playNow(at: index)
  }

  func closeRecordForTesting() {
    closeRecord()
  }

  func playOpenedTrackForTesting(_ index: Int) {
    playOpenedTrack(at: index)
  }

  func revealForTesting(_ index: Int) async {
    guard let item = list.items[safe: index] else { return }
    switch item {
    case .more(let section): await loadMore(section)
    case .moreFeed(let feed): await loadMoreFeed(feed)
    default: break
    }
  }
}
