#if DEBUG
import AppKit
import CustomDump
import MosaicComponents
import Testing
@testable import MosaicCanvas

@MainActor
struct WorkspaceCircleAppearanceTests {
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
