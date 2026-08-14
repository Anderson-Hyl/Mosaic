import AppKit
import MosaicCore
import QuartzCore

@MainActor
public final class ParticleHostView: NSView {
  public enum Effect: Equatable, Sendable {
    case rain
    case fire
  }

  public var isAnimating: Bool {
    switch effect {
    case .rain: rainView.isAnimating
    case .fire: fireIsAnimating
    }
  }

  private var effect: Effect
  private var wantsAnimation = true
  private var renderTier: NodeRenderTier = .live
  private var seed: UInt64
  private let rainView: WeatherRainView
  private let emitter = CAEmitterLayer()
  private var lastSize: CGSize = .zero
  private var fireIsAnimating = false

  public init(effect: Effect, seed: UInt64 = 0x4D6F_7361_6963_5261) {
    self.effect = effect
    self.seed = seed
    self.rainView = WeatherRainView(seed: seed)
    super.init(frame: .zero)
    wantsLayer = true
    layer?.backgroundColor = NSColor.black.cgColor
    layer?.masksToBounds = true
    emitter.masksToBounds = true
    layer?.addSublayer(emitter)
    rainView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(rainView)
    NSLayoutConstraint.activate([
      rainView.leadingAnchor.constraint(equalTo: leadingAnchor),
      rainView.trailingAnchor.constraint(equalTo: trailingAnchor),
      rainView.topAnchor.constraint(equalTo: topAnchor),
      rainView.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
    applyVisibility()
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
    refresh()
  }

  public func setAnimating(_ animating: Bool) {
    wantsAnimation = animating
    refresh()
  }

  func setRenderTier(_ tier: NodeRenderTier) {
    renderTier = tier
    rainView.setRenderTier(tier)
    refresh()
  }

  func setSeed(_ seed: UInt64) {
    guard self.seed != seed else { return }
    self.seed = seed
    rainView.setSeed(seed)
  }

  func setReduceMotionForTesting(_ reduceMotion: Bool?) {
    rainView.setReduceMotionForTesting(reduceMotion)
    refresh()
  }

  var preferredRainFramesPerSecond: Int { rainView.preferredRainFramesPerSecond }
  var renderedRainParticleCount: Int { rainView.renderedParticleCount }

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
    let shouldRun =
      wantsAnimation
      && renderTier != .thumbnail
      && window != nil
      && !isHiddenOrHasHiddenAncestor
    rainView.setAnimating(shouldRun && effect == .rain)
    if effect == .fire, shouldRun {
      fireIsAnimating = true
      layoutEmitter()
    } else {
      fireIsAnimating = false
      emitter.birthRate = 0
    }
  }

  private func layoutEmitter() {
    let size = bounds.size
    guard size.width > 1, size.height > 1 else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    emitter.frame = bounds
    applyVisibility()
    if effect == .fire, size != lastSize || emitter.emitterCells == nil {
      lastSize = size
      applyEffect(in: size)
    }
    emitter.birthRate = (effect == .fire && fireIsAnimating) ? 1 : 0
    CATransaction.commit()
  }

  private func applyVisibility() {
    rainView.isHidden = effect != .rain
    emitter.isHidden = effect != .fire
  }

  private func applyEffect(in size: CGSize) {
    switch effect {
    case .rain:
      break
    case .fire:
      emitter.emitterShape = .line
      emitter.emitterMode = .outline
      emitter.emitterPosition = CGPoint(x: size.width / 2, y: size.height - 4)
      emitter.emitterSize = CGSize(width: size.width * 0.45, height: 1)
      emitter.emitterCells = [fireCell(), emberCell()]
    }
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
  static let softDot: CGImage = makeSoftDot()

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
