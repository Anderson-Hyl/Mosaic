import AppKit
import MosaicComponents
import MosaicCore

@MainActor
public final class WallpaperSheetViewController: MosaicSheetViewController {
  public var selected: WorkspaceWallpaper

  private let onSubmit: (WorkspaceWallpaper) -> Void
  private let onCancelled: () -> Void
  private var tiles: [WorkspaceWallpaper: MosaicButton] = [:]

  public init(
    theme: MosaicTheme,
    current: WorkspaceWallpaper,
    onSubmit: @escaping (WorkspaceWallpaper) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.selected = current
    self.onSubmit = onSubmit
    self.onCancelled = onCancel
    super.init(
      title: "Wallpaper",
      subtitle: "A solid fill for this workspace. Dropped images later.",
      systemImage: "photo",
      width: 480,
      theme: theme
    )
    contentBottomInset = 0
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override func viewDidLoad() {
    super.viewDidLoad()
    buildContent()
    setFooterNote("Applies only to this workspace.")
    setActions(
      cancel: .init(title: "Cancel", style: .secondary) { [weak self] in
        self?.onCancelled()
      },
      confirm: .init(title: "Apply", style: .primary) { [weak self] in
        guard let self else { return }
        self.onSubmit(self.selected)
      }
    )
  }

  private func buildContent() {
    let grid = NSGridView(views: [])
    grid.translatesAutoresizingMaskIntoConstraints = false
    grid.rowSpacing = 10
    grid.columnSpacing = 10
    grid.xPlacement = .fill
    grid.yPlacement = .fill

    let columns = 3
    var row: [NSView] = []
    for wallpaper in WorkspaceWallpaper.allCases {
      let button = MosaicButton(
        title: wallpaper.title,
        systemImage: wallpaper == .none ? "circle.dashed" : "circle.fill",
        style: .secondary
      )
      button.theme = theme
      button.onActivate = { [weak self] in
        self?.selected = wallpaper
        self?.refreshSelection()
      }
      tiles[wallpaper] = button
      row.append(button)
      if row.count == columns {
        grid.addRow(with: row)
        row = []
      }
    }
    if !row.isEmpty {
      while row.count < columns {
        row.append(NSView())
      }
      grid.addRow(with: row)
    }

    contentView.addSubview(grid)
    NSLayoutConstraint.activate([
      grid.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      grid.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      grid.topAnchor.constraint(equalTo: contentView.topAnchor),
      grid.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
    ])
    refreshSelection()
  }

  private func refreshSelection() {
    for (wallpaper, button) in tiles {
      button.style = wallpaper == selected ? .primary : .secondary
    }
  }
}
