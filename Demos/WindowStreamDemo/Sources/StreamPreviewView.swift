import AppKit
import CoreVideo

/// Draws ScreenCaptureKit frames and (optionally) maps clicks into the
/// letterboxed content for input forwarding experiments.
@MainActor
final class StreamPreviewView: NSView {
  private let imageLayer = CALayer()
  private let placeholderLabel = NSTextField(labelWithString: "Pick a window to start streaming")
  private let crosshairLayer = CAShapeLayer()

  /// Content pixel aspect (width / height) of the last frame.
  private(set) var contentAspect: CGFloat = 16 / 9
  /// When true, clicks inside the letterboxed image call `onContentClick`.
  var clickThroughEnabled = false {
    didSet { window?.invalidateCursorRects(for: self) }
  }

  /// Normalized point in the video content: (0,0) top-left, (1,1) bottom-right.
  var onContentClick: ((CGPoint) -> Void)?

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer?.backgroundColor = NSColor.black.cgColor
    layer?.masksToBounds = true
    layer?.cornerRadius = 8

    imageLayer.contentsGravity = .resizeAspect
    imageLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
    layer?.addSublayer(imageLayer)

    crosshairLayer.fillColor = nil
    crosshairLayer.strokeColor = NSColor.systemYellow.withAlphaComponent(0.9).cgColor
    crosshairLayer.lineWidth = 1
    crosshairLayer.isHidden = true
    layer?.addSublayer(crosshairLayer)

    placeholderLabel.font = .systemFont(ofSize: 13, weight: .medium)
    placeholderLabel.textColor = .secondaryLabelColor
    placeholderLabel.alignment = .center
    placeholderLabel.maximumNumberOfLines = 0
    placeholderLabel.lineBreakMode = .byWordWrapping
    placeholderLabel.translatesAutoresizingMaskIntoConstraints = false
    addSubview(placeholderLabel)
    NSLayoutConstraint.activate([
      placeholderLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
      placeholderLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
      placeholderLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 16),
      placeholderLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -16),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  /// Top-left origin so video rows and click math share one space.
  override var isFlipped: Bool { true }

  override func layout() {
    super.layout()
    imageLayer.frame = bounds
  }

  override func resetCursorRects() {
    if clickThroughEnabled, imageLayer.contents != nil {
      addCursorRect(bounds, cursor: .crosshair)
    } else {
      addCursorRect(bounds, cursor: .arrow)
    }
  }

  func display(pixelBuffer: CVPixelBuffer) {
    let width = CGFloat(CVPixelBufferGetWidth(pixelBuffer))
    let height = CGFloat(CVPixelBufferGetHeight(pixelBuffer))
    if height > 0 {
      contentAspect = width / height
    }

    if let surface = CVPixelBufferGetIOSurface(pixelBuffer)?.takeUnretainedValue() {
      imageLayer.contents = surface
    } else {
      imageLayer.contents = pixelBuffer
    }
    imageLayer.contentsScale = window?.backingScaleFactor ?? 2
    placeholderLabel.isHidden = true
    window?.invalidateCursorRects(for: self)
  }

  func showPlaceholder(_ text: String) {
    imageLayer.contents = nil
    placeholderLabel.stringValue = text
    placeholderLabel.isHidden = false
    crosshairLayer.isHidden = true
    window?.invalidateCursorRects(for: self)
  }

  // MARK: - Letterbox geometry (matches `.resizeAspect`)

  /// The rectangle inside `bounds` where the video is actually drawn.
  func letterboxedContentRect() -> CGRect {
    let viewSize = bounds.size
    guard viewSize.width > 1, viewSize.height > 1, contentAspect > 0 else {
      return bounds
    }
    let viewAspect = viewSize.width / viewSize.height
    if viewAspect > contentAspect {
      // View is wider → pillarbox.
      let height = viewSize.height
      let width = height * contentAspect
      let x = (viewSize.width - width) / 2
      return CGRect(x: x, y: 0, width: width, height: height)
    } else {
      // View is taller → letterbox.
      let width = viewSize.width
      let height = width / contentAspect
      let y = (viewSize.height - height) / 2
      return CGRect(x: 0, y: y, width: width, height: height)
    }
  }

  /// Maps a view-local point to normalized content coordinates, or nil if in the bar.
  func normalizedContentPoint(at local: CGPoint) -> CGPoint? {
    let rect = letterboxedContentRect()
    guard rect.width > 0, rect.height > 0, rect.contains(local) else { return nil }
    let nx = (local.x - rect.minX) / rect.width
    let ny = (local.y - rect.minY) / rect.height
    return CGPoint(
      x: min(1, max(0, nx)),
      y: min(1, max(0, ny))
    )
  }

  // MARK: - Clicks

  override func mouseDown(with event: NSEvent) {
    guard clickThroughEnabled, imageLayer.contents != nil else {
      super.mouseDown(with: event)
      return
    }
    let local = convert(event.locationInWindow, from: nil)
    guard let normalized = normalizedContentPoint(at: local) else {
      super.mouseDown(with: event)
      return
    }
    flashCrosshair(at: local)
    onContentClick?(normalized)
  }

  private func flashCrosshair(at point: CGPoint) {
    let size: CGFloat = 14
    let path = CGMutablePath()
    path.move(to: CGPoint(x: point.x - size, y: point.y))
    path.addLine(to: CGPoint(x: point.x + size, y: point.y))
    path.move(to: CGPoint(x: point.x, y: point.y - size))
    path.addLine(to: CGPoint(x: point.x, y: point.y + size))
    crosshairLayer.path = path
    crosshairLayer.frame = bounds
    crosshairLayer.isHidden = false
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
      self?.crosshairLayer.isHidden = true
    }
  }
}
