import AppKit
import MosaicComponents
import MosaicCore

/// Sheet for **Open PR Review…**: PR ref, checkout directory, optional web/agent.
@MainActor
public final class PRReviewEditorViewController: MosaicSheetViewController {
  private let prLabel = NSTextField(labelWithString: "Pull request")
  private let prField = MosaicTextField(frame: .zero)

  private let directoryLabel = NSTextField(labelWithString: "Directory")
  private let directoryField = MosaicTextField(frame: .zero)
  private let browseButton = MosaicButton(title: "Browse", style: .secondary)

  private let webToggle = MosaicCheckbox(frame: .zero)
  private let webLabel = NSTextField(labelWithString: "Open PR page in a web tile")

  private let agentLabel = NSTextField(labelWithString: "Agent tile")
  private let agentPopup = NSPopUpButton(frame: .zero, pullsDown: false)

  private let notice = NSTextField(
    wrappingLabelWithString:
      "Creates a new room with Files, Review note, Tests/Git shells, and triage stickies. Does not post a GitHub review."
  )

  private var isSubmitting = false
  private var noticeIsError = false

  private let onSubmit: (PRReviewDraft) -> Void
  private let onCancelled: () -> Void

  public init(
    theme: MosaicTheme,
    defaultDirectory: String? = nil,
    onSubmit: @escaping (PRReviewDraft) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.onSubmit = onSubmit
    self.onCancelled = onCancel
    super.init(
      title: "Open PR Review",
      subtitle: nil,
      systemImage: "arrow.triangle.branch",
      width: 520,
      theme: theme
    )
    let start = defaultDirectory ?? FileManager.default.homeDirectoryForCurrentUser.path
    directoryField.text = start
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override func viewDidLoad() {
    super.viewDidLoad()

    for label in [prLabel, directoryLabel, webLabel, agentLabel] {
      label.font = .systemFont(ofSize: 12, weight: .medium)
      label.translatesAutoresizingMaskIntoConstraints = false
      contentView.addSubview(label)
    }

    prField.placeholder = "42  ·  owner/repo#42  ·  PR URL"
    directoryField.placeholder = "Checkout path"
    for field in [prField, directoryField] {
      field.theme = theme
      field.translatesAutoresizingMaskIntoConstraints = false
      contentView.addSubview(field)
    }
    prField.onCommit = { [weak self] _ in self?.submit() }

    browseButton.theme = theme
    browseButton.translatesAutoresizingMaskIntoConstraints = false
    browseButton.onActivate = { [weak self] in self?.browse() }
    contentView.addSubview(browseButton)

    webToggle.theme = theme
    webToggle.isOn = true
    webToggle.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(webToggle)
    webLabel.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(webLabel)

    agentPopup.removeAllItems()
    agentPopup.addItem(withTitle: "None")
    for tool in AgentTool.allCases {
      agentPopup.addItem(withTitle: tool.title)
      agentPopup.lastItem?.representedObject = tool.rawValue
    }
    agentPopup.selectItem(at: 0)
    agentPopup.translatesAutoresizingMaskIntoConstraints = false
    agentPopup.controlSize = .regular
    agentPopup.font = .systemFont(ofSize: 13)
    contentView.addSubview(agentPopup)

    notice.font = .systemFont(ofSize: 12, weight: .regular)
    notice.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(notice)

    NSLayoutConstraint.activate([
      prLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      prLabel.topAnchor.constraint(equalTo: contentView.topAnchor),

      prField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      prField.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      prField.topAnchor.constraint(equalTo: prLabel.bottomAnchor, constant: 6),

      directoryLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      directoryLabel.topAnchor.constraint(equalTo: prField.bottomAnchor, constant: 14),

      directoryField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      directoryField.trailingAnchor.constraint(equalTo: browseButton.leadingAnchor, constant: -8),
      directoryField.topAnchor.constraint(equalTo: directoryLabel.bottomAnchor, constant: 6),

      browseButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      browseButton.centerYAnchor.constraint(equalTo: directoryField.centerYAnchor),
      browseButton.widthAnchor.constraint(equalToConstant: 88),

      webToggle.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      webToggle.topAnchor.constraint(equalTo: directoryField.bottomAnchor, constant: 16),

      webLabel.leadingAnchor.constraint(equalTo: webToggle.trailingAnchor, constant: 8),
      webLabel.centerYAnchor.constraint(equalTo: webToggle.centerYAnchor),
      webLabel.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor),

      agentLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      agentLabel.topAnchor.constraint(equalTo: webToggle.bottomAnchor, constant: 14),

      agentPopup.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      agentPopup.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      agentPopup.topAnchor.constraint(equalTo: agentLabel.bottomAnchor, constant: 6),
      agentPopup.heightAnchor.constraint(greaterThanOrEqualToConstant: 28),

      notice.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      notice.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      notice.topAnchor.constraint(equalTo: agentPopup.bottomAnchor, constant: 14),
      notice.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
    ])

    setActions(
      cancel: .init(title: "Cancel", style: .secondary) { [weak self] in
        self?.onCancelled()
      },
      confirm: .init(title: "Open", style: .primary) { [weak self] in
        self?.submit()
      }
    )
    applyTheme()
  }

  public override func viewDidAppear() {
    super.viewDidAppear()
    _ = prField.focus()
  }

  public func presentError(_ message: String) {
    isSubmitting = false
    noticeIsError = true
    notice.stringValue = message
    notice.textColor = theme.colors.danger
    confirmButton?.isEnabled = true
  }

  public func clearError() {
    guard noticeIsError else { return }
    noticeIsError = false
    notice.stringValue =
      "Creates a new room with Files, Review note, Tests/Git shells, and triage stickies. Does not post a GitHub review."
    notice.textColor = theme.colors.grayText
  }

  private func browse() {
    guard let window = view.window else { return }
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.allowsMultipleSelection = false
    panel.canCreateDirectories = false
    panel.prompt = "Choose"
    let current = directoryField.text.trimmingCharacters(in: .whitespacesAndNewlines)
    if !current.isEmpty {
      panel.directoryURL = URL(fileURLWithPath: current)
    }
    panel.beginSheetModal(for: window) { [weak self] response in
      guard response == .OK, let url = panel.url else { return }
      MainActor.assumeIsolated {
        self?.directoryField.text = url.path
      }
    }
  }

  private func submit() {
    guard !isSubmitting else { return }
    clearError()
    let pr = prField.text.trimmingCharacters(in: .whitespacesAndNewlines)
    let directory = directoryField.text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !pr.isEmpty else {
      presentError("Enter a pull request number or URL.")
      return
    }
    guard !directory.isEmpty else {
      presentError("Choose a checkout directory.")
      return
    }
    isSubmitting = true
    confirmButton?.isEnabled = false

    let agent: AgentTool?
    if let raw = agentPopup.selectedItem?.representedObject as? String {
      agent = AgentTool(rawValue: raw)
    } else {
      agent = nil
    }

    onSubmit(
      PRReviewDraft(
        pr: pr,
        directoryPath: directory,
        includeWeb: webToggle.isOn,
        agent: agent
      )
    )
  }
}
