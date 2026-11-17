import AppKit
import MosaicComponents
import MosaicCore

/// What the Worktree… sheet collects. The feature layer runs `git worktree add`
/// and opens a workspace on the checkout: Files, Git, and an agent or terminal.
public struct WorktreeDraft: Equatable, Sendable {
  public var repositoryPath: String
  public var baseBranch: String
  public var worktreeName: String
  public var agent: AgentTool?

  public init(
    repositoryPath: String,
    baseBranch: String,
    worktreeName: String,
    agent: AgentTool? = nil
  ) {
    self.repositoryPath = repositoryPath
    self.baseBranch = baseBranch
    self.worktreeName = worktreeName
    self.agent = agent
  }
}

/// Where a pending Worktree… sheet will place tiles, and which folder to
/// start the git-folder field from.
public struct WorktreeSheetTarget: Equatable, Sendable {
  public var placement: CanvasPoint
  public var defaultDirectory: String?

  public init(placement: CanvasPoint, defaultDirectory: String? = nil) {
    self.placement = placement
    self.defaultDirectory = defaultDirectory
  }
}

/// One-shot create: cut a worktree, then open Files, Git, and a shell in it.
///
/// The checkout is a workspace so the agent or terminal starts in that folder.
/// Files and Git pin the same path, in case a tile is later dragged out.
@MainActor
public final class WorktreeSheetViewController: MosaicSheetViewController {
  private let gitFolderLabel = NSTextField(labelWithString: "Git folder")
  private let gitFolderField = MosaicTextField(frame: .zero)
  private let gitBrowseButton = MosaicButton(title: "Browse", style: .secondary)
  private let baseBranchLabel = NSTextField(labelWithString: "Base branch")
  private let baseBranchPopup = NSPopUpButton(frame: .zero, pullsDown: false)
  private let worktreeNameLabel = NSTextField(labelWithString: "Worktree name")
  private let worktreeNameField = MosaicTextField(frame: .zero)
  private let agentLabel = NSTextField(labelWithString: "Agent tile")
  private let agentPopup = NSPopUpButton(frame: .zero, pullsDown: false)
  private let worktreeNotice = NSTextField(
    wrappingLabelWithString:
      "Creates a sibling folder <repo>-<name> with a new branch of the same name."
  )

  private var isSubmitting = false
  private var worktreeNoticeIsError = false

  private let onSubmit: (WorktreeDraft) -> Void
  private let onCancelled: () -> Void

  public init(
    theme: MosaicTheme,
    defaultDirectory: String? = nil,
    onSubmit: @escaping (WorktreeDraft) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.onSubmit = onSubmit
    self.onCancelled = onCancel
    super.init(
      title: "New worktree",
      subtitle: "Opens Files, Git, and an agent or terminal in the new checkout.",
      systemImage: "arrow.triangle.branch",
      width: 520,
      theme: theme
    )
    let start = defaultDirectory ?? FileManager.default.homeDirectoryForCurrentUser.path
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
      confirm: .init(title: "Create", style: .primary) { [weak self] in
        self?.submit()
      }
    )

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
    reloadBaseBranches()
    refreshConfirmState()
  }

  public override func viewDidAppear() {
    super.viewDidAppear()
    worktreeNameField.focus()
  }

  /// Surfaces a failure from the feature layer when create did not dismiss the sheet.
  public func presentWorktreeError(_ message: String) {
    isSubmitting = false
    showWorktreeError(message)
    refreshConfirmState()
  }

  public override func applyTheme() {
    super.applyTheme()
    guard isViewLoaded else { return }
    applySheetColors()
  }

  private func buildContent() {
    for label in [gitFolderLabel, baseBranchLabel, worktreeNameLabel, agentLabel] {
      label.font = .systemFont(ofSize: 12, weight: .medium)
      label.translatesAutoresizingMaskIntoConstraints = false
      contentView.addSubview(label)
    }

    gitFolderField.placeholder = "/Users/you/projects/foo"
    worktreeNameField.placeholder = "feature-branch"
    for field in [gitFolderField, worktreeNameField] {
      field.theme = theme
      field.translatesAutoresizingMaskIntoConstraints = false
      contentView.addSubview(field)
    }

    gitBrowseButton.theme = theme
    gitBrowseButton.translatesAutoresizingMaskIntoConstraints = false
    gitBrowseButton.onActivate = { [weak self] in self?.browse() }
    contentView.addSubview(gitBrowseButton)

    baseBranchPopup.translatesAutoresizingMaskIntoConstraints = false
    baseBranchPopup.controlSize = .regular
    baseBranchPopup.font = .systemFont(ofSize: 13)
    contentView.addSubview(baseBranchPopup)

    agentPopup.removeAllItems()
    agentPopup.addItem(withTitle: "None")
    for tool in AgentTool.tileChoices {
      agentPopup.addItem(withTitle: tool.title)
      agentPopup.lastItem?.representedObject = tool.rawValue
    }
    agentPopup.selectItem(at: 0)
    agentPopup.translatesAutoresizingMaskIntoConstraints = false
    agentPopup.controlSize = .regular
    agentPopup.font = .systemFont(ofSize: 13)
    contentView.addSubview(agentPopup)

    worktreeNotice.font = .systemFont(ofSize: 12, weight: .regular)
    worktreeNotice.maximumNumberOfLines = 0
    worktreeNotice.preferredMaxLayoutWidth = 480
    worktreeNotice.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(worktreeNotice)

    NSLayoutConstraint.activate([
      gitFolderLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      gitFolderLabel.topAnchor.constraint(equalTo: contentView.topAnchor),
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

      agentLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      agentLabel.topAnchor.constraint(equalTo: worktreeNameField.bottomAnchor, constant: 16),
      agentPopup.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      agentPopup.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      agentPopup.topAnchor.constraint(equalTo: agentLabel.bottomAnchor, constant: 6),
      agentPopup.heightAnchor.constraint(greaterThanOrEqualToConstant: 28),

      worktreeNotice.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      worktreeNotice.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      worktreeNotice.topAnchor.constraint(equalTo: agentPopup.bottomAnchor, constant: 12),
      worktreeNotice.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
    ])

    applySheetColors()
  }

  private func applySheetColors() {
    for label in [gitFolderLabel, baseBranchLabel, worktreeNameLabel, agentLabel] {
      label.textColor = theme.colors.grayText
    }
    worktreeNotice.textColor =
      worktreeNoticeIsError ? theme.colors.danger : theme.colors.grayText
    gitFolderField.theme = theme
    worktreeNameField.theme = theme
    gitBrowseButton.theme = theme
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

  private var selectedAgent: AgentTool? {
    guard let raw = agentPopup.selectedItem?.representedObject as? String else {
      return nil
    }
    return AgentTool(rawValue: raw)
  }

  private func refreshConfirmState() {
    confirmButton?.title = isSubmitting ? "Creating…" : "Create"
    if isSubmitting {
      confirmButton?.isEnabled = false
      return
    }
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

  private func browse() {
    guard let window = view.window else { return }
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.allowsMultipleSelection = false
    panel.canCreateDirectories = true
    panel.prompt = "Choose"
    let current = gitFolderField.text.trimmingCharacters(in: .whitespacesAndNewlines)
    if !current.isEmpty {
      panel.directoryURL = URL(fileURLWithPath: current)
    }
    panel.beginSheetModal(for: window) { [weak self] response in
      guard response == .OK, let url = panel.url else { return }
      MainActor.assumeIsolated {
        self?.gitFolderField.text = url.path
        self?.clearWorktreeError()
        self?.reloadBaseBranches()
        self?.refreshConfirmState()
      }
    }
  }

  private func submit() {
    guard confirmButton?.isEnabled ?? false, !isSubmitting else { return }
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
      WorktreeDraft(
        repositoryPath: repo,
        baseBranch: selectedBaseBranch,
        worktreeName: worktreeName,
        agent: selectedAgent
      )
    )
  }
}
