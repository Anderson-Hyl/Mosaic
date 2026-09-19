import AppKit
import MosaicCore

/// Original Mosaic artwork on a 24-unit grid. A shared recipe keeps the picker,
/// title chrome and minimap recognizable at every size, without image assets.
@MainActor
enum LayeredRobotAvatar {
  static func draw(
    profile: AgentProfile, theme: MosaicTheme, in bounds: NSRect, scale: CGFloat = 1,
    baseColor: NSColor? = nil
  ) {
    guard bounds.width > 0, bounds.height > 0 else { return }
    let traits = RobotAvatarTraits(seed: profile.avatarCode)
    let colors = Colors(base: baseColor ?? MosaicPalette.color(profile.color.rgba))
    // Pixel art only reads when a unit is a whole number of device pixels: 44 pt
    // on a 2x display is 3.67 px per unit, which is what smeared the face
    // previews. Below two device pixels per unit the 24 unit recipe cannot
    // survive at all, so tiny hosts (the 20 pt waiting pill, the 22 pt chrome
    // avatar) fall back to a 12 unit grid — the same reason the reference art
    // switches to an 8x8 grid at 32 px. Then snap, centre and stay on grid.
    let scale = max(1, scale)
    let device = min(bounds.width, bounds.height) * scale
    let fine = (device / 24).rounded(.down) >= 2
    let units = fine ? 24 : 12
    let step = fine ? 1 : 2
    let unitDevice = max(1, (device / CGFloat(units)).rounded(.down))
    let unit = unitDevice / scale
    let side = CGFloat(units) * unit
    let origin = NSPoint(
      x: ((bounds.midX - side / 2) * scale).rounded(.down) / scale,
      y: ((bounds.midY - side / 2) * scale).rounded(.down) / scale
    )
    // Panel work needs at least three device pixels per unit to survive.
    let detailed = unitDevice >= 3
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current?.shouldAntialias = false
    /// Coordinates are authored on the 24 unit grid; a coarse tier folds them
    /// onto the 12 unit grid, keeping every shape at least one unit wide.
    func block(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ color: NSColor) {
      let cx = x / step
      let cy = y / step
      let cw = max(1, (w + step - 1) / step)
      let ch = max(1, (h + step - 1) / step)
      color.setFill()
      NSRect(x: origin.x + CGFloat(cx) * unit, y: origin.y + CGFloat(cy) * unit,
        width: CGFloat(cw) * unit, height: CGFloat(ch) * unit).fill()
    }
    func shell(_ x: Int, _ y: Int, _ w: Int, _ h: Int) {
      block(x, y, w, h, colors.shadow)
      block(x, y, w - 1, h - 1, colors.body)
      block(x, y, w - 1, 1, colors.highlight)
      if detailed { block(x, y + 1, 1, h - 2, colors.highlight) }
    }

    // The family owns the silhouette; the seed owns its modular details.
    switch profile.faceStyle {
    case .classic:
      let inset = traits.shell == 0 ? 1 : 0
      shell(3 + inset, 5, 18 - inset * 2, 15)
      shell(5, 4, 14, 2)
      shell(6, 20, 4, 3)
      shell(14, 20, 4, 3)
    case .visor:
      shell(3, 5, 18, 15)
      shell(5 - traits.shell, 3, 14 + traits.shell * 2, 3)
      shell(6, 20, 12, 2)
    case .cyclops:
      shell(5, 3, 14, 18)
      shell(3, 6, 18, 12)
      if traits.shell == 1 { shell(7, 1, 10, 3) }
      if traits.shell == 2 { shell(4, 19, 4, 3); shell(16, 19, 4, 3) }
    case .cat:
      let earWidth = 3 + (traits.ears % 2) * 2
      let earY = 1 + (traits.ears / 2) * 2
      shell(3, earY, earWidth, 8 - earY)
      shell(21 - earWidth, earY, earWidth, 8 - earY)
      block(4, earY + 2, earWidth - 2, 2, colors.screen)
      block(22 - earWidth, earY + 2, earWidth - 2, 2, colors.screen)
      shell(3, 7, 18, 12)
      shell(5 + traits.shell, 19, 14 - traits.shell * 2, 3)
    case .satellite:
      shell(5, 4, 14, 17)
      shell(0, 6 - traits.shell, 4, 13 + traits.shell)
      shell(20, 6 - traits.shell, 4, 13 + traits.shell)
      block(1, 8, 2, 8, colors.screen)
      block(21, 8, 2, 8, colors.screen)
      block(3, 11, 3, 3, colors.shadow)
      block(18, 11, 3, 3, colors.shadow)
      if detailed {
        for y in stride(from: 9, through: 15, by: 3) {
          block(1, y, 2, 1, colors.highlight)
          block(21, y, 2, 1, colors.highlight)
        }
      }
    case .arcade:
      shell(4, 2, 16, 20)
      shell(3 - traits.shell, 21, 18 + traits.shell * 2, 2)
      block(7, 18, 1, 3, colors.screen)
      block(6, 19, 3, 1, colors.screen)
      block(15, 19, 2, 1, colors.lens)
    }

    if profile.faceStyle != .cat && profile.faceStyle != .arcade {
      switch traits.antenna {
      case 0:
        block(11, 1, 2, 4, colors.shadow)
        block(10, 0, 4, 2, colors.lens)
      case 1:
        block(7, 1, 1, 4, colors.shadow)
        block(16, 1, 1, 4, colors.shadow)
        block(6, 0, 3, 2, colors.highlight)
        block(15, 0, 3, 2, colors.highlight)
      case 2:
        block(10, 1, 4, 3, colors.shadow)
        block(8, 0, 8, 1, colors.highlight)
      case 3:
        block(11, 2, 2, 2, colors.shadow)
        block(9, 1, 6, 1, colors.lens)
      default: break
      }
    }
    if profile.faceStyle != .satellite && profile.faceStyle != .cat {
      let y = 8 + traits.ears
      if traits.ears < 3 {
        shell(1, y, 3, 5 - traits.ears)
        shell(20, y, 3, 5 - traits.ears)
      }
    }

    // A recessed screen and a bright lens remain separate from the shell hue.
    let screenY = profile.faceStyle == .cat ? 8 : 7
    let screenHeight = profile.faceStyle == .arcade ? 10 : 11
    block(5, screenY - 1, 14, screenHeight + 1, colors.shadow)
    block(5, screenY, 14, screenHeight, colors.screen)
    if detailed { block(6, screenY, 12, 1, colors.reflection) }
    let eyeY = screenY + 2
    if profile.faceStyle == .cyclops {
      let width = traits.eyes < 4 ? 8 : 10
      let x = 12 - width / 2
      block(x, eyeY - 1, width, 5, colors.body)
      block(x + 1, eyeY, width - 2, 3, colors.shadow)
      let pupilX = 9 + traits.eyes % 4
      block(pupilX, eyeY, 3, traits.eyes % 2 == 0 ? 3 : 2, colors.lens)
    } else if profile.faceStyle == .visor {
      block(6, eyeY, 12, 3, colors.body)
      block(7 + traits.eyes, eyeY, 3, 3, colors.lens)
      if traits.eyes % 2 == 0 { block(6, eyeY + 2, 12, 1, colors.shadow) }
    } else {
      for x in [7, 14] {
        switch traits.eyes {
        case 0: block(x, eyeY, 3, 3, colors.lens)
        case 1: block(x, eyeY + 1, 3, 1, colors.lens)
        case 2:
          block(x, eyeY, 3, 1, colors.lens)
          block(x, eyeY + 1, 1, 2, colors.lens)
          block(x + 2, eyeY + 1, 1, 2, colors.lens)
        case 3:
          block(x, eyeY, 3, 4, colors.body)
          block(x + 1, eyeY + 1, 1, 2, colors.lens)
        case 4: block(x + 1, eyeY, 2, 4, colors.lens)
        case 5:
          block(x, eyeY + 1, 4, 1, colors.lens)
          block(x + 1, eyeY, 1, 3, colors.lens)
        case 6:
          block(x, eyeY, 3, 3, colors.lens)
          block(x + 1, eyeY + 1, 1, 1, colors.screen)
        default:
          block(x, eyeY, 2, 2, colors.lens)
          block(x + 1, eyeY + 2, 2, 1, colors.lens)
        }
      }
    }

    let mouthY = screenY + 7
    switch traits.mouth {
    case 0: block(9, mouthY, 6, 1, colors.body)
    case 1:
      block(8, mouthY, 2, 1, colors.body)
      block(14, mouthY, 2, 1, colors.body)
      block(10, mouthY + 1, 4, 1, colors.body)
    case 2:
      for x in stride(from: 9, through: 15, by: 2) { block(x, mouthY, 1, 2, colors.body) }
    case 3:
      block(10, mouthY - 1, 4, 3, colors.body)
      block(11, mouthY, 2, 1, colors.screen)
    case 4:
      block(8, mouthY, 3, 1, colors.body)
      block(13, mouthY, 3, 1, colors.body)
    default:
      block(9, mouthY + 1, 5, 1, colors.body)
      block(14, mouthY, 2, 1, colors.body)
    }
    if profile.faceStyle == .cat && detailed {
      block(1, 16, 3, 1, colors.highlight)
      block(20, 16, 3, 1, colors.highlight)
    }
    if detailed && profile.faceStyle != .arcade {
      for index in 0...traits.panel {
        block(7 + index * 3, 19, 1, 1, index == 0 ? colors.lens : colors.shadow)
      }
    }
  }

  /// Color roles derive from the existing identity tint, never a second palette.
  struct Colors {
    let body: NSColor
    let shadow: NSColor
    let highlight: NSColor
    let screen: NSColor
    let lens: NSColor
    let reflection: NSColor

    init(base: NSColor) {
      let rgb = base.usingColorSpace(.sRGB) ?? base
      body = rgb
      shadow = rgb.blended(withFraction: 0.40, of: .black) ?? rgb
      highlight = rgb.blended(withFraction: 0.38, of: .white) ?? rgb
      screen = rgb.blended(withFraction: 0.88, of: .black) ?? rgb
      lens = rgb.blended(withFraction: 0.76, of: .white) ?? rgb
      reflection = rgb.blended(withFraction: 0.74, of: .black) ?? rgb
    }
  }
}
