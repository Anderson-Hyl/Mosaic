import AppKit
import Testing

@testable import MosaicComponents

@MainActor
struct MosaicHoverLiftTests {
  @Test func liftMovesTheLayerUpByOnePoint() {
    let view = NSView(frame: NSRect(x: 0, y: 0, width: 40, height: 40))
    MosaicHoverLift.apply(to: view, lifted: true)
    #expect(view.layer != nil)
    #expect(abs((view.layer?.transform.m42 ?? 0) + MosaicHoverLift.distance) < 0.01)

    MosaicHoverLift.apply(to: view, lifted: false)
    #expect(abs(view.layer?.transform.m42 ?? 1) < 0.01)
  }
}
