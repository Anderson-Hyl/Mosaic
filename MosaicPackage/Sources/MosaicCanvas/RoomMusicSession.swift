import Foundation
import MosaicCore

public enum SoundtrackPlaybackPhase: Equatable, Sendable {
  case idle
  case loading
  case playing
  case paused
  case ended
  case failed
}

public struct SoundtrackPlaybackProgress: Equatable, Sendable {
  public var elapsed: TimeInterval
  public var duration: TimeInterval
  public var trackTitle: String?
  public var trackArtist: String?
  public var trackArtworkURL: URL?
  public var canSkipPrevious: Bool
  public var canSkipNext: Bool

  public static let empty = SoundtrackPlaybackProgress(
    elapsed: 0,
    duration: 0,
    trackTitle: nil,
    trackArtist: nil,
    trackArtworkURL: nil,
    canSkipPrevious: false,
    canSkipNext: false
  )

  public init(
    elapsed: TimeInterval = 0,
    duration: TimeInterval = 0,
    trackTitle: String? = nil,
    trackArtist: String? = nil,
    trackArtworkURL: URL? = nil,
    canSkipPrevious: Bool = false,
    canSkipNext: Bool = false
  ) {
    self.elapsed = elapsed
    self.duration = duration
    self.trackTitle = trackTitle
    self.trackArtist = trackArtist
    self.trackArtworkURL = trackArtworkURL
    self.canSkipPrevious = canSkipPrevious
    self.canSkipNext = canSkipNext
  }

  /// The chrome pill names whatever the queue is on now, not the row that was
  /// picked when the room was bound.
  public func nowPlayingTitle(for soundtrack: RoomSoundtrack) -> String {
    let headline = nowPlayingHeadline(for: soundtrack)
    let caption = nowPlayingCaption(for: soundtrack)
    if caption.isEmpty { return headline }
    return "\(headline)  ·  \(caption)"
  }

  public func nowPlayingHeadline(for soundtrack: RoomSoundtrack) -> String {
    Self.nonEmpty(trackTitle)
      ?? Self.nonEmpty(soundtrack.startSongTitle)
      ?? soundtrack.title
  }

  public func nowPlayingCaption(for soundtrack: RoomSoundtrack) -> String {
    Self.nonEmpty(trackArtist) ?? Self.nonEmpty(soundtrack.artistName) ?? ""
  }

  private static func nonEmpty(_ raw: String?) -> String? {
    let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    return trimmed.isEmpty ? nil : trimmed
  }
}

@MainActor
public protocol RoomMusicPlaying: AnyObject {
  func play(_ soundtrack: RoomSoundtrack) async
  func pause()
  func resume()
  func setUpNext(_ songIDs: [String])
  func skipToNext()
  func skipToPrevious()
  func seek(to time: TimeInterval)
  var isActuallyPlaying: Bool { get }
  var didFailLastPlay: Bool { get }
  var progress: SoundtrackPlaybackProgress { get }
  var onPlayerStateChange: (() -> Void)? { get set }
}

extension RoomMusicPlaying {
  public func resume() {}
  public func setUpNext(_ songIDs: [String]) {}
  public func skipToNext() {}
  public func skipToPrevious() {}
  public func seek(to time: TimeInterval) {}
  public var progress: SoundtrackPlaybackProgress { .empty }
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
  /// The binding whose queue the player still holds, so a pause can be lifted
  /// with `resume()` instead of a reload that would restart the track at 0:00.
  private var loadedSoundtrackID: String?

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
    loadedSoundtrackID = nil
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
    loadedSoundtrackID = nil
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
      resumePlayback()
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
      resumePlayback()
    }
  }

  /// Lifts a pause on the queue the player already holds. Anything else — a
  /// different binding, a failed or finished track — has to load again.
  private func resumePlayback() {
    guard let soundtrack, phase == .paused, loadedSoundtrackID == soundtrack.id else {
      startPlayback()
      return
    }
    SoundtrackDebugLog.notice("resume in place \(soundtrack.title)")
    phase = .loading
    player.resume()
    onPlaybackStateChange?()
  }

  public var progress: SoundtrackPlaybackProgress {
    var next = player.progress
    if let soundtrack {
      if next.trackTitle == nil {
        next.trackTitle = soundtrack.startSongTitle ?? soundtrack.title
      }
      if next.trackArtist == nil {
        let artist = soundtrack.artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        next.trackArtist = artist.isEmpty ? soundtrack.kind.label : artist
      }
      let canUseNativeNeighbors = soundtrack.kind != .station
        && (phase == .playing || phase == .paused)
      if !canUseNativeNeighbors {
        next.canSkipPrevious = false
        next.canSkipNext = false
      }
    } else {
      next.canSkipPrevious = false
      next.canSkipNext = false
    }
    return next
  }

  public func setUpNext(_ songIDs: [String]) {
    player.setUpNext(songIDs)
  }

  public func skipNext() {
    guard soundtrack != nil, !isLocked, progress.canSkipNext else { return }
    SoundtrackDebugLog.notice("skip next title=\(soundtrack?.title ?? "")")
    player.skipToNext()
    onPlaybackStateChange?()
  }

  public func skipPrevious() {
    guard soundtrack != nil, !isLocked, progress.canSkipPrevious else { return }
    SoundtrackDebugLog.notice("skip previous title=\(soundtrack?.title ?? "")")
    player.skipToPrevious()
    onPlaybackStateChange?()
  }

  public func seek(to time: TimeInterval) {
    guard soundtrack != nil, !isLocked else { return }
    player.seek(to: max(0, time))
    onPlaybackStateChange?()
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
      loadedSoundtrackID = soundtrack?.id
    } else {
      phase = .failed
      loadedSoundtrackID = nil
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
      } else if player.isActuallyPlaying {
        phase = .playing
        loadedSoundtrackID = soundtrack?.id
      }
    case .playing:
      if player.didFailLastPlay {
        phase = .failed
      } else if !player.isActuallyPlaying {
        phase = .ended
        loadedSoundtrackID = nil
      }
    default:
      break
    }
    // The card lives on the ticks where only the entry or playhead moved.
    onPlaybackStateChange?()
  }

  private func cancelPlayback() {
    if playTask != nil {
      SoundtrackDebugLog.notice("cancel in-flight play")
    }
    playTask?.cancel()
    playTask = nil
  }
}
