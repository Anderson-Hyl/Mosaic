import AppKit
import MosaicComponents
import MosaicCore

/// Close-room confirmation, Telegram-style rather than a system alert.
///
/// Closing a room removes its workspaces and tiles (schema cascade). There is
/// no "keep the tiles" option — membership of a room is total.
@MainActor
public final class RoomCloseViewController: MosaicSheetViewController {
  private let detailLabel = NSTextField(wrappingLabelWithString: "")
  private let onConfirm: () -> Void
  private let onCancelled: () -> Void

  public init(
    theme: MosaicTheme,
    roomName: String,
    workspaceCount: Int,
    tileCount: Int,
    onConfirm: @escaping () -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.onConfirm = onConfirm
    self.onCancelled = onCancel
    let name = roomName.isEmpty ? "Untitled Room" : roomName
    super.init(
      // TODO: localize once a String Catalog is in place.
      title: "Close “\(name)”?",
      subtitle: "This removes the room from the sidebar permanently.",
      systemImage: "xmark.circle",
      width: 440,
      theme: theme
    )
    detailLabel.stringValue = Self.detail(
      workspaceCount: workspaceCount,
      tileCount: tileCount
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
      confirm: .init(title: "Close Room", style: .destructive) { [weak self] in
        self?.onConfirm()
      }
    )
  }

  private func buildContent() {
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
  }

  public override func applyTheme() {
    super.applyTheme()
    guard isViewLoaded else { return }
    applySheetColors()
  }

  private func applySheetColors() {
    detailLabel.textColor = theme.colors.grayText
  }

  /// Copy that names what the cascade will take with the room.
  static func detail(workspaceCount: Int, tileCount: Int) -> String {
    let workspaces: String
    switch workspaceCount {
    case 0: workspaces = "no workspaces"
    case 1: workspaces = "1 workspace"
    default: workspaces = "\(workspaceCount) workspaces"
    }
    let tiles: String
    switch tileCount {
    case 0: tiles = "no tiles"
    case 1: tiles = "1 tile"
    default: tiles = "\(tileCount) tiles"
    }
    return
      "It holds \(workspaces) and \(tiles). Terminals and agents in those tiles end with the room."
  }
}
