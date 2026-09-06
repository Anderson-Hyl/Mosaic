#if DEBUG
import AppKit
import CustomDump
import MosaicComponents
import Testing
@testable import MosaicCanvas

@MainActor
struct WorkspaceCircleAppearanceTests {
  @Test func cullingIncludesNameAndWaitingButDoesNotExpandHitGeometry() {
    let item = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: CGRect(x: 80, y: -116, width: 80, height: 80), name: "Workspace", count: 8,
      waitingCount: 1)
    let viewport = CGRect(x: 0, y: 0, width: 240, height: 180)
    #expect(!item.circle.intersects(viewport))
    #expect(WorkspaceCirclePreviewView.drawingBounds(for: item, theme: .standard).intersects(viewport))
    expectNoDifference(item.circle, CGRect(x: 80, y: -116, width: 80, height: 80))
  }

  @Test(arguments: [36.0, 48, 56, 80, 160])
  func identityGroupStaysCenteredAndNameStaysOutside(diameter: Double) {
    let circle = CGRect(x: 40, y: 40, width: diameter, height: diameter)
    let layout = WorkspaceCirclePreviewView.contentLayout(in: circle, theme: .standard)
    let group = layout.symbol.map { $0.union(layout.count) } ?? layout.count
    expectNoDifference(group.midY, circle.midY)
    expectNoDifference(layout.count.midX, circle.midX)
    #expect(circle.contains(group))
    #expect(layout.name.minY > circle.maxY)
    expectNoDifference(layout.symbol != nil, diameter >= 56)
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func renderedSurfaceIsOpaqueAndSelectionAddsOnlyOuterHalo(appearance: NSAppearance.Name) throws {
    let view = WorkspaceCirclePreviewView(frame: CGRect(x: 0, y: 0, width: 240, height: 180))
    view.appearance = NSAppearance(named: appearance)
    var item = WorkspaceCirclePreviewView.Item(
      workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: CGRect(x: 80, y: 40, width: 80, height: 80), name: "Workspace", count: 8)
    view.apply(items: [item], theme: .standard)
    let idle = try render(view)
    let top = try #require(idle.colorAt(x: 120, y: 48))
    let bottom = try #require(idle.colorAt(x: 120, y: 112))
    #expect(top.alphaComponent > 0.99)
    #expect(bottom.alphaComponent > 0.99)
    #expect(top != bottom)
    #expect(try #require(idle.colorAt(x: 78, y: 80)).alphaComponent < 0.01)
    item.isSelected = true
    view.apply(items: [item], theme: .standard)
    let selected = try render(view)
    #expect(try #require(selected.colorAt(x: 78, y: 80)).alphaComponent > 0.1)
    expectNoDifference(selected.colorAt(x: 120, y: 48), top)
    expectNoDifference(view.items.first?.circle, item.circle)
    #expect(view.hitTest(CGPoint(x: 120, y: 80)) == nil)
  }

  private func render(_ view: NSView) throws -> NSBitmapImageRep {
    let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 240,
      pixelsHigh: 180, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    view.cacheDisplay(in: view.bounds, to: bitmap)
    return bitmap
  }

  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
  func symbolPixelsUseCountInk(appearance: NSAppearance.Name) throws {
    let view = WorkspaceCirclePreviewView(frame: .zero)
    let appearance = try #require(NSAppearance(named: appearance))
    var result: Result<Void, Error> = .success(())
    appearance.performAsCurrentDrawingAppearance {
      result = Result {
      let symbol = try #require(view.identitySymbol())
      #expect(view.identitySymbol() === symbol)
      let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64,
        pixelsHigh: 64, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
        isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
      let context = try #require(NSGraphicsContext(bitmapImageRep: bitmap))
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = context
      symbol.draw(in: CGRect(x: 0, y: 0, width: 64, height: 64))
      NSGraphicsContext.restoreGraphicsState()
      let ink = try #require(MosaicPalette.resolved(view.theme.colors.text).usingColorSpace(.deviceRGB))
      var solidPixels = 0
      for y in 0..<64 {
        for x in 0..<64 {
          guard let pixel = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
            pixel.alphaComponent > 0.95 else { continue }
          solidPixels += 1
          #expect(abs(pixel.redComponent - ink.redComponent) < 0.025)
          #expect(abs(pixel.greenComponent - ink.greenComponent) < 0.025)
          #expect(abs(pixel.blueComponent - ink.blueComponent) < 0.025)
        }
      }
      #expect(solidPixels > 20)
      }
    }
    try result.get()
  }
}
#endif
