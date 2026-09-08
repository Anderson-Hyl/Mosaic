import AppKit
import MosaicCanvas
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicFeatures

@Suite(.serialized)
@MainActor
struct SoundtrackPopoverTests {
  @Test
  func changeButtonMatchesCardInsetsAndFiresCallback() {
    _ = NSApplication.shared
    let popover = SoundtrackPopover()
    let song = RoomSoundtrack(
      id: "song.1",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/song/song.1")!
    )
    popover.apply(theme: .standard)
    popover.transport.apply(soundtrack: song, artwork: nil, phase: .playing, theme: .standard)
    let content = popover.layoutContentForTesting()
    let window = NSWindow(
      contentRect: NSRect(origin: .zero, size: content.frame.size),
      styleMask: [.borderless],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    window.contentView = content
    window.layoutIfNeeded()
    defer { window.close() }
    let button = popover.changeButtonForTesting
    let inset = MosaicTheme.standard.spacingM

    #expect(button.title == "Change Soundtrack…")
    #expect(button.style == .plain)
    #expect(button.systemImage == "music.note.list")
    #expect(button.theme == .standard)
    #expect(abs(content.bounds.width - popover.transport.intrinsicContentSize.width) < 0.5)
    #expect(abs(button.frame.minX) < 0.5)
    #expect(button.frame.width < content.bounds.width - inset * 2)
    #expect(abs(button.frame.minY - MosaicTheme.standard.spacingS) < 0.5)
    #expect(abs(button.frame.height - MosaicTheme.standard.controlHeight) < 0.5)
    let footerGap = MosaicTheme.standard.spacingXS + 1
    #expect(abs(popover.transport.frame.minY - button.frame.maxY - footerGap) < 0.5)
    #expect(abs(content.bounds.height - (button.frame.maxY + footerGap + popover.transport.frame.height)) < 0.5)

    var fired = 0
    popover.onChangeSoundtrack = { fired += 1 }
    button.onActivate?()
    #expect(fired == 1)
    #expect(!popover.isShown)
  }
}
