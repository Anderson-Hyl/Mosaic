import AppKit
import MosaicComponents
import MosaicCore

/// Delete-workspace confirmation, Telegram-style rather than a system alert.
///
/// The choice Campus offers rides on a checkbox: delete the tiles inside too,
/// or keep them — kept tiles are explicitly released when the workspace is
/// removed, regardless of where their compatibility frames happen to be.
@MainActor
public final class WorkspaceDeleteViewController: MosaicSheetViewController {
  private let detailLabel = NSTextField(wrappingLabelWithString: "")
  private let tilesBox = NSView(frame: .zero)
  private let tilesToggle = MosaicCheckbox(frame: .zero)
  private let tilesTitle = NSTextField(labelWithString: "")
  private let tilesDetail = NSTextField(wrappingLabelWithString: "")
  private let tileCount: Int

  private let onConfirm: (_ deleteTiles: Bool) -> Void
  private let onCancelled: () -> Void

  public init(
    theme: MosaicTheme,
    workspaceName: String,
    tileCount: Int,
    onConfirm: @escaping (_ deleteTiles: Bool) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.tileCount = tileCount
    self.onConfirm = onConfirm
    self.onCancelled = onCancel
    let name = workspaceName.isEmpty ? "Untitled Workspace" : workspaceName
    super.init(
      // TODO: localize once a String Catalog is in place.
      title: "Delete “\(name)”?",
      subtitle: "This removes the workspace from the canvas and the sidebar.",
      systemImage: "trash",
      width: 440,
      theme: theme
    )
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
      confirm: .init(title: "Delete", style: .destructive) { [weak self] in
        guard let self else { return }
        self.onConfirm(self.tileCount > 0 && self.tilesToggle.isOn)
      }
    )
  }

  private func buildContent() {
    detailLabel.stringValue =
      tileCount > 0
      ? "Tiles keep their place on the canvas unless you delete them too."
      : "The workspace is empty — nothing else is affected."
    detailLabel.font = .systemFont(ofSize: 12, weight: .regular)
    detailLabel.translatesAutoresizingMaskIntoConstraints = false
    contentView.addSubview(detailLabel)

    tilesBox.wantsLayer = true
    tilesBox.translatesAutoresizingMaskIntoConstraints = false
    tilesBox.isHidden = tileCount == 0

    tilesTitle.stringValue =
      tileCount == 1 ? "Also delete 1 tile inside" : "Also delete \(tileCount) tiles inside"
    tilesTitle.font = .systemFont(ofSize: 13, weight: .medium)
    tilesTitle.translatesAutoresizingMaskIntoConstraints = false

    tilesDetail.stringValue = "Terminal tiles end their shells when deleted."
    tilesDetail.font = .systemFont(ofSize: 12, weight: .regular)
    tilesDetail.translatesAutoresizingMaskIntoConstraints = false

    tilesToggle.theme = theme
    tilesToggle.translatesAutoresizingMaskIntoConstraints = false
    tilesToggle.setAccessibilityLabel("Also delete tiles inside")

    tilesBox.addSubview(tilesTitle)
    tilesBox.addSubview(tilesDetail)
    tilesBox.addSubview(tilesToggle)
    contentView.addSubview(tilesBox)

    var constraints: [NSLayoutConstraint] = [
      detailLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      detailLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      detailLabel.topAnchor.constraint(equalTo: contentView.topAnchor),
    ]
    if tileCount == 0 {
      constraints.append(
        detailLabel.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
      )
    } else {
      constraints += [
        tilesBox.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
        tilesBox.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
        tilesBox.topAnchor.constraint(equalTo: detailLabel.bottomAnchor, constant: 14),
        tilesBox.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

        tilesTitle.leadingAnchor.constraint(equalTo: tilesBox.leadingAnchor, constant: 14),
        tilesTitle.topAnchor.constraint(equalTo: tilesBox.topAnchor, constant: 12),
        tilesTitle.trailingAnchor.constraint(
          lessThanOrEqualTo: tilesToggle.leadingAnchor,
          constant: -12
        ),

        tilesDetail.leadingAnchor.constraint(equalTo: tilesTitle.leadingAnchor),
        tilesDetail.topAnchor.constraint(equalTo: tilesTitle.bottomAnchor, constant: 2),
        tilesDetail.trailingAnchor.constraint(
          equalTo: tilesToggle.leadingAnchor,
          constant: -12
        ),
        tilesDetail.bottomAnchor.constraint(equalTo: tilesBox.bottomAnchor, constant: -12),

        tilesToggle.trailingAnchor.constraint(equalTo: tilesBox.trailingAnchor, constant: -14),
        tilesToggle.centerYAnchor.constraint(equalTo: tilesBox.centerYAnchor),
      ]
    }
    NSLayoutConstraint.activate(constraints)

    applySheetColors()
  }

  public override func applyTheme() {
    super.applyTheme()
    guard isViewLoaded else { return }
    applySheetColors()
  }

  private func applySheetColors() {
    detailLabel.textColor = theme.colors.grayText
    tilesTitle.textColor = theme.colors.text
    tilesDetail.textColor = theme.colors.grayText
    tilesToggle.theme = theme
    tilesBox.withEffectiveAppearance {
      tilesBox.layer?.cornerRadius = theme.cornerRadiusSmall
      tilesBox.layer?.backgroundColor = theme.colors.controlTrack.cgColor
      tilesBox.layer?.borderWidth = 1
      tilesBox.layer?.borderColor = theme.colors.subtleBorder.cgColor
    }
  }
}
