import Foundation
import MosaicCore
import Testing

@testable import MosaicFeatures

@Suite
@MainActor
struct RainTileTests {
  @Test
  func theCreateMenuOffersWallpaperInsteadOfARainTile() {
    let ids = CanvasWorkspaceViewController.createMenuEntries(
      region: nil,
      isPresentingMaximize: false
    ).compactMap(\.item?.id)
    #expect(ids.contains(CanvasWorkspaceViewController.wallpaperItemID))
    #expect(ids.contains(CanvasNodeKind.rain.rawValue) == false)
  }

  @Test
  func defaultTitleAndSize() {
    #expect(defaultTitle(for: .rain) == "Rain")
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
