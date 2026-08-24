import AppKit
import MosaicCore
import Testing

@testable import MosaicCanvas

@Suite(.serialized)
@MainActor
struct SoundtrackTransportTests {
  @Test
  func pillShowsTheBoundSongAndStaysVisibleWithoutOne() {
    _ = NSApplication.shared
    let workspace = makeWorkspace()
    workspace.applySoundtrackTransport(soundtrack: nil, artwork: nil, phase: .idle)
    #expect(workspace.soundtrackTransport.isHidden == false)
    #expect(workspace.soundtrackTransport.titleText == "Soundtrack")

    let song = RoomSoundtrack(
      id: "song.1",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/song/song.1")!
    )
    workspace.applySoundtrackTransport(soundtrack: song, artwork: nil, phase: .playing)
    workspace.layoutSubtreeIfNeeded()
    #expect(workspace.soundtrackTransport.isHidden == false)
    #expect(workspace.soundtrackTransport.titleText == song.displayName)
    #expect(workspace.soundtrackTransport.isPlaying)

    workspace.applySoundtrackTransport(soundtrack: nil, artwork: nil, phase: .idle)
    #expect(workspace.soundtrackTransport.isHidden == false)
    #expect(workspace.soundtrackTransport.titleText == "Soundtrack")
  }

  @Test
  func pillHidesWhenATileIsMaximized() {
    _ = NSApplication.shared
    let workspace = makeWorkspace()
    let node = CanvasNode(
      kind: .note,
      title: "Readme",
      frame: CanvasRect(x: 0, y: 0, width: 240, height: 160)
    )
    let song = RoomSoundtrack(
      id: "song.1",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/song/song.1")!
    )
    workspace.applySoundtrackTransport(soundtrack: song, artwork: nil, phase: .playing)
    workspace.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      ),
      forceViewport: true
    )
    #expect(workspace.soundtrackTransport.isHidden == false)

    workspace.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: CanvasViewport(center: .zero, zoom: 1),
        maximizedNodeID: node.id
      ),
      forceViewport: true
    )
    #expect(workspace.soundtrackTransport.isHidden)

    workspace.apply(
      snapshot: CanvasSceneSnapshot(
        nodes: [node],
        viewport: CanvasViewport(center: .zero, zoom: 1)
      ),
      forceViewport: true
    )
    #expect(workspace.soundtrackTransport.isHidden == false)
  }

  @Test
  func emptyPillUsesTheAppleMusicMarkAndBoundArtworkFillsIt() {
    _ = NSApplication.shared
    let workspace = makeWorkspace()
    workspace.applySoundtrackTransport(soundtrack: nil, artwork: nil, phase: .idle)
    #expect(workspace.soundtrackTransport.showsBoundArtworkMark == false)

    let song = RoomSoundtrack(
      id: "song.1",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/song/song.1")!
    )
    workspace.applySoundtrackTransport(soundtrack: song, artwork: nil, phase: .playing)
    #expect(workspace.soundtrackTransport.showsBoundArtworkMark == false)

    let artwork = NSImage(size: NSSize(width: 16, height: 16))
    artwork.lockFocus()
    NSColor.red.setFill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: 16, height: 16)).fill()
    artwork.unlockFocus()
    workspace.applySoundtrackTransport(soundtrack: song, artwork: artwork, phase: .playing)
    #expect(workspace.soundtrackTransport.showsBoundArtworkMark)
  }

  @Test
  func playButtonTogglesWithoutOpeningPicker() {
    _ = NSApplication.shared
    let workspace = makeWorkspace()
    let song = RoomSoundtrack(
      id: "song.1",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/song/song.1")!
    )
    var toggles = 0
    var picker = 0
    workspace.onSoundtrackToggle = { toggles += 1 }
    workspace.onSoundtrackPicker = { picker += 1 }
    workspace.applySoundtrackTransport(soundtrack: song, artwork: nil, phase: .playing)
    workspace.layoutSubtreeIfNeeded()

    workspace.soundtrackTransport.onTogglePlayback?()
    #expect(toggles == 1)
    #expect(picker == 0)

    workspace.soundtrackTransport.onOpenPicker?()
    #expect(picker == 1)
    #expect(toggles == 1)
  }

  @Test
  func loadingShowsPauseAndFailedOffersRetry() {
    _ = NSApplication.shared
    let workspace = makeWorkspace()
    let song = RoomSoundtrack(
      id: "song.1",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/song/song.1")!
    )
    workspace.applySoundtrackTransport(soundtrack: song, artwork: nil, phase: .loading)
    #expect(workspace.soundtrackTransport.isPlaying)

    workspace.applySoundtrackTransport(soundtrack: song, artwork: nil, phase: .failed)
    #expect(workspace.soundtrackTransport.isPlaying == false)
    #expect(workspace.soundtrackTransport.toolTip == "Couldn't play. Click to retry.")
  }

  private func makeWorkspace() -> CanvasWorkspaceNSView {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let workspace = CanvasWorkspaceNSView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
    window.contentView = workspace
    window.makeKeyAndOrderFront(nil)
    window.layoutIfNeeded()
    return workspace
  }
}
