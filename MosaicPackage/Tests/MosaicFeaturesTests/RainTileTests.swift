import Foundation
import MosaicCore
import Testing

@testable import MosaicFeatures

@Suite
@MainActor
struct RainTileTests {
  @Test
  func theCreateMenuOffersARainTile() {
    let ids = CanvasWorkspaceViewController.createMenuEntries(
      region: nil,
      isPresentingMaximize: false
    ).compactMap(\.item?.id)
    #expect(ids.contains(CanvasNodeKind.rain.rawValue))
    #expect(
      ids.contains(CanvasWorkspaceViewController.wallpaperMenuID) == false,
      "wallpaper belongs on a workspace, not the open canvas"
    )
  }

  @Test
  func aWorkspaceOffersWallpaperAlongsideTheRainTile() {
    let region = CanvasWorkspaceRegion(
      id: UUID(),
      name: "API",
      frame: CanvasRect(x: 0, y: 0, width: 400, height: 300)
    )
    let ids = CanvasWorkspaceViewController.createMenuEntries(
      region: region,
      isPresentingMaximize: false
    ).compactMap(\.item?.id)
    #expect(ids.contains(CanvasNodeKind.rain.rawValue))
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
}
