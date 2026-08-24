import MosaicCore

public enum SoundtrackPlaybackPhase: Equatable, Sendable {
  case idle
  case loading
  case playing
  case paused
  case ended
  case failed
}

@MainActor
public protocol RoomMusicPlaying: AnyObject {
  func play(_ soundtrack: RoomSoundtrack) async
  func pause()
  var isActuallyPlaying: Bool { get }
  var didFailLastPlay: Bool { get }
  var onPlayerStateChange: (() -> Void)? { get set }
}

@MainActor
public final class SilentRoomMusicPlayer: RoomMusicPlaying {
  public init() {}

  public func play(_ soundtrack: RoomSoundtrack) async {}

  public func pause() {}

  public var isActuallyPlaying: Bool { false }

  public var didFailLastPlay: Bool { false }

  public var onPlayerStateChange: (() -> Void)?
}

@MainActor
public final class RoomMusicSession {
  private let player: any RoomMusicPlaying
  private var playTask: Task<Void, Never>?
  private var isUserPaused = false

  public var onPlaybackStateChange: (() -> Void)?

  public private(set) var soundtrack: RoomSoundtrack?
  public private(set) var isLocked = false
  public private(set) var phase: SoundtrackPlaybackPhase = .idle

  public var wantsPlayback: Bool { soundtrack != nil && !isLocked && !isUserPaused }

  public var isPlaying: Bool { phase == .playing }

  public var showsPauseControl: Bool { phase == .loading || phase == .playing }

  public init(player: any RoomMusicPlaying = SilentRoomMusicPlayer()) {
    self.player = player
    self.player.onPlayerStateChange = { [weak self] in
      self?.syncFromPlayer()
    }
    SoundtrackDebugLog.notice("session start log=\(SoundtrackDebugLog.filePath)")
  }

  public func observe(_ next: RoomSoundtrack?) {
    if next == soundtrack {
      SoundtrackDebugLog.notice(
        "observe skip same binding id=\(next?.id ?? "nil") title=\(next?.title ?? "nil") locked=\(isLocked) userPaused=\(isUserPaused) phase=\(phase)"
      )
      return
    }
    SoundtrackDebugLog.notice(
      "observe \(soundtrack?.id ?? "nil") -> \(next?.id ?? "nil") title=\(next?.title ?? "nil") locked=\(isLocked) userPaused=\(isUserPaused)"
    )
    soundtrack = next
    isUserPaused = false
    if next == nil {
      phase = .idle
      cancelPlayback()
      player.pause()
      onPlaybackStateChange?()
      return
    }
    if isLocked {
      SoundtrackDebugLog.notice("observe paused because locked")
      cancelPlayback()
      player.pause()
      phase = .paused
      onPlaybackStateChange?()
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
      if phase == .loading || phase == .playing {
        phase = .paused
      }
      onPlaybackStateChange?()
    } else if !isUserPaused, soundtrack != nil {
      startPlayback()
    }
  }

  public func pause() {
    SoundtrackDebugLog.notice("pause id=\(soundtrack?.id ?? "nil")")
    cancelPlayback()
    player.pause()
    if soundtrack == nil {
      phase = .idle
    } else if phase == .loading || phase == .playing {
      phase = .paused
    }
    onPlaybackStateChange?()
  }

  public func togglePlayback() {
    guard soundtrack != nil, !isLocked else {
      SoundtrackDebugLog.notice(
        "toggle ignored soundtrack=\(soundtrack != nil) locked=\(isLocked)"
      )
      return
    }
    if phase == .loading || phase == .playing {
      SoundtrackDebugLog.notice("toggle pause \(soundtrack?.title ?? "")")
      isUserPaused = true
      cancelPlayback()
      player.pause()
      phase = .paused
      onPlaybackStateChange?()
    } else {
      SoundtrackDebugLog.notice("toggle resume \(soundtrack?.title ?? "")")
      isUserPaused = false
      startPlayback()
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
      if self.soundtrack == nil {
        phase = .idle
      }
      onPlaybackStateChange?()
      return
    }
    if replacing {
      SoundtrackDebugLog.notice("stop previous before \(soundtrack.title)")
      player.pause()
    }
    SoundtrackDebugLog.notice(
      "startPlayback kind=\(soundtrack.kind.rawValue) id=\(soundtrack.id) title=\(soundtrack.title) url=\(soundtrack.url.absoluteString)"
    )
    phase = .loading
    onPlaybackStateChange?()
    playTask = Task {
      await player.play(soundtrack)
      guard !Task.isCancelled else { return }
      self.finishPlayAttempt()
    }
  }

  private func finishPlayAttempt() {
    if player.isActuallyPlaying {
      phase = .playing
    } else {
      phase = .failed
    }
    SoundtrackDebugLog.notice(
      "play attempt finished phase=\(phase) failed=\(player.didFailLastPlay)"
    )
    onPlaybackStateChange?()
  }

  private func syncFromPlayer() {
    guard soundtrack != nil, !isLocked, !isUserPaused else { return }
    switch phase {
    case .loading:
      if player.didFailLastPlay {
        phase = .failed
        onPlaybackStateChange?()
      } else if player.isActuallyPlaying {
        phase = .playing
        onPlaybackStateChange?()
      }
    case .playing:
      if player.didFailLastPlay {
        phase = .failed
        onPlaybackStateChange?()
      } else if !player.isActuallyPlaying {
        phase = .ended
        onPlaybackStateChange?()
      }
    default:
      break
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
