import AppKit
import MosaicCore

@MainActor
public final class AppleMusicMarkView: NSView {
  public private(set) var showsArtwork = false
  var cornerRadiusForTesting: CGFloat { layer?.cornerRadius ?? 0 }

  private let gradientLayer = CAGradientLayer()
  private let artworkLayer = CALayer()
  private let noteView = NSImageView(frame: .zero)
  private var noteSizeConstraint: NSLayoutConstraint?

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

    noteView.imageScaling = .scaleProportionallyDown
    noteView.imageAlignment = .alignCenter
    noteView.image = NSImage(systemSymbolName: "music.note", accessibilityDescription: nil)
    noteView.contentTintColor = .white
    noteView.translatesAutoresizingMaskIntoConstraints = false

    layer?.insertSublayer(gradientLayer, at: 0)
    layer?.addSublayer(artworkLayer)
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

  public func apply(artwork: NSImage?, isBound: Bool = false) {
    if let artwork, let cgImage = Self.cgImage(from: artwork) {
      showsArtwork = true
      artworkLayer.contents = cgImage
      artworkLayer.isHidden = false
      gradientLayer.isHidden = true
      noteView.isHidden = true
    } else {
      showsArtwork = false
      artworkLayer.contents = nil
      artworkLayer.isHidden = true
      gradientLayer.isHidden = false
      noteView.isHidden = false
    }
    layer?.borderWidth = isBound ? 1 : 0
    layer?.borderColor = isBound ? Self.markBottom.cgColor : nil
  }

  public override func layout() {
    super.layout()
    let side = min(bounds.width, bounds.height)
    layer?.cornerRadius = side / 2
    gradientLayer.frame = bounds
    artworkLayer.frame = bounds
    let note = max(8, (side * 0.48).rounded())
    noteSizeConstraint?.constant = note
    noteView.symbolConfiguration = .init(pointSize: max(7, note * 0.72), weight: .semibold)
    refreshBackingScale()
  }

  public override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    refreshBackingScale()
  }

  private func refreshBackingScale() {
    let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    layer?.contentsScale = scale
    gradientLayer.contentsScale = scale
    artworkLayer.contentsScale = scale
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
