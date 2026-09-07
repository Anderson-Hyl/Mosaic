import AppKit
import Testing
@testable import MosaicFeatures

@MainActor
@Suite(.serialized)
struct SoundtrackToolbarButtonTests {
  @Test func nativeToolbarOwnsActiveBackgroundAndRestoresPlainStyle() {
    _ = NSApplication.shared
    let item = NSToolbarItem(itemIdentifier: .init("test.music"))
    let button = SoundtrackToolbarButton(target: nil, action: nil)
    item.view = button
    SoundtrackToolbarButton.updateAppearance(of: item, active: true)
    if #available(macOS 26.0, *) {
      #expect(item.style == .prominent)
      #expect(item.backgroundTintColor != nil)
      #expect(button.borderShape == .circle)
    }
    #expect(!button.constraints.contains { $0.firstItem === button && $0.secondItem == nil })
    SoundtrackToolbarButton.updateAppearance(of: item, active: false)
    if #available(macOS 26.0, *) {
      #expect(item.style == .plain)
      #expect(item.backgroundTintColor == nil)
    }
  }

  @Test func playingAnimatesBarsAndPauseKeepsStaticBars() {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 60),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let button = SoundtrackToolbarButton(target: nil, action: nil)
    window.contentView?.addSubview(button)
    button.update(isActive: true, isAnimating: true, tint: .systemBlue)
    #expect(button.isBordered)
    #expect(button.isActive)
    let expected = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 5
    #expect(button.playbackAnimationCount == expected)
    button.update(isActive: true, isAnimating: true, tint: .systemBlue)
    #expect(button.playbackAnimationCount == expected)
    button.update(isActive: true, isAnimating: false, tint: .systemBlue)
    #expect(button.isBordered)
    #expect(button.isActive)
    #expect(button.playbackAnimationCount == 0)
    button.update(isActive: false, isAnimating: false, tint: .systemBlue)
    #expect(!button.isActive)
    #expect(button.playbackAnimationCount == 0)
    button.update(isActive: true, isAnimating: true, tint: .systemBlue)
    button.removeFromSuperview()
    #expect(button.playbackAnimationCount == 0)
  }

  @Test func motionRequiresVisibleEnabledPlaybackAndAllowsReducedMotionOptOut() {
    #expect(SoundtrackToolbarButton.shouldAnimate(animating: true, enabled: true, attached: true, reduceMotion: false))
    #expect(!SoundtrackToolbarButton.shouldAnimate(animating: false, enabled: true, attached: true, reduceMotion: false))
    #expect(!SoundtrackToolbarButton.shouldAnimate(animating: true, enabled: false, attached: true, reduceMotion: false))
    #expect(!SoundtrackToolbarButton.shouldAnimate(animating: true, enabled: true, attached: false, reduceMotion: false))
    #expect(!SoundtrackToolbarButton.shouldAnimate(animating: true, enabled: true, attached: true, reduceMotion: true))
  }

  @Test func detachedPlaybackUpdatesKeepGeometryAndNativeClickTarget() {
    _ = NSApplication.shared
    let button = SoundtrackToolbarButton(target: nil, action: nil)
    button.layoutSubtreeIfNeeded()
    let size = button.fittingSize
    button.update(isActive: true, isAnimating: true, tint: .systemBlue)
    #expect(button.isActive)
    #expect(!button.isAnimatingPlayback)
    button.update(isActive: true, isAnimating: true, tint: .systemBlue)
    #expect(button.fittingSize == size)
    button.update(isActive: true, isAnimating: false, tint: .systemBlue)
    #expect(button.isActive)
    #expect(!button.isAnimatingPlayback)
    #expect(button.fittingSize == size)
    button.update(isActive: false, isAnimating: false, tint: .systemBlue)
    #expect(!button.isActive)
    #expect(button.fittingSize == size)
  }
}
