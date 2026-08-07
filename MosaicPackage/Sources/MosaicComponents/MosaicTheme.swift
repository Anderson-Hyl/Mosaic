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
  public var background: NSColor
  public var elevatedBackground: NSColor
  public var panelBackground: NSColor
  public var text: NSColor
  public var grayText: NSColor
  public var tertiaryText: NSColor
  public var accent: NSColor
  public var accentMuted: NSColor
  public var border: NSColor
  public var subtleBorder: NSColor
  public var selectedFill: NSColor
  public var hoverFill: NSColor
  public var gridMajor: NSColor
  public var gridMinor: NSColor
  public var gridDot: NSColor

  public static func resolve(tint: MosaicRGBA) -> MosaicColorTokens {
    let accent = NSColor(
      srgbRed: tint.red,
      green: tint.green,
      blue: tint.blue,
      alpha: tint.alpha
    )
    let separator = NSColor.separatorColor

    return MosaicColorTokens(
      background: .controlBackgroundColor,
      elevatedBackground: .windowBackgroundColor,
      panelBackground: NSColor.controlBackgroundColor.withAlphaComponent(0.94),
      text: .labelColor,
      grayText: .secondaryLabelColor,
      tertiaryText: .tertiaryLabelColor,
      accent: accent,
      accentMuted: accent.withAlphaComponent(0.18),
      border: separator,
      subtleBorder: separator.withAlphaComponent(0.45),
      selectedFill: .windowBackgroundColor,
      hoverFill: NSColor.quaternaryLabelColor.withAlphaComponent(0.14),
      gridMajor: separator.withAlphaComponent(0.20),
      gridMinor: separator.withAlphaComponent(0.10),
      gridDot: separator.withAlphaComponent(0.22)
    )
  }

  public init(
    background: NSColor,
    elevatedBackground: NSColor,
    panelBackground: NSColor,
    text: NSColor,
    grayText: NSColor,
    tertiaryText: NSColor,
    accent: NSColor,
    accentMuted: NSColor,
    border: NSColor,
    subtleBorder: NSColor,
    selectedFill: NSColor,
    hoverFill: NSColor,
    gridMajor: NSColor,
    gridMinor: NSColor,
    gridDot: NSColor
  ) {
    self.background = background
    self.elevatedBackground = elevatedBackground
    self.panelBackground = panelBackground
    self.text = text
    self.grayText = grayText
    self.tertiaryText = tertiaryText
    self.accent = accent
    self.accentMuted = accentMuted
    self.border = border
    self.subtleBorder = subtleBorder
    self.selectedFill = selectedFill
    self.hoverFill = hoverFill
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
