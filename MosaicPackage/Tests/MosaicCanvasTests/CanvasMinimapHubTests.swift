import AppKit
import CustomDump
import MosaicCore
import Testing
@testable import MosaicCanvas

@MainActor
struct CanvasMinimapHubTests {
  private let id = UUID(uuidString: "00000000-0000-4000-8000-000000000995")!

  @Test func hubExtentIgnoresLegacyRectangleAndFoldKeepsMapScale() {
    var workspace = CanvasWorkspace(id: id, name: "Hub", anchor: .zero)
    let node = CanvasNode(id: .init(rawValue: id), kind: .note, title: "Member",
      frame: CanvasRect(x: 200, y: 100, width: 100, height: 100), workspaceID: id)
    let snapshot = CanvasSceneSnapshot(workspaceDomains: [workspace], workspacePresentations: [
      .init(id: id, name: "Old rectangle", frame: CanvasRect(x: -10000, y: -10000, width: 20000, height: 20000))
    ], nodes: [node])
    let world = CanvasMinimapView.worldBounds(snapshot: snapshot, hubs: [workspace])
    #expect(world.width < 1000)
    #expect(CanvasMinimapView.worldBounds(snapshot: snapshot, hubs: nil).width > 10000)
    workspace.isFolded = true
    expectNoDifference(CanvasMinimapView.worldBounds(snapshot: snapshot, hubs: [workspace]), world)
    expectNoDifference(CanvasMinimapView.visibleMemberIDs(nodes: [node], hubs: [workspace], revealed: []), [])
    expectNoDifference(CanvasMinimapView.visibleMemberIDs(nodes: [node], hubs: [workspace], revealed: [node.id]), [node.id])
  }

  @Test(arguments: [240.0, 10000, 1000000])
  func markersStayVisibleAndInsideMap(extent: Double) throws {
    let content = CGRect(x: 8, y: 8, width: 174, height: 116)
    let world = CanvasRect(x: -extent / 2, y: -extent / 2, width: extent, height: extent)
    for anchor in [CanvasPoint.zero, CanvasPoint(x: world.maxX, y: world.maxY)] {
      let rect = try #require(CanvasMinimapView.hubRect(anchor: anchor, world: world, content: content))
      #expect(rect.width >= 8 && rect.width <= 14)
      expectNoDifference(rect.width, rect.height)
      #expect(content.contains(rect.insetBy(dx: -2, dy: -2)))
    }
    expectNoDifference(CanvasMinimapView.hubRect(anchor: .zero, world: world, content: .zero), nil)
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func hubIdentityChangesItsGradientAndNotTheMapBackground(appearance: NSAppearance.Name) throws {
    let map = CanvasMinimapView(frame: CGRect(x: 0, y: 0, width: 190, height: 132))
    map.appearance = NSAppearance(named: appearance)
    var workspace = CanvasWorkspace(id: id, name: "Hub", anchor: .zero)
    let snapshot = CanvasSceneSnapshot(workspaceDomains: [workspace])
    func render() throws -> NSBitmapImageRep {
      let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 190,
        pixelsHigh: 132, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
      map.cacheDisplay(in: map.bounds, to: bitmap)
      return bitmap
    }
    map.apply(snapshot: snapshot, canvasViewSize: .zero, theme: .standard, hubWorkspaces: [workspace])
    let blue = try render()
    workspace.accent = .pink
    map.apply(snapshot: snapshot, canvasViewSize: .zero, theme: .standard, hubWorkspaces: [workspace])
    let pink = try render()
    #expect(blue.colorAt(x: 95, y: 66) != pink.colorAt(x: 95, y: 66))
    expectNoDifference(blue.colorAt(x: 30, y: 30), pink.colorAt(x: 30, y: 30))
  }
}
