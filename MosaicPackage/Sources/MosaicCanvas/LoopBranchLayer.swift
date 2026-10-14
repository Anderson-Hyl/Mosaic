import AppKit
import MosaicCore

final class LoopBranchLayer: CALayer {
  private var wires: [LoopWire] = []
  private var color: CGColor = NSColor.controlAccentColor.cgColor
  private var labelColor: CGColor = NSColor.labelColor.cgColor
  private var backingScale: CGFloat = 2

  override init() {
    super.init()
    contentsScale = backingScale
    needsDisplayOnBoundsChange = true
    name = "mosaic.loop.branches"
  }

  override init(layer: Any) {
    if let other = layer as? LoopBranchLayer {
      wires = other.wires
      color = other.color
      labelColor = other.labelColor
      backingScale = other.backingScale
    }
    super.init(layer: layer)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  func setWires(_ wires: [LoopWire], color: CGColor, labelColor: CGColor, scale: CGFloat) {
    self.wires = wires
    self.color = color
    self.labelColor = labelColor
    backingScale = max(1, scale)
    contentsScale = backingScale
    setNeedsDisplay()
  }

  override func draw(in context: CGContext) {
    context.setAllowsAntialiasing(true)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    for wire in wires {
      let path = CGMutablePath()
      let start = CGPoint(x: wire.from.x, y: wire.from.y)
      let end = CGPoint(x: wire.to.x, y: wire.to.y)
      let bend = max(24, (end.x - start.x) * 0.45)
      path.move(to: start)
      path.addCurve(
        to: end,
        control1: CGPoint(x: start.x + bend, y: start.y),
        control2: CGPoint(x: end.x - bend, y: end.y)
      )
      context.addPath(path)
      context.setStrokeColor(color)
      context.setLineWidth(1.5)
      context.setLineDash(phase: 0, lengths: [5, 4])
      context.strokePath()
      if let label = wire.label {
        let point = CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2 - 14)
        draw(label, at: point, in: context)
      }
    }
  }

  private func draw(_ text: String, at point: CGPoint, in context: CGContext) {
    let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
    let attributes: [NSAttributedString.Key: Any] = [
      .font: font,
      .foregroundColor: NSColor(cgColor: labelColor) ?? .labelColor,
    ]
    let measured = (text as NSString).size(withAttributes: attributes)
    let rect = CGRect(
      x: point.x - measured.width / 2 - 6,
      y: point.y - measured.height / 2 - 2,
      width: measured.width + 12,
      height: measured.height + 4
    )
    context.saveGState()
    context.setLineDash(phase: 0, lengths: [])
    context.setFillColor(NSColor.windowBackgroundColor.withAlphaComponent(0.92).cgColor)
    context.addPath(CGPath(roundedRect: rect, cornerWidth: 6, cornerHeight: 6, transform: nil))
    context.fillPath()
    context.restoreGState()
    NSGraphicsContext.saveGraphicsState()
    let graphics = NSGraphicsContext(cgContext: context, flipped: true)
    NSGraphicsContext.current = graphics
    (text as NSString).draw(
      at: CGPoint(x: rect.minX + 6, y: rect.minY + 2),
      withAttributes: attributes
    )
    NSGraphicsContext.restoreGraphicsState()
  }
}
