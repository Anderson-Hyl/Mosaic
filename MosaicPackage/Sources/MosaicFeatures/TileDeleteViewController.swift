import AppKit
import MosaicComponents
import MosaicCore

@MainActor
public final class TileDeleteViewController: MosaicSheetViewController {
  private let detailLabel = NSTextField(wrappingLabelWithString: "")
  private let onConfirm: () -> Void
  private let onCancelled: () -> Void

  public init(
    theme: MosaicTheme,
    tileName: String,
    warning: String,
    onConfirm: @escaping () -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.onConfirm = onConfirm
    self.onCancelled = onCancel
    super.init(
      title: "Delete “\(tileName)”?",
      subtitle: "This removes the tile from the canvas.",
      systemImage: "trash",
      width: 440,
      theme: theme
    )
    detailLabel.stringValue = warning
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override func viewDidLoad() {
    super.viewDidLoad()
    detailLabel.font = .systemFont(ofSize: 12, weight: .regular)
    detailLabel.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(detailLabel)
    NSLayoutConstraint.activate([
      detailLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      detailLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      detailLabel.topAnchor.constraint(equalTo: contentView.topAnchor),
      detailLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
    ])
    applySheetColors()
    setActions(
      cancel: .init(title: "Cancel", style: .secondary) { [weak self] in
        self?.onCancelled()
      },
      confirm: .init(title: "Delete", style: .destructive) { [weak self] in
        self?.onConfirm()
      }
    )
  }

  public override func applyTheme() {
    super.applyTheme()
    guard isViewLoaded else { return }
    applySheetColors()
  }

  private func applySheetColors() {
    detailLabel.textColor = theme.colors.danger
  }
}
