import AppKit
import ApplicationServices
import MosaicCanvas
import MosaicCore

public struct MusicAppPlayTiming: Equatable, Sendable {
  public var waitBeforeSpace: Duration
  public var waitAfterSpace: Duration

  public static func plan(kind: RoomSoundtrack.Kind, musicAlreadyRunning: Bool) -> Self {
    switch kind {
    case .song:
      MusicAppPlayTiming(
        waitBeforeSpace: musicAlreadyRunning ? .milliseconds(1_600) : .milliseconds(2_800),
        waitAfterSpace: .milliseconds(900)
      )
    case .album, .playlist:
      MusicAppPlayTiming(
        waitBeforeSpace: musicAlreadyRunning ? .milliseconds(2_400) : .milliseconds(3_600),
        waitAfterSpace: .milliseconds(1_400)
      )
    }
  }
}

@MainActor
public final class MusicAppPlayback: RoomMusicPlaying {
  public init() {}

  public func play(_ soundtrack: RoomSoundtrack) async {
    guard
      let musicURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Music")
    else { return }
    let alreadyRunning = isMusicRunning()
    let timing = MusicAppPlayTiming.plan(
      kind: soundtrack.kind,
      musicAlreadyRunning: alreadyRunning
    )
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = false
    configuration.hides = false
    do {
      try await NSWorkspace.shared.open(
        [soundtrack.url],
        withApplicationAt: musicURL,
        configuration: configuration
      )
    } catch {
      return
    }
    try? await Task.sleep(for: timing.waitBeforeSpace)
    guard !Task.isCancelled, isMusicRunning() else { return }
    sendSpaceToMusic()
    try? await Task.sleep(for: timing.waitAfterSpace)
    guard !Task.isCancelled else { return }
    yieldFrontToMosaic()
  }

  public func pause() {
    guard isMusicRunning() else { return }
    let source = """
      tell application "Music"
        pause
      end tell
      """
    var errorInfo: NSDictionary?
    NSAppleScript(source: source)?.executeAndReturnError(&errorInfo)
    yieldFrontToMosaic()
  }

  private func isMusicRunning() -> Bool {
    musicApp() != nil
  }

  private func musicApp() -> NSRunningApplication? {
    NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").first
  }

  private func sendSpaceToMusic() {
    guard let music = musicApp() else { return }
    let source = CGEventSource(stateID: .combinedSessionState)
    let down = CGEvent(keyboardEventSource: source, virtualKey: 0x31, keyDown: true)
    let up = CGEvent(keyboardEventSource: source, virtualKey: 0x31, keyDown: false)
    down?.postToPid(pid_t(music.processIdentifier))
    up?.postToPid(pid_t(music.processIdentifier))
  }

  private func yieldFrontToMosaic() {
    if let music = musicApp(), music.isActive {
      music.hide()
    }
    NSApp.activate()
  }
}
