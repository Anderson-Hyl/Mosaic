import AppKit
import MosaicCore

@MainActor
public final class ParticleHostView: NSView {
  public var isAnimating: Bool { rainView.isAnimating }

  private var wantsAnimation = true
  private var renderTier: NodeRenderTier = .live
  private var seed: UInt64
  private let rainView: WeatherRainView

  public init(seed: UInt64 = 0x4D6F_7361_6963_5261) {
    self.seed = seed
    self.rainView = WeatherRainView(seed: seed)
    super.init(frame: .zero)
    wantsLayer = true
    layer?.backgroundColor = WeatherAtmosphere.look(for: .standard).horizon.nsColor.cgColor
    layer?.masksToBounds = true
    rainView.translatesAutoresizingMaskIntoConstraints = false
    addSubview(rainView)
    NSLayoutConstraint.activate([
      rainView.leadingAnchor.constraint(equalTo: leadingAnchor),
      rainView.trailingAnchor.constraint(equalTo: trailingAnchor),
      rainView.topAnchor.constraint(equalTo: topAnchor),
      rainView.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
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

  func setWeather(_ weather: RainTileConfiguration) {
    rainView.setWeather(weather)
  }

  func setIntensity(_ intensity: RainIntensity) {
    rainView.setIntensity(intensity)
  }

  func setReduceMotionForTesting(_ reduceMotion: Bool?) {
    rainView.setReduceMotionForTesting(reduceMotion)
    refresh()
  }

  var preferredRainFramesPerSecond: Int { rainView.preferredRainFramesPerSecond }
  var renderedRainParticleCount: Int { rainView.renderedParticleCount }
  var rainIntensity: RainIntensity { rainView.rainIntensity }
  var thunderstorm: Bool { rainView.thunderstorm }

  public override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    refresh()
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
    rainView.setAnimating(shouldRun)
  }
}
