import AppKit
import MosaicCanvas
import MosaicComponents
import MosaicCore
import os

/// The room's soundtrack picker: a search field over one list.
///
/// Every state — library, search hits, recents, loading, an opened record — is
/// the same column in the same place. Nothing re-anchors when the content
/// changes, so there is no compact/maximized or hero/no-hero layout to keep in
/// step: rows leave the header stack when they have nothing to say, and the
/// list swaps its items.
@MainActor
public final class SoundtrackPickerViewController: MosaicSheetViewController {
  private let searchField = MosaicTextField(frame: .zero)
  private let nowPlayingRow = SoundtrackNowPlayingRow(frame: .zero)
  private let crumbRow = SoundtrackCrumbRow(frame: .zero)
  private let headerStack = NSStackView()
  private let scrollView = NSScrollView()
  private let list = SoundtrackResultListView(frame: .zero)
  private let albumPage = SoundtrackAlbumPageView(frame: .zero)
  private let statusPill = NSView(frame: .zero)
  private let statusLabel = NSTextField(wrappingLabelWithString: "")

  private var bound: RoomSoundtrack?
  private var openedRecord: SoundtrackPick?
  private var browseMemory: SoundtrackBrowseSession {
    get { browseStore.session }
    set { browseStore.session = newValue }
  }
  private var searchResults: [SoundtrackPick] = []
  private var recents: [SoundtrackPick] = []
  private var loadingSections: Set<SoundtrackBrowse> = []
  private var pagingSections: Set<SoundtrackBrowse> = []
  private var hasAnyLibrary = false
  private var searchTask: Task<Void, Never>?
  private var resolveGeneration = 0
  private var tracksGeneration = 0
  private var artworkByURL: [URL: NSImage] {
    get { browseStore.artwork }
    set { browseStore.artwork = newValue }
  }
  private var artworkLoads: [URL: Task<Void, Never>] = [:]
  private var heroArtworkTask: Task<Void, Never>?
  private var compactListHeight: NSLayoutConstraint?
  private var documentWidth: NSLayoutConstraint?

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
    recents = recentStore.load()
    setLoading(!browseStore.hasAnySection)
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
    searchField.theme = theme
    searchField.onChange = { [weak self] term in self?.search(term) }
    searchField.onCommit = { [weak self] _ in self?.activateSelection() }
    searchField.onCommand = { [weak self] command in
      self?.handle(command) ?? false
    }

    nowPlayingRow.onClear = { [weak self] in self?.clearSoundtrack() }
    crumbRow.onBack = { [weak self] in self?.closeRecord() }

    headerStack.orientation = .vertical
    headerStack.alignment = .leading
    headerStack.distribution = .fill
    headerStack.spacing = 10
    headerStack.translatesAutoresizingMaskIntoConstraints = false
    headerStack.addArrangedSubview(searchField)
    headerStack.addArrangedSubview(nowPlayingRow)
    headerStack.addArrangedSubview(crumbRow)

    list.theme = theme
    list.onActivate = { [weak self] index in self?.activate(at: index) }
    list.onOpen = { [weak self] index in self?.openRecord(at: index) }
    list.onPlayNow = { [weak self] index in self?.playNow(at: index) }
    list.onReveal = { [weak self] index in self?.loadMoreIfNeeded(revealing: index) }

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
      nowPlayingRow.leadingAnchor.constraint(equalTo: headerStack.leadingAnchor),
      nowPlayingRow.trailingAnchor.constraint(equalTo: headerStack.trailingAnchor),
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
    applySheetColors()
  }

  public override func sheetDidChangeMaximized(_ isMaximized: Bool) {
    compactListHeight?.isActive = !isMaximized
    contentInset = isMaximized ? Self.maximizedContentInset : 20
    footerInset = isMaximized ? Self.maximizedContentInset : 20
  }

  private func applySheetColors() {
    searchField.theme = theme
    list.theme = theme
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

  private func refreshNowPlaying() {
    guard let bound else {
      nowPlayingRow.isHidden = true
      heroArtworkTask?.cancel()
      return
    }
    nowPlayingRow.isHidden = false
    nowPlayingRow.apply(bound, theme: theme)
    loadHeroArtwork(bound.artworkURL)
  }

  private func refreshCrumb() {
    guard let openedRecord else {
      crumbRow.isHidden = true
      return
    }
    crumbRow.isHidden = false
    crumbRow.apply(current: openedRecord.title, theme: theme)
  }

  private func refreshFooterHint() {
    if openedRecord != nil {
      setFooterNote("↑↓ move · ⏎ play from here · ← back")
    } else {
      setFooterNote("↑↓ move · ⏎ play · → tracks · esc close")
    }
  }

  // MARK: - The list

  private var isSearching: Bool {
    !searchField.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  /// The whole picker in one array. Recents lead because they are what actually
  /// gets replayed; a search replaces them with the hits, grouped the same way
  /// the library is so the two states read alike.
  private func buildItems() -> [SoundtrackListItem] {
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
    let restored = previous.flatMap { items.firstIndex(of: $0) }
    list.theme = theme
    list.apply(items: items, selecting: restored)
    for (index, item) in items.enumerated() {
      guard let pick = item.pick, let host = list.host(at: index) else { continue }
      loadRowArtwork(pick.artworkURL, into: host)
    }
    presentEmptyStatus()
  }

  private func presentEmptyStatus() {
    guard openedRecord == nil else { return }
    if isSearching {
      if searchResults.isEmpty, !loadingSections.contains(.albums) {
        let term = searchField.text.trimmingCharacters(in: .whitespacesAndNewlines)
        setStatus("Nothing in Apple Music for “\(term)”.")
      } else {
        setStatus("")
      }
      return
    }
    if list.items.isEmpty, loadingSections.isEmpty, hasAnyLibrary {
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
      guard openedRecord != nil else { return false }
      closeRecord()
      return true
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
    guard let index = list.selectedIndex, let pick = list.items[index].pick else { return false }
    guard pick.kind != .song else { return false }
    openRecord(pick)
    return true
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
      if pick.kind == .song {
        onUpNext(Self.songRun(in: list.items, from: index))
        resolveAndPlay(pick)
      } else {
        openRecord(pick)
      }
    case .more(let section):
      Task { await self.loadMore(section) }
    case .header, .skeleton:
      break
    }
  }

  private func openRecord(at index: Int) {
    guard let pick = list.items[safe: index]?.pick, pick.kind != .song else { return }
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

  private func loadMoreIfNeeded(revealing row: Int) {
    guard !isSearching, openedRecord == nil else { return }
    guard case .more(let section) = list.items[safe: row] else { return }
    guard !pagingSections.contains(section) else { return }
    Task { await self.loadMore(section) }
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
    guard !term.isEmpty else {
      searchResults = []
      setStatus("")
      refreshList()
      return
    }
    searchTask = Task {
      try? await Task.sleep(for: .milliseconds(220))
      guard !Task.isCancelled, isSearching else { return }
      do {
        let results = try await self.searchPicks(term)
        guard !Task.isCancelled, isSearching else { return }
        searchResults = results
        refreshList()
      } catch {
        guard !Task.isCancelled, isSearching else { return }
        searchResults = []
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

  private func searchPicks(_ term: String) async throws -> [SoundtrackPick] {
    let catalog = catalog
    return try await Task.detached { try await catalog.search(term) }.value
  }

  // MARK: - Binding

  private func applyBound(_ next: RoomSoundtrack?) {
    bound = next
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
        return "“\(pick.title)” has no Music URL. Stations and radio cannot be a soundtrack."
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
    heroArtworkTask?.cancel()
    nowPlayingRow.setArtwork(nil)
    guard let url else { return }
    if let cached = artworkByURL[url] {
      nowPlayingRow.setArtwork(cached)
      return
    }
    heroArtworkTask = Task {
      guard let image = await Self.fetch(url) else { return }
      guard !Task.isCancelled else { return }
      artworkByURL[url] = image
      nowPlayingRow.setArtwork(image)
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
  var isNowPlayingVisibleForTesting: Bool { !nowPlayingRow.isHidden }
  var nowPlayingRowForTesting: SoundtrackNowPlayingRow { nowPlayingRow }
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

  func applyBrowseForTesting(_ pages: [SoundtrackBrowse: [SoundtrackPick]]) {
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
    browseMemory.apply(SoundtrackBrowsePage(items: picks, next: next), to: section)
    hasAnyLibrary = true
    loadingSections.removeAll()
    refreshList()
  }

  func applyRecentsForTesting(_ picks: [SoundtrackPick]) {
    recents = picks
    refreshList()
  }

  func searchForTesting(_ term: String) {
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
    guard case .more(let section) = list.items[safe: index] else { return }
    await loadMore(section)
  }
}
