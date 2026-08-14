import AppKit
import MosaicComponents
import MosaicCore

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
  private let artworkView = NSImageView(frame: .zero)
  private let soundtrackValue = NSTextField(labelWithString: "")
  private let clearButton = MosaicButton(title: "Clear", style: .secondary)
  private var searchBelowLabel: NSLayoutConstraint?
  private var searchBelowArtwork: NSLayoutConstraint?
  private var artworkTask: Task<Void, Never>?
  private let searchField = MosaicTextField(frame: .zero)
  private let statusLabel = NSTextField(wrappingLabelWithString: "")
  private let scrollView = NSScrollView()
  private let table = NSTableView()

  private var draft: RoomSoundtrack?
  private var songs: [CatalogSongHit] = []
  private var searchTask: Task<Void, Never>?
  private let catalog: MusicCatalogClient
  private let onDraftChange: (RoomSoundtrack?) -> Void
  private let onSubmit: (_ name: String, _ directoryPath: String?, _ soundtrack: RoomSoundtrack?)
    -> Void
  private let onCancelled: () -> Void

  public init(
    theme: MosaicTheme,
    name: String,
    directoryPath: String?,
    soundtrack: RoomSoundtrack?,
    catalog: MusicCatalogClient = .unavailable,
    onDraftChange: @escaping (RoomSoundtrack?) -> Void = { _ in },
    onSubmit: @escaping (_ name: String, _ directoryPath: String?, _ soundtrack: RoomSoundtrack?)
      -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.draft = soundtrack
    self.catalog = catalog
    self.onDraftChange = onDraftChange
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

    artworkView.imageScaling = .scaleProportionallyUpOrDown
    artworkView.wantsLayer = true
    artworkView.layer?.cornerRadius = 6
    artworkView.layer?.masksToBounds = true
    artworkView.translatesAutoresizingMaskIntoConstraints = false

    soundtrackValue.font = .systemFont(ofSize: 13)
    soundtrackValue.lineBreakMode = .byTruncatingTail
    soundtrackValue.translatesAutoresizingMaskIntoConstraints = false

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
    table.rowHeight = 28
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
    scrollView.heightAnchor.constraint(equalToConstant: 148).isActive = true

    contentView.addSubview(nameLabel)
    contentView.addSubview(nameField)
    contentView.addSubview(directoryLabel)
    contentView.addSubview(directoryField)
    contentView.addSubview(browseButton)
    contentView.addSubview(soundtrackLabel)
    contentView.addSubview(artworkView)
    contentView.addSubview(soundtrackValue)
    contentView.addSubview(clearButton)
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

      artworkView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      artworkView.topAnchor.constraint(equalTo: soundtrackLabel.bottomAnchor, constant: 8),
      artworkView.widthAnchor.constraint(equalToConstant: 48),
      artworkView.heightAnchor.constraint(equalToConstant: 48),

      soundtrackValue.leadingAnchor.constraint(equalTo: artworkView.trailingAnchor, constant: 10),
      soundtrackValue.centerYAnchor.constraint(equalTo: artworkView.centerYAnchor),
      soundtrackValue.trailingAnchor.constraint(
        equalTo: clearButton.leadingAnchor,
        constant: -8
      ),

      clearButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      clearButton.centerYAnchor.constraint(equalTo: artworkView.centerYAnchor),

      searchField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      searchField.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

      statusLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      statusLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      statusLabel.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 8),

      scrollView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      scrollView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      scrollView.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 8),
      scrollView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
    ])

    searchBelowLabel = searchField.topAnchor.constraint(
      equalTo: soundtrackLabel.bottomAnchor,
      constant: 8
    )
    searchBelowArtwork = searchField.topAnchor.constraint(
      equalTo: artworkView.bottomAnchor,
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
    artworkView.isHidden = !bound
    soundtrackValue.isHidden = !bound
    clearButton.isHidden = !bound
    if let draft {
      soundtrackValue.stringValue = draft.displayName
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
    artworkView.image = nil
    guard let url else { return }
    artworkTask = Task {
      let data: Data
      do {
        (data, _) = try await URLSession.shared.data(from: url)
      } catch {
        return
      }
      guard !Task.isCancelled, let image = NSImage(data: data) else { return }
      artworkView.image = image
    }
  }

  private func setStatus(_ text: String) {
    statusLabel.stringValue = text
  }

  private func applyDraft(_ next: RoomSoundtrack?) {
    guard draft != next else { return }
    draft = next
    refreshSoundtrack()
    onDraftChange(next)
  }

  private func clearSoundtrack() {
    table.deselectAll(nil)
    applyDraft(nil)
  }

  private func refreshAuthorization() async {
    let status = await catalog.requestAuthorization()
    switch status {
    case .authorized:
      setStatus("Search the catalog, then pick a song.")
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
      setStatus("Apple Music catalog search is unavailable.")
    }
  }

  private func search(_ raw: String) {
    let term = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    searchTask?.cancel()
    guard !term.isEmpty else { return }
    setStatus("Searching “\(term)”…")
    searchTask = Task {
      do {
        let results = try await catalog.searchSongs(term)
        guard !Task.isCancelled else { return }
        songs = results
        table.reloadData()
        if songs.isEmpty {
          setStatus("No songs for “\(term)”.")
        } else {
          setStatus("\(songs.count) songs. Click one to bind it.")
        }
      } catch {
        guard !Task.isCancelled else { return }
        songs = []
        table.reloadData()
        setStatus("Search failed: \(error.localizedDescription)")
      }
    }
  }

  @objc
  private func useSelection() {
    applySelection(table.selectedRow)
  }

  private func applySelection(_ row: Int) {
    guard songs.indices.contains(row) else { return }
    let hit = songs[row]
    Task {
      do {
        let resolved = try await catalog.resolve(hit)
        guard !Task.isCancelled else { return }
        if let soundtrack = resolved.soundtrack() {
          applyDraft(soundtrack)
          setStatus("Bound “\(soundtrack.displayName)”. Save to keep it.")
        } else {
          setStatus("That catalog song has no Music URL.")
        }
      } catch {
        setStatus("Could not resolve that song: \(error.localizedDescription)")
      }
    }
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
    guard confirmButton?.isEnabled ?? false else { return }
    let path = directoryField.text.trimmingCharacters(in: .whitespacesAndNewlines)
    let name = nameField.text.trimmingCharacters(in: .whitespacesAndNewlines)
    onSubmit(name.isEmpty ? "Untitled Room" : name, path.isEmpty ? nil : path, draft)
  }

  public func numberOfRows(in tableView: NSTableView) -> Int {
    songs.count
  }

  public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int)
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
    cell.textField?.stringValue = songs[row].displayName
    cell.textField?.textColor = theme.colors.text
    return cell
  }

  public func tableViewSelectionDidChange(_ notification: Notification) {
    let row = table.selectedRow
    guard row >= 0 else { return }
    applySelection(row)
  }
}
