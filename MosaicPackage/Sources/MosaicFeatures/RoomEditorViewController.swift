import AppKit
import MosaicComponents
import MosaicCore

/// What the new-room sheet collects.
public struct RoomDraft: Equatable, Sendable {
  public enum Source: Equatable, Sendable {
    /// A plain project folder.
    case folder(path: String?)
    /// A git worktree cut from an existing repository. Not implemented yet.
    case gitWorktree(repositoryPath: String?, baseBranch: String, worktreeName: String)
  }

  public var name: String
  public var source: Source

  public init(name: String, source: Source) {
    self.name = name
    self.source = source
  }

  /// The folder the room's workspace binds to, once created.
  public var directoryPath: String? {
    switch source {
    case let .folder(path): path
    case let .gitWorktree(repositoryPath, _, _): repositoryPath
    }
  }
}

/// New-room sheet.
///
/// Two source types, matching Campus: a plain folder, or a git worktree cut from
/// a repository. Only **folder** is implemented — the worktree side shows its
/// real fields so the shape is visible, but cannot be submitted yet.
@MainActor
public final class RoomEditorViewController: MosaicSheetViewController {
  private enum SourceKind: Int {
    case folder = 0
    case worktree = 1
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
  private let baseBranchField = MosaicTextField(frame: .zero)
  private let worktreeNameLabel = NSTextField(labelWithString: "Worktree name")
  private let worktreeNameField = MosaicTextField(frame: .zero)
  private let worktreeNotice = NSTextField(
    wrappingLabelWithString: "Git worktree rooms are not available yet."
  )

  private var kind: SourceKind = .folder
  private var folderViews: [NSView] = []
  private var worktreeViews: [NSView] = []

  private let onSubmit: (RoomDraft) -> Void
  private let onCancelled: () -> Void

  public init(
    theme: MosaicTheme,
    defaultDirectory: String? = nil,
    onSubmit: @escaping (RoomDraft) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.onSubmit = onSubmit
    self.onCancelled = onCancel
    super.init(
      title: "New room",
      subtitle: nil,
      systemImage: "square.grid.2x2",
      width: 520,
      theme: theme
    )
    directoryField.text =
      defaultDirectory ?? FileManager.default.homeDirectoryForCurrentUser.path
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
      confirm: .init(title: "Create", style: .primary) { [weak self] in
        self?.submit()
      }
    )
    nameField.onChange = { [weak self] _ in self?.refreshConfirmState() }
    nameField.onCommit = { [weak self] _ in self?.submit() }
    directoryField.onChange = { [weak self] _ in self?.refreshConfirmState() }
    applyKind(.folder)
  }

  public override func viewDidAppear() {
    super.viewDidAppear()
    nameField.focus()
  }

  private func buildContent() {
    for label in [
      typeLabel, nameLabel, directoryLabel, gitFolderLabel, baseBranchLabel, worktreeNameLabel,
    ] {
      label.font = .systemFont(ofSize: 12, weight: .medium)
      label.translatesAutoresizingMaskIntoConstraints = false
      contentView.addSubview(label)
    }

    typeControl.items = [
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
    baseBranchField.text = "Current HEAD"
    worktreeNameField.placeholder = "feature-branch"

    for field in [nameField, directoryField, gitFolderField, baseBranchField, worktreeNameField] {
      field.theme = theme
      field.translatesAutoresizingMaskIntoConstraints = false
      contentView.addSubview(field)
    }
    for button in [browseButton, newFolderButton, gitBrowseButton] {
      button.theme = theme
      button.translatesAutoresizingMaskIntoConstraints = false
      contentView.addSubview(button)
    }
    browseButton.onActivate = { [weak self] in self?.browse(into: self?.directoryField) }
    gitBrowseButton.onActivate = { [weak self] in self?.browse(into: self?.gitFolderField) }
    newFolderButton.onActivate = { [weak self] in self?.createFolder() }

    worktreeNotice.font = .systemFont(ofSize: 12, weight: .regular)
    worktreeNotice.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(worktreeNotice)

    folderViews = [directoryLabel, directoryField, browseButton, newFolderButton]
    worktreeViews = [
      gitFolderLabel, gitFolderField, gitBrowseButton,
      baseBranchLabel, baseBranchField,
      worktreeNameLabel, worktreeNameField,
      worktreeNotice,
    ]

    NSLayoutConstraint.activate([
      typeLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      typeLabel.topAnchor.constraint(equalTo: contentView.topAnchor),

      typeControl.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      typeControl.topAnchor.constraint(equalTo: typeLabel.bottomAnchor, constant: 6),
      typeControl.widthAnchor.constraint(equalToConstant: 260),

      nameLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      nameLabel.topAnchor.constraint(equalTo: typeControl.bottomAnchor, constant: 16),

      nameField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      nameField.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      nameField.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 6),

      // Folder mode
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

      // Worktree mode
      gitFolderLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      gitFolderLabel.topAnchor.constraint(equalTo: nameField.bottomAnchor, constant: 16),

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
      baseBranchField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      baseBranchField.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      baseBranchField.topAnchor.constraint(equalTo: baseBranchLabel.bottomAnchor, constant: 6),

      worktreeNameLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      worktreeNameLabel.topAnchor.constraint(
        equalTo: baseBranchField.bottomAnchor,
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
    ])

    // The content view's height follows whichever mode is showing.
    folderBottom = directoryField.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
    worktreeBottom = worktreeNotice.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)

    applySheetColors()
  }

  private var folderBottom: NSLayoutConstraint?
  private var worktreeBottom: NSLayoutConstraint?

  /// Test/preview hook: shows the worktree fields without a click.
  func selectWorktreeForPreview() {
    applyKind(.worktree)
  }

  private func applyKind(_ kind: SourceKind) {
    self.kind = kind
    typeControl.selectedTag = kind.rawValue

    let showFolder = kind == .folder
    folderViews.forEach { $0.isHidden = !showFolder }
    worktreeViews.forEach { $0.isHidden = showFolder }
    folderBottom?.isActive = showFolder
    worktreeBottom?.isActive = !showFolder

    nameField.placeholder = showFolder ? "Untitled" : "Worktree name"
    refreshConfirmState()
    view.needsLayout = true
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
    worktreeNotice.textColor = theme.colors.danger
    typeControl.theme = theme
    for field in [nameField, directoryField, gitFolderField, baseBranchField, worktreeNameField] {
      field.theme = theme
    }
    for button in [browseButton, newFolderButton, gitBrowseButton] {
      button.theme = theme
    }
  }

  /// Folder rooms need an existing directory; worktree rooms can't be created
  /// at all yet, which the notice explains.
  private func refreshConfirmState() {
    switch kind {
    case .folder:
      let path = directoryField.text.trimmingCharacters(in: .whitespacesAndNewlines)
      var isDirectory: ObjCBool = false
      let ok =
        path.isEmpty
        || (FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
          && isDirectory.boolValue)
      confirmButton?.isEnabled = ok
    case .worktree:
      confirmButton?.isEnabled = false
    }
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
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        self?.directoryField.text = url.path
        self?.refreshConfirmState()
      }
    }
  }

  private func submit() {
    guard confirmButton?.isEnabled ?? false else { return }
    let name = nameField.text.trimmingCharacters(in: .whitespacesAndNewlines)
    switch kind {
    case .folder:
      let path = directoryField.text.trimmingCharacters(in: .whitespacesAndNewlines)
      onSubmit(RoomDraft(name: name, source: .folder(path: path.isEmpty ? nil : path)))
    case .worktree:
      // Unreachable while the notice keeps Create disabled.
      break
    }
  }
}
