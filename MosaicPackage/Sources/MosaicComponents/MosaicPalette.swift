import AppKit
import MosaicCore

/// Mosaic's surface ramp.
///
/// Every step shares hue 215° and is anchored on `slate800` — `#29303A`, the
/// context-menu plate this palette was designed from. Saturation eases off
/// toward both ends so the light steps stay neutral enough for text.
///
/// Steps are raw hex rather than `NSColor` so they can be read from any
/// isolation context; build colours with `color(_:)` / `dynamic(dark:light:)`.
public enum MosaicPalette {
  public static let slate50: UInt32 = 0xF2_F5FA
  public static let slate100: UInt32 = 0xE1_E6ED
  public static let slate200: UInt32 = 0xC5_CCD6
  public static let slate300: UInt32 = 0xA2_ABB8
  public static let slate400: UInt32 = 0x81_8B99
  public static let slate500: UInt32 = 0x62_6C7A
  public static let slate600: UInt32 = 0x4A_5361
  public static let slate700: UInt32 = 0x38_404D
  /// The anchor: the Telegram-reference context menu plate.
  public static let slate800: UInt32 = 0x29_303A
  /// Modal sheet plate — cooler than slate800, matching the ⌘N picker mock.
  public static let sheetPlate: UInt32 = 0x29_2B2F
  public static let sheetPlateLight: UInt32 = 0xF4_F4F5
  public static let slate900: UInt32 = 0x1E_242B
  public static let slate950: UInt32 = 0x15_191F
  public static let white: UInt32 = 0xFF_FFFF

  /// Accent ramp — the *same* hue as the slate steps, saturated. The accent is
  /// the surface family at full strength, not a separate colour.
  /// `accent500` is the brand tint (`MosaicBrand.tint`).
  public static let accent300: UInt32 = 0x6F_ADF7
  public static let accent400: UInt32 = 0x44_92F2
  public static let accent500: UInt32 = 0x2D_74CC
  public static let accent600: UInt32 = 0x23_5A9E
  public static let accent700: UInt32 = 0x18_3F70

  /// Destructive role. Lifted on dark so it clears the plate (4.5:1 on
  /// `slate800`), deepened on light so it clears white (5.1:1).
  public static let dangerDark: UInt32 = 0xF2_6D6A
  public static let dangerLight: UInt32 = 0xC8_3A34

  /// Success role, saturation matched to danger. Dark on plate, deep on white.
  public static let successDark: UInt32 = 0x6F_BF8A
  public static let successLight: UInt32 = 0x2E_7D4F

  /// Warning role. Leaves 215° — used by the rain storm toggle. Dark on
  /// plate, deepened on white.
  public static let warningDark: UInt32 = 0xED_D147
  public static let warningLight: UInt32 = 0xB8_860B

  /// Attention-layer waiting mark. Leaves 215° (with danger, success,
  /// warning). Dark `#F5B441` as specified; light deepened to clear white.
  public static let attentionAmberDark: UInt32 = 0xF5_B441
  public static let attentionAmberLight: UInt32 = 0xC4_8A12

  /// Attention-layer succeeded mark. Distinct from `successDark` (`#6FBF8A`)
  /// so the "just finished" tag matches the mock (`#4FB477` on plate).
  public static let attentionGreenDark: UInt32 = 0x4F_B477
  public static let attentionGreenLight: UInt32 = 0x2A_7A4E

  public static func color(_ hex: UInt32, alpha: CGFloat = 1) -> NSColor {
    NSColor(
      srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
      green: CGFloat((hex >> 8) & 0xFF) / 255,
      blue: CGFloat(hex & 0xFF) / 255,
      alpha: alpha
    )
  }

  public static func color(_ rgba: MosaicRGBA) -> NSColor {
    NSColor(
      srgbRed: CGFloat(rgba.red),
      green: CGFloat(rgba.green),
      blue: CGFloat(rgba.blue),
      alpha: CGFloat(rgba.alpha)
    )
  }

  /// Appearance-adaptive colour.
  ///
  /// Note that `cgColor` is a *snapshot* of whatever appearance was current when
  /// it was read, so layer-backed views must re-apply their colours from
  /// `viewDidChangeEffectiveAppearance()`. Views that consume `NSColor` directly
  /// (text, tints) adapt on their own.
  public static func dynamic(dark: UInt32, light: UInt32, alpha: CGFloat = 1) -> NSColor {
    resolving { isDark in color(isDark ? dark : light, alpha: alpha) }
  }

  public static func resolving(_ make: @escaping @Sendable (Bool) -> NSColor) -> NSColor {
    NSColor(name: nil) { appearance in
      make(isDark(appearance))
    }
  }

  public static func isDark(_ appearance: NSAppearance = .currentDrawing()) -> Bool {
    appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
  }

  public static func resolved(_ color: NSColor) -> NSColor {
    color.usingColorSpace(.sRGB) ?? color
  }

  public static func relativeLuma(_ color: NSColor) -> CGFloat {
    let srgb = resolved(color)
    return 0.2126 * srgb.redComponent + 0.7152 * srgb.greenComponent + 0.0722 * srgb.blueComponent
  }

  /// Black-or-white ink for text sitting on an absolute tint — the workspace
  /// chip, whose fill is the user's colour verbatim in either appearance.
  /// Light tints (Rec. 709 luma above 150/255) take `slate950`, the rest take
  /// white: the contrast guardrail the old full-strength title band lacked.
  public static func ink(on tint: MosaicRGBA) -> NSColor {
    let luma = 0.2126 * tint.red + 0.7152 * tint.green + 0.0722 * tint.blue
    return color(luma > 150.0 / 255.0 ? slate950 : white)
  }

  /// Resolves a tint into a usable fill per appearance.
  ///
  /// The clamps only *rescue* a tint that would be unreadable on the surface —
  /// one already in range (like `accent500`) passes through untouched, so the
  /// palette's own accent is not second-guessed. Hue and saturation are always
  /// preserved; only brightness moves.
  /// `lift` nudges brightness for interaction states (+ hover, − pressed) while
  /// staying on the tint's hue.
  public static func accent(
    tint: MosaicRGBA,
    alpha: CGFloat = 1,
    lift: CGFloat = 0
  ) -> NSColor {
    resolving { isDark in
      let base = NSColor(
        srgbRed: CGFloat(tint.red),
        green: CGFloat(tint.green),
        blue: CGFloat(tint.blue),
        alpha: 1
      )
      var hue: CGFloat = 0
      var saturation: CGFloat = 0
      var brightness: CGFloat = 0
      var baseAlpha: CGFloat = 0
      base.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &baseAlpha)
      let level =
        isDark
        ? min(max(brightness, 0.62), 0.88)
        : min(max(brightness, 0.34), 0.62)
      return NSColor(
        hue: hue,
        saturation: saturation,
        brightness: min(max(level + lift, 0.08), 0.95),
        alpha: alpha
      )
    }
  }
}

public extension NSView {
  /// Resolves `NSColor` → `cgColor` against *this view's* appearance rather than
  /// whatever happens to be current, which outside a draw cycle is the app's.
  func withEffectiveAppearance(_ body: () -> Void) {
    effectiveAppearance.performAsCurrentDrawingAppearance(body)
  }
}
