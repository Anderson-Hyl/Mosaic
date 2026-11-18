import AppKit
import MosaicComponents
import MosaicCore

@MainActor
public final class TaskStartViewController: MosaicSheetViewController {
  private let titleField = MosaicTextField(frame: .zero)
  private let goalField = MosaicTextField(frame: .zero)
  private let sessions = NSPopUpButton(frame: .zero, pullsDown: false)
  private let directoryField = MosaicTextField(frame: .zero)
  private let browseButton = MosaicButton(title: "Browse", style: .secondary)
  private let onStartPi: (String, String, String) -> Void
  private let onStartCodex: ((String, String, String) -> Void)?
  private let onStartGrok: ((String, String, String) -> Void)?
  private let onStartClaude: ((String, String, String) -> Void)?
  private let onStartKiro: ((String, String, String) -> Void)?
  private let onStartGeneric: ((String, String, String, String) -> Void)?
  private let commandField = MosaicTextField(frame: .zero)
  private let commandLabel = NSTextField(labelWithString: "Command")
  private let errorLabel = NSTextField(wrappingLabelWithString: "")
  private let owners: [CanvasNode]
  private let onSubmit: (String, String, CanvasNodeID, AgentTileConfiguration) -> Void
  private let onCancelled: () -> Void

  public init(
    theme: MosaicTheme, owners: [CanvasNode], sourceID: CanvasNodeID?,
    workingDirectory: String?, onStartPi: @escaping (String, String, String) -> Void,
    onStartCodex: ((String, String, String) -> Void)? = nil,
    onStartGrok: ((String, String, String) -> Void)? = nil,
    onStartClaude: ((String, String, String) -> Void)? = nil,
    onStartKiro: ((String, String, String) -> Void)? = nil,
    onStartGeneric: ((String, String, String, String) -> Void)? = nil,
    onSubmit: @escaping (String, String, CanvasNodeID, AgentTileConfiguration) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.owners = owners
    self.onStartPi = onStartPi
    self.onStartCodex = onStartCodex
    self.onStartGrok = onStartGrok
    self.onStartClaude = onStartClaude
    self.onStartKiro = onStartKiro
    self.onStartGeneric = onStartGeneric
    self.onSubmit = onSubmit
    self.onCancelled = onCancel
    super.init(
      title: "Start Task", subtitle: sourceID == nil
        ? "Start a conversation from your goal and enter Task. Pi pauses for review when a plan is ready."
        : "Start a conversation from your goal. Pi pauses for review when a plan is ready. Your source terminal is not changed.",
      systemImage: "checklist", width: 480, theme: theme
    )
    directoryField.text = workingDirectory ?? ""
    sessions.addItem(withTitle: "New Pi conversation")
    if onStartCodex != nil { sessions.addItem(withTitle: "New Codex conversation") }
    if onStartGrok != nil { sessions.addItem(withTitle: "New Grok conversation") }
    if onStartClaude != nil { sessions.addItem(withTitle: "New Claude conversation") }
    if onStartKiro != nil { sessions.addItem(withTitle: "New Kiro conversation") }
    if onStartGeneric != nil { sessions.addItem(withTitle: "New conversation in another CLI") }
    sessions.addItems(withTitles: owners.map { owner in
      let id = owner.agentConfiguration?.sessionID?.uuidString.prefix(8) ?? ""
      return "\(owner.title) · \(id)"
    })
    sessions.selectItem(at: 0)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  public override func viewDidLoad() {
    super.viewDidLoad()
    titleField.placeholder = "Task title"
    goalField.placeholder = "Goal and constraints"
    titleField.theme = theme
    goalField.theme = theme
    directoryField.placeholder = "Absolute project folder"
    directoryField.theme = theme
    browseButton.theme = theme
    browseButton.setContentHuggingPriority(.required, for: .horizontal)
    browseButton.setContentCompressionResistancePriority(.required, for: .horizontal)
    browseButton.onActivate = { [weak self] in self?.browse() }
    let directoryRow = NSStackView(views: [directoryField, browseButton])
    directoryRow.orientation = .horizontal
    directoryRow.alignment = .centerY
    directoryRow.spacing = theme.spacingS
    for field in [titleField, goalField, directoryField] {
      field.onChange = { [weak self] _ in self?.refreshConfirm() }
      field.onCommit = { [weak self] _ in self?.submit() }
    }
    commandField.placeholder = "Command, e.g. agy {prompt}"
    commandField.theme = theme
    commandField.onChange = { [weak self] _ in self?.refreshConfirm() }
    commandField.onCommit = { [weak self] _ in self?.submit() }
    commandLabel.font = theme.fontMedium
    commandLabel.textColor = theme.colors.grayText
    sessions.target = self
    sessions.action = #selector(conversationChanged)
    let explanation = NSTextField(wrappingLabelWithString:
      "Uses installed Pi and Plannotator with your existing Pi model authorization. The agent has access to this folder, but creating a Task is not permission to explore or edit it. Start with the discussion in your session. No dependencies are installed. Existing conversations are linked only, without restarting or prompting them.")
    explanation.font = theme.fontRegular
    explanation.textColor = theme.colors.grayText
    errorLabel.font = theme.fontRegular
    errorLabel.textColor = theme.colors.danger
    errorLabel.isHidden = true
    let stack = NSStackView(views: [
      label("Title"), titleField, label("Goal"), goalField,
      label("Conversation"), sessions, commandLabel, commandField, label("Project folder"), directoryRow, explanation, errorLabel,
    ])
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.spacing = 8
    stack.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      stack.topAnchor.constraint(equalTo: contentView.topAnchor),
      stack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
      titleField.widthAnchor.constraint(equalTo: stack.widthAnchor),
      goalField.widthAnchor.constraint(equalTo: stack.widthAnchor),
      sessions.widthAnchor.constraint(equalTo: stack.widthAnchor),
      commandField.widthAnchor.constraint(equalTo: stack.widthAnchor),
      directoryRow.widthAnchor.constraint(equalTo: stack.widthAnchor),
      explanation.widthAnchor.constraint(equalTo: stack.widthAnchor),
      errorLabel.widthAnchor.constraint(equalTo: stack.widthAnchor),
    ])
    setActions(
      cancel: .init(title: "Cancel", style: .secondary) { [weak self] in self?.onCancelled() },
      confirm: .init(title: "Start Task", style: .primary, isEnabledInitially: false) { [weak self] in self?.submit() }
    )
    conversationChanged()
  }

  private var genericIndex: Int? {
    guard onStartGeneric != nil else { return nil }
    return 1 + [onStartCodex != nil, onStartGrok != nil, onStartClaude != nil, onStartKiro != nil].filter { $0 }.count
  }

  @objc private func conversationChanged() {
    let generic = sessions.indexOfSelectedItem == genericIndex
    commandField.isHidden = !generic
    commandLabel.isHidden = !generic
    refreshConfirm()
  }

  public override func viewDidAppear() {
    super.viewDidAppear()
    titleField.focus()
  }

  public func showError(_ message: String?) {
    errorLabel.stringValue = message ?? ""
    errorLabel.isHidden = message == nil
    if message != nil { refreshConfirm() }
  }

  private func label(_ text: String) -> NSTextField {
    let field = NSTextField(labelWithString: text)
    field.font = theme.fontMedium
    field.textColor = theme.colors.grayText
    return field
  }

  private func refreshConfirm() {
    confirmButton?.isEnabled = !directoryField.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && !titleField.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && !goalField.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      && (sessions.indexOfSelectedItem != genericIndex || GenericTaskCommand(commandField.text) != nil)
  }

  private func browse() {
    guard let window = view.window else { return }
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
    panel.beginSheetModal(for: window) { [weak self] response in
      guard response == .OK, let url = panel.url else { return }
      MainActor.assumeIsolated {
        self?.directoryField.text = url.path
        self?.refreshConfirm()
      }
    }
  }

  private func submit() {
    guard confirmButton?.isEnabled == true else { return }
    if sessions.indexOfSelectedItem == 0 {
      confirmButton?.isEnabled = false
      onStartPi(titleField.text, goalField.text, directoryField.text)
      return
    }
    var next = 1
    if let onStartCodex {
      if sessions.indexOfSelectedItem == next {
        confirmButton?.isEnabled = false
        onStartCodex(titleField.text, goalField.text, directoryField.text)
        return
      }
      next += 1
    }
    if let onStartGrok {
      if sessions.indexOfSelectedItem == next {
        confirmButton?.isEnabled = false
        onStartGrok(titleField.text, goalField.text, directoryField.text)
        return
      }
      next += 1
    }
    if let onStartClaude {
      if sessions.indexOfSelectedItem == next {
        confirmButton?.isEnabled = false
        onStartClaude(titleField.text, goalField.text, directoryField.text)
        return
      }
      next += 1
    }
    if let onStartKiro {
      if sessions.indexOfSelectedItem == next {
        confirmButton?.isEnabled = false
        onStartKiro(titleField.text, goalField.text, directoryField.text)
        return
      }
      next += 1
    }
    if let onStartGeneric {
      if sessions.indexOfSelectedItem == next {
        confirmButton?.isEnabled = false
        onStartGeneric(titleField.text, goalField.text, directoryField.text, commandField.text)
        return
      }
      next += 1
    }
    let index = sessions.indexOfSelectedItem - next
    guard owners.indices.contains(index) else { return }
    let owner = owners[index]
    guard let configuration = try? TaskSessionBinding.configuration(for: owner) else { return }
    confirmButton?.isEnabled = false
    onSubmit(titleField.text, goalField.text, owner.id, configuration)
  }
}
