import AppKit
import MosaicCanvas
import MosaicComponents
import MosaicCore
import os

@MainActor
public final class SoundtrackPickerViewController: MosaicSheetViewController {
  private let heroCluster = NSView(frame: .zero)
  private let heroArtwork = SoundtrackPosterView(frame: .zero)
  private let nowPlayingLabel = NSTextField(labelWithString: "Soundtrack")
  private let titleLabel = NSTextField(labelWithString: "")
  private let detailLabel = NSTextField(labelWithString: "")
  private let clearButton = MosaicButton(title: "Clear", style: .secondary)
  private let browseControl = MosaicSegmentedControl(frame: .zero)
  private let searchField = MosaicTextField(frame: .zero)
  private let statusPill = NSView(frame: .zero)
  private let statusLabel = NSTextField(wrappingLabelWithString: "")
  private let scrollView = NSScrollView()
  private let grid = SoundtrackCoverGridView(frame: .zero)
  private let albumPage = SoundtrackAlbumPageView(frame: .zero)
  private let backButton = MosaicButton(title: "Back", systemImage: "chevron.left", style: .plain)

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
  private var resolveGeneration = 0
  private var tracksGeneration = 0
  private var openedRecord: SoundtrackPick?
  private var scrollBelowHero: NSLayoutConstraint?
  private var scrollAtTop: NSLayoutConstraint?
  private var scrollBelowBack: NSLayoutConstraint?
  private var backBelowHero: NSLayoutConstraint?
  private var backAtTop: NSLayoutConstraint?
  private var albumWidthConstraint: NSLayoutConstraint?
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
    setFooterNote(Self.browseFooter(for: .albums))
    setDismissAction(
      .init(title: "Done", style: .primary) { [weak self] in
        self?.onDismiss()
      }
    )
    searchField.onChange = { [weak self] term in self?.search(term) }
    searchField.onCommit = { [weak self] term in self?.search(term) }
    clearButton.onActivate = { [weak self] in self?.clearSoundtrack() }
    refreshHero()
    setLoading(true)
    Task { await self.refreshAuthorization() }
  }

  private func buildContent() {
    heroCluster.wantsLayer = true
    heroCluster.translatesAutoresizingMaskIntoConstraints = false

    nowPlayingLabel.stringValue = "Soundtrack"
    nowPlayingLabel.font = theme.fontCaption
    nowPlayingLabel.translatesAutoresizingMaskIntoConstraints = false

    heroArtwork.cornerRadius = theme.cornerRadiusNested
    heroArtwork.translatesAutoresizingMaskIntoConstraints = false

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
    grid.onPlay = { [weak self] index in self?.playPick(at: index) }
    grid.onReveal = { [weak self] index in self?.loadMoreIfNeeded(revealing: index) }

    backButton.theme = theme
    backButton.isHidden = true
    backButton.translatesAutoresizingMaskIntoConstraints = false
    backButton.onActivate = { [weak self] in self?.closeRecord() }

    albumPage.onPlayContainer = { [weak self] in
      guard let pick = self?.openedRecord else { return }
      self?.resolveAndPlay(pick)
    }
    albumPage.onSelectTrack = { [weak self] index in
      self?.playOpenedTrack(at: index)
    }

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
    contentView.addSubview(backButton)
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
    scrollBelowHero = scrollView.topAnchor.constraint(
      equalTo: heroCluster.bottomAnchor,
      constant: 16
    )
    scrollAtTop = scrollView.topAnchor.constraint(equalTo: contentView.topAnchor)
    scrollBelowBack = scrollView.topAnchor.constraint(
      equalTo: backButton.bottomAnchor,
      constant: 8
    )
    backBelowHero = backButton.topAnchor.constraint(
      equalTo: heroCluster.bottomAnchor,
      constant: 16
    )
    backAtTop = backButton.topAnchor.constraint(equalTo: contentView.topAnchor)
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

      backButton.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),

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
    albumWidthConstraint = albumPage.widthAnchor.constraint(
      equalTo: scrollView.contentView.widthAnchor
    )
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
    applyRecordLayout()
    if showsLoading, picks.isEmpty, openedRecord == nil {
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
    backButton.theme = theme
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
    if openedRecord == nil {
      if playing {
        browseBelowHero?.isActive = true
      } else {
        browseAtTop?.isActive = true
      }
    }
    if let bound {
      titleLabel.textColor = theme.colors.text
      let artist = bound.artistName.trimmingCharacters(in: .whitespacesAndNewlines)
      let start = bound.startSongTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let headline = start.isEmpty ? bound.title : start
      let meta: String
      if !start.isEmpty {
        meta = artist.isEmpty ? bound.title : "\(bound.title)  ·  \(artist)"
      } else {
        meta = artist.isEmpty ? bound.kindLabel : "\(bound.kindLabel)  ·  \(artist)"
      }
      if isMaximized {
        titleLabel.stringValue = "\(headline)  ·  \(meta)"
        detailLabel.stringValue = ""
        detailLabel.isHidden = true
      } else {
        titleLabel.stringValue = headline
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
    if openedRecord != nil { closeRecord() }
    let term = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    searchTask?.cancel()
    guard !term.isEmpty else {
      showCachedOrLoad(browseSection)
      return
    }
    searchTask = Task {
      try? await Task.sleep(for: .milliseconds(220))
      guard !Task.isCancelled, isSearching else { return }
      setStatus("")
      do {
        let results = try await self.searchPicks(term)
        guard !Task.isCancelled, isSearching else { return }
        picks = Self.filter(results, to: self.browseSection)
        syncSelectionFromBound()
        reloadBrowsePresentation()
        setLoading(false)
        if picks.isEmpty {
          setStatus(Self.emptySearchStatus(term: term, section: self.browseSection))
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

  private static func emptySearchStatus(term: String, section: SoundtrackBrowse) -> String {
    let others = SoundtrackBrowse.allCases.filter { $0 != section }.map(\.title)
    let hint = others.joined(separator: " or ")
    return "Nothing for “\(term)” in \(section.title). Try \(hint)."
  }

  private func selectBrowse(_ tag: Int) {
    let sections = SoundtrackBrowse.allCases
    guard sections.indices.contains(tag), sections[tag] != browseSection else { return }
    if openedRecord != nil { closeRecord() }
    browseSection = sections[tag]
    searchField.text = ""
    setFooterNote(Self.browseFooter(for: browseSection))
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
    let pick = picks[index]
    SoundtrackDebugLog.notice(
      "row select row=\(index) kind=\(pick.kind.rawValue) title=\(pick.displayName)"
    )
    if pick.kind == .song {
      resolveAndPlay(pick)
    } else {
      openRecord(pick)
    }
  }

  private func playPick(at index: Int) {
    guard picks.indices.contains(index) else { return }
    selectedPickID = picks[index].id
    grid.selectedID = selectedPickID
    resolveAndPlay(picks[index])
  }

  private static func browseFooter(for section: SoundtrackBrowse) -> String {
    switch section {
    case .songs: "Click a song to play."
    case .albums, .mix: "Click a cover to open. Hover play to start."
    }
  }

  private func applyRecordLayout() {
    let showing = openedRecord != nil
    browseControl.isHidden = showing
    searchField.isHidden = showing
    backButton.isHidden = !showing
    scrollBelowHero?.isActive = false
    scrollAtTop?.isActive = false
    scrollBelowBack?.isActive = false
    if showing {
      NSLayoutConstraint.deactivate(compactToolbarConstraints)
      NSLayoutConstraint.deactivate(maximizedToolbarConstraints)
      browseAtTop?.isActive = false
      browseBelowHero?.isActive = false
      scrollBelowSearch?.isActive = false
      backBelowHero?.isActive = bound != nil
      backAtTop?.isActive = bound == nil
      scrollBelowBack?.isActive = true
    } else {
      backBelowHero?.isActive = false
      backAtTop?.isActive = false
      scrollBelowSearch?.isActive = true
      applyToolbarLayout()
      if bound != nil {
        browseBelowHero?.isActive = true
      } else {
        browseAtTop?.isActive = true
      }
    }
  }

  private func openRecord(_ pick: SoundtrackPick) {
    openedRecord = pick
    tracksGeneration += 1
    let generation = tracksGeneration
    applyRecordLayout()
    scrollView.documentView = albumPage
    albumWidthConstraint?.isActive = true
    setFooterNote("Click a track to start there.")
    setStatus("")
    let image = pick.artworkURL.flatMap { artworkByURL[$0] }
    albumPage.apply(pick: pick, tracks: [], artworkImage: image, theme: theme)
    Task {
      do {
        let tracks = try await self.recordTracks(pick)
        guard generation == self.tracksGeneration, self.openedRecord?.id == pick.id else {
          return
        }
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
    albumWidthConstraint?.isActive = false
    scrollView.documentView = grid
    applyRecordLayout()
    setFooterNote(Self.browseFooter(for: browseSection))
    setStatus("")
    presentBrowseStatus(browseSection)
    reloadBrowsePresentation()
  }

  private func playOpenedTrack(at index: Int) {
    guard let pick = openedRecord, albumPage.tracks.indices.contains(index) else { return }
    resolveAndPlay(pick, startingAt: albumPage.tracks[index])
  }

  private func recordTracks(_ pick: SoundtrackPick) async throws -> [SoundtrackTrack] {
    let catalog = catalog
    return try await Task.detached { try await catalog.tracks(pick) }.value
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
          "resolved kind=\(soundtrack.kind.rawValue) id=\(soundtrack.id) start=\(soundtrack.startSongID ?? "nil") url=\(soundtrack.url.absoluteString)"
        )
        applyBound(soundtrack)
        setStatus("")
        onDismiss()
      } catch {
        guard generation == self.resolveGeneration else { return }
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
  var heroCaptionForTesting: String { nowPlayingLabel.stringValue }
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

  func playPickForTesting(_ index: Int) {
    playPick(at: index)
  }

  var isShowingRecordForTesting: Bool { openedRecord != nil }
  var albumTrackCountForTesting: Int { albumPage.tracks.count }
  var albumPageForTesting: SoundtrackAlbumPageView { albumPage }
  var backButtonForTesting: MosaicButton { backButton }

  func closeRecordForTesting() {
    closeRecord()
  }

  func playOpenedTrackForTesting(_ index: Int) {
    playOpenedTrack(at: index)
  }
}
