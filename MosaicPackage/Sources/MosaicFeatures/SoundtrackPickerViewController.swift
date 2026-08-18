import AppKit
import MosaicCanvas
import MosaicComponents
import MosaicCore
import os

@MainActor
public final class SoundtrackPickerViewController: MosaicSheetViewController {
  private let heroCluster = NSView(frame: .zero)
  private let heroArtwork = SoundtrackPosterView(frame: .zero)
  private let nowPlayingLabel = NSTextField(labelWithString: "Now playing")
  private let titleLabel = NSTextField(labelWithString: "")
  private let detailLabel = NSTextField(labelWithString: "")
  private let clearButton = MosaicButton(title: "Clear", style: .secondary)
  private let browseControl = MosaicSegmentedControl(frame: .zero)
  private let searchField = MosaicTextField(frame: .zero)
  private let statusPill = NSView(frame: .zero)
  private let statusLabel = NSTextField(wrappingLabelWithString: "")
  private let scrollView = NSScrollView()
  private let grid = SoundtrackCoverGridView(frame: .zero)

  private var bound: RoomSoundtrack?
  private var selectedPickID: String?
  private var browseBelowHero: NSLayoutConstraint?
  private var browseAtTop: NSLayoutConstraint?
  private var scrollBelowSearch: NSLayoutConstraint?
  private var picks: [SoundtrackPick] = []
  private var browseSection: SoundtrackBrowse = .albums
  private var browseMemory = SoundtrackBrowseSession()
  private var isLoadingPage = false
  private var showsLoading = false
  private var searchTask: Task<Void, Never>?
  private var artworkTask: Task<Void, Never>?
  private var artworkByURL: [URL: NSImage] = [:]
  private var artworkLoads: [URL: Task<Void, Never>] = [:]
  private var compactScrollHeight: NSLayoutConstraint?
  private var compactToolbarConstraints: [NSLayoutConstraint] = []
  private var maximizedToolbarConstraints: [NSLayoutConstraint] = []
  private var compactHeroConstraints: [NSLayoutConstraint] = []
  private var maximizedHeroConstraints: [NSLayoutConstraint] = []
  private let catalog: MusicCatalogClient
  private let onBind: (RoomSoundtrack?) -> Void
  private let onDismiss: () -> Void
  static let maximizedSearchWidth: CGFloat = 380
  static let heroClusterMaxWidth: CGFloat = 480
  static let heroBarHeight: CGFloat = 60
  static let heroBarArtSize: CGFloat = 40
  static let compactArtSize: CGFloat = 72
  static let maximizedContentInset: CGFloat = 28

  public init(
    theme: MosaicTheme,
    soundtrack: RoomSoundtrack?,
    catalog: MusicCatalogClient = .unavailable,
    onBind: @escaping (RoomSoundtrack?) -> Void,
    onDismiss: @escaping () -> Void
  ) {
    self.bound = soundtrack
    self.catalog = catalog
    self.onBind = onBind
    self.onDismiss = onDismiss
    super.init(
      title: "Soundtrack",
      subtitle: "Plays across every room.",
      systemImage: "music.note",
      width: 520,
      allowsMaximize: true,
      theme: theme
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
    setFooterNote("Click a cover to play.")
    setDismissAction(
      .init(title: "Done", style: .primary) { [weak self] in
        self?.onDismiss()
      }
    )
    searchField.onCommit = { [weak self] term in self?.search(term) }
    clearButton.onActivate = { [weak self] in self?.clearSoundtrack() }
    refreshHero()
    setLoading(true)
    Task { await self.refreshAuthorization() }
  }

  public override func viewDidAppear() {
    super.viewDidAppear()
    searchField.focus()
  }

  private func buildContent() {
    heroCluster.wantsLayer = true
    heroCluster.translatesAutoresizingMaskIntoConstraints = false

    nowPlayingLabel.font = theme.fontCaption
    nowPlayingLabel.translatesAutoresizingMaskIntoConstraints = false

    heroArtwork.cornerRadius = theme.cornerRadiusNested
    heroArtwork.playBadgeFill = MosaicPalette.color(MosaicBrand.appleMusicTint)
    heroArtwork.translatesAutoresizingMaskIntoConstraints = false
    heroArtwork.onPlay = { [weak self] in
      guard let self, let bound else { return }
      SoundtrackDebugLog.notice("hero replay \(bound.displayName)")
      self.onBind(bound)
    }

    titleLabel.font = theme.fontHeadline
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    titleLabel.translatesAutoresizingMaskIntoConstraints = false

    detailLabel.font = theme.fontRegular
    detailLabel.lineBreakMode = .byTruncatingTail
    detailLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    detailLabel.translatesAutoresizingMaskIntoConstraints = false

    clearButton.theme = theme
    clearButton.setContentHuggingPriority(.required, for: .horizontal)
    clearButton.setContentCompressionResistancePriority(.required, for: .horizontal)
    clearButton.translatesAutoresizingMaskIntoConstraints = false

    searchField.placeholder = "Search Apple Music"
    searchField.theme = theme
    searchField.translatesAutoresizingMaskIntoConstraints = false
    searchField.setContentHuggingPriority(.init(100), for: .horizontal)

    browseControl.items = SoundtrackBrowse.allCases.enumerated().map { index, section in
      MosaicSegmentItem(title: section.title, tag: index)
    }
    browseControl.selectedTag = SoundtrackBrowse.allCases.firstIndex(of: browseSection) ?? 0
    browseControl.onSelectionChange = { [weak self] tag in
      self?.selectBrowse(tag)
    }
    browseControl.theme = theme
    browseControl.translatesAutoresizingMaskIntoConstraints = false
    browseControl.setContentHuggingPriority(.defaultHigh, for: .horizontal)
    browseControl.setContentCompressionResistancePriority(.required, for: .horizontal)

    statusPill.wantsLayer = true
    statusPill.translatesAutoresizingMaskIntoConstraints = false
    statusPill.isHidden = true

    statusLabel.font = theme.fontRegular
    statusLabel.alignment = .center
    statusLabel.maximumNumberOfLines = 3
    statusLabel.preferredMaxLayoutWidth = 360
    statusLabel.translatesAutoresizingMaskIntoConstraints = false

    grid.theme = theme
    grid.onSelect = { [weak self] index in self?.selectPick(at: index) }
    grid.onPlay = { [weak self] index in self?.selectPick(at: index) }
    grid.onReveal = { [weak self] index in self?.loadMoreIfNeeded(revealing: index) }

    scrollView.documentView = grid
    scrollView.hasVerticalScroller = true
    scrollView.hasHorizontalScroller = false
    scrollView.autohidesScrollers = true
    scrollView.borderType = .noBorder
    scrollView.drawsBackground = false
    scrollView.translatesAutoresizingMaskIntoConstraints = false
    scrollView.contentView.postsBoundsChangedNotifications = true
    let scrollHeight = scrollView.heightAnchor.constraint(equalToConstant: 280)
    compactScrollHeight = scrollHeight
    scrollHeight.isActive = !isMaximized

    heroCluster.addSubview(heroArtwork)
    heroCluster.addSubview(nowPlayingLabel)
    heroCluster.addSubview(titleLabel)
    heroCluster.addSubview(detailLabel)
    heroCluster.addSubview(clearButton)
    contentView.addSubview(heroCluster)
    contentView.addSubview(browseControl)
    contentView.addSubview(searchField)
    contentView.addSubview(scrollView)
    contentView.addSubview(statusPill)
    statusPill.addSubview(statusLabel)

    browseAtTop = browseControl.topAnchor.constraint(equalTo: contentView.topAnchor)
    browseBelowHero = browseControl.topAnchor.constraint(
      equalTo: heroCluster.bottomAnchor,
      constant: 16
    )
    scrollBelowSearch = scrollView.topAnchor.constraint(
      equalTo: searchField.bottomAnchor,
      constant: 10
    )
    setStatus("")

    compactToolbarConstraints = [
      browseControl.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      searchField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      searchField.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      searchField.topAnchor.constraint(equalTo: browseControl.bottomAnchor, constant: 8),
    ]
    maximizedToolbarConstraints = [
      browseControl.trailingAnchor.constraint(
        lessThanOrEqualTo: searchField.leadingAnchor,
        constant: -10
      ),
      searchField.centerYAnchor.constraint(equalTo: browseControl.centerYAnchor),
      searchField.widthAnchor.constraint(equalToConstant: Self.maximizedSearchWidth),
      searchField.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
    ]

    let clusterCap = heroCluster.widthAnchor.constraint(
      lessThanOrEqualToConstant: Self.heroClusterMaxWidth
    )
    let clusterPreferred = heroCluster.widthAnchor.constraint(
      equalToConstant: Self.heroClusterMaxWidth
    )
    clusterPreferred.priority = .defaultHigh
    compactHeroConstraints = [
      heroCluster.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor),
      clusterCap,
      clusterPreferred,
      heroArtwork.topAnchor.constraint(equalTo: heroCluster.topAnchor, constant: theme.spacingS),
      heroArtwork.bottomAnchor.constraint(
        equalTo: heroCluster.bottomAnchor,
        constant: -theme.spacingS
      ),
      heroArtwork.widthAnchor.constraint(equalToConstant: Self.compactArtSize),
      heroArtwork.heightAnchor.constraint(equalToConstant: Self.compactArtSize),
      nowPlayingLabel.topAnchor.constraint(equalTo: heroArtwork.topAnchor, constant: 4),
      titleLabel.topAnchor.constraint(equalTo: nowPlayingLabel.bottomAnchor, constant: 2),
      detailLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
      detailLabel.bottomAnchor.constraint(lessThanOrEqualTo: heroArtwork.bottomAnchor),
    ]
    maximizedHeroConstraints = [
      heroCluster.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      heroCluster.heightAnchor.constraint(equalToConstant: Self.heroBarHeight),
      heroArtwork.centerYAnchor.constraint(equalTo: heroCluster.centerYAnchor),
      heroArtwork.widthAnchor.constraint(equalToConstant: Self.heroBarArtSize),
      heroArtwork.heightAnchor.constraint(equalToConstant: Self.heroBarArtSize),
      nowPlayingLabel.topAnchor.constraint(equalTo: heroArtwork.topAnchor),
      titleLabel.topAnchor.constraint(equalTo: nowPlayingLabel.bottomAnchor, constant: 1),
    ]

    NSLayoutConstraint.activate([
      heroCluster.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      heroCluster.topAnchor.constraint(equalTo: contentView.topAnchor),

      heroArtwork.leadingAnchor.constraint(
        equalTo: heroCluster.leadingAnchor,
        constant: theme.spacingS
      ),

      nowPlayingLabel.leadingAnchor.constraint(
        equalTo: heroArtwork.trailingAnchor,
        constant: theme.spacingM
      ),
      nowPlayingLabel.trailingAnchor.constraint(
        lessThanOrEqualTo: clearButton.leadingAnchor,
        constant: -theme.spacingS
      ),

      titleLabel.leadingAnchor.constraint(equalTo: nowPlayingLabel.leadingAnchor),
      titleLabel.trailingAnchor.constraint(
        equalTo: clearButton.leadingAnchor,
        constant: -theme.spacingS
      ),

      detailLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
      detailLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),

      clearButton.trailingAnchor.constraint(
        equalTo: heroCluster.trailingAnchor,
        constant: -theme.spacingS
      ),
      clearButton.centerYAnchor.constraint(equalTo: heroArtwork.centerYAnchor),

      browseControl.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),

      scrollView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      scrollView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      scrollView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
      scrollBelowSearch!,

      grid.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),

      statusPill.centerXAnchor.constraint(equalTo: scrollView.centerXAnchor),
      statusPill.centerYAnchor.constraint(equalTo: scrollView.centerYAnchor),

      statusLabel.leadingAnchor.constraint(equalTo: statusPill.leadingAnchor, constant: 14),
      statusLabel.trailingAnchor.constraint(equalTo: statusPill.trailingAnchor, constant: -14),
      statusLabel.topAnchor.constraint(equalTo: statusPill.topAnchor, constant: 5),
      statusLabel.bottomAnchor.constraint(equalTo: statusPill.bottomAnchor, constant: -5),
    ])
    applyToolbarLayout()
    applyHeroLayout()
    applySheetColors()
  }

  public override func applyTheme() {
    super.applyTheme()
    guard isViewLoaded else { return }
    applySheetColors()
  }

  public override func sheetDidChangeMaximized(_ isMaximized: Bool) {
    compactScrollHeight?.isActive = !isMaximized
    contentInset = isMaximized ? Self.maximizedContentInset : 20
    footerInset = isMaximized ? Self.maximizedContentInset : 20
    applyToolbarLayout()
    applyHeroLayout()
    refreshHero()
    if showsLoading, picks.isEmpty {
      showLoadingSkeletons()
    }
  }

  private func applyToolbarLayout() {
    if isMaximized {
      NSLayoutConstraint.deactivate(compactToolbarConstraints)
      NSLayoutConstraint.activate(maximizedToolbarConstraints)
    } else {
      NSLayoutConstraint.deactivate(maximizedToolbarConstraints)
      NSLayoutConstraint.activate(compactToolbarConstraints)
    }
  }

  private func applyHeroLayout() {
    if isMaximized {
      NSLayoutConstraint.deactivate(compactHeroConstraints)
      NSLayoutConstraint.activate(maximizedHeroConstraints)
    } else {
      NSLayoutConstraint.deactivate(maximizedHeroConstraints)
      NSLayoutConstraint.activate(compactHeroConstraints)
    }
  }

  private func applySheetColors() {
    nowPlayingLabel.textColor = theme.colors.grayText
    statusLabel.textColor = theme.colors.grayText
    searchField.theme = theme
    browseControl.theme = theme
    clearButton.theme = theme
    grid.theme = theme
    heroCluster.withEffectiveAppearance {
      heroCluster.layer?.backgroundColor = theme.colors.controlTrack.cgColor
      heroCluster.layer?.cornerRadius = theme.cornerRadiusMedium
    }
    statusPill.withEffectiveAppearance {
      statusPill.layer?.backgroundColor = theme.colors.sheetBackground.withAlphaComponent(0.88)
        .cgColor
      statusPill.layer?.cornerRadius = 15
      statusPill.layer?.borderWidth = 1
      statusPill.layer?.borderColor = theme.colors.sheetHairline.cgColor
    }
    if !picks.isEmpty {
      reloadBrowsePresentation()
    }
    refreshHero()
  }

  private func refreshHero() {
    let playing = bound != nil
    heroCluster.isHidden = !playing
    nowPlayingLabel.isHidden = !playing
    heroArtwork.isHidden = !playing
    titleLabel.isHidden = !playing
    detailLabel.isHidden = !playing
    clearButton.isHidden = !playing
    browseBelowHero?.isActive = false
    browseAtTop?.isActive = false
    if playing {
      browseBelowHero?.isActive = true
    } else {
      browseAtTop?.isActive = true
    }
    if let bound {
      titleLabel.textColor = theme.colors.text
      let artist = bound.artistName.trimmingCharacters(in: .whitespacesAndNewlines)
      let meta = artist.isEmpty ? bound.kindLabel : "\(bound.kindLabel)  ·  \(artist)"
      if isMaximized {
        titleLabel.stringValue = "\(bound.title)  ·  \(meta)"
        detailLabel.stringValue = ""
        detailLabel.isHidden = true
      } else {
        titleLabel.stringValue = bound.title
        detailLabel.stringValue = meta
        detailLabel.textColor = theme.colors.grayText
        detailLabel.isHidden = false
      }
    } else {
      titleLabel.stringValue = ""
      detailLabel.stringValue = ""
    }
    loadArtwork(bound?.artworkURL)
  }

  private func loadArtwork(_ url: URL?) {
    artworkTask?.cancel()
    heroArtwork.setArtwork(nil, placeholderTint: theme.colors.grayText)
    guard let url else { return }
    artworkTask = Task {
      let data: Data
      do {
        (data, _) = try await URLSession.shared.data(from: url)
      } catch {
        return
      }
      guard !Task.isCancelled, let image = NSImage(data: data) else { return }
      heroArtwork.setArtwork(image)
    }
  }

  private func setLoading(_ loading: Bool) {
    showsLoading = loading
    if loading, picks.isEmpty {
      showLoadingSkeletons()
      setStatus("Loading \(browseSection.title.lowercased())…")
    } else if !loading, picks.isEmpty, grid.isShowingSkeletons {
      grid.apply(picks: [])
    }
  }

  private func showLoadingSkeletons() {
    let width = max(grid.bounds.width, scrollView.bounds.width)
    let columns = SoundtrackCoverGridView.columns(forWidth: width)
    grid.showSkeletons(count: columns * 2)
  }

  private func setStatus(_ text: String) {
    let show = !text.isEmpty
    statusLabel.stringValue = text
    statusPill.isHidden = !show
    statusLabel.isHidden = !show
  }

  private func applyBound(_ next: RoomSoundtrack?) {
    bound = next
    syncSelectionFromBound()
    refreshHero()
    onBind(next)
  }

  private func clearSoundtrack() {
    clearBrowseSelection()
    applyBound(nil)
    setStatus("")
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

  private func refreshAuthorization() async {
    let status = await authorizedStatus()
    switch status {
    case .authorized:
      setStatus("")
      await loadBrowse()
    case .denied:
      setLoading(false)
      setStatus(
        "Denied. Enable Media & Apple Music for Mosaic in System Settings › Privacy & Security."
      )
    case .restricted:
      setLoading(false)
      setStatus("Restricted. This Mac cannot authorize Apple Music.")
    case .notDetermined:
      setLoading(false)
      setStatus("Authorization not determined.")
    case .privacyAcknowledgementRequired:
      setLoading(false)
      setStatus(
        "Open the Music app, sign in to Apple Music, and accept the latest privacy policy."
      )
    case .unavailable:
      setLoading(false)
      setStatus("Apple Music is unavailable.")
    }
  }

  private var isSearching: Bool {
    !searchField.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private func search(_ raw: String) {
    let term = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    searchTask?.cancel()
    guard !term.isEmpty else {
      showCachedOrLoad(browseSection)
      return
    }
    picks = []
    reloadBrowsePresentation()
    setStatus("")
    setLoading(true)
    searchTask = Task {
      do {
        let results = try await self.searchPicks(term)
        guard !Task.isCancelled, isSearching else { return }
        picks = Self.filter(results, to: self.browseSection)
        syncSelectionFromBound()
        reloadBrowsePresentation()
        setLoading(false)
        if picks.isEmpty {
          setStatus("Nothing for “\(term)” in \(self.browseSection.title).")
        } else {
          setStatus("")
        }
      } catch {
        guard !Task.isCancelled, isSearching else { return }
        picks = []
        reloadBrowsePresentation()
        setLoading(false)
        setStatus("Search failed: \(error.localizedDescription)")
      }
    }
  }

  private func selectBrowse(_ tag: Int) {
    let sections = SoundtrackBrowse.allCases
    guard sections.indices.contains(tag), sections[tag] != browseSection else { return }
    browseSection = sections[tag]
    searchField.text = ""
    showCachedOrLoad(browseSection)
  }

  private func showCachedOrLoad(_ section: SoundtrackBrowse) {
    if browseMemory.hasLoaded(section) {
      applyCached(section)
      return
    }
    Task { await self.loadBrowse() }
  }

  private func applyCached(_ section: SoundtrackBrowse) {
    picks = browseMemory.items(for: section)
    syncSelectionFromBound()
    reloadBrowsePresentation()
    setLoading(false)
    presentBrowseStatus(section)
  }

  private func presentBrowseStatus(_ section: SoundtrackBrowse) {
    if picks.isEmpty {
      setStatus(section.emptyStatus)
    } else {
      setStatus("")
    }
  }

  private func loadBrowse() async {
    searchTask?.cancel()
    let section = browseSection
    if browseMemory.hasLoaded(section) {
      applyCached(section)
      return
    }
    setStatus("")
    setLoading(true)
    searchTask = Task {
      do {
        let page = try await self.browsePage(section, nil)
        guard !Task.isCancelled, browseSection == section, !isSearching else { return }
        browseMemory.apply(page, to: section)
        picks = browseMemory.items(for: section)
        syncSelectionFromBound()
        reloadBrowsePresentation()
        setLoading(false)
        presentBrowseStatus(section)
        if picks.isEmpty, browseMemory.next(for: section) != nil {
          await self.loadMore()
        }
      } catch {
        guard !Task.isCancelled, browseSection == section, !isSearching else { return }
        picks = []
        reloadBrowsePresentation()
        setLoading(false)
        setStatus("Could not load \(section.title.lowercased()): \(error.localizedDescription)")
      }
    }
    await searchTask?.value
  }

  private func loadMoreIfNeeded(revealing row: Int) {
    guard shouldLoadMore(revealing: row) else { return }
    Task { await self.loadMore() }
  }

  private func shouldLoadMore(revealing row: Int) -> Bool {
    guard !isSearching else { return false }
    guard browseMemory.next(for: browseSection) != nil else { return false }
    guard !isLoadingPage else { return false }
    let threshold = max(picks.count - 5, 0)
    return row >= threshold
  }

  private func loadMore() async {
    let section = browseSection
    guard !isSearching, !isLoadingPage else { return }
    guard let cursor = browseMemory.next(for: section) else { return }
    isLoadingPage = true
    if picks.isEmpty { setLoading(true) }
    defer {
      isLoadingPage = false
      setLoading(false)
    }
    do {
      let page = try await browsePage(section, cursor)
      guard browseSection == section, !isSearching else { return }
      if page.items.isEmpty {
        browseMemory.finish(section)
        presentBrowseStatus(section)
        return
      }
      let previousCount = browseMemory.items(for: section).count
      browseMemory.apply(page, to: section)
      let merged = browseMemory.items(for: section)
      if merged.count == previousCount {
        browseMemory.finish(section)
      }
      picks = merged
      syncSelectionFromBound()
      reloadBrowsePresentation()
      presentBrowseStatus(section)
    } catch {
      guard browseSection == section, !isSearching else { return }
      if picks.isEmpty {
        setStatus("Could not load \(section.title.lowercased()): \(error.localizedDescription)")
      } else {
        setStatus(
          "Could not load more \(section.title.lowercased()): \(error.localizedDescription)"
        )
      }
    }
  }

  private static func filter(_ picks: [SoundtrackPick], to section: SoundtrackBrowse)
    -> [SoundtrackPick]
  {
    picks.filter { pick in
      switch section {
      case .albums: pick.kind == .album
      case .songs: pick.kind == .song
      case .mix:
        pick.kind == .playlist
          && MusicCatalogClient.isMix(name: pick.title)
      }
    }
  }

  private func selectPick(at index: Int) {
    guard picks.indices.contains(index) else { return }
    selectedPickID = picks[index].id
    grid.selectedID = selectedPickID
    SoundtrackDebugLog.notice(
      "row play row=\(index) title=\(picks[index].displayName)"
    )
    resolveAndPlay(picks[index])
  }

  private func resolveAndPlay(_ pick: SoundtrackPick) {
    SoundtrackDebugLog.notice(
      "resolve begin title=\(pick.displayName) id=\(pick.id)"
    )
    Task {
      do {
        let catalog = self.catalog
        let soundtrack = try await Self.resolveRacingTimeout(catalog: catalog, pick: pick)
        guard !Task.isCancelled else { return }
        SoundtrackDebugLog.notice(
          "resolved kind=\(soundtrack.kind.rawValue) id=\(soundtrack.id) url=\(soundtrack.url.absoluteString)"
        )
        applyBound(soundtrack)
        setStatus("")
        onDismiss()
      } catch {
        SoundtrackDebugLog.error(
          "resolve failed title=\(pick.displayName) \(error.localizedDescription)"
        )
        setStatus(Self.resolveFailureMessage(for: pick, error: error))
        clearBrowseSelection()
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

  private func reloadBrowsePresentation() {
    grid.theme = theme
    grid.selectedID = selectedPickID
    grid.apply(picks: picks)
    for (index, pick) in picks.enumerated() {
      loadRowArtwork(pick.artworkURL, into: grid.cards[index])
    }
  }

  private func clearBrowseSelection() {
    selectedPickID = nil
    grid.selectedID = nil
  }

  private func syncSelectionFromBound() {
    guard let bound else {
      selectedPickID = nil
      grid.selectedID = nil
      return
    }
    selectedPickID = picks.first(where: { pick in
      pick.id == bound.id || (pick.kind == bound.kind && pick.title == bound.title)
    })?.id
    grid.selectedID = selectedPickID
  }

  private func loadRowArtwork(_ url: URL?, into host: SoundtrackArtworkHost) {
    host.artworkURL = url
    if let url, let cached = artworkByURL[url] {
      host.setArtwork(cached)
      return
    }
    host.setArtwork(nil)
    guard let url else { return }
    if artworkLoads[url] == nil {
      artworkLoads[url] = Task { [weak self] in
        let data: Data
        do {
          (data, _) = try await URLSession.shared.data(from: url)
        } catch {
          return
        }
        guard !Task.isCancelled, let image = NSImage(data: data) else { return }
        self?.artworkByURL[url] = image
        self?.grid.visibleHosts(matching: url).forEach { $0.setArtwork(image) }
      }
    }
  }
}

extension SoundtrackPickerViewController {
  var isHeroVisibleForTesting: Bool { !heroCluster.isHidden }
  var heroTitleForTesting: String { titleLabel.stringValue }
  var heroPosterForTesting: SoundtrackPosterView { heroArtwork }
  var heroClusterFrameForTesting: NSRect { heroCluster.frame }
  var clearButtonFrameForTesting: NSRect { clearButton.frame }
  var coverCardsForTesting: [SoundtrackCoverCard] { grid.cards }
  var pickCountForTesting: Int { picks.count }
  var coverGridForTesting: SoundtrackCoverGridView { grid }
  var isStatusVisibleForTesting: Bool { !statusPill.isHidden }
  var statusTextForTesting: String { statusLabel.stringValue }
  var isLoadingIndicatorVisibleForTesting: Bool { showsLoading }
  var isShowingSkeletonsForTesting: Bool { grid.isShowingSkeletons }
  var heroArtSizeForTesting: CGSize { heroArtwork.bounds.size }
  var browseControlFrameForTesting: NSRect { browseControl.frame }
  var searchFieldFrameForTesting: NSRect { searchField.frame }
  var statusLabelFrameForTesting: NSRect { statusLabel.frame }
  var browseControlForTesting: MosaicSegmentedControl { browseControl }

  func applyPicksForTesting(_ picks: [SoundtrackPick]) {
    self.picks = picks
    syncSelectionFromBound()
    reloadBrowsePresentation()
    setLoading(false)
    presentBrowseStatus(browseSection)
  }

  func revealForTesting(_ index: Int) async {
    guard shouldLoadMore(revealing: index) else { return }
    await loadMore()
  }

  func selectPickForTesting(_ index: Int) {
    selectPick(at: index)
  }
}
