import AppKit
import MosaicComponents
import MosaicCore

@MainActor
extension MarketingCapture {
  /// Editorial composition of separately captured native surfaces. Transparency
  /// lets the live Tour backdrop run continuously behind the individual panels.
  func tourArtwork() async throws -> NSImage? {
    switch shot {
    case .tourBeside:
      return try TourArtworkStage.render(
        .review(
          session: tileImage(scene.grokPayments), diff: gitDetailImage(),
          note: tileImage(scene.notePayments)),
        appearance: appearanceName
      )
    case .tourGlance:
      let overview = try image()
      let destination = try MarketingCapture(
        shot: .tourWaiting, appearance: appearanceName, scene: scene)
      defer { destination.tearDown() }
      try await destination.show()
      return try TourArtworkStage.render(
        .overview(map: overview, session: destination.tileImage(scene.grokPayments)),
        appearance: appearanceName
      )
    default: return nil
    }
  }
}

@MainActor
private final class TourArtworkStage: NSView {
  enum Contents {
    case review(session: NSImage, diff: NSImage, note: NSImage)
    case overview(map: NSImage, session: NSImage)
  }

  private let contents: Contents
  private let theme = MosaicTheme.standard

  init(contents: Contents) {
    self.contents = contents
    super.init(frame: NSRect(x: 0, y: 0, width: 660, height: 412))
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
  override var isFlipped: Bool { true }

  static func render(_ contents: Contents, appearance: NSAppearance.Name) throws -> NSImage {
    let view = TourArtworkStage(contents: contents)
    view.appearance = NSAppearance(named: appearance)
    let window = NSWindow(
      contentRect: view.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = view.appearance
    window.contentView = view
    defer { window.close() }
    view.layoutSubtreeIfNeeded()
    guard
      let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 1320, pixelsHigh: 824,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
      )
    else { throw MarketingCaptureError.missingBitmap }
    rep.size = view.bounds.size
    view.cacheDisplay(in: view.bounds, to: rep)
    let image = NSImage(size: view.bounds.size)
    image.addRepresentation(rep)
    return image
  }

  override func draw(_ dirtyRect: NSRect) {
    switch contents {
    case .review(let session, let diff, let note):
      caption("THE CONVERSATION", x: 28, y: 8)
      card(session, frame: NSRect(x: 24, y: 32, width: 408, height: 183))
      caption("YOUR DECISION", x: 32, y: 242)
      card(note, frame: NSRect(x: 28, y: 266, width: 188, height: 108))
      caption("GIT DIFF", x: 452, y: 150)
      // The detail is the Git view's real preview stack, including its filename
      // and attributed working-tree diff, with a larger readable foreground.
      card(diff, frame: NSRect(x: 228, y: 178, width: 408, height: 196), padding: 12)
    case .overview(let map, let session):
      caption("SEE THE WHOLE ROOM", x: 28, y: 16)
      card(map, frame: NSRect(x: 24, y: 44, width: 396, height: 259))
      keycap("⌥ O", frame: NSRect(x: 460, y: 40, width: 76, height: 44))
      label("Overview", x: 452, y: 96, font: theme.fontHeadline)
      connector()
      label("Pick a tile.", x: 28, y: 330, font: theme.fontTitle)
      label("Return to its live session.", x: 28, y: 358, font: theme.fontMenu)
      card(session, frame: NSRect(x: 248, y: 180, width: 384, height: 188))
      let cursor = NSCursor.arrow.image
      cursor.draw(
        in: NSRect(x: 150, y: 125, width: cursor.size.width, height: cursor.size.height),
        from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
  }

  private func card(_ image: NSImage, frame: NSRect, padding: CGFloat = 0) {
    let radius = padding == 0 ? theme.cornerRadiusMedium : theme.cornerRadiusLarge
    let path = NSBezierPath(roundedRect: frame, xRadius: radius, yRadius: radius)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    let strength: CGFloat = MosaicPalette.isDark(effectiveAppearance) ? 1 : 0.6
    shadow.shadowColor = NSColor.black.withAlphaComponent(
      CGFloat(theme.shadowMedium.opacity) * strength)
    shadow.shadowBlurRadius = theme.shadowMedium.radius
    shadow.shadowOffset = NSSize(width: 0, height: theme.shadowMedium.offsetY)
    shadow.set()
    theme.colors.panelBackground.setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGraphicsContext.saveGraphicsState()
    path.addClip()
    let well = frame.insetBy(dx: padding, dy: padding)
    let scale = min(well.width / image.size.width, well.height / image.size.height)
    let fitted = NSRect(
      x: well.minX, y: well.minY,
      width: image.size.width * scale, height: image.size.height * scale)
    image.draw(
      in: fitted, from: .zero, operation: .sourceOver,
      fraction: 1, respectFlipped: true, hints: nil)
    NSGraphicsContext.restoreGraphicsState()
    theme.colors.sheetHairline.setStroke()
    path.lineWidth = 1
    path.stroke()
  }

  private func caption(_ text: String, x: CGFloat, y: CGFloat) {
    label(text, x: x, y: y, font: theme.fontCaptionSemibold)
  }

  private func label(_ text: String, x: CGFloat, y: CGFloat, font: NSFont) {
    (text as NSString).draw(
      at: NSPoint(x: x, y: y),
      withAttributes: [
        .font: font, .foregroundColor: theme.colors.text.withAlphaComponent(0.85),
      ])
  }

  private func keycap(_ text: String, frame: NSRect) {
    let path = NSBezierPath(
      roundedRect: frame, xRadius: theme.cornerRadiusMedium, yRadius: theme.cornerRadiusMedium)
    theme.colors.panelBackground.setFill()
    path.fill()
    theme.colors.sheetHairline.setStroke()
    path.stroke()
    label(text, x: frame.minX + 18, y: frame.minY + 10, font: theme.fontDisplay)
  }

  private func connector() {
    let path = NSBezierPath()
    path.move(to: NSPoint(x: 136, y: 167))
    path.curve(
      to: NSPoint(x: 260, y: 216), controlPoint1: NSPoint(x: 144, y: 212),
      controlPoint2: NSPoint(x: 205, y: 216))
    path.lineWidth = 2
    theme.colors.accent.setStroke()
    path.stroke()
  }
}
