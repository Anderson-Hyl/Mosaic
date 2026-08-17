import AppKit
import MosaicCore

public struct MosaicTheme: Equatable, Sendable {
  public var tint: MosaicRGBA
  public var cornerRadiusSmall: CGFloat
  public var cornerRadiusMedium: CGFloat
  public var spacingXS: CGFloat
  public var spacingS: CGFloat
  public var spacingM: CGFloat
  public var spacingL: CGFloat
  public var controlHeight: CGFloat

  public init(
    tint: MosaicRGBA = MosaicBrand.tint,
    cornerRadiusSmall: CGFloat = 6,
    cornerRadiusMedium: CGFloat = 10,
    spacingXS: CGFloat = 4,
    spacingS: CGFloat = 8,
    spacingM: CGFloat = 12,
    spacingL: CGFloat = 16,
    controlHeight: CGFloat = 28
  ) {
    self.tint = tint
    self.cornerRadiusSmall = cornerRadiusSmall
    self.cornerRadiusMedium = cornerRadiusMedium
    self.spacingXS = spacingXS
    self.spacingS = spacingS
    self.spacingM = spacingM
    self.spacingL = spacingL
    self.controlHeight = controlHeight
  }

  public static let standard = MosaicTheme()

  public func replacingTint(_ tint: MosaicRGBA) -> MosaicTheme {
    var theme = self
    theme.tint = tint
    return theme
  }
}

@MainActor
public struct MosaicColorTokens {
  /// Deepest surface: the infinite canvas floor everything else sits on.
  public var canvasBackground: NSColor
  /// Window / root shell base.
  public var elevatedBackground: NSColor
  /// Raised surface: tiles on the canvas.
  public var background: NSColor
  /// Floating surface: chrome cards and the context menu plate.
  public var panelBackground: NSColor
  /// Modal sheet plate. Distinct from `panelBackground` so chrome cards stay
  /// on the menu ramp while sheets use the cooler picker fill.
  public var sheetBackground: NSColor
  public var sheetHairline: NSColor
  public var sheetFooterFill: NSColor
  /// Recessed surface: segmented-control tracks and other wells.
  public var controlTrack: NSColor
  /// Raised control surface (buttons), and its interaction steps.
  public var controlSurface: NSColor
  public var controlSurfaceHover: NSColor
  public var controlSurfacePressed: NSColor
  public var text: NSColor
  public var grayText: NSColor
  public var tertiaryText: NSColor
  public var accent: NSColor
  public var accentHover: NSColor
  public var accentPressed: NSColor
  public var accentMuted: NSColor
  /// Content colour for destructive actions, plus its interaction washes.
  public var danger: NSColor
  public var dangerMuted: NSColor
  public var dangerPressed: NSColor
  public var border: NSColor
  public var subtleBorder: NSColor
  public var selectedFill: NSColor
  public var hoverFill: NSColor
  public var pressedFill: NSColor
  public var gridMajor: NSColor
  public var gridMinor: NSColor
  public var gridDot: NSColor

  /// Tokens are pure functions of the tint, so resolving once per tint keeps the
  /// canvas redraw path from rebuilding ~18 colours every frame.
  private static var cache: [MosaicRGBA: MosaicColorTokens] = [:]

  public static func resolve(tint: MosaicRGBA) -> MosaicColorTokens {
    if let cached = cache[tint] { return cached }
    let tokens = build(tint: tint)
    cache[tint] = tokens
    return tokens
  }

  /// Roles map onto `MosaicPalette` steps. Dark mode climbs the ramp with
  /// elevation (canvas 950 → tile 900 → panel 800); light mode inverts, putting
  /// white on a soft slate floor. Interaction fills stay in the accent family so
  /// hover → pressed → selected read as one gesture.
  private static func build(tint: MosaicRGBA) -> MosaicColorTokens {
    let accent = MosaicPalette.accent(tint: tint)
    return MosaicColorTokens(
      canvasBackground: MosaicPalette.dynamic(
        dark: MosaicPalette.slate950,
        light: MosaicPalette.slate50
      ),
      elevatedBackground: MosaicPalette.dynamic(
        dark: MosaicPalette.slate950,
        light: MosaicPalette.slate50
      ),
      background: MosaicPalette.dynamic(
        dark: MosaicPalette.slate900,
        light: MosaicPalette.white
      ),
      panelBackground: MosaicPalette.dynamic(
        dark: MosaicPalette.slate800,
        light: MosaicPalette.white
      ),
      sheetBackground: MosaicPalette.dynamic(
        dark: MosaicPalette.sheetPlate,
        light: MosaicPalette.sheetPlateLight
      ),
      sheetHairline: MosaicPalette.resolving { isDark in
        MosaicPalette.color(isDark ? MosaicPalette.white : 0x00_0000, alpha: isDark ? 0.09 : 0.08)
      },
      sheetFooterFill: MosaicPalette.resolving { isDark in
        MosaicPalette.color(0x00_0000, alpha: isDark ? 0.12 : 0.04)
      },
      controlTrack: MosaicPalette.dynamic(
        dark: MosaicPalette.slate950,
        light: MosaicPalette.slate100
      ),
      // Raised on the panel, gaining contrast as the pointer engages.
      controlSurface: MosaicPalette.dynamic(
        dark: MosaicPalette.slate700,
        light: MosaicPalette.slate100
      ),
      controlSurfaceHover: MosaicPalette.dynamic(
        dark: MosaicPalette.slate600,
        light: MosaicPalette.slate200
      ),
      controlSurfacePressed: MosaicPalette.dynamic(
        dark: MosaicPalette.slate500,
        light: MosaicPalette.slate300
      ),
      text: MosaicPalette.dynamic(dark: MosaicPalette.slate50, light: MosaicPalette.slate950),
      grayText: MosaicPalette.dynamic(dark: MosaicPalette.slate300, light: MosaicPalette.slate500),
      tertiaryText: MosaicPalette.dynamic(
        dark: MosaicPalette.slate400,
        light: MosaicPalette.slate400
      ),
      accent: accent,
      accentHover: MosaicPalette.accent(tint: tint, lift: 0.07),
      accentPressed: MosaicPalette.accent(tint: tint, lift: -0.07),
      accentMuted: MosaicPalette.accent(tint: tint, alpha: 0.18),
      danger: MosaicPalette.dynamic(
        dark: MosaicPalette.dangerDark,
        light: MosaicPalette.dangerLight
      ),
      dangerMuted: MosaicPalette.dynamic(
        dark: MosaicPalette.dangerDark,
        light: MosaicPalette.dangerLight,
        alpha: 0.16
      ),
      dangerPressed: MosaicPalette.dynamic(
        dark: MosaicPalette.dangerDark,
        light: MosaicPalette.dangerLight,
        alpha: 0.28
      ),
      border: MosaicPalette.dynamic(dark: MosaicPalette.slate600, light: MosaicPalette.slate200),
      subtleBorder: MosaicPalette.dynamic(
        dark: MosaicPalette.slate700,
        light: MosaicPalette.slate100
      ),
      selectedFill: accent,
      hoverFill: MosaicPalette.resolving { isDark in
        MosaicPalette.accent(tint: tint, alpha: isDark ? 0.22 : 0.14)
      },
      pressedFill: MosaicPalette.resolving { isDark in
        MosaicPalette.accent(tint: tint, alpha: isDark ? 0.34 : 0.22)
      },
      gridMajor: MosaicPalette.dynamic(dark: MosaicPalette.slate800, light: MosaicPalette.slate200),
      gridMinor: MosaicPalette.dynamic(dark: MosaicPalette.slate900, light: MosaicPalette.slate100),
      gridDot: MosaicPalette.dynamic(dark: MosaicPalette.slate700, light: MosaicPalette.slate300)
    )
  }

  public init(
    canvasBackground: NSColor,
    elevatedBackground: NSColor,
    background: NSColor,
    panelBackground: NSColor,
    sheetBackground: NSColor,
    sheetHairline: NSColor,
    sheetFooterFill: NSColor,
    controlTrack: NSColor,
    controlSurface: NSColor,
    controlSurfaceHover: NSColor,
    controlSurfacePressed: NSColor,
    text: NSColor,
    grayText: NSColor,
    tertiaryText: NSColor,
    accent: NSColor,
    accentHover: NSColor,
    accentPressed: NSColor,
    accentMuted: NSColor,
    danger: NSColor,
    dangerMuted: NSColor,
    dangerPressed: NSColor,
    border: NSColor,
    subtleBorder: NSColor,
    selectedFill: NSColor,
    hoverFill: NSColor,
    pressedFill: NSColor,
    gridMajor: NSColor,
    gridMinor: NSColor,
    gridDot: NSColor
  ) {
    self.canvasBackground = canvasBackground
    self.elevatedBackground = elevatedBackground
    self.background = background
    self.panelBackground = panelBackground
    self.sheetBackground = sheetBackground
    self.sheetHairline = sheetHairline
    self.sheetFooterFill = sheetFooterFill
    self.controlTrack = controlTrack
    self.controlSurface = controlSurface
    self.controlSurfaceHover = controlSurfaceHover
    self.controlSurfacePressed = controlSurfacePressed
    self.text = text
    self.grayText = grayText
    self.tertiaryText = tertiaryText
    self.accent = accent
    self.accentHover = accentHover
    self.accentPressed = accentPressed
    self.accentMuted = accentMuted
    self.danger = danger
    self.dangerMuted = dangerMuted
    self.dangerPressed = dangerPressed
    self.border = border
    self.subtleBorder = subtleBorder
    self.selectedFill = selectedFill
    self.hoverFill = hoverFill
    self.pressedFill = pressedFill
    self.gridMajor = gridMajor
    self.gridMinor = gridMinor
    self.gridDot = gridDot
  }
}

@MainActor
public extension MosaicTheme {
  var colors: MosaicColorTokens {
    .resolve(tint: tint)
  }

  var fontRegular: NSFont {
    .systemFont(ofSize: 12, weight: .regular)
  }

  var fontMedium: NSFont {
    .systemFont(ofSize: 12, weight: .medium)
  }

  var fontSemibold: NSFont {
    .systemFont(ofSize: 13, weight: .semibold)
  }

  var fontCaption: NSFont {
    .systemFont(ofSize: 11, weight: .regular)
  }

  var fontHeadline: NSFont {
    .systemFont(ofSize: 13, weight: .semibold)
  }

  var fontMonoCaption: NSFont {
    .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
  }
}
