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
    #expect(CanvasMinimapView.worldBounds(snapshot: snapshot, hubs: []).width < 1000)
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

  @Test func clickMapsTheContentCenterToTheWorldCenter() throws {
    let world = CanvasRect(x: -120, y: -80, width: 240, height: 160)
    let bounds = CGRect(x: 0, y: 0, width: 190, height: 132)
    let point = try #require(CanvasMinimapView.worldPoint(
      at: CGPoint(x: bounds.midX, y: bounds.midY), bounds: bounds, world: world))
    expectNoDifference(point.x, world.center.x)
    expectNoDifference(point.y, world.center.y)
  }

  @Test func navigationPrefersAHubMarkerThenTheMappedWorldPoint() throws {
    let workspace = CanvasWorkspace(id: id, name: "Hub", anchor: .zero)
    let node = CanvasNode(
      id: .init(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000996")!),
      kind: .note, title: "Far",
      frame: CanvasRect(x: 400, y: 200, width: 80, height: 60)
    )
    let map = CanvasMinimapView(frame: CGRect(x: 0, y: 0, width: 190, height: 132))
    map.apply(
      snapshot: CanvasSceneSnapshot(workspaceDomains: [workspace], nodes: [node]),
      canvasViewSize: CanvasSize(width: 800, height: 600),
      theme: .standard,
      hubWorkspaces: [workspace]
    )
    let world = CanvasMinimapView.worldBounds(
      snapshot: CanvasSceneSnapshot(workspaceDomains: [workspace], nodes: [node]),
      hubs: [workspace]
    )
    let content = map.bounds.insetBy(dx: 8, dy: 8)
    let hub = try #require(CanvasMinimapView.hubRect(anchor: .zero, world: world, content: content))
    expectNoDifference(map.navigationTarget(at: CGPoint(x: hub.midX, y: hub.midY)), .zero)
    let mapped = try #require(map.navigationTarget(at: CGPoint(x: content.maxX - 4, y: content.maxY - 4)))
    #expect(mapped.x > 0 && mapped.y > 0)
  }

  @Test(arguments: ["jump", "scrub", "overview"])
  func clickMovesTheCameraAndOverviewIgnoresIt(gesture: String) throws {
    _ = NSApplication.shared
    let map = CanvasMinimapView(frame: CGRect(x: 0, y: 0, width: 190, height: 132))
    let window = NSWindow(contentRect: map.frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.contentView = map
    defer { window.close() }
    let workspace = CanvasWorkspace(id: id, name: "Hub", anchor: .zero)
    let node = CanvasNode(
      id: .init(rawValue: UUID(uuidString: "00000000-0000-4000-8000-000000000996")!),
      kind: .note, title: "Far",
      frame: CanvasRect(x: 400, y: 200, width: 80, height: 60)
    )
    map.apply(
      snapshot: CanvasSceneSnapshot(
        workspaceDomains: [workspace],
        nodes: [node],
        isOverviewing: gesture == "overview"
      ),
      canvasViewSize: CanvasSize(width: 800, height: 600),
      theme: .standard,
      hubWorkspaces: [workspace]
    )
    var jumps: [CanvasPoint] = []
    var scrubs: [CanvasPoint] = []
    var ended = 0
    map.onJumpToWorld = { jumps.append($0) }
    map.onScrubToWorld = { scrubs.append($0) }
    map.onScrubEnded = { ended += 1 }
    let start = CGPoint(x: 150, y: 100)
    func mouse(_ type: NSEvent.EventType, _ point: CGPoint) throws -> NSEvent {
      try #require(NSEvent.mouseEvent(
        with: type, location: map.convert(point, to: nil),
        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
        eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1
      ))
    }
    map.mouseDown(with: try mouse(.leftMouseDown, start))
    if gesture == "scrub" {
      map.mouseDragged(with: try mouse(.leftMouseDragged, CGPoint(x: start.x + 12, y: start.y)))
    }
    map.mouseUp(with: try mouse(.leftMouseUp, gesture == "scrub" ? CGPoint(x: start.x + 12, y: start.y) : start))
    switch gesture {
    case "jump":
      #expect(jumps.count == 1)
      expectNoDifference(scrubs.isEmpty, true)
      expectNoDifference(ended, 0)
    case "scrub":
      expectNoDifference(jumps.isEmpty, true)
      #expect(!scrubs.isEmpty)
      expectNoDifference(ended, 1)
    default:
      expectNoDifference(jumps.isEmpty, true)
      expectNoDifference(scrubs.isEmpty, true)
      expectNoDifference(ended, 0)
    }
  }
}
