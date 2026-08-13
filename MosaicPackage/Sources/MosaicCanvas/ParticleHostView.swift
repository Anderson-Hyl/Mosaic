import AppKit
import QuartzCore

public final class ParticleHostView: NSView {
  public enum Effect: Equatable, Sendable {
    case rain
    case fire
  }

  public private(set) var isAnimating = false

  private var effect: Effect
  private var wantsAnimation = true
  private let emitter = CAEmitterLayer()
  private var lastSize: CGSize = .zero

  public init(effect: Effect) {
    self.effect = effect
    super.init(frame: .zero)
    wantsLayer = true
    layer?.backgroundColor = NSColor.black.cgColor
    layer?.masksToBounds = true
    emitter.masksToBounds = true
    layer?.addSublayer(emitter)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public func setEffect(_ effect: Effect) {
    guard self.effect != effect else { return }
    self.effect = effect
    lastSize = .zero
    layoutEmitter()
  }

  public func setAnimating(_ animating: Bool) {
    wantsAnimation = animating
    refresh()
  }

  public override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    refresh()
  }

  public override func layout() {
    super.layout()
    layoutEmitter()
  }

  public override var isFlipped: Bool { true }
  public override var isOpaque: Bool { true }
  public override func hitTest(_ point: NSPoint) -> NSView? { nil }

  private func refresh() {
    let shouldRun = wantsAnimation && window != nil && !isHiddenOrHasHiddenAncestor
    isAnimating = shouldRun
    if shouldRun {
      layoutEmitter()
    } else {
      emitter.birthRate = 0
    }
  }

  private func layoutEmitter() {
    let size = bounds.size
    guard size.width > 1, size.height > 1 else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    emitter.frame = bounds
    if size != lastSize || emitter.emitterCells == nil {
      lastSize = size
      applyEffect(in: size)
    }
    emitter.birthRate = isAnimating ? 1 : 0
    CATransaction.commit()
  }

  private func applyEffect(in size: CGSize) {
    switch effect {
    case .rain:
      emitter.emitterShape = .line
      emitter.emitterMode = .outline
      emitter.emitterPosition = CGPoint(x: size.width / 2, y: -8)
      emitter.emitterSize = CGSize(width: size.width + 40, height: 1)
      emitter.emitterCells = [rainCell(), splashCell()]
    case .fire:
      emitter.emitterShape = .line
      emitter.emitterMode = .outline
      emitter.emitterPosition = CGPoint(x: size.width / 2, y: size.height - 4)
      emitter.emitterSize = CGSize(width: size.width * 0.45, height: 1)
      emitter.emitterCells = [fireCell(), emberCell()]
    }
  }

  private func rainCell() -> CAEmitterCell {
    let cell = CAEmitterCell()
    cell.contents = ParticleImages.streak
    cell.birthRate = 70
    cell.lifetime = 1.8
    cell.lifetimeRange = 0.4
    cell.velocity = 520
    cell.velocityRange = 160
    cell.yAcceleration = 280
    cell.emissionLongitude = .pi
    cell.emissionRange = 0.04
    cell.scale = 0.35
    cell.scaleRange = 0.18
    cell.color = NSColor(srgbRed: 0.72, green: 0.82, blue: 1, alpha: 0.55).cgColor
    cell.alphaRange = 0.15
    return cell
  }

  private func splashCell() -> CAEmitterCell {
    let cell = CAEmitterCell()
    cell.contents = ParticleImages.softDot
    cell.birthRate = 18
    cell.lifetime = 0.28
    cell.lifetimeRange = 0.08
    cell.velocity = 40
    cell.velocityRange = 20
    cell.yAcceleration = 80
    cell.emissionLongitude = .pi
    cell.emissionRange = 0.8
    cell.scale = 0.08
    cell.scaleRange = 0.04
    cell.scaleSpeed = -0.15
    cell.alphaSpeed = -1.8
    cell.color = NSColor(srgbRed: 0.8, green: 0.88, blue: 1, alpha: 0.45).cgColor
    cell.emitterCells = nil
    cell.beginTime = 0
    return cell
  }

  private func fireCell() -> CAEmitterCell {
    let cell = CAEmitterCell()
    cell.contents = ParticleImages.softDot
    cell.birthRate = 90
    cell.lifetime = 1.1
    cell.lifetimeRange = 0.35
    cell.velocity = 70
    cell.velocityRange = 30
    cell.yAcceleration = -90
    cell.xAcceleration = 8
    cell.emissionLongitude = -.pi / 2
    cell.emissionRange = 0.28
    cell.scale = 0.55
    cell.scaleRange = 0.25
    cell.scaleSpeed = -0.35
    cell.alphaSpeed = -0.7
    cell.color = NSColor(srgbRed: 1, green: 0.45, blue: 0.08, alpha: 0.85).cgColor
    cell.redRange = 0.15
    cell.greenRange = 0.2
    return cell
  }

  private func emberCell() -> CAEmitterCell {
    let cell = CAEmitterCell()
    cell.contents = ParticleImages.softDot
    cell.birthRate = 14
    cell.lifetime = 1.6
    cell.lifetimeRange = 0.4
    cell.velocity = 110
    cell.velocityRange = 40
    cell.yAcceleration = -40
    cell.emissionLongitude = -.pi / 2
    cell.emissionRange = 0.5
    cell.scale = 0.12
    cell.scaleRange = 0.06
    cell.alphaSpeed = -0.4
    cell.color = NSColor(srgbRed: 1, green: 0.82, blue: 0.35, alpha: 0.7).cgColor
    return cell
  }
}

private enum ParticleImages {
  static let streak: CGImage = makeStreak()
  static let softDot: CGImage = makeSoftDot()

  private static func makeStreak() -> CGImage {
    let width = 4
    let height = 28
    let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { rect in
      NSGradient(
        colors: [
          NSColor.white.withAlphaComponent(0),
          NSColor.white.withAlphaComponent(0.95),
          NSColor.white.withAlphaComponent(0),
        ]
      )?.draw(in: rect, angle: 90)
      return true
    }
    return cgImage(from: image)
  }

  private static func makeSoftDot() -> CGImage {
    let size = 32
    let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
      NSGradient(
        colors: [
          NSColor.white,
          NSColor.white.withAlphaComponent(0),
        ]
      )?.draw(in: NSBezierPath(ovalIn: rect), relativeCenterPosition: .zero)
      return true
    }
    return cgImage(from: image)
  }

  private static func cgImage(from image: NSImage) -> CGImage {
    var rect = NSRect(origin: .zero, size: image.size)
    return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)!
  }
}
