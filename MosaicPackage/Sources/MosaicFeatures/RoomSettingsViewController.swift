import AppKit
import MosaicComponents
import MosaicCore

/// Room settings, modelled on Campus's room sheet: the name and the project
/// folder free tiles inherit. Sharing/members from the reference is server
/// territory and deliberately absent.
@MainActor
public final class RoomSettingsViewController: MosaicSheetViewController {
  private let nameField = MosaicTextField(frame: .zero)
  private let directoryField = MosaicTextField(frame: .zero)
  private let browseButton = MosaicButton(title: "Browse", style: .secondary)
  private let nameLabel = NSTextField(labelWithString: "Name")
  private let directoryLabel = NSTextField(labelWithString: "Directory")

  private let onSubmit: (_ name: String, _ directoryPath: String?) -> Void
  private let onCancelled: () -> Void

  public init(
    theme: MosaicTheme,
    name: String,
    directoryPath: String?,
    onSubmit: @escaping (_ name: String, _ directoryPath: String?) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.onSubmit = onSubmit
    self.onCancelled = onCancel
    super.init(
      // TODO: localize once a String Catalog is in place.
      title: "Room",
      subtitle: "Tiles outside every workspace inherit the room's folder.",
      systemImage: "square.grid.2x2",
      width: 460,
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
    refreshConfirmState()
  }

  public override func viewDidAppear() {
    super.viewDidAppear()
    nameField.focus()
  }

  private func buildContent() {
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
      directoryField.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

      browseButton.centerYAnchor.constraint(equalTo: directoryField.centerYAnchor),
      browseButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
    ])

    applySheetColors()
  }

  public override func applyTheme() {
    super.applyTheme()
    guard isViewLoaded else { return }
    applySheetColors()
  }

  private func applySheetColors() {
    for label in [nameLabel, directoryLabel] {
      label.textColor = theme.colors.grayText
    }
    nameField.theme = theme
    directoryField.theme = theme
    browseButton.theme = theme
  }

  /// An empty directory is allowed (free tiles fall back to the shell's own
  /// default); a path that doesn't exist is not.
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
