import AppKit
import MosaicCore

/// One offline robot recipe shared by the picker and tile chrome.
@MainActor
public final class AgentAvatarView: NSView {
  /// The sizes the canvas actually draws a face at, so a picker can prove the
  /// mark still reads there and the hosts cannot drift apart.
  public static let chromeSize: CGFloat = 22
  public static let menuMarkSize: CGFloat = 18
  public static let portraitSize: CGFloat = 96

  public var profile: AgentProfile? {
    didSet {
      setAccessibilityLabel(profile.map { "\($0.name) robot avatar" })
      needsDisplay = true
    }
  }
  public var theme: MosaicTheme = .standard { didSet { needsDisplay = true } }
  /// Paints the recessed plate the face sits in. Choice surfaces use it so a
  /// face reads as a specimen rather than a glyph floating on the sheet.
  public var showsWell = false { didSet { needsDisplay = true } }

  public override init(frame: NSRect) {
    super.init(frame: frame)
    setAccessibilityElement(true)
    setAccessibilityRole(.image)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  public override var isFlipped: Bool { true }

  public override func draw(_ dirtyRect: NSRect) {
    guard let profile else { return }
    var art = bounds
    if showsWell {
      theme.colors.canvasBackground.setFill()
      NSBezierPath(roundedRect: bounds, xRadius: theme.cornerRadiusSmall,
        yRadius: theme.cornerRadiusSmall).fill()
      // The face sits in the well rather than touching its edges.
      art = bounds.insetBy(dx: bounds.width * Self.wellPadding, dy: bounds.height * Self.wellPadding)
    }
    Self.draw(profile: profile, theme: theme, in: art, scale: Self.scale(of: self))
  }

  /// Share of the well left as padding around the face.
  static let wellPadding: CGFloat = 0.10

  /// The same pixel recipe can be painted on a small map without creating views.
  /// Pass `scale` whenever the host is not this view: the artwork snaps to whole
  /// device pixels, and the drawing context transform does not carry the backing
  /// scale — it stays identity inside a layer-backed view.
  public static func draw(
    profile: AgentProfile, theme: MosaicTheme, in bounds: NSRect, scale: CGFloat = 1
  ) {
    LayeredRobotAvatar.draw(profile: profile, theme: theme, in: bounds, scale: scale)
  }

  /// The backing scale a view draws into. Off-screen hosts fall back to the layer.
  public static func scale(of view: NSView) -> CGFloat {
    view.window?.backingScaleFactor ?? view.layer?.contentsScale ?? 1
  }

  /// The face drawn before a tile has a profile. Deliberately not one of the
  /// identity colors: it means "no face yet", not "a profile you forgot".
  public static let placeholder = AgentProfile(
    name: "", avatarSeed: "mosaic-placeholder-v1", faceStyle: .classic)

  /// A profile's mark as an image, for surfaces that need artwork instead of a
  /// view: the sheet header, a context-menu row, a settings button. Pass a nil
  /// profile for the neutral placeholder, so no surface has to reach for an SF
  /// Symbol to mean "profile".
  ///
  /// Pass the destination's `scale`: the bitmap is rendered at that resolution
  /// and tagged with `size` in points. `well` paints the recessed plate the
  /// avatar sits in elsewhere on the canvas.
  public static func mark(
    for profile: AgentProfile?, theme: MosaicTheme, size: CGFloat,
    scale: CGFloat = 2, well: Bool = false
  ) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    let pixels = max(1, Int((size * max(1, scale)).rounded()))
    guard
      let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
      let context = NSGraphicsContext(bitmapImageRep: rep)
    else { return image }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.cgContext.translateBy(x: 0, y: CGFloat(pixels))
    context.cgContext.scaleBy(x: 1, y: -1)
    let bounds = NSRect(x: 0, y: 0, width: size, height: size)
    var art = bounds
    if well {
      theme.colors.canvasBackground.setFill()
      NSBezierPath(roundedRect: bounds, xRadius: theme.cornerRadiusSmall,
        yRadius: theme.cornerRadiusSmall).fill()
      art = bounds.insetBy(dx: size * Self.wellPadding, dy: size * Self.wellPadding)
    }
    LayeredRobotAvatar.draw(
      profile: profile ?? placeholder, theme: theme, in: art, scale: scale,
      baseColor: profile == nil ? MosaicPalette.color(MosaicPalette.slate500) : nil)
    NSGraphicsContext.restoreGraphicsState()
    rep.size = NSSize(width: size, height: size)
    image.addRepresentation(rep)
    // A bitmap must not be a template, or a tinted host would recolor the face.
    image.isTemplate = false
    return image
  }
}
