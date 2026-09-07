#if DEBUG
import AppKit
import CustomDump
import MosaicComponents
import MosaicCore
import Testing
@testable import MosaicCanvas

@MainActor
struct WorkspaceHarnessLayerTests {
  @Test func drawsOnePathPerWireWithKnockoutThenMainAndWaitingLast() throws {
    let layer = WorkspaceHarnessLayer()
    let resting = CubicBezier(
      start: CanvasPoint(x: 10, y: 20),
      control1: CanvasPoint(x: 20, y: 20),
      control2: CanvasPoint(x: 30, y: 20),
      end: CanvasPoint(x: 40, y: 20))
    let waiting = CubicBezier(
      start: CanvasPoint(x: 10, y: 40),
      control1: CanvasPoint(x: 20, y: 40),
      control2: CanvasPoint(x: 30, y: 40),
      end: CanvasPoint(x: 40, y: 40))
    let knockout = NSColor.white.cgColor
    layer.setCommands(
      [
        WorkspaceHarnessWireCommand(
          segments: [resting], color: NSColor.gray.withAlphaComponent(0.5).cgColor, lineWidth: 1.5,
          knockoutColor: knockout, knockoutWidth: 4),
        WorkspaceHarnessWireCommand(
          segments: [waiting], color: NSColor.gray.withAlphaComponent(0.65).cgColor, lineWidth: 1.5,
          knockoutColor: knockout, knockoutWidth: 4, isWaiting: true),
      ],
      scale: 2)
    let bitmap = try #require(
      NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 80, pixelsHigh: 60, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    let context = try #require(NSGraphicsContext(bitmapImageRep: bitmap))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    layer.bounds = CGRect(x: 0, y: 0, width: 80, height: 60)
    layer.draw(in: context.cgContext)
    NSGraphicsContext.restoreGraphicsState()
    expectNoDifference(layer.lastDrawStrokeCount, 4)
    expectNoDifference(layer.lastDrawStrokes.map(\.knockout), [true, true, false, false])
    expectNoDifference(layer.lastDrawStrokes.map(\.waiting), [false, true, false, true])
    expectNoDifference(MosaicTheme.standard.cornerRadiusLarge, 14)
    expectNoDifference(WorkspaceWireRouter.Parameters.standard.cornerRadius, 14)
  }
}
#endif
