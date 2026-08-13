import Foundation
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicFeatures

@Suite
@MainActor
struct RainTileTests {
  @Test
  func theCreateMenuNestsRainUnderFun() throws {
    let top = CanvasWorkspaceViewController.createMenuEntries(
      region: nil,
      isPresentingMaximize: false
    ).compactMap(\.item)
    #expect(
      top.contains { $0.id == CanvasNodeKind.rain.rawValue } == false,
      "rain lives one level down so the root stays a work menu"
    )
    let fun = try #require(top.first { $0.id == CanvasWorkspaceViewController.funMenuID })
    #expect(fun.title == "Fun")
    #expect(fun.accessory == .chevron)
    #expect(
      fun.submenu.compactMap(\.item).map(\.id)
        == [
          CanvasNodeKind.rain.rawValue,
          CanvasNodeKind.drops.rawValue,
          CanvasNodeKind.fire.rawValue,
          CanvasNodeKind.noise.rawValue,
        ]
    )
    #expect(
      fun.submenu.compactMap(\.item).map(\.title)
        == ["Digital Rain", "Rain", "Fire", "White Noise"]
    )
    #expect(
      top.contains { $0.id == CanvasWorkspaceViewController.wallpaperMenuID } == false,
      "wallpaper belongs on a workspace, not the open canvas"
    )
  }

  @Test
  func aWorkspaceOffersWallpaperAlongsideFun() {
    let region = CanvasWorkspaceRegion(
      id: UUID(),
      name: "API",
      frame: CanvasRect(x: 0, y: 0, width: 400, height: 300)
    )
    let ids = CanvasWorkspaceViewController.createMenuEntries(
      region: region,
      isPresentingMaximize: false
    ).compactMap(\.item?.id)
    #expect(ids.contains(CanvasWorkspaceViewController.funMenuID))
    #expect(ids.contains(CanvasWorkspaceViewController.wallpaperMenuID))
  }

  @Test
  func rainTileSettingsOfferLockMosaic() {
    let ids = CanvasWorkspaceViewController.tileSettingsEntries(
      kind: .rain,
      currentDigit: nil,
      usedDigits: []
    ).compactMap(\.item?.id)
    #expect(ids.contains(CanvasWorkspaceViewController.lockMosaicItemID))
    let noteIDs = CanvasWorkspaceViewController.tileSettingsEntries(
      kind: .note,
      currentDigit: nil,
      usedDigits: []
    ).compactMap(\.item?.id)
    #expect(noteIDs.contains(CanvasWorkspaceViewController.lockMosaicItemID) == false)
    for kind in [CanvasNodeKind.drops, .fire] {
      let lockIDs = CanvasWorkspaceViewController.tileSettingsEntries(
        kind: kind,
        currentDigit: nil,
        usedDigits: []
      ).compactMap(\.item?.id)
      #expect(lockIDs.contains(CanvasWorkspaceViewController.lockMosaicItemID))
    }
    let noiseIDs = CanvasWorkspaceViewController.tileSettingsEntries(
      kind: .noise,
      currentDigit: nil,
      usedDigits: []
    ).compactMap(\.item?.id)
    #expect(noiseIDs.contains(CanvasWorkspaceViewController.lockMosaicItemID) == false)
  }

  @Test
  func defaultTitleAndSize() {
    #expect(defaultTitle(for: .rain) == "Digital Rain")
    let size = defaultSize(for: .rain)
    #expect(size.width >= 280)
    #expect(size.height >= 200)
  }

  @Test
  func sidebarSymbol() {
    #expect(SidebarViewController.tileSymbol(for: .rain) == "cloud.heavyrain")
  }

  @Test
  func rainStoresNoContent() {
    #expect(AppFeature.storedContent(for: .rain, "anything") == "")
  }

  @Test
  func whiteNoiseIsAFunTile() {
    #expect(defaultTitle(for: .noise) == "White Noise")
    let size = defaultSize(for: .noise)
    #expect(size.width >= 200)
    #expect(size.height >= 140)
    #expect(SidebarViewController.tileSymbol(for: .noise) == "waveform")
    #expect(AppFeature.storedContent(for: .noise, "anything") == "")
  }

  @Test
  func particleRainAndFireAreLockableScenes() {
    #expect(defaultTitle(for: .drops) == "Rain")
    #expect(defaultTitle(for: .fire) == "Fire")
    #expect(SidebarViewController.tileSymbol(for: .drops) == "cloud.rain")
    #expect(SidebarViewController.tileSymbol(for: .fire) == "flame")
    #expect(CanvasNodeKind.drops.lockVisual == .rain)
    #expect(CanvasNodeKind.fire.lockVisual == .fire)
    #expect(CanvasNodeKind.rain.lockVisual == .digitalRain)
    #expect(CanvasNodeKind.noise.lockVisual == nil)
  }
}
