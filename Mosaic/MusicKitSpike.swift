#if DEBUG
import AppKit
import ApplicationServices
import MosaicComponents
import MosaicCore
import MusicKit

@MainActor
enum MusicKitSpike {
  private static var presented: MusicKitSpikeSheet?
  fileprivate static var usedMusicApp = false

  static func present(on window: NSWindow) {
    dismiss()
    guard let host = window.contentViewController else { return }
    let sheet = MusicKitSpikeSheet(
      theme: MosaicTheme(tint: MosaicBrand.tint),
      onDismiss: dismiss
    )
    host.addChild(sheet)
    sheet.view.translatesAutoresizingMaskIntoConstraints = false
    host.view.addSubview(sheet.view)
    NSLayoutConstraint.activate([
      sheet.view.leadingAnchor.constraint(equalTo: host.view.leadingAnchor),
      sheet.view.trailingAnchor.constraint(equalTo: host.view.trailingAnchor),
      sheet.view.topAnchor.constraint(equalTo: host.view.topAnchor),
      sheet.view.bottomAnchor.constraint(equalTo: host.view.bottomAnchor),
    ])
    sheet.viewDidAppear()
    presented = sheet
  }

  static func dismiss() {
    guard let sheet = presented else { return }
    if usedMusicApp {
      MusicKitSpikeSheet.pauseMusicApp()
      usedMusicApp = false
    }
    sheet.view.removeFromSuperview()
    sheet.removeFromParent()
    presented = nil
  }
}

@MainActor
private final class MusicKitSpikeSheet: MosaicSheetViewController, NSTableViewDataSource,
  NSTableViewDelegate
{
  private let searchField = MosaicTextField(frame: .zero)
  private let statusLabel = NSTextField(wrappingLabelWithString: "")
  private let scrollView = NSScrollView()
  private let table = NSTableView()
  private var songs: [Song] = []
  private var searchTask: Task<Void, Never>?
  private let onDismiss: () -> Void

  init(theme: MosaicTheme, onDismiss: @escaping () -> Void) {
    self.onDismiss = onDismiss
    super.init(
      title: "Room soundtrack spike",
      subtitle: "Authorize, search the catalog, play in the Music app. Not saved.",
      systemImage: "music.note",
      width: 520,
      theme: theme
    )
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    buildContent()
    setActions(
      cancel: .init(title: "Close", style: .secondary) { [weak self] in
        self?.onDismiss()
      },
      confirm: .init(title: "Play", style: .primary, isEnabledInitially: false) { [weak self] in
        self?.playSelection()
      }
    )
    searchField.onCommit = { [weak self] term in
      self?.search(term)
    }
    Task { await self.refreshAuthorization() }
  }

  override func viewDidAppear() {
    super.viewDidAppear()
    searchField.focus()
  }

  private func buildContent() {
    searchField.placeholder = "Search songs"
    searchField.theme = theme
    searchField.translatesAutoresizingMaskIntoConstraints = false

    statusLabel.font = .systemFont(ofSize: 12, weight: .regular)
    statusLabel.textColor = theme.colors.grayText
    statusLabel.maximumNumberOfLines = 3
    statusLabel.translatesAutoresizingMaskIntoConstraints = false

    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("song"))
    column.title = "Song"
    column.resizingMask = .autoresizingMask
    table.addTableColumn(column)
    table.headerView = nil
    table.dataSource = self
    table.delegate = self
    table.rowHeight = 28
    table.allowsEmptySelection = false
    table.allowsMultipleSelection = false
    table.target = self
    table.doubleAction = #selector(playSelection)
    table.style = .plain
    table.backgroundColor = .clear

    scrollView.documentView = table
    scrollView.hasVerticalScroller = true
    scrollView.borderType = .noBorder
    scrollView.drawsBackground = false
    scrollView.translatesAutoresizingMaskIntoConstraints = false
    scrollView.heightAnchor.constraint(equalToConstant: 220).isActive = true

    contentView.addSubview(searchField)
    contentView.addSubview(statusLabel)
    contentView.addSubview(scrollView)

    NSLayoutConstraint.activate([
      searchField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      searchField.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      searchField.topAnchor.constraint(equalTo: contentView.topAnchor),

      statusLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      statusLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      statusLabel.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 8),

      scrollView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      scrollView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      scrollView.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 10),
      scrollView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
    ])
  }

  private func setStatus(_ text: String) {
    statusLabel.stringValue = text
  }

  private func refreshPlayEnabled() {
    confirmButton?.isEnabled = table.selectedRow >= 0 && songs.indices.contains(table.selectedRow)
  }

  private func refreshAuthorization() async {
    let status = await MusicAuthorization.request()
    switch status {
    case .authorized:
      do {
        let subscription = try await MusicSubscription.current
        if subscription.canPlayCatalogContent {
          setStatus("Authorized · Apple Music catalog playback is available.")
        } else {
          setStatus(
            "Authorized · no catalog playback. An Apple Music subscription is required to stream catalog songs."
          )
        }
      } catch {
        if isPrivacyAcknowledgement(error) {
          setStatus(
            "Authorized · open the Music app, sign in to Apple Music, and accept the latest privacy policy. Then search again."
          )
        } else {
          setStatus("Authorized · subscription check failed: \(error.localizedDescription)")
        }
      }
    case .denied:
      setStatus(
        "Denied. Enable Media & Apple Music for Mosaic Debug in System Settings › Privacy & Security."
      )
    case .restricted:
      setStatus("Restricted. This Mac cannot authorize Apple Music.")
    case .notDetermined:
      setStatus("Authorization not determined.")
    @unknown default:
      setStatus("Authorization status: \(status).")
    }
  }

  private func search(_ raw: String) {
    let term = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    searchTask?.cancel()
    guard !term.isEmpty else { return }
    guard MusicAuthorization.currentStatus == .authorized else {
      Task { await refreshAuthorization() }
      return
    }
    setStatus("Searching “\(term)”…")
    searchTask = Task {
      do {
        var request = MusicCatalogSearchRequest(term: term, types: [Song.self])
        request.limit = 20
        let response = try await request.response()
        guard !Task.isCancelled else { return }
        songs = Array(response.songs)
        table.reloadData()
        if songs.isEmpty {
          setStatus("No songs for “\(term)”.")
        } else {
          table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
          setStatus("\(songs.count) songs.")
        }
        refreshPlayEnabled()
      } catch {
        guard !Task.isCancelled else { return }
        songs = []
        table.reloadData()
        refreshPlayEnabled()
        setStatus(searchFailure(error))
      }
    }
  }

  private func isPrivacyAcknowledgement(_ error: Error) -> Bool {
    if let subscriptionError = error as? MusicSubscription.Error,
      subscriptionError == .privacyAcknowledgementRequired
    {
      return true
    }
    let text = error.localizedDescription.lowercased()
    return text.contains("privacy acknowledgement")
  }

  private func searchFailure(_ error: Error) -> String {
    if isPrivacyAcknowledgement(error) {
      return
        "Apple Music needs a privacy acknowledgement. Open the Music app, sign in, accept the policy, then search again."
    }
    let text = String(describing: error)
    if text.contains("401") || text.contains("Unauthorized") {
      return
        "Catalog request returned 401. Confirm MusicKit is ticked on the App ID com.stareraadaspace.mosaic.debug and that Xcode is signed into team J24ZKG6Q2X."
    }
    return "Search failed: \(error.localizedDescription)"
  }

  @objc
  private func playSelection() {
    let row = table.selectedRow
    guard songs.indices.contains(row) else { return }
    let song = songs[row]
    setStatus("Opening “\(song.title)” in Music…")
    Task {
      do {
        let playable = try await resolvedSong(song)
        let outcome = try await playInMusicApp(playable)
        MusicKitSpike.usedMusicApp = true
        setStatus(outcome)
      } catch {
        setStatus(playFailure(error))
      }
    }
  }

  private func resolvedSong(_ song: Song) async throws -> Song {
    var request = MusicCatalogResourceRequest<Song>(matching: \.id, equalTo: song.id)
    request.limit = 1
    let response = try await request.response()
    return response.items.first ?? song
  }

  private func isMusicRunning() -> Bool {
    !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music")
      .isEmpty
  }

  private func playInMusicApp(_ song: Song) async throws -> String {
    guard let songURL = song.url else {
      throw MusicAppPlayError.missingURL
    }
    guard
      let musicURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Music")
    else {
      throw MusicAppPlayError.scriptUnavailable
    }
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = true
    try await NSWorkspace.shared.open(
      [songURL],
      withApplicationAt: musicURL,
      configuration: configuration
    )
    try await Task.sleep(for: .milliseconds(2_400))
    if !isMusicRunning() {
      throw MusicAppPlayError.musicQuit
    }

    NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music")
      .first?
      .activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
    try await Task.sleep(for: .milliseconds(400))
    sendSpaceToMusic()
    try await Task.sleep(for: .milliseconds(900))

    if musicPlayerState()?.hasPrefix("playing") == true {
      return "Playing in Music: “\(song.title)” — \(song.artistName)."
    }
    _ = pressMusicPlayButton()
    try await Task.sleep(for: .milliseconds(700))
    if musicPlayerState()?.hasPrefix("playing") == true {
      return "Playing in Music: “\(song.title)” — \(song.artistName)."
    }
    return
      "Opened “\(song.title)” in Music. Click the play triangle in Music’s bar if you hear nothing."
  }

  private func musicPlayerState() -> String? {
    switch runMusicScript("tell application \"Music\" to get player state as string") {
    case .ok(let value):
      return value?.lowercased()
    case .failed, .scriptUnavailable:
      return nil
    }
  }

  private func sendSpaceToMusic() {
    guard
      let music = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music")
        .first
    else { return }
    let source = CGEventSource(stateID: .combinedSessionState)
    let down = CGEvent(keyboardEventSource: source, virtualKey: 0x31, keyDown: true)
    let up = CGEvent(keyboardEventSource: source, virtualKey: 0x31, keyDown: false)
    down?.postToPid(pid_t(music.processIdentifier))
    up?.postToPid(pid_t(music.processIdentifier))
  }

  private func pressMusicPlayButton() -> Bool {
    let prompt = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
    guard AXIsProcessTrustedWithOptions(prompt) else { return false }
    guard
      let music = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music")
        .first
    else { return false }
    let app = AXUIElementCreateApplication(music.processIdentifier)
    return pressPlayButton(in: app, depth: 0)
  }

  private func pressPlayButton(in element: AXUIElement, depth: Int) -> Bool {
    guard depth < 12 else { return false }
    var roleValue: CFTypeRef?
    if AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleValue)
      == .success,
      let role = roleValue as? String, role == (kAXButtonRole as String)
    {
      let titles = [kAXTitleAttribute, kAXDescriptionAttribute, kAXIdentifierAttribute]
        .compactMap { attribute -> String? in
          var value: CFTypeRef?
          guard
            AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success
          else { return nil }
          return value as? String
        }
        .joined(separator: " ")
        .lowercased()
      if titles.contains("play"), !titles.contains("pause") {
        return AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
      }
    }
    var childrenValue: CFTypeRef?
    guard
      AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &childrenValue)
        == .success,
      let children = childrenValue as? [AXUIElement]
    else { return false }
    return children.contains { pressPlayButton(in: $0, depth: depth + 1) }
  }

  private func runMusicScript(_ source: String) -> MusicScriptResult {
    var errorInfo: NSDictionary?
    guard let script = NSAppleScript(source: source) else {
      return .scriptUnavailable
    }
    let result = script.executeAndReturnError(&errorInfo)
    if let errorInfo {
      return .failed(errorInfo)
    }
    return .ok(result.stringValue)
  }

  fileprivate static func pauseMusicApp() {
    let source = """
      tell application "Music"
        pause
      end tell
      """
    var errorInfo: NSDictionary?
    NSAppleScript(source: source)?.executeAndReturnError(&errorInfo)
  }

  private func playFailure(_ error: Error) -> String {
    if isPrivacyAcknowledgement(error) {
      return "Play failed: accept the Apple Music privacy policy in the Music app, then try again."
    }
    if let musicError = error as? MusicAppPlayError {
      return musicError.localizedDescription
    }
    return "Play failed: \(error.localizedDescription)"
  }

  func numberOfRows(in tableView: NSTableView) -> Int {
    songs.count
  }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int)
    -> NSView?
  {
    let id = NSUserInterfaceItemIdentifier("songCell")
    let cell =
      tableView.makeView(withIdentifier: id, owner: nil) as? NSTableCellView ?? {
        let cell = NSTableCellView()
        cell.identifier = id
        let label = NSTextField(labelWithString: "")
        label.lineBreakMode = .byTruncatingTail
        label.font = .systemFont(ofSize: 13)
        label.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(label)
        cell.textField = label
        NSLayoutConstraint.activate([
          label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
          label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
          label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
      }()
    let song = songs[row]
    cell.textField?.stringValue = "\(song.title)  ·  \(song.artistName)"
    cell.textField?.textColor = theme.colors.text
    return cell
  }

  func tableViewSelectionDidChange(_ notification: Notification) {
    refreshPlayEnabled()
  }
}

private enum MusicScriptResult {
  case ok(String?)
  case scriptUnavailable
  case failed(NSDictionary)
}

private enum MusicAppPlayError: LocalizedError {
  case missingURL
  case scriptUnavailable
  case musicQuit
  case failed(NSDictionary)

  var errorDescription: String? {
    switch self {
    case .missingURL:
      return "Play failed: this catalog song has no Music URL."
    case .scriptUnavailable:
      return "Play failed: Music.app was not found."
    case .musicQuit:
      return "Play failed: Music quit immediately after opening the song."
    case .failed(let info):
      let message =
        info[NSAppleScript.errorMessage] as? String
        ?? String(describing: info)
      return "Play failed in Music: \(message). Allow Mosaic Debug to control Music if asked."
    }
  }
}
#endif
