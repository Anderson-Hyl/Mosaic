import AppKit
import MosaicCore

@MainActor
public final class DigitalRainView: NSView {
  public var isAnimating: Bool { displayLink != nil }

  private var simulation: DigitalRainSimulation
  private var displayLink: CADisplayLink?
  private var lastTimestamp: CFTimeInterval?
  private var cellSize: CGFloat = 12
  private var wantsAnimation = true

  public init(seed: UInt64 = 1) {
    self.simulation = DigitalRainSimulation(columns: 8, rows: 12, seed: seed)
    super.init(frame: .zero)
    wantsLayer = true
    layer?.backgroundColor = NSColor.black.cgColor
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public func setAnimating(_ animating: Bool) {
    wantsAnimation = animating
    refreshAnimation()
  }

  public override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    refreshAnimation()
  }

  public override func layout() {
    super.layout()
    resizeSimulation()
  }

  public override var isFlipped: Bool { true }
  public override var isOpaque: Bool { true }
  public override func hitTest(_ point: NSPoint) -> NSView? { nil }

  public override func draw(_ dirtyRect: NSRect) {
    NSColor.black.setFill()
    dirtyRect.fill()
    let font = NSFont.monospacedSystemFont(ofSize: cellSize * 0.86, weight: .medium)
    let attributes: [NSAttributedString.Key: Any] = [
      .font: font,
      .foregroundColor: NSColor.white,
    ]
    for glyph in simulation.glyphs {
      let x = CGFloat(glyph.column) * cellSize
      let y = CGFloat(glyph.row) * cellSize
      let rect = NSRect(x: x, y: y, width: cellSize, height: cellSize)
      guard rect.intersects(dirtyRect) else { continue }
      let color =
        glyph.brightness > 0.92
        ? NSColor(srgbRed: 0.82, green: 1, blue: 0.82, alpha: glyph.brightness)
        : NSColor(srgbRed: 0.18, green: 0.86, blue: 0.32, alpha: glyph.brightness)
      var attrs = attributes
      attrs[.foregroundColor] = color
      String(glyph.character).draw(in: rect, withAttributes: attrs)
    }
  }

  private func resizeSimulation() {
    let size = bounds.size
    guard size.width > 1, size.height > 1 else { return }
    let nextCell = max(9, min(14, floor(size.height / 18)))
    cellSize = nextCell
    let columns = max(1, Int(size.width / cellSize))
    let rows = max(1, Int(size.height / cellSize))
    simulation.resize(columns: columns, rows: rows)
  }

  private func refreshAnimation() {
    let shouldRun = wantsAnimation && window != nil && !isHiddenOrHasHiddenAncestor
    if shouldRun {
      startDisplayLink()
    } else {
      stopDisplayLink()
    }
  }

  private func startDisplayLink() {
    guard displayLink == nil else { return }
    resizeSimulation()
    lastTimestamp = nil
    let link = displayLink(target: self, selector: #selector(step(_:)))
    link.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 24)
    link.add(to: .main, forMode: .common)
    displayLink = link
  }

  private func stopDisplayLink() {
    displayLink?.invalidate()
    displayLink = nil
    lastTimestamp = nil
  }

  @objc private func step(_ link: CADisplayLink) {
    let now = link.timestamp
    let delta: Double
    if let lastTimestamp {
      delta = min(0.05, now - lastTimestamp)
    } else {
      delta = 1.0 / 24.0
    }
    lastTimestamp = now
    simulation.tick(delta: delta)
    needsDisplay = true
  }

}
