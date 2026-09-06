#if DEBUG
import AppKit
import MosaicComponents
import MosaicCore
import Testing
@testable import MosaicCanvas

@MainActor
struct WorkspaceIdentityGradientTests {
  @Test(arguments: [NSAppearance.Name.aqua, .darkAqua], WorkspaceAccent.allCases)
  func gradientRemainsOpaqueAndReadable(appearance name: NSAppearance.Name, accent: WorkspaceAccent) throws {
    let appearance = try #require(NSAppearance(named: name))
    let view = WorkspaceCirclePreviewView(frame: CGRect(x: 0, y: 0, width: 240, height: 180))
    view.appearance = appearance
    view.apply(items: [.init(workspaceID: UUID(uuidString: "00000000-0000-4000-8000-000000000991")!,
      circle: CGRect(x: 80, y: 40, width: 80, height: 80), name: "Workspace", count: 8,
      accent: accent)], theme: .standard)
    let bitmap = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 240,
      pixelsHigh: 180, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    view.cacheDisplay(in: view.bounds, to: bitmap)
    var ink = NSColor.labelColor
    appearance.performAsCurrentDrawingAppearance {
      ink = MosaicPalette.resolved(MosaicTheme.standard.colors.text)
    }
    for y in [48, 112] {
      let background = try #require(bitmap.colorAt(x: 120, y: y))
      #expect(background.alphaComponent > 0.99)
      let a = try luminance(ink), b = try luminance(background)
      #expect((max(a, b) + 0.05) / (min(a, b) + 0.05) >= 4.5)
    }
    #expect(bitmap.colorAt(x: 120, y: 48) != bitmap.colorAt(x: 120, y: 112))
  }

  private func luminance(_ color: NSColor) throws -> Double {
    let rgb = try #require(color.usingColorSpace(.sRGB))
    func linear(_ value: CGFloat) -> Double {
      let value = Double(value)
      return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent) + 0.0722 * linear(rgb.blueComponent)
  }
}
#endif
