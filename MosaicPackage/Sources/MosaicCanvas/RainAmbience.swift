import AVFoundation
import MosaicCore

@MainActor
public protocol RainAmbienceControlling: AnyObject {
  func retain() -> RainAmbienceLease
}

public final class RainAmbienceLease: Sendable {
  private let onEnd: @Sendable () -> Void

  public init(onEnd: @escaping @Sendable () -> Void = {}) {
    self.onEnd = onEnd
  }

  deinit {
    onEnd()
  }
}

@MainActor
public final class SilentRainAmbience: RainAmbienceControlling {
  public init() {}

  public func retain() -> RainAmbienceLease {
    RainAmbienceLease()
  }
}

@MainActor
public enum RainAmbience {
  public static var current: any RainAmbienceControlling = RainAmbiencePlayer.shared
}

public enum AmbienceKind: Sendable {
  case rain
  case white
}

@MainActor
public final class RainAmbiencePlayer: RainAmbienceControlling {
  public static let shared = RainAmbiencePlayer(kind: .rain)
  public static let whiteNoise = RainAmbiencePlayer(kind: .white)

  public private(set) var leaseCount = 0
  public let isEnabled: Bool
  public let kind: AmbienceKind

  private var engine: AVAudioEngine?
  private var sourceNode: AVAudioSourceNode?
  private var renderSource: RenderSource?

  public var isPlaying: Bool {
    engine?.isRunning == true
  }

  public init(kind: AmbienceKind = .rain, enabled: Bool? = nil, seed: UInt64 = 21) {
    self.kind = kind
    self.isEnabled = enabled ?? !ProcessInfo.processInfo.isRunningTests
    self.renderSource = RenderSource(kind: kind, sampleRate: 44_100, seed: seed)
  }

  public func retain() -> RainAmbienceLease {
    leaseCount += 1
    syncEngine()
    return RainAmbienceLease { [weak self] in
      self?.releaseFromAnyThread()
    }
  }

  private nonisolated func releaseFromAnyThread() {
    if Thread.isMainThread {
      MainActor.assumeIsolated {
        release()
      }
    } else {
      Task { @MainActor in
        self.release()
      }
    }
  }

  private func release() {
    leaseCount = max(0, leaseCount - 1)
    syncEngine()
  }

  private func syncEngine() {
    let shouldRun = isEnabled && leaseCount > 0
    let running = engine?.isRunning == true
    if shouldRun, !running {
      startEngine()
    } else if !shouldRun, running {
      stopEngine()
    }
  }

  /// Built outside the main actor: CoreAudio calls the render block on its
  /// own real-time thread, and a block formed in a `@MainActor` method
  /// inherits that isolation — Swift 6 then traps on the first buffer.
  private nonisolated static func makeSourceNode(_ render: RenderSource) -> AVAudioSourceNode {
    AVAudioSourceNode { _, _, frameCount, audioBufferList in
      render.fill(frameCount: frameCount, audioBufferList: audioBufferList)
    }
  }

  private func startEngine() {
    guard engine == nil else { return }
    let engine = AVAudioEngine()
    let hardware = engine.outputNode.outputFormat(forBus: 0)
    let sampleRate = hardware.sampleRate > 0 ? hardware.sampleRate : 44_100
    let channelCount = hardware.channelCount > 0 ? hardware.channelCount : 2
    guard
      let format = AVAudioFormat(
        standardFormatWithSampleRate: sampleRate,
        channels: channelCount
      )
    else { return }
    let render = RenderSource(kind: kind, sampleRate: sampleRate, seed: 21)
    renderSource = render
    let source = Self.makeSourceNode(render)
    engine.attach(source)
    engine.connect(source, to: engine.mainMixerNode, format: format)
    engine.mainMixerNode.outputVolume = 0.55
    self.engine = engine
    self.sourceNode = source
    do {
      try engine.start()
    } catch {
      stopEngine()
    }
  }

  private func stopEngine() {
    engine?.stop()
    if let source = sourceNode, let engine {
      engine.detach(source)
    }
    engine = nil
    sourceNode = nil
    renderSource = nil
  }
}

private final class RenderSource: @unchecked Sendable {
  var source: NoiseSource

  init(kind: AmbienceKind, sampleRate: Double, seed: UInt64) {
    source = NoiseSource(kind: kind, sampleRate: sampleRate, seed: seed)
  }

  func fill(
    frameCount: AVAudioFrameCount,
    audioBufferList: UnsafeMutablePointer<AudioBufferList>
  ) -> OSStatus {
    let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
    guard let first = abl.first, let data = first.mData else { return noErr }
    let frames = min(Int(frameCount), Int(first.mDataByteSize) / MemoryLayout<Float>.size)
    let firstChannel = data.assumingMemoryBound(to: Float.self)
    source.fill(UnsafeMutableBufferPointer(start: firstChannel, count: frames))
    for buffer in abl.dropFirst() {
      guard let channel = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
      let count = min(frames, Int(buffer.mDataByteSize) / MemoryLayout<Float>.size)
      channel.update(from: firstChannel, count: count)
    }
    return noErr
  }
}

private enum NoiseSource {
  case rain(RainNoise)
  case white(WhiteNoise)

  init(kind: AmbienceKind, sampleRate: Double, seed: UInt64) {
    switch kind {
    case .rain:
      self = .rain(RainNoise(sampleRate: sampleRate, seed: seed))
    case .white:
      self = .white(WhiteNoise(sampleRate: sampleRate, seed: seed))
    }
  }

  mutating func fill(_ buffer: UnsafeMutableBufferPointer<Float>) {
    switch self {
    case .rain(var rain):
      rain.fill(buffer)
      self = .rain(rain)
    case .white(var white):
      white.fill(buffer)
      self = .white(white)
    }
  }
}

extension ProcessInfo {
  fileprivate var isRunningTests: Bool {
    environment["XCTestConfigurationFilePath"] != nil
      || NSClassFromString("XCTestCase") != nil
  }
}
