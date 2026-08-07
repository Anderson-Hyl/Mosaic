import AppKit
import MosaicComponents
import MosaicCore

@MainActor
public final class CanvasChromeView: NSView {
  public var onBackgroundStyleChange: ((CanvasBackgroundStyle) -> Void)?

  private let panel = MosaicPanel(frame: .zero)
  private let titleLabel = NSTextField(labelWithString: "Canvas")
  private let statusLabel = NSTextField(labelWithString: "")
  private let hintLabel = NSTextField(wrappingLabelWithString: "")
  private let segmentedControl = MosaicSegmentedControl(frame: .zero)
  private let stack = NSStackView()
  private var theme: MosaicTheme = .standard

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    commonInit()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private func commonInit() {
    panel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(panel)
    NSLayoutConstraint.activate([
      panel.leadingAnchor.constraint(equalTo: leadingAnchor),
      panel.trailingAnchor.constraint(equalTo: trailingAnchor),
      panel.topAnchor.constraint(equalTo: topAnchor),
      panel.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])

    titleLabel.isEditable = false
    titleLabel.isBordered = false
    titleLabel.backgroundColor = .clear

    statusLabel.isEditable = false
    statusLabel.isBordered = false
    statusLabel.backgroundColor = .clear

    hintLabel.maximumNumberOfLines = 2
    hintLabel.stringValue =
      "Scroll pan · ⌥/⌘ scroll zoom · pinch zoom · drag nodes · space-drag pan"

    segmentedControl.items = CanvasBackgroundStyle.allCases.enumerated().map { index, style in
      MosaicSegmentItem(title: style.title, systemImage: style.systemImage, tag: index)
    }
    segmentedControl.onSelectionChange = { [weak self] tag in
      guard let style = CanvasBackgroundStyle.allCases[safe: tag] else { return }
      self?.onBackgroundStyleChange?(style)
    }
    segmentedControl.translatesAutoresizingMaskIntoConstraints = false
    segmentedControl.widthAnchor.constraint(equalToConstant: 248).isActive = true

    stack.orientation = .vertical
    stack.alignment = .leading
    stack.translatesAutoresizingMaskIntoConstraints = false
    stack.addArrangedSubview(titleLabel)
    stack.addArrangedSubview(segmentedControl)
    stack.addArrangedSubview(statusLabel)
    stack.addArrangedSubview(hintLabel)

    panel.contentView.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: panel.contentView.leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: panel.contentView.trailingAnchor),
      stack.topAnchor.constraint(equalTo: panel.contentView.topAnchor),
      stack.bottomAnchor.constraint(equalTo: panel.contentView.bottomAnchor),
    ])

    apply(theme: theme)
  }

  public func apply(theme: MosaicTheme) {
    self.theme = theme
    panel.theme = theme
    titleLabel.font = theme.fontHeadline
    titleLabel.textColor = theme.colors.text
    statusLabel.font = theme.fontMonoCaption
    statusLabel.textColor = theme.colors.grayText
    hintLabel.font = theme.fontCaption
    hintLabel.textColor = theme.colors.tertiaryText
    segmentedControl.theme = theme
    stack.spacing = theme.spacingS
  }

  public func update(
    backgroundStyle: CanvasBackgroundStyle,
    zoom: Double,
    nodeCount: Int,
    selectionCount: Int
  ) {
    if let index = CanvasBackgroundStyle.allCases.firstIndex(of: backgroundStyle) {
      segmentedControl.selectedTag = index
    }
    let zoomPercent = Int((zoom * 100).rounded())
    statusLabel.stringValue =
      "zoom \(zoomPercent)% · \(nodeCount) nodes · \(selectionCount) selected · \(backgroundStyle.title.lowercased())"
  }
}

private extension Array {
  subscript(safe index: Int) -> Element? {
    indices.contains(index) ? self[index] : nil
  }
}
