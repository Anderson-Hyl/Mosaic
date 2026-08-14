import AppKit
import ApplicationServices
import MosaicCanvas
import MosaicCore

@MainActor
public final class MusicAppPlayback: RoomMusicPlaying {
  public init() {}

  public func play(_ soundtrack: RoomSoundtrack) async {
    guard
      let musicURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Music")
    else { return }
    let alreadyRunning = isMusicRunning()
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.activates = false
    configuration.hides = !alreadyRunning
    do {
      try await NSWorkspace.shared.open(
        [soundtrack.url],
        withApplicationAt: musicURL,
        configuration: configuration
      )
    } catch {
      return
    }
    yieldFrontToMosaic()
    try? await Task.sleep(for: .milliseconds(2_400))
    guard !Task.isCancelled, isMusicRunning() else { return }
    sendSpaceToMusic()
    yieldFrontToMosaic()
    try? await Task.sleep(for: .milliseconds(900))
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
