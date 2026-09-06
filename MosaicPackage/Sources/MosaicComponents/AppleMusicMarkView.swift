import AppKit
import MosaicCore

@MainActor
public final class AppleMusicMarkView: NSView {
  public private(set) var showsArtwork = false
  public private(set) var showsPlayingIndicator = false
  var cornerRadiusForTesting: CGFloat { layer?.cornerRadius ?? 0 }

  private let gradientLayer = CAGradientLayer()
  private let artworkLayer = CALayer()
  private let dimLayer = CALayer()
  private let barsHost = CALayer()
  private let barLayers = (0..<3).map { _ in CALayer() }
  private let noteView = NSImageView(frame: .zero)
  private var noteSizeConstraint: NSLayoutConstraint?
  private var isPlaying = false
  private var artworkSource: NSImage?
  private var hasAppliedArtwork = false
  var barAnimationStartsForTesting = 0

  public override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.masksToBounds = true

    gradientLayer.startPoint = CGPoint(x: 0.5, y: 1)
    gradientLayer.endPoint = CGPoint(x: 0.5, y: 0)
    gradientLayer.colors = [
      Self.markTop.cgColor,
      Self.markBottom.cgColor,
    ]

    artworkLayer.contentsGravity = .resizeAspectFill
    artworkLayer.isHidden = true
    dimLayer.backgroundColor = NSColor.black.withAlphaComponent(0.38).cgColor
    dimLayer.isHidden = true
    barsHost.isHidden = true

    noteView.imageScaling = .scaleProportionallyDown
    noteView.imageAlignment = .alignCenter
    noteView.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)
    noteView.contentTintColor = .white
    noteView.translatesAutoresizingMaskIntoConstraints = false

    layer?.insertSublayer(gradientLayer, at: 0)
    layer?.addSublayer(artworkLayer)
    layer?.addSublayer(dimLayer)
    layer?.addSublayer(barsHost)
    for bar in barLayers {
      bar.backgroundColor = NSColor.white.cgColor
      barsHost.addSublayer(bar)
    }
    addSubview(noteView)

    let noteSize = noteView.widthAnchor.constraint(equalToConstant: 10)
    noteSizeConstraint = noteSize
    NSLayoutConstraint.activate([
      noteView.centerXAnchor.constraint(equalTo: centerXAnchor),
      noteView.centerYAnchor.constraint(equalTo: centerYAnchor),
      noteSize,
      noteView.heightAnchor.constraint(equalTo: noteView.widthAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public func apply(artwork: NSImage?, isBound: Bool = false, isPlaying: Bool = false) {
    if !hasAppliedArtwork || artwork !== artworkSource {
      if let artwork, let cgImage = Self.cgImage(from: artwork) {
        hasAppliedArtwork = true
        artworkSource = artwork
        showsArtwork = true
        artworkLayer.contents = cgImage
        artworkLayer.isHidden = false
        gradientLayer.isHidden = true
      } else if !(isBound && showsArtwork) {
        hasAppliedArtwork = true
        artworkSource = artwork
        showsArtwork = false
        artworkLayer.contents = nil
        artworkLayer.isHidden = true
        gradientLayer.isHidden = false
      }
    }
    layer?.borderWidth = isBound ? 1 : 0
    layer?.borderColor = isBound ? Self.markBottom.cgColor : nil
    self.isPlaying = isPlaying
    refreshPlaying()
  }

  public override func layout() {
    super.layout()
    let side = min(bounds.width, bounds.height)
    layer?.cornerRadius = side / 2
    gradientLayer.frame = bounds
    artworkLayer.frame = bounds
    dimLayer.frame = bounds
    barsHost.frame = bounds
    layoutBars(side: side)
    let note = max(8, (side * 0.48).rounded())
    noteSizeConstraint?.constant = note
    noteView.symbolConfiguration = .init(pointSize: max(7, note * 0.72), weight: .semibold)
    refreshBackingScale()
  }

  public override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    refreshPlaying()
  }

  public override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    refreshBackingScale()
  }

  private func refreshPlaying() {
    showsPlayingIndicator = isPlaying
    dimLayer.isHidden = !(isPlaying && showsArtwork)
    barsHost.isHidden = !isPlaying
    noteView.isHidden = showsArtwork || isPlaying
    layoutBars(side: min(bounds.width, bounds.height))
    syncPlayingAnimation()
  }

  private func layoutBars(side: CGFloat) {
    guard side > 0 else { return }
    let barWidth = max(1.5, (side * 0.10 * 2).rounded() / 2)
    let gap = max(1.5, (side * 0.08 * 2).rounded() / 2)
    let maxHeight = max(6, (side * 0.52).rounded())
    let total = barWidth * 3 + gap * 2
    let originX = ((side - total) / 2).rounded()
    let originY = ((side - maxHeight) / 2).rounded()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for (index, bar) in barLayers.enumerated() {
      bar.anchorPoint = CGPoint(x: 0.5, y: 0)
      bar.bounds = CGRect(x: 0, y: 0, width: barWidth, height: maxHeight)
      bar.position = CGPoint(
        x: originX + CGFloat(index) * (barWidth + gap) + barWidth / 2,
        y: originY
      )
      bar.cornerRadius = barWidth / 2
      bar.backgroundColor = NSColor.white.cgColor
    }
    CATransaction.commit()
  }

  private func syncPlayingAnimation() {
    let key = "mosaic.soundtrack.bar"
    let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    let attached = window != nil
    guard isPlaying, attached else {
      for bar in barLayers {
        bar.removeAnimation(forKey: key)
        bar.transform = CATransform3DIdentity
      }
      return
    }
    if reduceMotion {
      let scales: [CGFloat] = [0.55, 0.85, 0.4]
      for (index, bar) in barLayers.enumerated() {
        bar.removeAnimation(forKey: key)
        bar.transform = CATransform3DMakeScale(1, scales[index], 1)
      }
      return
    }
    // A repaint per player tick must not restart the bars mid-bounce.
    guard barLayers.contains(where: { $0.animation(forKey: key) == nil }) else { return }
    barAnimationStartsForTesting += 1
    for (index, bar) in barLayers.enumerated() {
      bar.removeAnimation(forKey: key)
      bar.transform = CATransform3DIdentity
      let anim = CABasicAnimation(keyPath: "transform.scale.y")
      anim.fromValue = 0.28
      anim.toValue = 1
      anim.duration = [0.32, 0.44, 0.38][index]
      anim.autoreverses = true
      anim.repeatCount = .infinity
      anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      anim.beginTime = CACurrentMediaTime() + [0, 0.12, 0.05][index]
      bar.add(anim, forKey: key)
    }
  }

  private func refreshBackingScale() {
    let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    layer?.contentsScale = scale
    gradientLayer.contentsScale = scale
    artworkLayer.contentsScale = scale
    dimLayer.contentsScale = scale
    barsHost.contentsScale = scale
    for bar in barLayers {
      bar.contentsScale = scale
    }
  }

  private static let markTop = NSColor(srgbRed: 251 / 255, green: 77 / 255, blue: 133 / 255, alpha: 1)
  private static let markBottom = NSColor(
    srgbRed: MosaicBrand.appleMusicTint.red,
    green: MosaicBrand.appleMusicTint.green,
    blue: MosaicBrand.appleMusicTint.blue,
    alpha: 1
  )

  private static func cgImage(from image: NSImage) -> CGImage? {
    var rect = CGRect(origin: .zero, size: image.size)
    return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
  }
}
