import AppKit
import MosaicCore

@MainActor
final class CanvasNodeHostView: NSView {
  private(set) var nodeID: CanvasNodeID
  private(set) var tier: NodeRenderTier
  private var contentView: NSView?
  private let contentFactory: CanvasNodeContentFactory

  init(node: CanvasNode, tier: NodeRenderTier, contentFactory: CanvasNodeContentFactory) {
    self.nodeID = node.id
    self.tier = tier
    self.contentFactory = contentFactory
    super.init(frame: .zero)
    wantsLayer = true
    layer?.masksToBounds = false
    update(node: node, tier: tier, isSelected: false)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func update(node: CanvasNode, tier: NodeRenderTier, isSelected: Bool) {
    nodeID = node.id
    self.tier = tier

    if let contentView {
      contentFactory.updateContentView(contentView, node: node, tier: tier)
    } else {
      let view = contentFactory.makeContentView(for: node, tier: tier)
      view.translatesAutoresizingMaskIntoConstraints = false
      addSubview(view)
      NSLayoutConstraint.activate([
        view.leadingAnchor.constraint(equalTo: leadingAnchor),
        view.trailingAnchor.constraint(equalTo: trailingAnchor),
        view.topAnchor.constraint(equalTo: topAnchor),
        view.bottomAnchor.constraint(equalTo: bottomAnchor),
      ])
      contentView = view
    }

    layer?.shadowOpacity = isSelected ? 0.22 : 0.08
    layer?.shadowRadius = isSelected ? 10 : 4
    layer?.shadowOffset = CGSize(width: 0, height: -1)
    layer?.shadowColor = NSColor.black.cgColor
  }
}
