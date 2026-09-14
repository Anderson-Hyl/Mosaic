import AppKit
import MosaicCore

/// One offline robot recipe shared by the picker and tile chrome.
@MainActor
public final class AgentAvatarView: NSView {
  public var profile: AgentProfile? {
    didSet {
      setAccessibilityLabel(profile.map { "\($0.name) robot avatar" })
      needsDisplay = true
    }
  }
  public var theme: MosaicTheme = .standard { didSet { needsDisplay = true } }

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
    Self.draw(profile: profile, theme: theme, in: bounds)
  }

  /// The same pixel recipe can be painted on a small map without creating views.
  public static func draw(profile: AgentProfile, theme: MosaicTheme, in bounds: NSRect) {
    if profile.avatarRecipe == .layered {
      LayeredRobotAvatar.draw(profile: profile, theme: theme, in: bounds)
      return
    }
    let code = profile.avatarCode
    let unit = min(bounds.width, bounds.height) / 16
    let origin = NSPoint(x: bounds.midX - 8 * unit, y: bounds.midY - 8 * unit)
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current?.shouldAntialias = false
    func block(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ color: NSColor) {
      color.setFill()
      NSRect(x: origin.x + CGFloat(x) * unit, y: origin.y + CGFloat(y) * unit,
        width: CGFloat(w) * unit, height: CGFloat(h) * unit).fill()
    }
    let metal = profile.color.map { MosaicPalette.color($0.rgba) } ?? theme.colors.accent
    let screen = theme.colors.background
    let light = theme.colors.text
    if profile.faceStyle != .classic {
      let blink = Int((code >> 3) & 1)
      switch profile.faceStyle {
      case .visor:
        block(3, 3, 10, 11, metal)
        block(1, 6, 2, 5, metal)
        block(13, 6, 2, 5, metal)
        block(4, 5, 8, 5, screen)
        block(5, 6 + blink, 6, 1, light)
        block(6, 12, 4, 1, screen)
        block(7, 1, 2, 2, metal)
      case .cyclops:
        block(4, 2, 8, 12, metal)
        block(2, 4, 12, 8, metal)
        block(5, 4, 6, 6, screen)
        block(6 + blink, 5, 3, 3, light)
        block(6, 12, 4, 1, screen)
        block(2, 7, 1, 3, light)
        block(13, 7, 1, 3, light)
      case .cat:
        block(2, 1, 3, 5, metal)
        block(11, 1, 3, 5, metal)
        block(2, 5, 12, 8, metal)
        block(4, 12, 8, 2, metal)
        block(4, 6, 8, 5, screen)
        block(5, 7, 1 + blink, 2, light)
        block(10 - blink, 7, 1 + blink, 2, light)
        block(7, 10, 2, 1, metal)
        block(0, 9, 3, 1, light)
        block(13, 9, 3, 1, light)
      case .satellite:
        block(5, 3, 6, 10, metal)
        block(1, 5, 3, 7, metal)
        block(12, 5, 3, 7, metal)
        block(4, 7, 8, 2, metal)
        block(6, 5, 4, 5, screen)
        block(7, 6 + blink, 2, 2, light)
        block(7, 0, 2, 3, metal)
        block(6, 0, 4, 1, light)
        block(6, 14, 4, 1, metal)
      case .arcade:
        block(3, 1, 10, 13, metal)
        block(4, 3, 8, 7, screen)
        block(5, 5, 2, 2 - blink, light)
        block(9, 5, 2, 2 - blink, light)
        block(7, 8, 2, 1, light)
        block(5, 11, 1, 3, screen)
        block(4, 12, 3, 1, screen)
        block(10, 12, 1, 1, light)
        block(3, 15, 10, 1, metal)
      case .classic: break
      }
      return
    }
    let wide = Int(code & 1)
    block(3 - wide, 4, 10 + wide * 2, 9, metal)
    block(4, 3, 8, 1, metal)
    block(4, 13, 8, 1, metal)
    block(4 - wide, 5, 8 + wide * 2, 6, screen)
    // Antenna/ears and eyes supply distinct silhouettes even in monochrome.
    if (code >> 7) & 1 == 0 {
      block(7, 1, 2, 3, metal)
      block(6, 0, 4, 1, light)
    } else {
      block(3, 1, 1, 3, metal)
      block(12, 1, 1, 3, metal)
      block(2, 0, 3, 1, light)
      block(11, 0, 3, 1, light)
    }
    let ears = Int((code >> 2) & 1) + 1
    block(0, 6, 2, ears + 2, metal)
    block(14, 6, 2, ears + 2, metal)
    let eyeHeight = Int((code >> 3) & 1) + 1
    let eyeInset = Int((code >> 4) & 1)
    block(4 + eyeInset, 6, 2, eyeHeight, light)
    block(10 - eyeInset, 6, 2, eyeHeight, light)
    if (code >> 5) & 1 == 0 {
      block(6, 9, 4, 1, light)
    } else {
      block(6, 9, 1, 1, light)
      block(9, 9, 1, 1, light)
      block(7, 10, 2, 1, light)
    }
    for column in 0..<4 where (code >> (8 + column)) & 1 != 0 {
      block(4 + column * 2, 12, 1, 1, screen)
    }
    block(5, 14, 2, 2, metal)
    block(9, 14, 2, 2, metal)
  }
}
