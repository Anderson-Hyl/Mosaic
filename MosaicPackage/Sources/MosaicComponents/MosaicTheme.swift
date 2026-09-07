import AppKit
import MosaicCore

public struct MosaicTheme: Equatable, Sendable {
  public var tint: MosaicRGBA
  public var cornerRadiusNested: CGFloat
  public var cornerRadiusSmall: CGFloat
  public var cornerRadiusMedium: CGFloat
  public var cornerRadiusLarge: CGFloat
  public var spacingXS: CGFloat
  public var spacingS: CGFloat
  public var spacingM: CGFloat
  public var spacingL: CGFloat
  public var controlHeight: CGFloat
  public var alphaSubtle: CGFloat
  public var alphaHover: CGFloat
  public var alphaPressed: CGFloat
  public var alphaSelected: CGFloat
  public var alphaStroke: CGFloat
  public var fontSizeCaption: CGFloat
  public var fontSizeBody: CGFloat
  public var fontSizeHeadline: CGFloat
  public var fontSizeTitle: CGFloat
  public var fontSizeDisplay: CGFloat
  public var fontSizeLock: CGFloat
  public var shadowSmall: MosaicShadow
  public var shadowMedium: MosaicShadow
  public var shadowLarge: MosaicShadow

  public init(
    tint: MosaicRGBA = MosaicBrand.tint,
    cornerRadiusNested: CGFloat = 4,
    cornerRadiusSmall: CGFloat = 6,
    cornerRadiusMedium: CGFloat = 10,
    cornerRadiusLarge: CGFloat = 14,
    spacingXS: CGFloat = 4,
    spacingS: CGFloat = 8,
    spacingM: CGFloat = 12,
    spacingL: CGFloat = 16,
    controlHeight: CGFloat = 28,
    alphaSubtle: CGFloat = 0.06,
    alphaHover: CGFloat = 0.12,
    alphaPressed: CGFloat = 0.18,
    alphaSelected: CGFloat = 0.24,
    alphaStroke: CGFloat = 0.34,
    fontSizeCaption: CGFloat = 11,
    fontSizeBody: CGFloat = 12,
    fontSizeHeadline: CGFloat = 13,
    fontSizeTitle: CGFloat = 16,
    fontSizeDisplay: CGFloat = 22,
    fontSizeLock: CGFloat = 28,
    shadowSmall: MosaicShadow = MosaicShadow(opacity: 0.22, radius: 10, offsetY: -2),
    shadowMedium: MosaicShadow = MosaicShadow(opacity: 0.28, radius: 14, offsetY: -2),
    shadowLarge: MosaicShadow = MosaicShadow(opacity: 0.50, radius: 40, offsetY: -12)
  ) {
    self.tint = tint
    self.cornerRadiusNested = cornerRadiusNested
    self.cornerRadiusSmall = cornerRadiusSmall
    self.cornerRadiusMedium = cornerRadiusMedium
    self.cornerRadiusLarge = cornerRadiusLarge
    self.spacingXS = spacingXS
    self.spacingS = spacingS
    self.spacingM = spacingM
    self.spacingL = spacingL
    self.controlHeight = controlHeight
    self.alphaSubtle = alphaSubtle
    self.alphaHover = alphaHover
    self.alphaPressed = alphaPressed
    self.alphaSelected = alphaSelected
    self.alphaStroke = alphaStroke
    self.fontSizeCaption = fontSizeCaption
    self.fontSizeBody = fontSizeBody
    self.fontSizeHeadline = fontSizeHeadline
    self.fontSizeTitle = fontSizeTitle
    self.fontSizeDisplay = fontSizeDisplay
    self.fontSizeLock = fontSizeLock
    self.shadowSmall = shadowSmall
    self.shadowMedium = shadowMedium
    self.shadowLarge = shadowLarge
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
  public var success: NSColor
  public var successMuted: NSColor
  public var successPressed: NSColor
  public var warning: NSColor
  public var warningMuted: NSColor
  public var warningPressed: NSColor
  /// Attention-layer "waiting on you" amber. Not the rain warning yellow.
  public var waiting: NSColor
  public var waitingMuted: NSColor
  /// Attention-layer "just finished". Distinct from `success` so the tag
  /// matches the mock green rather than the audit success step.
  public var succeeded: NSColor
  public var succeededMuted: NSColor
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
      accentMuted: MosaicPalette.accent(tint: tint, alpha: 0.24),
      danger: MosaicPalette.dynamic(
        dark: MosaicPalette.dangerDark,
        light: MosaicPalette.dangerLight
      ),
      dangerMuted: MosaicPalette.dynamic(
        dark: MosaicPalette.dangerDark,
        light: MosaicPalette.dangerLight,
        alpha: 0.18
      ),
      dangerPressed: MosaicPalette.dynamic(
        dark: MosaicPalette.dangerDark,
        light: MosaicPalette.dangerLight,
        alpha: 0.24
      ),
      success: MosaicPalette.dynamic(
        dark: MosaicPalette.successDark,
        light: MosaicPalette.successLight
      ),
      successMuted: MosaicPalette.dynamic(
        dark: MosaicPalette.successDark,
        light: MosaicPalette.successLight,
        alpha: 0.18
      ),
      successPressed: MosaicPalette.dynamic(
        dark: MosaicPalette.successDark,
        light: MosaicPalette.successLight,
        alpha: 0.24
      ),
      warning: MosaicPalette.dynamic(
        dark: MosaicPalette.warningDark,
        light: MosaicPalette.warningLight
      ),
      warningMuted: MosaicPalette.dynamic(
        dark: MosaicPalette.warningDark,
        light: MosaicPalette.warningLight,
        alpha: 0.18
      ),
      warningPressed: MosaicPalette.dynamic(
        dark: MosaicPalette.warningDark,
        light: MosaicPalette.warningLight,
        alpha: 0.24
      ),
      waiting: MosaicPalette.dynamic(
        dark: MosaicPalette.attentionAmberDark,
        light: MosaicPalette.attentionAmberLight
      ),
      waitingMuted: MosaicPalette.dynamic(
        dark: MosaicPalette.attentionAmberDark,
        light: MosaicPalette.attentionAmberLight,
        alpha: 0.18
      ),
      succeeded: MosaicPalette.dynamic(
        dark: MosaicPalette.attentionGreenDark,
        light: MosaicPalette.attentionGreenLight
      ),
      succeededMuted: MosaicPalette.dynamic(
        dark: MosaicPalette.attentionGreenDark,
        light: MosaicPalette.attentionGreenLight,
        alpha: 0.18
      ),
      border: MosaicPalette.dynamic(dark: MosaicPalette.slate600, light: MosaicPalette.slate200),
      subtleBorder: MosaicPalette.dynamic(
        dark: MosaicPalette.slate700,
        light: MosaicPalette.slate100
      ),
      selectedFill: accent,
      hoverFill: MosaicPalette.accent(tint: tint, alpha: 0.12),
      pressedFill: MosaicPalette.accent(tint: tint, alpha: 0.18),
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
    success: NSColor,
    successMuted: NSColor,
    successPressed: NSColor,
    warning: NSColor,
    warningMuted: NSColor,
    warningPressed: NSColor,
    waiting: NSColor,
    waitingMuted: NSColor,
    succeeded: NSColor,
    succeededMuted: NSColor,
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
    self.success = success
    self.successMuted = successMuted
    self.successPressed = successPressed
    self.warning = warning
    self.warningMuted = warningMuted
    self.warningPressed = warningPressed
    self.waiting = waiting
    self.waitingMuted = waitingMuted
    self.succeeded = succeeded
    self.succeededMuted = succeededMuted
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
    .systemFont(ofSize: fontSizeBody, weight: .regular)
  }

  var fontMedium: NSFont {
    .systemFont(ofSize: fontSizeBody, weight: .medium)
  }

  var fontSemibold: NSFont {
    .systemFont(ofSize: fontSizeHeadline, weight: .semibold)
  }

  var fontCaption: NSFont {
    .systemFont(ofSize: fontSizeCaption, weight: .regular)
  }

  var fontCaptionSemibold: NSFont {
    .systemFont(ofSize: fontSizeCaption, weight: .semibold)
  }

  var fontHeadline: NSFont {
    .systemFont(ofSize: fontSizeHeadline, weight: .semibold)
  }

  var fontMenu: NSFont {
    .systemFont(ofSize: fontSizeHeadline, weight: .regular)
  }

  var fontTitle: NSFont {
    .systemFont(ofSize: fontSizeTitle, weight: .semibold)
  }

  var fontDisplay: NSFont {
    .systemFont(ofSize: fontSizeDisplay, weight: .semibold)
  }

  var fontLock: NSFont {
    .systemFont(ofSize: fontSizeLock, weight: .semibold)
  }

  var fontMonoCaption: NSFont {
    .monospacedDigitSystemFont(ofSize: fontSizeCaption, weight: .regular)
  }

  var fontMonoCaptionMedium: NSFont {
    .monospacedDigitSystemFont(ofSize: fontSizeCaption, weight: .medium)
  }

  var fontMono: NSFont {
    .monospacedSystemFont(ofSize: fontSizeCaption, weight: .regular)
  }

  var fontMonoMedium: NSFont {
    .monospacedSystemFont(ofSize: fontSizeCaption, weight: .medium)
  }

  func paintShadow(_ shadow: MosaicShadow, on layer: CALayer) {
    layer.shadowColor = NSColor.black.cgColor
    layer.shadowOpacity = shadow.opacity
    layer.shadowRadius = shadow.radius
    layer.shadowOffset = CGSize(width: 0, height: shadow.offsetY)
  }

  func paintFloatingChrome(
    on layer: CALayer?,
    plate: NSColor,
    cornerRadius: CGFloat,
    shadow: MosaicShadow
  ) {
    guard let layer else { return }
    layer.backgroundColor = plate.cgColor
    layer.cornerRadius = cornerRadius
    layer.borderWidth = 1
    layer.borderColor = colors.sheetHairline.cgColor
    paintShadow(shadow, on: layer)
  }
}

public struct MosaicShadow: Equatable, Sendable {
  public var opacity: Float
  public var radius: CGFloat
  public var offsetY: CGFloat

  public init(opacity: Float, radius: CGFloat, offsetY: CGFloat) {
    self.opacity = opacity
    self.radius = radius
    self.offsetY = offsetY
  }

  public func withOpacity(_ opacity: Float) -> MosaicShadow {
    MosaicShadow(opacity: opacity, radius: radius, offsetY: offsetY)
  }
}
