import AppKit
import MosaicComponents
import MosaicCore

@MainActor
public final class WallpaperSheetViewController: MosaicSheetViewController {
  public var selectedStyle: CanvasBackgroundStyle
  public var lockMosaic: Bool = false

  private let onSubmit: (CanvasBackgroundStyle, Bool) -> Void
  private let onCancelled: () -> Void
  private let lockBox = MosaicCheckbox(frame: .zero)
  private let lockLabel = NSTextField(labelWithString: "Lock Mosaic")
  private var tiles: [CanvasBackgroundStyle: MosaicButton] = [:]

  public init(
    theme: MosaicTheme,
    current: CanvasBackgroundStyle,
    onSubmit: @escaping (CanvasBackgroundStyle, Bool) -> Void,
    onCancel: @escaping () -> Void
  ) {
    self.selectedStyle = current
    self.onSubmit = onSubmit
    self.onCancelled = onCancel
    super.init(
      title: "Wallpaper",
      subtitle: "Choose a canvas background. Digital rain is a live floor — more images and shaders later.",
      systemImage: "photo",
      width: 560,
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
      confirm: .init(title: "Apply", style: .primary) { [weak self] in
        guard let self else { return }
        self.onSubmit(self.selectedStyle, self.lockMosaic)
      }
    )
  }

  private func buildContent() {
    lockBox.theme = theme
    lockBox.onToggle = { [weak self] isOn in
      self?.lockMosaic = isOn
    }
    lockLabel.font = .systemFont(ofSize: 13, weight: .medium)
    lockLabel.translatesAutoresizingMaskIntoConstraints = false
    lockBox.translatesAutoresizingMaskIntoConstraints = false

    let lockRow = NSStackView(views: [lockBox, lockLabel])
    lockRow.orientation = .horizontal
    lockRow.alignment = .centerY
    lockRow.spacing = 8
    lockRow.translatesAutoresizingMaskIntoConstraints = false

    let grid = NSGridView(views: [])
    grid.translatesAutoresizingMaskIntoConstraints = false
    grid.rowSpacing = 10
    grid.columnSpacing = 10
    grid.xPlacement = .fill
    grid.yPlacement = .fill

    let styles = CanvasBackgroundStyle.allCases
    let columns = 2
    var row: [NSView] = []
    for style in styles {
      let button = MosaicButton(title: style.title, systemImage: style.systemImage, style: .secondary)
      button.theme = theme
      button.onActivate = { [weak self] in
        self?.selectedStyle = style
        self?.refreshSelection()
      }
      tiles[style] = button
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

    contentView.addSubview(lockRow)
    contentView.addSubview(grid)
    NSLayoutConstraint.activate([
      lockRow.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      lockRow.trailingAnchor.constraint(lessThanOrEqualTo: contentView.trailingAnchor),
      lockRow.topAnchor.constraint(equalTo: contentView.topAnchor),

      grid.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
      grid.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
      grid.topAnchor.constraint(equalTo: lockRow.bottomAnchor, constant: 16),
      grid.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
    ])
    refreshSelection()
  }

  private func refreshSelection() {
    for (style, button) in tiles {
      button.style = style == selectedStyle ? .primary : .secondary
    }
  }
}
