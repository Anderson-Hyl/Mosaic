import AppKit
import MosaicCanvas
import MosaicComponents
import MosaicCore
import os

@MainActor
public final class RoomSettingsViewController: MosaicSheetViewController, NSTableViewDataSource,
  NSTableViewDelegate
{
  private let nameField = MosaicTextField(frame: .zero)
  private let directoryField = MosaicTextField(frame: .zero)
  private let browseButton = MosaicButton(title: "Browse", style: .secondary)
  private let nameLabel = NSTextField(labelWithString: "Name")
  private let directoryLabel = NSTextField(labelWithString: "Directory")
  private let soundtrackLabel = NSTextField(labelWithString: "Soundtrack")
  private let artworkPoster = SoundtrackPosterView(frame: .zero)
  private let soundtrackValue = NSTextField(labelWithString: "")
  private let clearButton = MosaicButton(title: "Clear", style: .secondary)
  private var searchBelowLabel: NSLayoutConstraint?
  private var searchBelowArtwork: NSLayoutConstraint?
  private var artworkTask: Task<Void, Never>?
  private let browseControl = MosaicSegmentedControl(frame: .zero)
  private let searchField = MosaicTextField(frame: .zero)
  private let statusLabel = NSTextField(wrappingLabelWithString: "")
  private let scrollView = NSScrollView()
  private let table = NSTableView()

  private var draft: RoomSoundtrack?
  private var picks: [SoundtrackPick] = []
  private var browseSection: SoundtrackBrowse = .albums
  private var browseMemory = SoundtrackBrowseSession()
  private var isLoadingPage = false
  private var searchTask: Task<Void, Never>?
  private var artworkByURL: [URL: NSImage] = [:]
  private var artworkLoads: [URL: Task<Void, Never>] = [:]
  private let catalog: MusicCatalogClient
  private let onSubmit: (_ name: String, _ directoryPath: String?, _ soundtrack: RoomSoundtrack?)
    -> Void
  private let onCancelled: () -> Void

  public init(
    theme: MosaicTheme,
    name: String,
    directoryPath: String?,
    soundtrack: RoomSoundtrack?,
    catalog: MusicCatalogClient = .unavailable,
    onSubmit: @escaping (_ name: String, _ directoryPath: String?, _ soundtrack: RoomSoundtrack?)
      -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.draft = soundtrack
    self.catalog = catalog
    self.onSubmit = onSubmit
    self.onCancelled = onCancel
    super.init(
      title: "Room",
      subtitle: "Tiles outside every workspace inherit the room's folder.",
      systemImage: "square.grid.2x2",
      width: 520,
      theme: theme
    )
    nameField.text = name
    directoryField.text = directoryPath ?? ""
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override func viewDidLoad() {
    super.viewDidLoad()
    buildContent()

    setActions(
      cancel: .init(title: "Cancel", style: .secondary) { [weak self] in
        self?.onCancelled()
      },
      confirm: .init(title: "Save", style: .primary) { [weak self] in
        self?.submit()
      }
    )
    nameField.onCommit = { [weak self] _ in self?.submit() }
    directoryField.onChange = { [weak self] _ in self?.refreshConfirmState() }
    searchField.onCommit = { [weak self] term in self?.search(term) }
    clearButton.onActivate = { [weak self] in self?.clearSoundtrack() }
    refreshConfirmState()
    refreshSoundtrack()
    Task { await self.refreshAuthorization() }
  }

  public override func viewDidAppear() {
    super.viewDidAppear()
    nameField.focus()
  }

  private func buildContent() {
    for label in [nameLabel, directoryLabel, soundtrackLabel] {
      label.font = .systemFont(ofSize: 12, weight: .medium)
      label.translatesAutoresizingMaskIntoConstraints = false
    }

    nameField.placeholder = "Untitled Room"
    searchField.placeholder = "Search Apple Music"
    for field in [nameField, directoryField, searchField] {
      field.theme = theme
      field.translatesAutoresizingMaskIntoConstraints = false
    }

    browseButton.theme = theme
    browseButton.translatesAutoresizingMaskIntoConstraints = false
    browseButton.onActivate = { [weak self] in self?.browse() }

    clearButton.theme = theme
    clearButton.translatesAutoresizingMaskIntoConstraints = false

    artworkPoster.cornerRadius = 6
    artworkPoster.translatesAutoresizingMaskIntoConstraints = false
    artworkPoster.onPlay = { [weak self] in
      SoundtrackDebugLog.notice("draft cover play")
      self?.submit()
    }

    soundtrackValue.font = .systemFont(ofSize: 13)
    soundtrackValue.lineBreakMode = .byTruncatingTail
    soundtrackValue.translatesAutoresizingMaskIntoConstraints = false

    browseControl.items = SoundtrackBrowse.allCases.enumerated().map { index, section in
      MosaicSegmentItem(title: section.title, tag: index)
    }
    browseControl.selectedTag = SoundtrackBrowse.allCases.firstIndex(of: browseSection) ?? 0
    browseControl.onSelectionChange = { [weak self] tag in
      self?.selectBrowse(tag)
    }
    browseControl.translatesAutoresizingMaskIntoConstraints = false

    statusLabel.font = .systemFont(ofSize: 12, weight: .regular)
    statusLabel.maximumNumberOfLines = 3
    statusLabel.translatesAutoresizingMaskIntoConstraints = false

    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("song"))
    column.title = "Song"
    column.resizingMask = .autoresizingMask
    table.addTableColumn(column)
    table.headerView = nil
    table.dataSource = self
    table.delegate = self
    table.rowHeight = 44
    table.allowsEmptySelection = true
    table.allowsMultipleSelection = false
    table.style = .plain
    table.backgroundColor = .clear
    table.doubleAction = #selector(useSelection)

    scrollView.documentView = table
    scrollView.hasVerticalScroller = true
    scrollView.borderType = .noBorder
    scrollView.drawsBackground = false
    scrollView.translatesAutoresizingMaskIntoConstraints = false
    scrollView.heightAnchor.constraint(equalToConstant: 196).isActive = true

    contentView.addSubview(nameLabel)
    contentView.addSubview(nameField)
    contentView.addSubview(directoryLabel)
    contentView.addSubview(directoryField)
    contentView.addSubview(browseButton)
    contentView.addSubview(soundtrackLabel)
    contentView.addSubview(artworkPoster)
    contentView.addSubview(soundtrackValue)
    contentView.addSubview(clearButton)
    contentView.addSubview(browseControl)
    contentView.addSubview(searchField)
    contentView.addSubview(statusLabel)
    contentView.addSubview(scrollView)

    NSLayoutConstraint.activate([
      nameLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      nameLabel.topAnchor.constraint(equalTo: contentView.topAnchor),

      nameField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      nameField.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      nameField.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 6),

      directoryLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      directoryLabel.topAnchor.constraint(equalTo: nameField.bottomAnchor, constant: 16),

      directoryField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      directoryField.topAnchor.constraint(equalTo: directoryLabel.bottomAnchor, constant: 6),
      directoryField.trailingAnchor.constraint(
        equalTo: browseButton.leadingAnchor,
        constant: -8
      ),

      browseButton.centerYAnchor.constraint(equalTo: directoryField.centerYAnchor),
      browseButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

      soundtrackLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      soundtrackLabel.topAnchor.constraint(equalTo: directoryField.bottomAnchor, constant: 16),

      artworkPoster.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      artworkPoster.topAnchor.constraint(equalTo: soundtrackLabel.bottomAnchor, constant: 8),
      artworkPoster.widthAnchor.constraint(equalToConstant: 48),
      artworkPoster.heightAnchor.constraint(equalToConstant: 48),

      soundtrackValue.leadingAnchor.constraint(equalTo: artworkPoster.trailingAnchor, constant: 10),
      soundtrackValue.centerYAnchor.constraint(equalTo: artworkPoster.centerYAnchor),
      soundtrackValue.trailingAnchor.constraint(
        equalTo: clearButton.leadingAnchor,
        constant: -8
      ),

      clearButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      clearButton.centerYAnchor.constraint(equalTo: artworkPoster.centerYAnchor),

      browseControl.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      browseControl.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

      searchField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      searchField.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      searchField.topAnchor.constraint(equalTo: browseControl.bottomAnchor, constant: 8),

      statusLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      statusLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      statusLabel.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 8),

      scrollView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      scrollView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      scrollView.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 8),
      scrollView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
    ])

    searchBelowLabel = browseControl.topAnchor.constraint(
      equalTo: soundtrackLabel.bottomAnchor,
      constant: 8
    )
    searchBelowArtwork = browseControl.topAnchor.constraint(
      equalTo: artworkPoster.bottomAnchor,
      constant: 10
    )

    applySheetColors()
  }

  public override func applyTheme() {
    super.applyTheme()
    guard isViewLoaded else { return }
    applySheetColors()
  }

  private func applySheetColors() {
    for label in [nameLabel, directoryLabel, soundtrackLabel] {
      label.textColor = theme.colors.grayText
    }
    statusLabel.textColor = theme.colors.grayText
    nameField.theme = theme
    directoryField.theme = theme
    searchField.theme = theme
    browseControl.theme = theme
    browseButton.theme = theme
    clearButton.theme = theme
    refreshSoundtrack()
  }

  private func refreshConfirmState() {
    let path = directoryField.text.trimmingCharacters(in: .whitespacesAndNewlines)
    var isDirectory: ObjCBool = false
    let exists =
      path.isEmpty
      || (FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
        && isDirectory.boolValue)
    confirmButton?.isEnabled = exists
  }

  private func refreshSoundtrack() {
    let bound = draft != nil
    artworkPoster.isHidden = !bound
    soundtrackValue.isHidden = !bound
    clearButton.isHidden = !bound
    if let draft {
      soundtrackValue.stringValue = "\(draft.kindLabel)  ·  \(draft.displayName)"
      soundtrackValue.textColor = theme.colors.text
    }
    searchBelowArtwork?.isActive = false
    searchBelowLabel?.isActive = false
    if bound {
      searchBelowArtwork?.isActive = true
    } else {
      searchBelowLabel?.isActive = true
    }
    loadArtwork(draft?.artworkURL)
  }

  private func loadArtwork(_ url: URL?) {
    artworkTask?.cancel()
    artworkPoster.setArtwork(nil, placeholderTint: theme.colors.grayText)
    guard let url else { return }
    artworkTask = Task {
      let data: Data
      do {
        (data, _) = try await URLSession.shared.data(from: url)
      } catch {
        return
      }
      guard !Task.isCancelled, let image = NSImage(data: data) else { return }
      artworkPoster.setArtwork(image)
    }
  }

  private func setStatus(_ text: String) {
    statusLabel.stringValue = text
  }

  private func applyDraft(_ next: RoomSoundtrack?) {
    guard draft != next else { return }
    draft = next
    refreshSoundtrack()
  }

  private func clearSoundtrack() {
    table.deselectAll(nil)
    applyDraft(nil)
  }

  /// MusicKit must not run on the main actor. The Debug control socket
  /// answers on the main queue; an in-process library browse otherwise
  /// freezes every `type` / `click` for tens of seconds.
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
      setStatus(browseSection.loadedStatus)
      await loadBrowse()
    case .denied:
      setStatus(
        "Denied. Enable Media & Apple Music for Mosaic in System Settings › Privacy & Security."
      )
    case .restricted:
      setStatus("Restricted. This Mac cannot authorize Apple Music.")
    case .notDetermined:
      setStatus("Authorization not determined.")
    case .privacyAcknowledgementRequired:
      setStatus(
        "Open the Music app, sign in to Apple Music, and accept the latest privacy policy."
      )
    case .unavailable:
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
    setStatus("Searching “\(term)”…")
    searchTask = Task {
      do {
        let results = try await self.searchPicks(term)
        guard !Task.isCancelled, isSearching else { return }
        picks = Self.filter(results, to: self.browseSection)
        table.reloadData()
        if picks.isEmpty {
          setStatus("Nothing for “\(term)” in \(self.browseSection.title).")
        } else {
          setStatus("\(picks.count) results. Select one, then Save.")
        }
      } catch {
        guard !Task.isCancelled, isSearching else { return }
        picks = []
        table.reloadData()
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
    table.deselectAll(nil)
    picks = browseMemory.items(for: section)
    table.reloadData()
    presentBrowseStatus(section)
  }

  private func presentBrowseStatus(_ section: SoundtrackBrowse) {
    if picks.isEmpty {
      setStatus(section.emptyStatus)
    } else {
      setStatus(section.loadedStatus)
    }
  }

  private func loadBrowse() async {
    searchTask?.cancel()
    let section = browseSection
    if browseMemory.hasLoaded(section) {
      applyCached(section)
      return
    }
    setStatus("Loading \(section.title.lowercased())…")
    searchTask = Task {
      do {
        let page = try await self.browsePage(section, nil)
        guard !Task.isCancelled, browseSection == section, !isSearching else { return }
        browseMemory.apply(page, to: section)
        table.deselectAll(nil)
        picks = browseMemory.items(for: section)
        table.reloadData()
        presentBrowseStatus(section)
        if picks.isEmpty, browseMemory.next(for: section) != nil {
          await self.loadMore()
        }
      } catch {
        guard !Task.isCancelled, browseSection == section, !isSearching else { return }
        picks = []
        table.reloadData()
        setStatus("Could not load \(section.title.lowercased()): \(error.localizedDescription)")
      }
    }
    await searchTask?.value
  }

  private func loadMoreIfNeeded(revealing row: Int) {
    guard !isSearching else { return }
    guard browseMemory.next(for: browseSection) != nil else { return }
    guard !isLoadingPage else { return }
    let threshold = max(picks.count - 5, 0)
    guard row >= threshold else { return }
    Task { await self.loadMore() }
  }

  private func loadMore() async {
    let section = browseSection
    guard !isSearching, !isLoadingPage else { return }
    guard let cursor = browseMemory.next(for: section) else { return }
    isLoadingPage = true
    setStatus("Loading more \(section.title.lowercased())…")
    defer { isLoadingPage = false }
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
      if merged.count > previousCount {
        table.beginUpdates()
        table.insertRows(
          at: IndexSet(integersIn: previousCount..<merged.count),
          withAnimation: .effectFade
        )
        table.endUpdates()
      } else {
        table.reloadData()
      }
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

  @objc
  private func useSelection() {
    applySelection(table.selectedRow)
  }

  private func applySelection(_ row: Int) {
    guard picks.indices.contains(row) else { return }
    SoundtrackDebugLog.notice(
      "row selected draft-only row=\(row) title=\(picks[row].displayName)"
    )
    resolve(picks[row], thenSave: false)
  }

  private func playAndSave(_ pick: SoundtrackPick) {
    SoundtrackDebugLog.notice(
      "cover play title=\(pick.displayName) id=\(pick.id) kind=\(pick.kind.rawValue)"
    )
    resolve(pick, thenSave: true)
  }

  private func resolve(_ pick: SoundtrackPick, thenSave: Bool) {
    SoundtrackDebugLog.notice(
      "resolve begin thenSave=\(thenSave) title=\(pick.displayName) id=\(pick.id)"
    )
    Task {
      do {
        if thenSave {
          setStatus("Saving “\(pick.displayName)”…")
        }
        let catalog = self.catalog
        let soundtrack = try await Self.resolveRacingTimeout(catalog: catalog, pick: pick)
        guard !Task.isCancelled else { return }
        SoundtrackDebugLog.notice(
          "resolved thenSave=\(thenSave) kind=\(soundtrack.kind.rawValue) id=\(soundtrack.id) url=\(soundtrack.url.absoluteString)"
        )
        applyDraft(soundtrack)
        if thenSave {
          submit()
          return
        }
        switch soundtrack.kind {
        case .album:
          setStatus("Selected album “\(soundtrack.displayName)”. Save to play it in order.")
        case .playlist:
          setStatus("Selected playlist “\(soundtrack.displayName)”. Save to play it.")
        case .song:
          setStatus("Selected “\(soundtrack.displayName)”. Save to play it.")
        }
      } catch {
        SoundtrackDebugLog.error(
          "resolve failed thenSave=\(thenSave) title=\(pick.displayName) \(error.localizedDescription)"
        )
        setStatus(Self.resolveFailureMessage(for: pick, error: error))
        // Clear the dead selection so clicking the row again is a selection
        // change again — the only thing that restarts a resolve.
        table.deselectAll(nil)
      }
    }
  }

  /// MusicKit lookups are not cancellation-aware, so a network stall used to
  /// hang the draft forever: the row stayed selected, no status, no Save.
  /// First answer wins — a late result after the timeout is dropped.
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

  private func browse() {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.canCreateDirectories = true
    panel.prompt = "Choose"
    let current = directoryField.text.trimmingCharacters(in: .whitespacesAndNewlines)
    if !current.isEmpty {
      panel.directoryURL = URL(fileURLWithPath: current)
    }
    guard let window = view.window else { return }
    panel.beginSheetModal(for: window) { [weak self] response in
      guard response == .OK, let url = panel.url else { return }
      MainActor.assumeIsolated {
        self?.directoryField.text = url.path
        self?.refreshConfirmState()
      }
    }
  }

  private func submit() {
    guard confirmButton?.isEnabled ?? false else {
      SoundtrackDebugLog.error(
        "submit blocked: confirm button disabled path=\(directoryField.text)"
      )
      return
    }
    let path = directoryField.text.trimmingCharacters(in: .whitespacesAndNewlines)
    let name = nameField.text.trimmingCharacters(in: .whitespacesAndNewlines)
    SoundtrackDebugLog.notice(
      "submit name=\(name.isEmpty ? "Untitled Room" : name) soundtrack=\(draft?.displayName ?? "nil") url=\(draft?.url.absoluteString ?? "nil")"
    )
    onSubmit(name.isEmpty ? "Untitled Room" : name, path.isEmpty ? nil : path, draft)
  }

  public func numberOfRows(in tableView: NSTableView) -> Int {
    picks.count
  }

  public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int)
    -> NSView?
  {
    let id = NSUserInterfaceItemIdentifier("soundtrackPickCell")
    let cell =
      tableView.makeView(withIdentifier: id, owner: nil) as? SoundtrackPickCell ?? {
        let cell = SoundtrackPickCell()
        cell.identifier = id
        return cell
      }()
    let pick = picks[row]
    cell.apply(pick: pick, theme: theme)
    cell.onPlay = { [weak self] in self?.playAndSave(pick) }
    loadRowArtwork(pick.artworkURL, into: cell)
    loadMoreIfNeeded(revealing: row)
    return cell
  }

  private func loadRowArtwork(_ url: URL?, into cell: SoundtrackPickCell) {
    cell.artworkURL = url
    if let url, let cached = artworkByURL[url] {
      cell.setArtwork(cached)
      return
    }
    cell.setArtwork(nil)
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
        self?.table.visibleCells(matching: url).forEach { $0.setArtwork(image) }
      }
    }
  }

  public func tableViewSelectionDidChange(_ notification: Notification) {
    let row = table.selectedRow
    guard row >= 0 else { return }
    applySelection(row)
  }
}

@MainActor
private final class SoundtrackPosterView: NSView {
  var onPlay: (() -> Void)?
  var cornerRadius: CGFloat = 4 {
    didSet { layer?.cornerRadius = cornerRadius }
  }

  private let artworkView = NSImageView(frame: .zero)
  private let dimView = NSView(frame: .zero)
  private let playView = NSImageView(frame: .zero)
  private var isHovered = false
  private var isPressed = false

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.masksToBounds = true
    layer?.cornerRadius = cornerRadius

    artworkView.imageScaling = .scaleProportionallyUpOrDown
    artworkView.translatesAutoresizingMaskIntoConstraints = false

    dimView.wantsLayer = true
    dimView.translatesAutoresizingMaskIntoConstraints = false
    dimView.isHidden = true

    playView.imageScaling = .scaleProportionallyUpOrDown
    playView.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: "Play")
    playView.contentTintColor = .white
    playView.translatesAutoresizingMaskIntoConstraints = false
    playView.isHidden = true

    addSubview(artworkView)
    addSubview(dimView)
    addSubview(playView)
    NSLayoutConstraint.activate([
      artworkView.leadingAnchor.constraint(equalTo: leadingAnchor),
      artworkView.trailingAnchor.constraint(equalTo: trailingAnchor),
      artworkView.topAnchor.constraint(equalTo: topAnchor),
      artworkView.bottomAnchor.constraint(equalTo: bottomAnchor),

      dimView.leadingAnchor.constraint(equalTo: leadingAnchor),
      dimView.trailingAnchor.constraint(equalTo: trailingAnchor),
      dimView.topAnchor.constraint(equalTo: topAnchor),
      dimView.bottomAnchor.constraint(equalTo: bottomAnchor),

      playView.centerXAnchor.constraint(equalTo: centerXAnchor, constant: 1),
      playView.centerYAnchor.constraint(equalTo: centerYAnchor),
      playView.widthAnchor.constraint(equalTo: widthAnchor, multiplier: 0.42),
      playView.heightAnchor.constraint(equalTo: playView.widthAnchor),
    ])

    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
        owner: self,
        userInfo: nil
      )
    )

    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    setAccessibilityLabel("Play and save soundtrack")
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func setArtwork(_ image: NSImage?, placeholderTint: NSColor? = nil) {
    if let image {
      artworkView.contentTintColor = nil
      artworkView.image = image
    } else {
      artworkView.contentTintColor = placeholderTint
      artworkView.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)
    }
  }

  private func refreshOverlay() {
    dimView.layer?.backgroundColor = NSColor.black.withAlphaComponent(isPressed ? 0.52 : 0.4)
      .cgColor
    dimView.isHidden = !isHovered
    playView.isHidden = !isHovered
    layer?.opacity = isPressed ? 0.92 : 1
  }

  override func resetCursorRects() {
    addCursorRect(bounds, cursor: .pointingHand)
  }

  override func mouseEntered(with event: NSEvent) {
    isHovered = true
    refreshOverlay()
  }

  override func mouseExited(with event: NSEvent) {
    isHovered = false
    isPressed = false
    refreshOverlay()
  }

  override func mouseDown(with event: NSEvent) {
    isPressed = true
    refreshOverlay()
  }

  override func mouseUp(with event: NSEvent) {
    let wasPressed = isPressed
    isPressed = false
    refreshOverlay()
    guard wasPressed else { return }
    let local = convert(event.locationInWindow, from: nil)
    if bounds.contains(local) {
      SoundtrackDebugLog.notice("cover mouseUp play")
      onPlay?()
    } else {
      SoundtrackDebugLog.notice("cover mouseUp missed bounds")
    }
  }

  override func hitTest(_ point: NSPoint) -> NSView? {
    bounds.contains(point) ? self : nil
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
private final class SoundtrackPickCell: NSTableCellView {
  private let artworkPoster = SoundtrackPosterView(frame: .zero)
  private let titleField = NSTextField(labelWithString: "")
  var artworkURL: URL?
  var onPlay: (() -> Void)? {
    didSet { artworkPoster.onPlay = onPlay }
  }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    artworkPoster.cornerRadius = 4
    artworkPoster.translatesAutoresizingMaskIntoConstraints = false

    titleField.lineBreakMode = .byTruncatingTail
    titleField.font = .systemFont(ofSize: 13)
    titleField.translatesAutoresizingMaskIntoConstraints = false
    textField = titleField

    addSubview(artworkPoster)
    addSubview(titleField)
    NSLayoutConstraint.activate([
      artworkPoster.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
      artworkPoster.centerYAnchor.constraint(equalTo: centerYAnchor),
      artworkPoster.widthAnchor.constraint(equalToConstant: 32),
      artworkPoster.heightAnchor.constraint(equalToConstant: 32),

      titleField.leadingAnchor.constraint(equalTo: artworkPoster.trailingAnchor, constant: 8),
      titleField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
      titleField.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(pick: SoundtrackPick, theme: MosaicTheme) {
    titleField.stringValue = pick.displayName
    titleField.textColor = theme.colors.text
    artworkPoster.setArtwork(nil, placeholderTint: theme.colors.grayText)
  }

  func setArtwork(_ image: NSImage?) {
    artworkPoster.setArtwork(image)
  }
}

extension NSTableView {
  fileprivate func visibleCells(matching url: URL) -> [SoundtrackPickCell] {
    guard let range = Range(rows(in: visibleRect)) else { return [] }
    return range.compactMap { row in
      guard let cell = view(atColumn: 0, row: row, makeIfNecessary: false) as? SoundtrackPickCell,
        cell.artworkURL == url
      else { return nil }
      return cell
    }
  }
}
