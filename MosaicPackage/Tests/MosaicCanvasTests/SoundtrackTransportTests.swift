import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicCanvas

@Suite(.serialized)
@MainActor
struct SoundtrackTransportTests {
  @Test
  func popoverTransportStaysExpandedWithoutHoverAndUsesNativeSurface() {
    _ = NSApplication.shared
    let transport = SoundtrackTransportView(frame: .zero)
    transport.usePopoverPresentation()
    transport.apply(soundtrack: nil, artwork: nil, phase: .idle, theme: .standard)
    transport.setHoveredForTesting(false)
    #expect(transport.isExpanded)
    #expect(transport.intrinsicContentSize.width == 320)
    #expect(transport.intrinsicContentSize.height >= 118)
    #expect(transport.layer?.backgroundColor == nil)
    #expect(transport.layer?.shadowOpacity == 0)
  }

  @Test
  func toolbarHidesMusicAndMovesAttentionToCanvasEdge() {
    _ = NSApplication.shared
    let workspace = makeWorkspace()
    workspace.applyAttention(count: 1, titles: ["Waiting"])
    workspace.navigationIsInWindowToolbar = true
    workspace.layoutSubtreeIfNeeded()
    #expect(workspace.soundtrackTransport.isHidden)
    #expect(abs(workspace.attentionPill.frame.maxX - (workspace.bounds.maxX - 12)) < 0.5)
    workspace.navigationIsInWindowToolbar = false
    workspace.layoutSubtreeIfNeeded()
    #expect(!workspace.soundtrackTransport.isHidden)
    #expect(abs(workspace.attentionPill.frame.maxX - (workspace.soundtrackTransport.frame.minX - 8)) < 0.5)
  }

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

  @Test
  func hoveringABoundPillExpandsANowPlayingCard() {
    _ = NSApplication.shared
    let workspace = makeWorkspace()
    let song = RoomSoundtrack(
      id: "song.1",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/song/song.1")!
    )
    workspace.applySoundtrackTransport(soundtrack: song, artwork: nil, phase: .playing)
    workspace.layoutSubtreeIfNeeded()
    let transport = workspace.soundtrackTransport
    #expect(!transport.isExpanded)
    #expect(abs(transport.fittingSize.height - MosaicTheme.standard.controlHeight) < 0.5)

    transport.setHoveredForTesting(true)
    workspace.layoutSubtreeIfNeeded()
    #expect(transport.isExpanded)
    #expect(transport.songTitleText == "Helplessness Blues")
    #expect(transport.artistText == "Fleet Foxes")
    #expect(transport.statusTextForTesting == "Playing")
    #expect(transport.brandTextForTesting == "Apple Music")
    #expect(abs(transport.fittingSize.width - SoundtrackTransportView.expandedWidth) < 0.5)
    #expect(transport.fittingSize.height > 100)
    #expect(transport.toolTip == nil)

    transport.setHoveredForTesting(false)
    workspace.layoutSubtreeIfNeeded()
    #expect(!transport.isExpanded)
    #expect(abs(transport.fittingSize.height - MosaicTheme.standard.controlHeight) < 0.5)
  }

  @Test
  func titleAndMarkHitsStayOnThePill() {
    _ = NSApplication.shared
    let workspace = makeWorkspace()
    workspace.applySoundtrackTransport(soundtrack: nil, artwork: nil, phase: .idle)
    workspace.layoutSubtreeIfNeeded()
    let transport = workspace.soundtrackTransport
    let mark = workspace.convert(NSPoint(x: 17, y: 14), from: transport)
    let title = workspace.convert(NSPoint(x: 50, y: 14), from: transport)
    #expect(workspace.hitTest(mark) === transport)
    #expect(workspace.hitTest(title) === transport)
  }

  @Test
  func playingLightsTheCollapsedMark() {
    _ = NSApplication.shared
    let workspace = makeWorkspace()
    let song = RoomSoundtrack(
      id: "song.1",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/song/song.1")!
    )
    workspace.applySoundtrackTransport(soundtrack: song, artwork: nil, phase: .playing)
    workspace.layoutSubtreeIfNeeded()
    let transport = workspace.soundtrackTransport
    #expect(transport.showsPlayingIndicator)
    #expect(transport.accessibilityLabelForTesting == "Soundtrack, Playing, \(song.displayName)")

    workspace.applySoundtrackTransport(soundtrack: song, artwork: nil, phase: .paused)
    workspace.layoutSubtreeIfNeeded()
    #expect(transport.showsPlayingIndicator == false)
    #expect(transport.accessibilityLabelForTesting == "Soundtrack, Paused, \(song.displayName)")

    workspace.applySoundtrackTransport(soundtrack: nil, artwork: nil, phase: .idle)
    #expect(transport.showsPlayingIndicator == false)
    #expect(transport.accessibilityLabelForTesting == "Soundtrack")
  }

  @Test
  func emptyPillDoesNotExpandOnHover() {
    _ = NSApplication.shared
    let workspace = makeWorkspace()
    workspace.applySoundtrackTransport(soundtrack: nil, artwork: nil, phase: .idle)
    let transport = workspace.soundtrackTransport
    transport.setHoveredForTesting(true)
    workspace.layoutSubtreeIfNeeded()
    #expect(!transport.isExpanded)
    #expect(abs(transport.fittingSize.height - MosaicTheme.standard.controlHeight) < 0.5)
  }

  @Test
  func expandedCardTitlesTheTrackInsideAnAlbum() {
    _ = NSApplication.shared
    let workspace = makeWorkspace()
    let album = RoomSoundtrack(
      kind: .album,
      id: "album.1",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/album/album.1")!
    ).startingAt(songID: "song.1", title: "Montezuma")
    workspace.applySoundtrackTransport(soundtrack: album, artwork: nil, phase: .playing)
    let transport = workspace.soundtrackTransport
    transport.setHoveredForTesting(true)
    #expect(transport.songTitleText == "Montezuma")
    #expect(transport.artistText == "Fleet Foxes")
    #expect(transport.titleText == album.displayName)
  }

  @Test
  func expandedCardTakesItsPlateFromTheArtwork() {
    _ = NSApplication.shared
    let workspace = makeWorkspace()
    let song = RoomSoundtrack(
      id: "song.1",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/song/song.1")!
    )
    let artwork = NSImage(size: NSSize(width: 16, height: 16))
    artwork.lockFocus()
    NSColor.blue.setFill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: 16, height: 16)).fill()
    artwork.unlockFocus()
    workspace.applySoundtrackTransport(soundtrack: song, artwork: artwork, phase: .playing)
    let transport = workspace.soundtrackTransport
    transport.setHoveredForTesting(true)
    workspace.layoutSubtreeIfNeeded()
    let plate = transport.plateColorForTesting?.usingColorSpace(.sRGB)
    #expect(plate != nil)
    if let plate {
      #expect(plate.blueComponent > plate.redComponent)
      #expect(plate.blueComponent > 0.2)
    }
  }

  @Test
  func expandedCardKeepsItsPlateWhenArtworkDropsOut() {
    _ = NSApplication.shared
    let workspace = makeWorkspace()
    let song = RoomSoundtrack(
      id: "song.1",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/song/song.1")!
    )
    let artwork = NSImage(size: NSSize(width: 16, height: 16))
    artwork.lockFocus()
    NSColor.blue.setFill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: 16, height: 16)).fill()
    artwork.unlockFocus()
    workspace.applySoundtrackTransport(soundtrack: song, artwork: artwork, phase: .playing)
    let transport = workspace.soundtrackTransport
    transport.setHoveredForTesting(true)
    workspace.layoutSubtreeIfNeeded()
    let plate = transport.plateColorForTesting?.usingColorSpace(.sRGB)
    #expect(plate != nil)

    workspace.applySoundtrackTransport(soundtrack: song, artwork: nil, phase: .playing)
    transport.setHoveredForTesting(true)
    workspace.layoutSubtreeIfNeeded()
    let kept = transport.plateColorForTesting?.usingColorSpace(.sRGB)
    #expect(kept != nil)
    if let plate, let kept {
      #expect(abs(plate.redComponent - kept.redComponent) < 0.02)
      #expect(abs(plate.blueComponent - kept.blueComponent) < 0.02)
    }
    let fallback = MosaicPalette.color(MosaicBrand.appleMusicTint).usingColorSpace(.sRGB)
    if let kept, let fallback {
      #expect(abs(kept.redComponent - fallback.redComponent) > 0.08)
    }
  }

  @Test
  func expandedCardShowsProgressAndSkip() {
    _ = NSApplication.shared
    let workspace = makeWorkspace()
    let album = RoomSoundtrack(
      kind: .album,
      id: "album.1",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/album/album.1")!
    )
    var next = 0
    var previous = 0
    var seek: TimeInterval = 0
    workspace.onSoundtrackSkipNext = { next += 1 }
    workspace.onSoundtrackSkipPrevious = { previous += 1 }
    workspace.onSoundtrackSeek = { seek = $0 }
    workspace.applySoundtrackTransport(
      soundtrack: album,
      artwork: nil,
      phase: .playing,
      progress: SoundtrackPlaybackProgress(
        elapsed: 42,
        duration: 195,
        trackTitle: "Montezuma",
        trackArtist: "Fleet Foxes",
        canSkipPrevious: true,
        canSkipNext: true
      )
    )
    let transport = workspace.soundtrackTransport
    transport.setHoveredForTesting(true)
    workspace.layoutSubtreeIfNeeded()
    #expect(transport.isExpanded)
    #expect(transport.songTitleText == "Montezuma")
    #expect(transport.elapsedTextForTesting == "0:42")
    #expect(transport.remainingTextForTesting == "3:15")

    transport.onSkipNext?()
    transport.onSkipPrevious?()
    transport.onSeek?(90)
    #expect(next == 1)
    #expect(previous == 1)
    #expect(abs(seek - 90) < 0.01)
  }

  @Test
  func liveStationHidesTheSeekControls() {
    _ = NSApplication.shared
    let workspace = makeWorkspace()
    let station = RoomSoundtrack(
      kind: .station,
      id: "ra.123",
      title: "Apple Music 1",
      artistName: "Apple Music",
      url: URL(string: "https://music.apple.com/us/station/ra.123")!,
      isLive: true
    )
    workspace.applySoundtrackTransport(
      soundtrack: station,
      artwork: nil,
      phase: .playing,
      progress: SoundtrackPlaybackProgress(
        elapsed: 0,
        duration: 0,
        trackTitle: "Apple Music 1",
        trackArtist: "Apple Music"
      )
    )
    workspace.soundtrackTransport.setHoveredForTesting(true)
    workspace.layoutSubtreeIfNeeded()
    #expect(workspace.soundtrackTransport.showsScrubberForTesting == false)
    #expect(workspace.soundtrackTransport.remainingTextForTesting == "--:--")
    #expect(workspace.soundtrackTransport.statusTextForTesting == "LIVE")
    #expect(
      workspace.soundtrackTransport.accessibilityLabelForTesting
        == "Soundtrack, LIVE, \(station.displayName)"
    )
  }

  @Test
  func nonLiveStationWithDurationKeepsItsTimeline() {
    _ = NSApplication.shared
    let workspace = makeWorkspace()
    let station = RoomSoundtrack(
      kind: .station,
      id: "ra.123",
      title: "Apple Music 1",
      artistName: "Apple Music",
      url: URL(string: "https://music.apple.com/us/station/ra.123")!,
      isLive: false
    )
    workspace.applySoundtrackTransport(
      soundtrack: station,
      artwork: nil,
      phase: .playing,
      progress: SoundtrackPlaybackProgress(elapsed: 12, duration: 180)
    )
    workspace.soundtrackTransport.setHoveredForTesting(true)
    workspace.layoutSubtreeIfNeeded()
    #expect(workspace.soundtrackTransport.showsScrubberForTesting)
    #expect(workspace.soundtrackTransport.remainingTextForTesting == "3:00")
  }

  @Test
  func nextGoesDimWhenTheQueueHasNowhereToGo() {
    _ = NSApplication.shared
    let workspace = makeWorkspace()
    let mix = RoomSoundtrack(
      kind: .playlist,
      id: "pl.1",
      title: "Chill",
      artistName: "Apple Music",
      url: URL(string: "https://music.apple.com/cn/playlist/chill/pl.1")!
    )
    workspace.applySoundtrackTransport(
      soundtrack: mix,
      artwork: nil,
      phase: .playing,
      progress: SoundtrackPlaybackProgress(
        elapsed: 8,
        duration: 200,
        canSkipPrevious: true,
        canSkipNext: false
      )
    )
    let transport = workspace.soundtrackTransport
    transport.setHoveredForTesting(true)
    workspace.layoutSubtreeIfNeeded()
    #expect(transport.canSkipForwardForTesting == false)
    #expect(transport.canSkipBackForTesting)

    workspace.applySoundtrackTransport(
      soundtrack: mix,
      artwork: nil,
      phase: .playing,
      progress: SoundtrackPlaybackProgress(
        elapsed: 8,
        duration: 200,
        canSkipPrevious: true,
        canSkipNext: true
      )
    )
    workspace.layoutSubtreeIfNeeded()
    #expect(transport.canSkipForwardForTesting)
  }

  @Test
  func aPlayerTickMovesTheCardToTheNewTrack() {
    _ = NSApplication.shared
    let workspace = makeWorkspace()
    let mix = RoomSoundtrack(
      kind: .playlist,
      id: "pl.1",
      title: "Chill",
      artistName: "Apple Music",
      url: URL(string: "https://music.apple.com/cn/playlist/chill/pl.1")!
    )
    workspace.applySoundtrackTransport(
      soundtrack: mix,
      artwork: nil,
      phase: .playing,
      progress: SoundtrackPlaybackProgress(
        elapsed: 30,
        duration: 200,
        trackTitle: "安靜的美好",
        trackArtist: "Lambert",
        canSkipPrevious: true,
        canSkipNext: true
      )
    )
    let transport = workspace.soundtrackTransport
    transport.setHoveredForTesting(true)
    workspace.layoutSubtreeIfNeeded()
    #expect(transport.songTitleText == "安靜的美好")
    #expect(transport.elapsedTextForTesting == "0:30")

    workspace.applySoundtrackTransport(
      soundtrack: mix,
      artwork: nil,
      phase: .playing,
      progress: SoundtrackPlaybackProgress(
        elapsed: 2,
        duration: 180,
        trackTitle: "風的季節",
        trackArtist: "Lambert",
        canSkipPrevious: true,
        canSkipNext: true
      )
    )
    workspace.layoutSubtreeIfNeeded()
    #expect(transport.songTitleText == "風的季節")
    #expect(transport.elapsedTextForTesting == "0:02")
    #expect(transport.remainingTextForTesting == "3:00")
  }

  @Test
  func theCollapsedPillFollowsTheQueuePastThePickedTrack() {
    _ = NSApplication.shared
    let workspace = makeWorkspace()
    let mix = RoomSoundtrack(
      kind: .playlist,
      id: "pl.1",
      title: "Chill",
      artistName: "Apple Music",
      url: URL(string: "https://music.apple.com/cn/playlist/chill/pl.1")!,
      startSongID: "song.1",
      startSongTitle: "安靜的美好"
    )
    workspace.applySoundtrackTransport(
      soundtrack: mix,
      artwork: nil,
      phase: .playing,
      progress: SoundtrackPlaybackProgress(
        elapsed: 30,
        duration: 200,
        trackTitle: "安靜的美好",
        trackArtist: "Lambert",
        canSkipNext: true
      )
    )
    let transport = workspace.soundtrackTransport
    #expect(transport.titleText.contains("安靜的美好"))

    workspace.applySoundtrackTransport(
      soundtrack: mix,
      artwork: nil,
      phase: .playing,
      progress: SoundtrackPlaybackProgress(
        elapsed: 2,
        duration: 180,
        trackTitle: "風的季節",
        trackArtist: "Lambert",
        canSkipNext: true
      )
    )
    #expect(transport.titleText.contains("風的季節"))
    #expect(transport.titleText.contains("Lambert"))
    #expect(!transport.titleText.contains("安靜的美好"))
  }

  @Test
  func anUnplayedPillStillNamesTheBinding() {
    _ = NSApplication.shared
    let workspace = makeWorkspace()
    let song = RoomSoundtrack(
      kind: .song,
      id: "song.1",
      title: "Helplessness Blues",
      artistName: "Fleet Foxes",
      url: URL(string: "https://music.apple.com/us/song/song.1")!
    )
    workspace.applySoundtrackTransport(soundtrack: song, artwork: nil, phase: .paused)
    #expect(workspace.soundtrackTransport.titleText == song.displayName)
  }

  @Test
  func playStillTogglesWhileTheCardIsExpanded() {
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
    workspace.soundtrackTransport.setHoveredForTesting(true)
    workspace.layoutSubtreeIfNeeded()

    workspace.soundtrackTransport.onTogglePlayback?()
    #expect(toggles == 1)
    #expect(picker == 0)
    #expect(workspace.soundtrackTransport.isExpanded)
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
