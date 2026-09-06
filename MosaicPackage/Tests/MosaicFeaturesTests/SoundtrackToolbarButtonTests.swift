import AppKit
import Testing
@testable import MosaicFeatures

@MainActor
@Suite(.serialized)
struct SoundtrackToolbarButtonTests {
  @Test func nativeToolbarOwnsPlayingBackgroundAndRestoresPlainStyle() {
    _ = NSApplication.shared
    let item = NSToolbarItem(itemIdentifier: .init("test.music"))
    let button = SoundtrackToolbarButton(target: nil, action: nil)
    item.view = button
    SoundtrackToolbarButton.updateAppearance(of: item, playing: true)
    if #available(macOS 26.0, *) {
      #expect(item.style == .prominent)
      #expect(item.backgroundTintColor != nil)
      #expect(button.borderShape == .circle)
    }
    #expect(!button.constraints.contains { $0.firstItem === button && $0.secondItem == nil })
    SoundtrackToolbarButton.updateAppearance(of: item, playing: false)
    if #available(macOS 26.0, *) {
      #expect(item.style == .plain)
      #expect(item.backgroundTintColor == nil)
    }
  }

  @Test func playingAddsRealLayerAnimationsAndPauseRemovesThem() {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 60),
      styleMask: [.titled], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let button = SoundtrackToolbarButton(target: nil, action: nil)
    window.contentView?.addSubview(button)
    button.update(isPlaying: true, tint: .systemBlue)
    #expect(button.isBordered)
    let expected = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 5
    #expect(button.playbackAnimationCount == expected)
    button.update(isPlaying: true, tint: .systemBlue)
    #expect(button.playbackAnimationCount == expected)
    button.update(isPlaying: false, tint: .systemBlue)
    #expect(button.isBordered)
    #expect(button.playbackAnimationCount == 0)
    button.update(isPlaying: true, tint: .systemBlue)
    button.removeFromSuperview()
    #expect(button.playbackAnimationCount == 0)
  }

  @Test func motionRequiresVisibleEnabledPlaybackAndAllowsReducedMotionOptOut() {
    #expect(SoundtrackToolbarButton.shouldAnimate(playing: true, enabled: true, attached: true, reduceMotion: false))
    #expect(!SoundtrackToolbarButton.shouldAnimate(playing: false, enabled: true, attached: true, reduceMotion: false))
    #expect(!SoundtrackToolbarButton.shouldAnimate(playing: true, enabled: false, attached: true, reduceMotion: false))
    #expect(!SoundtrackToolbarButton.shouldAnimate(playing: true, enabled: true, attached: false, reduceMotion: false))
    #expect(!SoundtrackToolbarButton.shouldAnimate(playing: true, enabled: true, attached: true, reduceMotion: true))
  }

  @Test func detachedPlaybackUpdatesKeepGeometryAndNativeClickTarget() {
    _ = NSApplication.shared
    let button = SoundtrackToolbarButton(target: nil, action: nil)
    button.layoutSubtreeIfNeeded()
    let size = button.fittingSize
    button.update(isPlaying: true, tint: .systemBlue)
    #expect(button.isPlaying)
    #expect(!button.isAnimatingPlayback)
    button.update(isPlaying: true, tint: .systemBlue)
    #expect(button.fittingSize == size)
    button.update(isPlaying: false, tint: .systemBlue)
    #expect(!button.isPlaying)
    #expect(!button.isAnimatingPlayback)
    #expect(button.fittingSize == size)
  }
}
