import AppKit
import MosaicComponents
import MosaicCore

/// Rename-tile sheet: one field for the name the tile's title bar and the
/// sidebar show. Notes never reach here — they name themselves from their
/// first line.
@MainActor
public final class TileRenameViewController: MosaicSheetViewController {
  private let nameField = MosaicTextField(frame: .zero)
  private let nameLabel = NSTextField(labelWithString: "Name")

  private let onSubmit: (_ title: String) -> Void
  private let onCancelled: () -> Void

  public init(
    theme: MosaicTheme,
    title: String,
    onSubmit: @escaping (_ title: String) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.onSubmit = onSubmit
    self.onCancelled = onCancel
    super.init(
      // TODO: localize once a String Catalog is in place.
      title: "Rename tile",
      subtitle: "The name appears in the tile's title bar and the sidebar.",
      systemImage: "pencil",
      width: 440,
      theme: theme
    )
    nameField.text = title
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
  }

  public override func viewDidAppear() {
    super.viewDidAppear()
    nameField.focus()
  }

  private func buildContent() {
    nameLabel.font = .systemFont(ofSize: 12, weight: .medium)
    nameLabel.translatesAutoresizingMaskIntoConstraints = false

    nameField.placeholder = "Untitled"
    nameField.theme = theme
    nameField.translatesAutoresizingMaskIntoConstraints = false

    contentView.addSubview(nameLabel)
    contentView.addSubview(nameField)

    NSLayoutConstraint.activate([
      nameLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      nameLabel.topAnchor.constraint(equalTo: contentView.topAnchor),

      nameField.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      nameField.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      nameField.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 6),
      nameField.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
    ])

    applySheetColors()
  }

  public override func applyTheme() {
    super.applyTheme()
    guard isViewLoaded else { return }
    applySheetColors()
  }

  private func applySheetColors() {
    nameLabel.textColor = theme.colors.grayText
    nameField.theme = theme
  }

  private func submit() {
    onSubmit(nameField.text.trimmingCharacters(in: .whitespacesAndNewlines))
  }
}
