import AppKit
import MosaicComponents
import MosaicCore

/// Native button interaction with an explicit, non-audio-reactive playing indicator.
@MainActor
final class SoundtrackToolbarButton: NSButton {
  private let symbolView = PassthroughSymbolView()
  private(set) var isPlaying = false
  private(set) var isAnimatingPlayback = false
  private var playingTint = NSColor.controlAccentColor
  private let bars = (0..<5).map { _ in CALayer() }
  private static let animationKey = "mosaic.toolbar.soundtrack.level"
  var playbackAnimationCount: Int { bars.filter { $0.animation(forKey: Self.animationKey) != nil }.count }

  init(target: AnyObject?, action: Selector?) {
    super.init(frame: .zero)
    self.target = target
    self.action = action
    title = ""
    bezelStyle = .automatic
    imagePosition = .imageOnly
    // Reserve native image-button metrics without a second visible image.
    image = NSImage(size: NSSize(width: 18, height: 18))
    if #available(macOS 26.0, *) { borderShape = .circle }
    setButtonType(.momentaryPushIn)
    setAccessibilityLabel("Soundtrack")
    wantsLayer = true
    for bar in bars {
      bar.backgroundColor = NSColor.white.cgColor
      bar.cornerRadius = 1
      bar.isHidden = true
      layer?.addSublayer(bar)
    }
    symbolView.translatesAutoresizingMaskIntoConstraints = false
    symbolView.imageScaling = .scaleProportionallyDown
    symbolView.imageFrameStyle = .none
    symbolView.setAccessibilityElement(false)
    addSubview(symbolView)
    NSLayoutConstraint.activate([
      symbolView.centerXAnchor.constraint(equalTo: centerXAnchor),
      symbolView.centerYAnchor.constraint(equalTo: centerYAnchor),
      symbolView.widthAnchor.constraint(equalToConstant: 18),
      symbolView.heightAnchor.constraint(equalToConstant: 18),
    ])
    updateSymbol()
    NSWorkspace.shared.notificationCenter.addObserver(self,
      selector: #selector(accessibilityOptionsChanged),
      name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  func update(isPlaying: Bool, tint: NSColor) {
    playingTint = tint
    if self.isPlaying != isPlaying {
      self.isPlaying = isPlaying
      updateSymbol()
    }
    refreshTint()
    refreshAnimation()
  }

  override var isEnabled: Bool {
    didSet {
      refreshTint()
      refreshAnimation()
    }
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    refreshAnimation()
  }

  @objc private func accessibilityOptionsChanged() { refreshAnimation() }

  private func updateSymbol() {
    symbolView.image = NSImage(systemSymbolName: "music.note",
      accessibilityDescription: nil)
    symbolView.isHidden = isPlaying
    for bar in bars { bar.isHidden = !isPlaying }
    needsDisplay = true
    needsLayout = true
  }

  static func updateAppearance(of item: NSToolbarItem, playing: Bool) {
    let red = MosaicBrand.appleMusicTint
    let color = NSColor(srgbRed: red.red, green: red.green, blue: red.blue, alpha: 1)
    if #available(macOS 26.0, *) {
      item.style = playing ? .prominent : .plain
      item.backgroundTintColor = playing ? color : nil
    } else {
      (item.view as? NSButton)?.bezelColor = playing ? color : nil
    }
  }

  override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for (index, bar) in bars.enumerated() {
      bar.bounds = CGRect(x: 0, y: 0, width: 2, height: 14)
      bar.position = CGPoint(x: bounds.midX + CGFloat(index - 2) * 3.5, y: bounds.midY)
      bar.contentsScale = window?.backingScaleFactor ?? 2
      if !isAnimatingPlayback {
        bar.transform = CATransform3DMakeScale(1, [0.4, 0.7, 1, 0.7, 0.4][index], 1)
      }
    }
    CATransaction.commit()
  }

  private func refreshTint() {
    symbolView.contentTintColor = isEnabled ? (isPlaying ? playingTint : .labelColor) : .disabledControlTextColor
    needsDisplay = true
  }

  static func shouldAnimate(playing: Bool, enabled: Bool, attached: Bool, reduceMotion: Bool) -> Bool {
    playing && enabled && attached && !reduceMotion
  }

  private func refreshAnimation() {
    let animate = Self.shouldAnimate(playing: isPlaying, enabled: isEnabled, attached: window != nil,
      reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    guard animate != isAnimatingPlayback || (!animate && playbackAnimationCount > 0) else { return }
    isAnimatingPlayback = animate
    if animate {
      for (index, bar) in bars.enumerated() {
        let animation = CAKeyframeAnimation(keyPath: "transform.scale.y")
        animation.values = [0.3, 0.85, 0.45, 1, 0.3]
        animation.keyTimes = [0, 0.25, 0.5, 0.75, 1]
        animation.duration = [0.85, 1.1, 0.95, 1.2, 1.0][index]
        animation.repeatCount = .infinity
        animation.beginTime = CACurrentMediaTime() - Double(index) * 0.19
        bar.add(animation, forKey: Self.animationKey)
      }
    } else {
      for (index, bar) in bars.enumerated() {
        bar.removeAnimation(forKey: Self.animationKey)
        bar.transform = CATransform3DMakeScale(1, [0.4, 0.7, 1, 0.7, 0.4][index], 1)
      }
    }
  }
}

@MainActor
private final class PassthroughSymbolView: NSImageView {
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
