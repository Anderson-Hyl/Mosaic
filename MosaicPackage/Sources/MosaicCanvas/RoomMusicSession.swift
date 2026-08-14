import MosaicCore

@MainActor
public protocol RoomMusicPlaying: AnyObject {
  func play(_ soundtrack: RoomSoundtrack) async
  func pause()
}

@MainActor
public final class SilentRoomMusicPlayer: RoomMusicPlaying {
  public init() {}

  public func play(_ soundtrack: RoomSoundtrack) async {}

  public func pause() {}
}

@MainActor
public final class RoomMusicSession {
  private let player: any RoomMusicPlaying
  private var playTask: Task<Void, Never>?
  private var isUserPaused = false

  public private(set) var soundtrack: RoomSoundtrack?
  public private(set) var isLocked = false

  public var wantsPlayback: Bool { soundtrack != nil && !isLocked && !isUserPaused }

  public var isPlaying: Bool { wantsPlayback }

  public init(player: any RoomMusicPlaying = SilentRoomMusicPlayer()) {
    self.player = player
  }

  public func observe(_ next: RoomSoundtrack?) {
    guard next != soundtrack else { return }
    soundtrack = next
    isUserPaused = false
    if isLocked {
      cancelPlayback()
      player.pause()
      return
    }
    startPlayback()
  }

  public func setLocked(_ locked: Bool) {
    guard isLocked != locked else { return }
    isLocked = locked
    if locked {
      cancelPlayback()
      player.pause()
    } else if !isUserPaused {
      startPlayback()
    }
  }

  public func pause() {
    cancelPlayback()
    player.pause()
  }

  public func togglePlayback() {
    guard soundtrack != nil, !isLocked else { return }
    if isUserPaused {
      isUserPaused = false
      startPlayback()
    } else {
      isUserPaused = true
      cancelPlayback()
      player.pause()
    }
  }

  private func startPlayback() {
    cancelPlayback()
    guard let soundtrack, !isUserPaused else {
      player.pause()
      return
    }
    playTask = Task {
      await player.play(soundtrack)
    }
  }

  private func cancelPlayback() {
    playTask?.cancel()
    playTask = nil
  }
}
