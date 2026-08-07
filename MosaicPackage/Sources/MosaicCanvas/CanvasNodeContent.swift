import AppKit
import MosaicComponents
import MosaicCore

@MainActor
public protocol CanvasNodeContentFactory: AnyObject {
  func makeContentView(for node: CanvasNode, tier: NodeRenderTier) -> NSView
  func updateContentView(_ view: NSView, node: CanvasNode, tier: NodeRenderTier)
}

@MainActor
public final class DefaultCanvasNodeContentFactory: CanvasNodeContentFactory {
  public var theme: MosaicTheme = .standard

  public init(theme: MosaicTheme = .standard) {
    self.theme = theme
  }

  public func makeContentView(for node: CanvasNode, tier: NodeRenderTier) -> NSView {
    let view = PlaceholderNodeView(frame: .zero)
    updateContentView(view, node: node, tier: tier)
    return view
  }

  public func updateContentView(_ view: NSView, node: CanvasNode, tier: NodeRenderTier) {
    guard let view = view as? PlaceholderNodeView else { return }
    view.apply(node: node, tier: tier, theme: theme)
  }
}

@MainActor
final class PlaceholderNodeView: NSView {
  private let titleLabel = NSTextField(labelWithString: "")
  private let kindLabel = NSTextField(labelWithString: "")
  private let tierLabel = NSTextField(labelWithString: "")

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.cornerRadius = 10
    layer?.borderWidth = 1

    titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
    titleLabel.lineBreakMode = .byTruncatingTail
    titleLabel.maximumNumberOfLines = 1

    kindLabel.font = .systemFont(ofSize: 11, weight: .medium)

    tierLabel.font = .systemFont(ofSize: 10, weight: .regular)

    for label in [titleLabel, kindLabel, tierLabel] {
      label.translatesAutoresizingMaskIntoConstraints = false
      addSubview(label)
    }

    NSLayoutConstraint.activate([
      titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
      titleLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
      titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 12),

      kindLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
      kindLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
      kindLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),

      tierLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
      tierLabel.trailingAnchor.constraint(equalTo: titleLabel.trailingAnchor),
      tierLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func apply(node: CanvasNode, tier: NodeRenderTier, theme: MosaicTheme) {
    titleLabel.stringValue = node.title
    titleLabel.textColor = theme.colors.text
    kindLabel.stringValue = node.kind.rawValue.capitalized
    kindLabel.textColor = theme.colors.grayText
    tierLabel.stringValue = tierLabelText(tier)
    tierLabel.textColor = theme.colors.tertiaryText

    let isThumbnail = tier == .thumbnail
    kindLabel.isHidden = isThumbnail
    tierLabel.isHidden = isThumbnail

    switch tier {
    case .thumbnail:
      layer?.backgroundColor = theme.colors.background.withAlphaComponent(0.88).cgColor
      layer?.borderColor = theme.colors.subtleBorder.cgColor
      layer?.borderWidth = 1
    case .preview:
      layer?.backgroundColor = theme.colors.elevatedBackground.cgColor
      layer?.borderColor = theme.colors.subtleBorder.cgColor
      layer?.borderWidth = 1
    case .live:
      layer?.backgroundColor = theme.colors.background.cgColor
      layer?.borderColor = theme.colors.accent.cgColor
      layer?.borderWidth = 2
    }
  }

  private func tierLabelText(_ tier: NodeRenderTier) -> String {
    switch tier {
    case .thumbnail: "Thumbnail"
    case .preview: "Preview"
    case .live: "Live"
    }
  }
}
