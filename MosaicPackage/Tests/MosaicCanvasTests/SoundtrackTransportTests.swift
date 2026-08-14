import AppKit
import MosaicCore
import Testing

@testable import MosaicCanvas

@Suite(.serialized)
@MainActor
struct SoundtrackTransportTests {
  @Test
  func pillShowsTheBoundSongAndHidesWithoutOne() {
    _ = NSApplication.shared
    let workspace = makeWorkspace()
    #expect(workspace.soundtrackTransport.isHidden)

    let song = RoomSoundtrack(
      id: "song.1",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/song/song.1")!
    )
    workspace.applySoundtrackTransport(soundtrack: song, artwork: nil, isPlaying: true)
    workspace.layoutSubtreeIfNeeded()
    #expect(workspace.soundtrackTransport.isHidden == false)
    #expect(workspace.soundtrackTransport.titleText == song.displayName)
    #expect(workspace.soundtrackTransport.isPlaying)

    workspace.applySoundtrackTransport(soundtrack: nil, artwork: nil, isPlaying: false)
    #expect(workspace.soundtrackTransport.isHidden)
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
    workspace.applySoundtrackTransport(soundtrack: song, artwork: nil, isPlaying: true)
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
  func playButtonTogglesWithoutOpeningSettings() {
    _ = NSApplication.shared
    let workspace = makeWorkspace()
    let song = RoomSoundtrack(
      id: "song.1",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/song/song.1")!
    )
    var toggles = 0
    var settings = 0
    workspace.onSoundtrackToggle = { toggles += 1 }
    workspace.onRoomSettings = { settings += 1 }
    workspace.applySoundtrackTransport(soundtrack: song, artwork: nil, isPlaying: true)
    workspace.layoutSubtreeIfNeeded()

    workspace.soundtrackTransport.onTogglePlayback?()
    #expect(toggles == 1)
    #expect(settings == 0)

    workspace.soundtrackTransport.onOpenSettings?()
    #expect(settings == 1)
    #expect(toggles == 1)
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
