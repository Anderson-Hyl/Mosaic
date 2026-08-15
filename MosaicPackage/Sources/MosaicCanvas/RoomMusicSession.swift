import MosaicCore

@MainActor
public protocol RoomMusicPlaying: AnyObject {
  func play(_ soundtrack: RoomSoundtrack) async
  func pause()
  var isActuallyPlaying: Bool { get }
}

@MainActor
public final class SilentRoomMusicPlayer: RoomMusicPlaying {
  public init() {}

  public func play(_ soundtrack: RoomSoundtrack) async {}

  public func pause() {}

  public var isActuallyPlaying: Bool { false }
}

@MainActor
public final class RoomMusicSession {
  private let player: any RoomMusicPlaying
  private var playTask: Task<Void, Never>?
  private var isUserPaused = false

  public var onPlaybackStateChange: (() -> Void)?

  public private(set) var soundtrack: RoomSoundtrack?
  public private(set) var isLocked = false

  public var wantsPlayback: Bool { soundtrack != nil && !isLocked && !isUserPaused }

  public var isPlaying: Bool { wantsPlayback && player.isActuallyPlaying }

  public init(player: any RoomMusicPlaying = SilentRoomMusicPlayer()) {
    self.player = player
    SoundtrackDebugLog.notice("session start log=\(SoundtrackDebugLog.filePath)")
  }

  public func observe(_ next: RoomSoundtrack?) {
    if next == soundtrack {
      SoundtrackDebugLog.notice(
        "observe skip same binding id=\(next?.id ?? "nil") title=\(next?.title ?? "nil") locked=\(isLocked) userPaused=\(isUserPaused)"
      )
      return
    }
    SoundtrackDebugLog.notice(
      "observe \(soundtrack?.id ?? "nil") -> \(next?.id ?? "nil") title=\(next?.title ?? "nil") locked=\(isLocked) userPaused=\(isUserPaused)"
    )
    soundtrack = next
    isUserPaused = false
    if isLocked {
      SoundtrackDebugLog.notice("observe paused because locked")
      cancelPlayback()
      player.pause()
      return
    }
    startPlayback()
  }

  public func replay() {
    SoundtrackDebugLog.notice(
      "replay id=\(soundtrack?.id ?? "nil") title=\(soundtrack?.title ?? "nil") locked=\(isLocked) userPaused=\(isUserPaused)"
    )
    guard soundtrack != nil, !isLocked else { return }
    isUserPaused = false
    startPlayback()
  }

  public func setLocked(_ locked: Bool) {
    guard isLocked != locked else { return }
    isLocked = locked
    SoundtrackDebugLog.notice("setLocked \(locked) userPaused=\(isUserPaused)")
    if locked {
      cancelPlayback()
      player.pause()
    } else if !isUserPaused {
      startPlayback()
    }
  }

  public func pause() {
    SoundtrackDebugLog.notice("pause id=\(soundtrack?.id ?? "nil")")
    cancelPlayback()
    player.pause()
  }

  public func togglePlayback() {
    guard soundtrack != nil, !isLocked else {
      SoundtrackDebugLog.notice(
        "toggle ignored soundtrack=\(soundtrack != nil) locked=\(isLocked)"
      )
      return
    }
    if isUserPaused || !player.isActuallyPlaying {
      SoundtrackDebugLog.notice("toggle resume \(soundtrack?.title ?? "")")
      isUserPaused = false
      startPlayback()
    } else {
      SoundtrackDebugLog.notice("toggle pause \(soundtrack?.title ?? "")")
      isUserPaused = true
      cancelPlayback()
      player.pause()
    }
  }

  private func startPlayback() {
    let replacing = playTask != nil
    cancelPlayback()
    guard let soundtrack, !isUserPaused else {
      SoundtrackDebugLog.notice(
        "startPlayback skipped title=\(self.soundtrack?.title ?? "nil") userPaused=\(isUserPaused)"
      )
      player.pause()
      return
    }
    if replacing {
      SoundtrackDebugLog.notice("stop previous before \(soundtrack.title)")
      player.pause()
    }
    SoundtrackDebugLog.notice(
      "startPlayback kind=\(soundtrack.kind.rawValue) id=\(soundtrack.id) title=\(soundtrack.title) url=\(soundtrack.url.absoluteString)"
    )
    playTask = Task {
      await player.play(soundtrack)
      self.onPlaybackStateChange?()
    }
  }

  private func cancelPlayback() {
    if playTask != nil {
      SoundtrackDebugLog.notice("cancel in-flight play")
    }
    playTask?.cancel()
    playTask = nil
  }
}
