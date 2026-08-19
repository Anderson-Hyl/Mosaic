import Foundation
import MosaicCore
import Testing

struct LobbyGraduateTests {
  @Test
  func encloseFrameWrapsTheUnionAndClearsTheTitleStrip() throws {
    let a = CanvasRect(x: 0, y: 0, width: 100, height: 80)
    let b = CanvasRect(x: 80, y: 40, width: 100, height: 80)
    let frame = try #require(LobbyGraduate.encloseFrame(tiles: [a, b]))
    let union = a.union(b)
    #expect(frame.minX == union.minX - LobbyGraduate.enclosePadding)
    #expect(frame.minY == union.minY - WorkspaceLayout.titleInset - LobbyGraduate.enclosePadding)
    #expect(frame.maxX == union.maxX + LobbyGraduate.enclosePadding)
    #expect(frame.maxY == union.maxY + LobbyGraduate.enclosePadding)

    let region = CanvasWorkspaceRegion(id: UUID(), name: "Cluster", frame: frame)
    #expect(region.contains(a), "membership is the tile centre")
    #expect(region.contains(b))
  }

  @Test
  func encloseFrameNeedsATile() {
    #expect(LobbyGraduate.encloseFrame(tiles: [] as [CanvasRect]) == nil)
  }
}
