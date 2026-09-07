import AppKit
import MosaicComponents
import MosaicCore

/// What the workspace sheet collects.
public struct WorkspaceDraft: Equatable, Sendable {
  public enum Source: Equatable, Sendable {
    case empty
    /// Bind an existing folder.
    case folder(path: String?)
    /// Run `git worktree add`, then bind the new checkout.
    case gitWorktree(repositoryPath: String, baseBranch: String, worktreeName: String)
  }

  public var name: String
  public var source: Source
  /// Create a room bound to the path instead of a workspace in the current one.
  public var opensAsNewRoom: Bool

  public init(name: String, source: Source, opensAsNewRoom: Bool) {
    self.name = name
    self.source = source
    self.opensAsNewRoom = opensAsNewRoom
  }

  /// Folder-only convenience used by tests and simple callers.
  public init(name: String, directoryPath: String?, opensAsNewRoom: Bool) {
    self.name = name
    self.source = .folder(path: directoryPath)
    self.opensAsNewRoom = opensAsNewRoom
  }

  /// Directory for a folder source. For worktree, the *repository* input path
  /// (the feature layer resolves the sibling checkout when creating).
  public var directoryPath: String? {
    switch source {
    case .empty: nil
    case let .folder(path): path
    case let .gitWorktree(repositoryPath, _, _): repositoryPath
    }
  }
}

/// New-workspace sheet: a plain folder, or a new git worktree area (Campus-style).
///
/// Worktree create runs `git worktree add` then either places a workspace on the
/// current canvas or opens a room bound to the new checkout (`Open as new room`).
@MainActor
public final class WorkspaceEditorViewController: MosaicSheetViewController {
  private enum SourceKind: Int {
    case folder = 0
    case worktree = 1
    case empty = 2
  }

  private let typeLabel = NSTextField(labelWithString: "Type")
  private let typeControl = MosaicSegmentedControl(frame: .zero)

  private let nameLabel = NSTextField(labelWithString: "Name")
  private let nameField = MosaicTextField(frame: .zero)

  // Folder mode
  private let directoryLabel = NSTextField(labelWithString: "Directory")
  private let directoryField = MosaicTextField(frame: .zero)
  private let browseButton = MosaicButton(title: "Browse", style: .secondary)
  private let newFolderButton = MosaicButton(title: "New folder", style: .secondary)

  // Worktree mode
  private let gitFolderLabel = NSTextField(labelWithString: "Git folder")
  private let gitFolderField = MosaicTextField(frame: .zero)
  private let gitBrowseButton = MosaicButton(title: "Browse", style: .secondary)
  private let baseBranchLabel = NSTextField(labelWithString: "Base branch")
  private let baseBranchPopup = NSPopUpButton(frame: .zero, pullsDown: false)
  private let worktreeNameLabel = NSTextField(labelWithString: "Worktree name")
  private let worktreeNameField = MosaicTextField(frame: .zero)
  private let worktreeNotice = NSTextField(
    wrappingLabelWithString:
      "Creates a sibling folder <repo>-<name> with a new branch of the same name."
  )

  private let roomToggle = MosaicCheckbox(frame: .zero)
  private let roomOptionBox = NSView(frame: .zero)
  private let roomOptionTitle = NSTextField(labelWithString: "Open as new room")
  private let roomOptionDetail = NSTextField(wrappingLabelWithString: "")
  private let roomOptionIcon = NSImageView(frame: .zero)

  private var kind: SourceKind = .folder
  private var folderViews: [NSView] = []
  private var worktreeViews: [NSView] = []
  private var isSubmitting = false
  private var worktreeNoticeIsError = false

  private var folderBottom: NSLayoutConstraint?
  private var worktreeBottom: NSLayoutConstraint?
  private var emptyBottom: NSLayoutConstraint?

  private let onSubmit: (WorkspaceDraft) -> Void
  private let onCancelled: () -> Void
  private let allowsOpenAsNewRoom: Bool
  private let transferSummary: String?
  private let transferNotice = NSTextField(wrappingLabelWithString: "")

  public init(
    theme: MosaicTheme,
    defaultDirectory: String? = nil,
    allowsOpenAsNewRoom: Bool = true,
    transferSummary: String? = nil,
    onSubmit: @escaping (WorkspaceDraft) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.onSubmit = onSubmit
    self.onCancelled = onCancel
    self.allowsOpenAsNewRoom = allowsOpenAsNewRoom
    self.transferSummary = transferSummary
    super.init(
      title: "New workspace",
      subtitle: "Tiles inside a workspace inherit its project folder.",
      systemImage: "plus.square",
      width: 520,
      theme: theme
    )
    let start = defaultDirectory ?? FileManager.default.homeDirectoryForCurrentUser.path
    directoryField.text = start
    gitFolderField.text = start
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
      confirm: .init(title: transferSummary == nil ? "Create" : "Create and Move", style: .primary) { [weak self] in
        self?.submit()
      }
    )

    nameField.onChange = { [weak self] _ in self?.refreshConfirmState() }
    nameField.onCommit = { [weak self] _ in self?.submit() }
    directoryField.onChange = { [weak self] _ in self?.refreshConfirmState() }
    gitFolderField.onChange = { [weak self] _ in
      self?.clearWorktreeError()
      self?.reloadBaseBranches()
      self?.refreshConfirmState()
    }
    worktreeNameField.onChange = { [weak self] _ in
      self?.clearWorktreeError()
      self?.refreshConfirmState()
    }
    worktreeNameField.onCommit = { [weak self] _ in self?.submit() }
    applyKind(.folder)
    reloadBaseBranches()
    roomOptionBox.isHidden = !allowsOpenAsNewRoom
  }

  public override func viewDidAppear() {
    super.viewDidAppear()
    if kind != .worktree {
      nameField.focus()
    } else {
      worktreeNameField.focus()
    }
  }

  /// Test/preview hook: shows the worktree fields without a click.
  func selectWorktreeForPreview() {
    applyKind(.worktree)
  }

  func selectEmptyForPreview() {
    applyKind(.empty)
  }

  /// Surfaces a failure from the feature layer when create did not dismiss the sheet.
  public func presentWorktreeError(_ message: String) {
    isSubmitting = false
    if let transferSummary {
      transferNotice.stringValue = message + "\n\n" + transferSummary
      transferNotice.textColor = theme.colors.danger
    }
    showWorktreeError(message)
    refreshConfirmState()
  }

  private func buildContent() {
    var typeTop = contentView.topAnchor
    if let transferSummary {
      let scroll = NSScrollView()
      scroll.translatesAutoresizingMaskIntoConstraints = false
      scroll.drawsBackground = false
      scroll.hasVerticalScroller = true
      scroll.autohidesScrollers = true
      transferNotice.stringValue = transferSummary
      transferNotice.font = .systemFont(ofSize: 13)
      transferNotice.textColor = theme.colors.grayText
      transferNotice.isSelectable = true
      transferNotice.translatesAutoresizingMaskIntoConstraints = false
      scroll.documentView = transferNotice
      contentView.addSubview(scroll)
      NSLayoutConstraint.activate([
        scroll.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
        scroll.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
        scroll.topAnchor.constraint(equalTo: contentView.topAnchor),
        scroll.heightAnchor.constraint(equalToConstant: 112),
        transferNotice.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
        transferNotice.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
        transferNotice.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
      ])
      typeTop = scroll.bottomAnchor
    }
    for label in [
      typeLabel, nameLabel, directoryLabel, gitFolderLabel, baseBranchLabel, worktreeNameLabel,
    ] {
      label.font = .systemFont(ofSize: 12, weight: .medium)
      label.translatesAutoresizingMaskIntoConstraints = false
      contentView.addSubview(label)
    }

    typeControl.items = [
      MosaicSegmentItem(title: "Empty", systemImage: "square.dashed", tag: SourceKind.empty.rawValue),
      MosaicSegmentItem(title: "Folder", systemImage: "folder", tag: SourceKind.folder.rawValue),
      MosaicSegmentItem(
        title: "Git worktree",
        systemImage: "arrow.triangle.branch",
        tag: SourceKind.worktree.rawValue
      ),
    ]
    typeControl.onSelectionChange = { [weak self] tag in
      self?.applyKind(SourceKind(rawValue: tag) ?? .folder)
    }
    typeControl.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(typeControl)

    nameField.placeholder = "Untitled"
    gitFolderField.placeholder = "/Users/you/projects/foo"
    worktreeNameField.placeholder = "feature-branch"

    for field in [nameField, directoryField, gitFolderField, worktreeNameField] {
      field.theme = theme
      field.translatesAutoresizingMaskIntoConstraints = false
      contentView.addSubview(field)
    }
    baseBranchPopup.translatesAutoresizingMaskIntoConstraints = false
    baseBranchPopup.controlSize = .regular
    baseBranchPopup.font = .systemFont(ofSize: 13)
    contentView.addSubview(baseBranchPopup)

    for button in [browseButton, newFolderButton, gitBrowseButton] {
      button.theme = theme
      button.translatesAutoresizingMaskIntoConstraints = false
      contentView.addSubview(button)
    }
    browseButton.onActivate = { [weak self] in self?.browse(into: self?.directoryField) }
    gitBrowseButton.onActivate = { [weak self] in self?.browse(into: self?.gitFolderField) }
    newFolderButton.onActivate = { [weak self] in self?.createFolder() }

    worktreeNotice.font = .systemFont(ofSize: 12, weight: .regular)
    worktreeNotice.maximumNumberOfLines = 0
    worktreeNotice.preferredMaxLayoutWidth = 480
    worktreeNotice.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(worktreeNotice)

    roomOptionBox.wantsLayer = true
    roomOptionBox.translatesAutoresizingMaskIntoConstraints = false

    roomOptionIcon.image = NSImage(
      systemSymbolName: "square.grid.2x2",
      accessibilityDescription: nil
    )
    roomOptionIcon.symbolConfiguration = .init(pointSize: 15, weight: .regular)
    roomOptionIcon.translatesAutoresizingMaskIntoConstraints = false

    roomOptionTitle.font = .systemFont(ofSize: 13, weight: .medium)
    roomOptionTitle.translatesAutoresizingMaskIntoConstraints = false
    roomOptionDetail.font = .systemFont(ofSize: 12, weight: .regular)
    roomOptionDetail.translatesAutoresizingMaskIntoConstraints = false

    roomToggle.theme = theme
    roomToggle.translatesAutoresizingMaskIntoConstraints = false
    roomToggle.setAccessibilityLabel("Open as new room")

    roomOptionBox.addSubview(roomOptionIcon)
    roomOptionBox.addSubview(roomOptionTitle)
    roomOptionBox.addSubview(roomOptionDetail)
    roomOptionBox.addSubview(roomToggle)
    contentView.addSubview(roomOptionBox)

    folderViews = [
      nameLabel, nameField,
      directoryLabel, directoryField, browseButton, newFolderButton,
    ]
    worktreeViews = [
      gitFolderLabel, gitFolderField, gitBrowseButton,
      baseBranchLabel, baseBranchPopup,
      worktreeNameLabel, worktreeNameField,
      worktreeNotice,
    ]

    NSLayoutConstraint.activate([
      typeLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      typeLabel.topAnchor.constraint(equalTo: typeTop, constant: transferSummary == nil ? 0 : 12),

      typeControl.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      typeControl.topAnchor.constraint(equalTo: typeLabel.bottomAnchor, constant: 6),
      typeControl.widthAnchor.constraint(equalToConstant: 280),

      // Folder: name + directory
      nameLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      nameLabel.topAnchor.constraint(equalTo: typeControl.bottomAnchor, constant: 16),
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
      browseButton.trailingAnchor.constraint(
        equalTo: newFolderButton.leadingAnchor,
        constant: -8
      ),
      newFolderButton.centerYAnchor.constraint(equalTo: directoryField.centerYAnchor),
      newFolderButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

      // Worktree fields share the top anchor under the type control
      gitFolderLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      gitFolderLabel.topAnchor.constraint(equalTo: typeControl.bottomAnchor, constant: 16),
      gitFolderField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      gitFolderField.topAnchor.constraint(equalTo: gitFolderLabel.bottomAnchor, constant: 6),
      gitFolderField.trailingAnchor.constraint(
        equalTo: gitBrowseButton.leadingAnchor,
        constant: -8
      ),
      gitBrowseButton.centerYAnchor.constraint(equalTo: gitFolderField.centerYAnchor),
      gitBrowseButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

      baseBranchLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      baseBranchLabel.topAnchor.constraint(equalTo: gitFolderField.bottomAnchor, constant: 16),
      baseBranchPopup.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      baseBranchPopup.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      baseBranchPopup.topAnchor.constraint(equalTo: baseBranchLabel.bottomAnchor, constant: 6),
      baseBranchPopup.heightAnchor.constraint(greaterThanOrEqualToConstant: 28),

      worktreeNameLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      worktreeNameLabel.topAnchor.constraint(
        equalTo: baseBranchPopup.bottomAnchor,
        constant: 16
      ),
      worktreeNameField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      worktreeNameField.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      worktreeNameField.topAnchor.constraint(
        equalTo: worktreeNameLabel.bottomAnchor,
        constant: 6
      ),

      worktreeNotice.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      worktreeNotice.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      worktreeNotice.topAnchor.constraint(
        equalTo: worktreeNameField.bottomAnchor,
        constant: 12
      ),

      roomOptionBox.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      roomOptionBox.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

      roomOptionIcon.leadingAnchor.constraint(equalTo: roomOptionBox.leadingAnchor, constant: 14),
      roomOptionIcon.topAnchor.constraint(equalTo: roomOptionTitle.topAnchor),
      roomOptionIcon.widthAnchor.constraint(equalToConstant: 20),
      roomOptionIcon.heightAnchor.constraint(equalToConstant: 20),

      roomOptionTitle.leadingAnchor.constraint(
        equalTo: roomOptionIcon.trailingAnchor,
        constant: 10
      ),
      roomOptionTitle.topAnchor.constraint(equalTo: roomOptionBox.topAnchor, constant: 14),
      roomOptionTitle.trailingAnchor.constraint(
        lessThanOrEqualTo: roomToggle.leadingAnchor,
        constant: -12
      ),

      roomOptionDetail.leadingAnchor.constraint(equalTo: roomOptionTitle.leadingAnchor),
      roomOptionDetail.topAnchor.constraint(equalTo: roomOptionTitle.bottomAnchor, constant: 2),
      roomOptionDetail.trailingAnchor.constraint(
        equalTo: roomToggle.leadingAnchor,
        constant: -12
      ),
      roomOptionDetail.bottomAnchor.constraint(
        equalTo: roomOptionBox.bottomAnchor,
        constant: -14
      ),

      roomToggle.trailingAnchor.constraint(equalTo: roomOptionBox.trailingAnchor, constant: -14),
      roomToggle.centerYAnchor.constraint(equalTo: roomOptionBox.centerYAnchor),
    ])

    folderBottom = roomOptionBox.topAnchor.constraint(
      equalTo: directoryField.bottomAnchor,
      constant: 16
    )
    worktreeBottom = roomOptionBox.topAnchor.constraint(
      equalTo: worktreeNotice.bottomAnchor,
      constant: 16
    )
    emptyBottom = roomOptionBox.topAnchor.constraint(equalTo: nameField.bottomAnchor, constant: 16)
    roomOptionBox.bottomAnchor.constraint(equalTo: contentView.bottomAnchor).isActive = true

    applySheetColors()
  }

  private func applyKind(_ kind: SourceKind) {
    self.kind = kind
    typeControl.selectedTag = kind.rawValue

    let showFolder = kind == .folder
    folderViews.forEach { $0.isHidden = !showFolder }
    worktreeViews.forEach { $0.isHidden = kind != .worktree }
    nameLabel.isHidden = kind == .worktree
    nameField.isHidden = kind == .worktree
    emptyBottom?.isActive = false
    folderBottom?.isActive = showFolder
    worktreeBottom?.isActive = kind == .worktree
    emptyBottom?.isActive = kind == .empty
    roomToggle.isHidden = kind == .empty
    roomOptionTitle.stringValue = kind == .empty ? "No directory binding" : "Open as new room"

    // Title / subtitle / room copy track Campus wording for the worktree path.
    if kind == .empty {
      roomOptionDetail.stringValue = "Tiles can use their own directory or inherit the room default. No folder or Git worktree is created."
    } else if showFolder {
      // MosaicSheetViewController title is fixed at init; labels on fields carry meaning.
      roomOptionDetail.stringValue =
        "Create a room bound to this folder instead of adding a workspace to the current one."
    } else {
      roomOptionDetail.stringValue =
        "Create a room bound to this worktree instead of placing an area on this canvas."
      clearWorktreeError()
      reloadBaseBranches()
    }
    isSubmitting = false
    refreshConfirmState()
    view.needsLayout = true
  }

  private func reloadBaseBranches() {
    let previous = baseBranchPopup.titleOfSelectedItem
    let repo = gitFolderField.text.trimmingCharacters(in: .whitespacesAndNewlines)
    let branches = GitWorktree.listBaseBranches(repositoryPath: repo)
    baseBranchPopup.removeAllItems()
    baseBranchPopup.addItems(withTitles: branches)
    if let previous, branches.contains(previous) {
      baseBranchPopup.selectItem(withTitle: previous)
    } else {
      baseBranchPopup.selectItem(at: 0)
    }
  }

  private var selectedBaseBranch: String {
    let title = baseBranchPopup.titleOfSelectedItem ?? GitWorktree.currentHEADTitle
    if title == GitWorktree.currentHEADTitle { return "" }
    return title
  }

  public override func applyTheme() {
    super.applyTheme()
    guard isViewLoaded else { return }
    applySheetColors()
  }

  private func applySheetColors() {
    for label in [
      typeLabel, nameLabel, directoryLabel, gitFolderLabel, baseBranchLabel, worktreeNameLabel,
    ] {
      label.textColor = theme.colors.grayText
    }
    worktreeNotice.textColor =
      worktreeNoticeIsError ? theme.colors.danger : theme.colors.grayText
    roomOptionTitle.textColor = theme.colors.text
    roomOptionDetail.textColor = theme.colors.grayText
    roomOptionIcon.contentTintColor = theme.colors.grayText
    typeControl.theme = theme
    for field in [nameField, directoryField, gitFolderField, worktreeNameField] {
      field.theme = theme
    }
    for button in [browseButton, newFolderButton, gitBrowseButton] {
      button.theme = theme
    }
    roomToggle.theme = theme

    roomOptionBox.withEffectiveAppearance {
      roomOptionBox.layer?.cornerRadius = theme.cornerRadiusSmall
      roomOptionBox.layer?.backgroundColor = theme.colors.controlTrack.cgColor
      roomOptionBox.layer?.borderWidth = 1
      roomOptionBox.layer?.borderColor = theme.colors.subtleBorder.cgColor
    }
  }

  private func refreshConfirmState() {
    confirmButton?.title = isSubmitting ? "Creating…" : "Create"
    if isSubmitting {
      confirmButton?.isEnabled = false
      return
    }
    switch kind {
    case .empty:
      confirmButton?.isEnabled = true
    case .folder:
      let path = directoryField.text.trimmingCharacters(in: .whitespacesAndNewlines)
      var isDirectory: ObjCBool = false
      let ok =
        path.isEmpty
        || (FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
          && isDirectory.boolValue)
      confirmButton?.isEnabled = ok
    case .worktree:
      let repo = gitFolderField.text.trimmingCharacters(in: .whitespacesAndNewlines)
      let name = worktreeNameField.text.trimmingCharacters(in: .whitespacesAndNewlines)
      var isDirectory: ObjCBool = false
      let repoOK =
        !repo.isEmpty
        && FileManager.default.fileExists(atPath: repo, isDirectory: &isDirectory)
        && isDirectory.boolValue
      let nameOK = !GitWorktree.sanitizeName(name).isEmpty
      confirmButton?.isEnabled = repoOK && nameOK
    }
  }

  private func clearWorktreeError() {
    worktreeNoticeIsError = false
    worktreeNotice.stringValue =
      "Creates a sibling folder <repo>-<name> with a new branch of the same name."
    worktreeNotice.textColor = theme.colors.grayText
  }

  private func showWorktreeError(_ message: String) {
    worktreeNoticeIsError = true
    worktreeNotice.stringValue = message
    worktreeNotice.textColor = theme.colors.danger
    worktreeNotice.invalidateIntrinsicContentSize()
    view.needsLayout = true
  }

  private func browse(into field: MosaicTextField?) {
    guard let field, let window = view.window else { return }
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.canCreateDirectories = true
    panel.prompt = "Choose"
    let current = field.text.trimmingCharacters(in: .whitespacesAndNewlines)
    if !current.isEmpty {
      panel.directoryURL = URL(fileURLWithPath: current)
    }
    panel.beginSheetModal(for: window) { [weak self] response in
      guard response == .OK, let url = panel.url else { return }
      MainActor.assumeIsolated {
        field.text = url.path
        self?.clearWorktreeError()
        if field === self?.gitFolderField {
          self?.reloadBaseBranches()
        }
        self?.refreshConfirmState()
      }
    }
  }

  private func createFolder() {
    guard let window = view.window else { return }
    let panel = NSSavePanel()
    panel.canCreateDirectories = true
    panel.prompt = "Create"
    panel.nameFieldStringValue = nameField.text.isEmpty ? "New Folder" : nameField.text
    let current = directoryField.text.trimmingCharacters(in: .whitespacesAndNewlines)
    if !current.isEmpty {
      panel.directoryURL = URL(fileURLWithPath: current)
    }
    panel.beginSheetModal(for: window) { [weak self] response in
      guard response == .OK, let url = panel.url else { return }
      MainActor.assumeIsolated {
        try? FileManager.default.createDirectory(
          at: url,
          withIntermediateDirectories: true
        )
        self?.directoryField.text = url.path
        self?.refreshConfirmState()
      }
    }
  }

  private func submit() {
    guard confirmButton?.isEnabled ?? false, !isSubmitting else { return }
    switch kind {
    case .empty:
      onSubmit(WorkspaceDraft(name: nameField.text.trimmingCharacters(in: .whitespacesAndNewlines),
        source: .empty, opensAsNewRoom: false))
    case .folder:
      let path = directoryField.text.trimmingCharacters(in: .whitespacesAndNewlines)
      onSubmit(
        WorkspaceDraft(
          name: nameField.text.trimmingCharacters(in: .whitespacesAndNewlines),
          source: .folder(path: path.isEmpty ? nil : path),
          opensAsNewRoom: allowsOpenAsNewRoom && roomToggle.isOn
        )
      )
    case .worktree:
      let repo = gitFolderField.text.trimmingCharacters(in: .whitespacesAndNewlines)
      let worktreeName = worktreeNameField.text.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !repo.isEmpty, !GitWorktree.sanitizeName(worktreeName).isEmpty else { return }
      do {
        try GitWorktree.preflight(
          repositoryPath: repo,
          worktreeName: worktreeName,
          baseBranch: selectedBaseBranch
        )
      } catch {
        presentWorktreeError(GitWorktree.Failure.message(from: error))
        return
      }
      clearWorktreeError()
      isSubmitting = true
      refreshConfirmState()
      onSubmit(
        WorkspaceDraft(
          name: worktreeName,
          source: .gitWorktree(
            repositoryPath: repo,
            baseBranch: selectedBaseBranch,
            worktreeName: worktreeName
          ),
          opensAsNewRoom: allowsOpenAsNewRoom && roomToggle.isOn
        )
      )
    }
  }
}
