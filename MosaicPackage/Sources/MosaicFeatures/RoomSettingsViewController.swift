import AppKit
import MosaicComponents
import MosaicCore

@MainActor
public final class RoomSettingsViewController: MosaicSheetViewController {
  private let nameField = MosaicTextField(frame: .zero)
  private let directoryField = MosaicTextField(frame: .zero)
  private let browseButton = MosaicButton(title: "Browse", style: .secondary)
  private let nameLabel = NSTextField(labelWithString: "Name")
  private let directoryLabel = NSTextField(labelWithString: "Directory")

  private let noteLabel = NSTextField(wrappingLabelWithString: "")
  private let isLobby: Bool
  private let onSubmit: (_ name: String, _ directoryPath: String?) -> Void
  private let onCancelled: () -> Void

  public init(
    theme: MosaicTheme,
    name: String,
    directoryPath: String?,
    isLobby: Bool = false,
    onSubmit: @escaping (_ name: String, _ directoryPath: String?) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.isLobby = isLobby
    self.onSubmit = onSubmit
    self.onCancelled = onCancel
    super.init(
      title: isLobby ? "Lobby" : "Room",
      subtitle: isLobby
        ? "Name and folder stay with the lobby."
        : "Tiles outside every workspace inherit the room's folder.",
      systemImage: isLobby ? "house.fill" : "square.grid.2x2",
      width: 480,
      theme: theme
    )
    nameField.text = name
    directoryField.text = directoryPath ?? ""
    noteLabel.stringValue =
      "The lobby is the starting ground. Its name and folder cannot be changed."
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override func viewDidLoad() {
    super.viewDidLoad()
    buildContent()

    if isLobby {
      setActions(
        cancel: .init(title: "Done", style: .primary) { [weak self] in
          self?.onCancelled()
        }
      )
    } else {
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
      refreshConfirmState()
    }
  }

  public override func viewDidAppear() {
    super.viewDidAppear()
    guard !isLobby else { return }
    nameField.focus()
  }

  var showsNameAndDirectoryForTesting: Bool { !isLobby }

  private func buildContent() {
    if isLobby {
      noteLabel.font = .systemFont(ofSize: 12, weight: .regular)
      noteLabel.translatesAutoresizingMaskIntoConstraints = false
      contentView.addSubview(noteLabel)
      NSLayoutConstraint.activate([
        noteLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
        noteLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
        noteLabel.topAnchor.constraint(equalTo: contentView.topAnchor),
        noteLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
      ])
      applySheetColors()
      return
    }

    for label in [nameLabel, directoryLabel] {
      label.font = .systemFont(ofSize: 12, weight: .medium)
      label.translatesAutoresizingMaskIntoConstraints = false
    }

    nameField.placeholder = "Untitled Room"
    for field in [nameField, directoryField] {
      field.theme = theme
      field.translatesAutoresizingMaskIntoConstraints = false
    }

    browseButton.theme = theme
    browseButton.translatesAutoresizingMaskIntoConstraints = false
    browseButton.onActivate = { [weak self] in self?.browse() }

    contentView.addSubview(nameLabel)
    contentView.addSubview(nameField)
    contentView.addSubview(directoryLabel)
    contentView.addSubview(directoryField)
    contentView.addSubview(browseButton)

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
      directoryField.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
    ])

    applySheetColors()
  }

  public override func applyTheme() {
    super.applyTheme()
    guard isViewLoaded else { return }
    applySheetColors()
  }

  private func applySheetColors() {
    noteLabel.textColor = theme.colors.grayText
    for label in [nameLabel, directoryLabel] {
      label.textColor = theme.colors.grayText
    }
    nameField.theme = theme
    directoryField.theme = theme
    browseButton.theme = theme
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
    onSubmit(name.isEmpty ? "Untitled Room" : name, path.isEmpty ? nil : path)
  }
}
