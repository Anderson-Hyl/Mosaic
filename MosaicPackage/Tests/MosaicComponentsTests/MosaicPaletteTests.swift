import AppKit
import MosaicCore
import Testing

@testable import MosaicComponents

@MainActor
@Suite
struct MosaicThemeScaleTests {
  @Test func radiusScaleIsFourSteps() {
    let theme = MosaicTheme.standard
    #expect(theme.cornerRadiusNested == 4)
    #expect(theme.cornerRadiusSmall == 6)
    #expect(theme.cornerRadiusMedium == 10)
    #expect(theme.cornerRadiusLarge == 14)
  }

  @Test func typeScaleDropsTenPoint() {
    let theme = MosaicTheme.standard
    #expect(theme.fontSizeCaption == 11)
    #expect(theme.fontSizeBody == 12)
    #expect(theme.fontSizeHeadline == 13)
    #expect(theme.fontSizeTitle == 16)
    #expect(theme.fontSizeDisplay == 22)
    #expect(theme.fontSizeLock == 28)
    #expect(theme.fontCaption.pointSize == 11)
    #expect(theme.fontCaptionSemibold.pointSize == 11)
    #expect(theme.fontTitle.pointSize == 16)
    #expect(theme.fontMonoCaption.pointSize == 11)
  }

  @Test func washScaleIsFiveSteps() {
    let theme = MosaicTheme.standard
    #expect(theme.alphaSubtle == 0.06)
    #expect(theme.alphaHover == 0.12)
    #expect(theme.alphaPressed == 0.18)
    #expect(theme.alphaSelected == 0.24)
    #expect(theme.alphaStroke == 0.34)
  }

  @Test func glyphButtonScaleIsThreeSteps() {
    #expect(MosaicGlyphButtonSize.small.side == 18)
    #expect(MosaicGlyphButtonSize.medium.side == 22)
    #expect(MosaicGlyphButtonSize.large.side == 28)
  }

  @Test func shadowScaleIsThreeSteps() {
    let theme = MosaicTheme.standard
    #expect(theme.shadowSmall.opacity == 0.22)
    #expect(theme.shadowSmall.radius == 10)
    #expect(theme.shadowSmall.offsetY == -2)
    #expect(theme.shadowMedium.opacity == 0.28)
    #expect(theme.shadowMedium.radius == 14)
    #expect(theme.shadowMedium.offsetY == -2)
    #expect(theme.shadowLarge.opacity == 0.50)
    #expect(theme.shadowLarge.radius == 40)
    #expect(theme.shadowLarge.offsetY == -12)
  }
}

@MainActor
@Suite
struct MosaicPaletteTests {
  @Test func drawingAppearanceDetectsAquaAndDarkAqua() {
    NSAppearance(named: .aqua)!.performAsCurrentDrawingAppearance {
      #expect(!MosaicPalette.isDark())
    }
    NSAppearance(named: .darkAqua)!.performAsCurrentDrawingAppearance {
      #expect(MosaicPalette.isDark())
    }
  }

  @Test func successHexMatchesTheAuditSteps() {
    #expect(MosaicPalette.successDark == 0x6F_BF8A)
    #expect(MosaicPalette.successLight == 0x2E_7D4F)
  }

  @Test func warningHexMatchesTheTileAuditSteps() {
    #expect(MosaicPalette.warningDark == 0xED_D147)
    #expect(MosaicPalette.warningLight == 0xB8_860B)
  }

  @Test func attentionAmberAndGreenLeaveTheHue() {
    #expect(MosaicPalette.attentionAmberDark == 0xF5_B441)
    #expect(MosaicPalette.attentionAmberLight == 0xC4_8A12)
    #expect(MosaicPalette.attentionGreenDark == 0x4F_B477)
    #expect(MosaicPalette.attentionGreenLight == 0x2A_7A4E)
  }

  @Test(arguments: [
    (NSAppearance.Name.darkAqua, MosaicPalette.attentionGreenDark),
    (NSAppearance.Name.aqua, MosaicPalette.attentionGreenLight),
  ])
  func succeededTokenResolvesToTheAttentionGreen(
    appearanceName: NSAppearance.Name,
    hex: UInt32
  ) {
    let appearance = NSAppearance(named: appearanceName)!
    appearance.performAsCurrentDrawingAppearance {
      let painted = MosaicTheme.standard.colors.succeeded.usingColorSpace(.sRGB)
      let expected = MosaicPalette.color(hex).usingColorSpace(.sRGB)
      #expect(painted?.redComponent == expected?.redComponent)
      #expect(painted?.greenComponent == expected?.greenComponent)
      #expect(painted?.blueComponent == expected?.blueComponent)
    }
  }

  @Test(arguments: [
    (NSAppearance.Name.darkAqua, MosaicPalette.warningDark),
    (NSAppearance.Name.aqua, MosaicPalette.warningLight),
  ])
  func warningTokenResolvesToThePaletteStep(
    appearanceName: NSAppearance.Name,
    hex: UInt32
  ) {
    let appearance = NSAppearance(named: appearanceName)!
    appearance.performAsCurrentDrawingAppearance {
      let painted = MosaicTheme.standard.colors.warning.usingColorSpace(.sRGB)
      let expected = MosaicPalette.color(hex).usingColorSpace(.sRGB)
      #expect(painted?.redComponent == expected?.redComponent)
      #expect(painted?.greenComponent == expected?.greenComponent)
      #expect(painted?.blueComponent == expected?.blueComponent)
    }
  }

  @Test(arguments: [
    (NSAppearance.Name.darkAqua, MosaicPalette.successDark),
    (NSAppearance.Name.aqua, MosaicPalette.successLight),
  ])
  func successTokenResolvesToThePaletteStep(
    appearanceName: NSAppearance.Name,
    hex: UInt32
  ) {
    let appearance = NSAppearance(named: appearanceName)!
    appearance.performAsCurrentDrawingAppearance {
      let painted = MosaicTheme.standard.colors.success.usingColorSpace(.sRGB)
      let expected = MosaicPalette.color(hex).usingColorSpace(.sRGB)
      #expect(painted?.redComponent == expected?.redComponent)
      #expect(painted?.greenComponent == expected?.greenComponent)
      #expect(painted?.blueComponent == expected?.blueComponent)
    }
  }

  @Test func successIsNotSystemGreen() {
    NSAppearance(named: .darkAqua)!.performAsCurrentDrawingAppearance {
      let success = MosaicTheme.standard.colors.success.usingColorSpace(.sRGB)
      let system = NSColor.systemGreen.usingColorSpace(.sRGB)
      #expect(success?.redComponent != system?.redComponent)
    }
  }

  @Test func dangerIsNotSystemRed() {
    NSAppearance(named: .darkAqua)!.performAsCurrentDrawingAppearance {
      let danger = MosaicTheme.standard.colors.danger.usingColorSpace(.sRGB)
      let system = NSColor.systemRed.usingColorSpace(.sRGB)
      #expect(danger?.redComponent != system?.redComponent)
    }
  }

  /// The workspace chip paints the user's colour verbatim, so its ink has to
  /// flip with the tint's luma — the light accents were exactly the ones the
  /// old white-on-band title strip could not carry.
  @Test(arguments: WorkspaceAccent.allCases)
  func chipInkFlipsWithTheAccentLuma(accent: WorkspaceAccent) {
    let lightAccents: Set<WorkspaceAccent> = [.orange, .green, .pink]
    let expected = lightAccents.contains(accent)
      ? MosaicPalette.color(MosaicPalette.slate950)
      : MosaicPalette.color(MosaicPalette.white)
    #expect(MosaicPalette.ink(on: accent.rgba) == expected)
  }
}
