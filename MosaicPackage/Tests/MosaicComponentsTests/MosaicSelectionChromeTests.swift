import AppKit
import Testing

@testable import MosaicComponents

@MainActor
@Suite
struct MosaicSelectionChromeTests {
  private let theme = MosaicTheme.standard

  @Test func idleIsHairlineWithoutWash() {
    let chrome = theme.selectionChrome()
    #expect(chrome.washAlpha == 0)
    #expect(chrome.borderWidth == 1)
    #expect(!chrome.usesAccentStroke)
    #expect(!chrome.showsHalo)
    #expect(!chrome.isDashed)
  }

  @Test func hoverAndPressedUseTheWashScale() {
    let hover = theme.selectionChrome(isHovered: true)
    #expect(hover.washAlpha == theme.alphaHover)
    #expect(hover.borderWidth == 1)
    #expect(!hover.usesAccentStroke)

    let pressed = theme.selectionChrome(isPressed: true)
    #expect(pressed.washAlpha == theme.alphaPressed)
    #expect(!pressed.usesAccentStroke)
  }

  @Test func selectedIsTwoPixelAccentAndSelectedWash() {
    let chrome = theme.selectionChrome(isSelected: true)
    #expect(chrome.washAlpha == theme.alphaSelected)
    #expect(chrome.borderWidth == 2)
    #expect(chrome.usesAccentStroke)
    #expect(!chrome.showsHalo)
    #expect(!chrome.isDashed)
  }

  @Test func focusedAddsHaloOnTopOfSelectedChrome() {
    let focused = theme.selectionChrome(isFocused: true)
    #expect(focused.washAlpha == theme.alphaSelected)
    #expect(focused.borderWidth == 2)
    #expect(focused.usesAccentStroke)
    #expect(focused.showsHalo)

    let both = theme.selectionChrome(isSelected: true, isFocused: true)
    #expect(both.showsHalo)
    #expect(both.washAlpha == theme.alphaSelected)
  }

  @Test func dropTargetIsDashedPressedWash() {
    let chrome = theme.selectionChrome(isSelected: true, isFocused: true, isDropTarget: true)
    #expect(chrome.washAlpha == theme.alphaPressed)
    #expect(chrome.borderWidth == 2)
    #expect(chrome.isDashed)
    #expect(!chrome.showsHalo)
    #expect(chrome.usesAccentStroke)
  }

  @Test func selectedBeatsHoverAndPressed() {
    let chrome = theme.selectionChrome(isSelected: true, isHovered: true, isPressed: true)
    #expect(chrome.washAlpha == theme.alphaSelected)
    #expect(chrome.borderWidth == 2)
  }

  @Test func selectionFillCompositesWashOntoThePlate() {
    NSAppearance(named: .darkAqua)!.performAsCurrentDrawingAppearance {
      let plate = theme.colors.background
      let washed = theme.selectionFill(plate: plate, washAlpha: theme.alphaSelected)
      #expect(washed != plate)
      let overlay = theme.selectionFill(plate: .clear, washAlpha: theme.alphaSelected)
      #expect(overlay.alphaComponent == theme.alphaSelected)
    }
  }
}
