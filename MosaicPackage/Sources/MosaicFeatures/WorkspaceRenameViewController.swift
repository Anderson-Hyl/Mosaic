import AppKit
import MosaicComponents
import MosaicCore

/// Rename-workspace sheet: the name and the one-line description shown in
/// title bars. Deliberately not the creation sheet — the directory is settled
/// at creation and moving it is a different, heavier operation.
@MainActor
public final class WorkspaceRenameViewController: MosaicSheetViewController {
  private let nameField = MosaicTextField(frame: .zero)
  private let summaryField = MosaicTextField(frame: .zero)
  private let nameLabel = NSTextField(labelWithString: "Name")
  private let summaryLabel = NSTextField(labelWithString: "Description")

  private let onSubmit: (_ name: String, _ summary: String) -> Void
  private let onCancelled: () -> Void

  public init(
    theme: MosaicTheme,
    name: String,
    summary: String,
    onSubmit: @escaping (_ name: String, _ summary: String) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.onSubmit = onSubmit
    self.onCancelled = onCancel
    super.init(
      // TODO: localize once a String Catalog is in place.
      title: "Rename workspace",
      subtitle: "The name and description appear in the workspace's title bar.",
      systemImage: "pencil",
      width: 440,
      theme: theme
    )
    nameField.text = name
    summaryField.text = summary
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
    summaryField.onCommit = { [weak self] _ in self?.submit() }
  }

  public override func viewDidAppear() {
    super.viewDidAppear()
    nameField.focus()
  }

  private func buildContent() {
    for label in [nameLabel, summaryLabel] {
      label.font = .systemFont(ofSize: 12, weight: .medium)
      label.translatesAutoresizingMaskIntoConstraints = false
    }

    nameField.placeholder = "Untitled"
    summaryField.placeholder = "What happens in this workspace"
    for field in [nameField, summaryField] {
      field.theme = theme
      field.translatesAutoresizingMaskIntoConstraints = false
    }

    contentView.addSubview(nameLabel)
    contentView.addSubview(nameField)
    contentView.addSubview(summaryLabel)
    contentView.addSubview(summaryField)

    NSLayoutConstraint.activate([
      nameLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      nameLabel.topAnchor.constraint(equalTo: contentView.topAnchor),

      nameField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      nameField.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      nameField.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 6),

      summaryLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      summaryLabel.topAnchor.constraint(equalTo: nameField.bottomAnchor, constant: 16),

      summaryField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      summaryField.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      summaryField.topAnchor.constraint(equalTo: summaryLabel.bottomAnchor, constant: 6),
      summaryField.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
    ])

    applySheetColors()
  }

  public override func applyTheme() {
    super.applyTheme()
    guard isViewLoaded else { return }
    applySheetColors()
  }

  private func applySheetColors() {
    for label in [nameLabel, summaryLabel] {
      label.textColor = theme.colors.grayText
    }
    nameField.theme = theme
    summaryField.theme = theme
  }

  private func submit() {
    onSubmit(
      nameField.text.trimmingCharacters(in: .whitespacesAndNewlines),
      summaryField.text.trimmingCharacters(in: .whitespacesAndNewlines)
    )
  }
}
