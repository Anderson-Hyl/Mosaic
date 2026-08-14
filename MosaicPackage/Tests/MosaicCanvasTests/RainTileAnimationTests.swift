import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicCanvas

@Suite(.serialized)
@MainActor
struct RainTileAnimationTests {
  @Test
  func thumbnailTierDoesNotAnimate() {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    let node = CanvasNode(
      kind: .rain,
      title: "Rain",
      frame: CanvasRect(x: 0, y: 0, width: 320, height: 240)
    )
    let view = RainNodeView(node: node, tier: .live, theme: .standard)
    window.contentView = view
    window.orderFront(nil)
    defer { window.orderOut(nil) }
    view.apply(node: node, tier: .live, theme: .standard, isSelected: true)
    #expect(view.isAnimating)
    view.apply(node: node, tier: .thumbnail, theme: .standard, isSelected: false)
    #expect(view.isAnimating == false)
  }

  @Test
  func weatherRainMapsPreviewLiveThumbnailAndReduceMotion() {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    let node = CanvasNode(
      kind: .drops,
      title: "Rain",
      frame: CanvasRect(x: 0, y: 0, width: 320, height: 240)
    )
    let view = ParticleNodeView(node: node, tier: .live, theme: .standard)
    view.particleView.setReduceMotionForTesting(false)
    window.contentView = view
    window.orderFront(nil)
    view.frame = window.contentView?.bounds ?? .zero
    view.layoutSubtreeIfNeeded()
    defer { window.orderOut(nil) }

    view.apply(node: node, tier: .live, theme: .standard, isSelected: true)
    view.layoutSubtreeIfNeeded()
    #expect(view.isAnimating)
    #expect(view.particleView.preferredRainFramesPerSecond == 60)
    let liveCount = view.particleView.renderedRainParticleCount

    view.apply(node: node, tier: .preview, theme: .standard, isSelected: false)
    view.layoutSubtreeIfNeeded()
    #expect(view.isAnimating)
    #expect(view.particleView.preferredRainFramesPerSecond == 30)
    #expect(view.particleView.renderedRainParticleCount < liveCount)

    view.apply(node: node, tier: .thumbnail, theme: .standard, isSelected: false)
    #expect(view.isAnimating == false)

    view.apply(node: node, tier: .live, theme: .standard, isSelected: true)
    view.particleView.setReduceMotionForTesting(true)
    #expect(view.isAnimating == false)
    view.particleView.setReduceMotionForTesting(false)
    #expect(view.isAnimating)

    window.contentView = NSView()
    #expect(view.isAnimating == false)
  }
}
