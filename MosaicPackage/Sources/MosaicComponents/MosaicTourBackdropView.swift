import AppKit

/// Static, resolution-independent pools of light. NSGradient's radial drawing
/// uses Quartz shading; the final axial wash meets the reading panel exactly.
/// The artwork stays on a separate view so no gradient obscures its text.
@MainActor
final class MosaicTourBackdropView: NSView {
  var theme: MosaicTheme { didSet { needsDisplay = true } }

  init(theme: MosaicTheme) {
    self.theme = theme
    super.init(frame: .zero)
    wantsLayer = true
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  override var isFlipped: Bool { true }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect) {
    let colors = theme.colors
    let floor = colors.sheetBackground
    floor.setFill()
    bounds.fill()
    let dark = MosaicPalette.isDark(effectiveAppearance)
    let accent = colors.accent
    let light = MosaicPalette.color(MosaicPalette.accent300)
    // All three lobes come from Mosaic's existing accent and slate family.
    glow(accent, opacity: dark ? 0.86 : 0.32, x: 0.18, y: 0.08, radius: 0.78)
    glow(light, opacity: dark ? 0.48 : 0.28, x: 0.9, y: 0.36, radius: 0.58)
    glow(accent, opacity: dark ? 0.5 : 0.2, x: 0.52, y: 0.65, radius: 0.42)
    NSGradient(starting: floor.withAlphaComponent(0), ending: floor)?.draw(
      from: NSPoint(x: 0, y: bounds.height * 0.52),
      to: NSPoint(x: 0, y: bounds.height), options: [.drawsAfterEndingLocation]
    )
  }

  private func glow(_ color: NSColor, opacity: CGFloat, x: CGFloat, y: CGFloat, radius: CGFloat) {
    let center = NSPoint(x: bounds.width * x, y: bounds.height * y)
    NSGradient(
      colorsAndLocations: (color.withAlphaComponent(opacity), 0),
      (color.withAlphaComponent(opacity * 0.45), 0.45),
      (color.withAlphaComponent(0), 1)
    )?.draw(fromCenter: center, radius: 0, toCenter: center, radius: bounds.width * radius)
  }
}
