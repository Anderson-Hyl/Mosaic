import AppKit
import MosaicComponents
import MosaicCore

/// What the workspace sheet collects.
public struct WorkspaceDraft: Equatable, Sendable {
  public var name: String
  public var directoryPath: String?
  /// Create a room bound to this folder instead of a workspace in the current one.
  public var opensAsNewRoom: Bool

  public init(name: String, directoryPath: String?, opensAsNewRoom: Bool) {
    self.name = name
    self.directoryPath = directoryPath
    self.opensAsNewRoom = opensAsNewRoom
  }
}

/// New-workspace sheet: name, project directory, and whether to make a room
/// instead.
///
/// The directory is the point — a terminal tile opened in this workspace starts
/// its shell there.
@MainActor
public final class WorkspaceEditorViewController: MosaicSheetViewController {
  private let nameField = MosaicTextField(frame: .zero)
  private let directoryField = MosaicTextField(frame: .zero)
  private let browseButton = MosaicButton(title: "Browse", style: .secondary)
  private let newFolderButton = MosaicButton(title: "New folder", style: .secondary)
  private let roomToggle = MosaicCheckbox(frame: .zero)
  private let roomOptionBox = NSView(frame: .zero)
  private let roomOptionTitle = NSTextField(labelWithString: "Open as new room")
  private let roomOptionDetail = NSTextField(
    wrappingLabelWithString:
      "Create a room bound to this folder instead of adding a workspace to the current one."
  )
  private let roomOptionIcon = NSImageView(frame: .zero)
  private let nameLabel = NSTextField(labelWithString: "Name")
  private let directoryLabel = NSTextField(labelWithString: "Directory")

  private let onSubmit: (WorkspaceDraft) -> Void
  private let onCancelled: () -> Void

  public init(
    theme: MosaicTheme,
    defaultDirectory: String? = nil,
    onSubmit: @escaping (WorkspaceDraft) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.onSubmit = onSubmit
    self.onCancelled = onCancel
    super.init(
      title: "New workspace",
      subtitle: "Tiles inside a workspace inherit its project folder.",
      systemImage: "plus.square",
      width: 480,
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

    nameField.placeholder = "Untitled"
    for field in [nameField, directoryField] {
      field.theme = theme
      field.translatesAutoresizingMaskIntoConstraints = false
    }

    for button in [browseButton, newFolderButton] {
      button.theme = theme
      button.translatesAutoresizingMaskIntoConstraints = false
    }
    browseButton.onActivate = { [weak self] in self?.browse() }
    newFolderButton.onActivate = { [weak self] in self?.createFolder() }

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

    contentView.addSubview(nameLabel)
    contentView.addSubview(nameField)
    contentView.addSubview(directoryLabel)
    contentView.addSubview(directoryField)
    contentView.addSubview(browseButton)
    contentView.addSubview(newFolderButton)
    contentView.addSubview(roomOptionBox)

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
      browseButton.trailingAnchor.constraint(
        equalTo: newFolderButton.leadingAnchor,
        constant: -8
      ),

      newFolderButton.centerYAnchor.constraint(equalTo: directoryField.centerYAnchor),
      newFolderButton.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

      roomOptionBox.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      roomOptionBox.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      roomOptionBox.topAnchor.constraint(equalTo: directoryField.bottomAnchor, constant: 16),
      roomOptionBox.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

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
    roomOptionTitle.textColor = theme.colors.text
    roomOptionDetail.textColor = theme.colors.grayText
    roomOptionIcon.contentTintColor = theme.colors.grayText
    nameField.theme = theme
    directoryField.theme = theme
    browseButton.theme = theme
    newFolderButton.theme = theme
    roomToggle.theme = theme

    roomOptionBox.withEffectiveAppearance {
      roomOptionBox.layer?.cornerRadius = theme.cornerRadiusSmall
      roomOptionBox.layer?.backgroundColor = theme.colors.controlTrack.cgColor
      roomOptionBox.layer?.borderWidth = 1
      roomOptionBox.layer?.borderColor = theme.colors.subtleBorder.cgColor
    }
  }

  /// A workspace with no name is allowed (it falls back to a placeholder), but a
  /// directory that doesn't exist is not.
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

  /// The panel can create folders itself; this just opens it in that mode with
  /// the current path as the starting point.
  private func createFolder() {
    let panel = NSSavePanel()
    panel.canCreateDirectories = true
    panel.prompt = "Create"
    panel.nameFieldStringValue = nameField.text.isEmpty ? "New Folder" : nameField.text
    let current = directoryField.text.trimmingCharacters(in: .whitespacesAndNewlines)
    if !current.isEmpty {
      panel.directoryURL = URL(fileURLWithPath: current)
    }
    guard let window = view.window else { return }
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
    guard confirmButton?.isEnabled ?? false else { return }
    let path = directoryField.text.trimmingCharacters(in: .whitespacesAndNewlines)
    onSubmit(
      WorkspaceDraft(
        name: nameField.text.trimmingCharacters(in: .whitespacesAndNewlines),
        directoryPath: path.isEmpty ? nil : path,
        opensAsNewRoom: roomToggle.isOn
      )
    )
  }
}
