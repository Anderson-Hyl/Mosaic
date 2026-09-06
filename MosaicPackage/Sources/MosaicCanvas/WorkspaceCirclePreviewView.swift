#if DEBUG
import AppKit
import MosaicComponents
import MosaicCore

/// Passive static preview; never participates in responder or port hit testing.
@MainActor
final class WorkspaceCirclePreviewView: NSView {
  struct Item: Equatable {
    var circle: CGRect
    var name: String
    var count: Int
    var waitingCount: Int = 0
  }
  var items: [Item] = []
  var theme = MosaicTheme.standard
  private let symbol = NSImage(systemSymbolName: "square.stack.3d.up", accessibilityDescription: nil)?
    .withSymbolConfiguration(.init(pointSize: 16, weight: .medium))
  private let centered: NSMutableParagraphStyle = {
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    style.lineBreakMode = .byTruncatingTail
    return style
  }()
  func apply(items: [Item], theme: MosaicTheme) {
    guard self.items != items || self.theme != theme else { return }
    self.items = items
    self.theme = theme
    needsDisplay = true
  }
  override var isFlipped: Bool { true }
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  override func draw(_ dirtyRect: NSRect) {
    for item in items {
      let path = NSBezierPath(ovalIn: item.circle)
      theme.colors.panelBackground.setFill()
      path.fill()
      theme.colors.grayText.withAlphaComponent(0.5).setStroke()
      path.lineWidth = 1
      path.stroke()
      guard item.circle.width >= 36 else { continue }
      symbol?.draw(in: CGRect(x: item.circle.midX - 10, y: item.circle.midY - 20, width: 20, height: 20))
      let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 12, weight: .medium),
        .foregroundColor: theme.colors.text, .paragraphStyle: centered,
      ]
      ("\(item.count)" as NSString).draw(in: CGRect(x: item.circle.minX, y: item.circle.midY + 2,
        width: item.circle.width, height: 18), withAttributes: attributes)
      (item.name as NSString).draw(in: CGRect(x: item.circle.midX - 100, y: item.circle.maxY + 6,
        width: 200, height: 20), withAttributes: attributes)
      if item.waitingCount > 0 {
        ("\(item.waitingCount) waiting" as NSString).draw(in: CGRect(x: item.circle.midX - 100,
          y: item.circle.maxY + 24, width: 200, height: 20), withAttributes: attributes)
      }
    }
  }
}
#endif
