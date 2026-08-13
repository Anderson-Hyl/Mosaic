import AVFoundation
import MosaicCore

public protocol RainAmbienceControlling: AnyObject, Sendable {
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

public final class SilentRainAmbience: RainAmbienceControlling, Sendable {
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

public final class RainAmbiencePlayer: RainAmbienceControlling, @unchecked Sendable {
  public static let shared = RainAmbiencePlayer(kind: .rain)
  public static let whiteNoise = RainAmbiencePlayer(kind: .white)

  public private(set) var leaseCount = 0
  public let isEnabled: Bool
  public let kind: AmbienceKind

  private let lock = NSLock()
  private var engine: AVAudioEngine?
  private var sourceNode: AVAudioSourceNode?
  private var source: NoiseSource

  public var isPlaying: Bool {
    lock.lock()
    defer { lock.unlock() }
    return engine?.isRunning == true
  }

  public init(kind: AmbienceKind = .rain, enabled: Bool? = nil, seed: UInt64 = 21) {
    self.kind = kind
    self.isEnabled = enabled ?? !ProcessInfo.processInfo.isRunningTests
    self.source = NoiseSource(kind: kind, sampleRate: 44_100, seed: seed)
  }

  public func retain() -> RainAmbienceLease {
    lock.lock()
    leaseCount += 1
    lock.unlock()
    syncEngine()
    return RainAmbienceLease { [weak self] in
      self?.release()
    }
  }

  private func release() {
    lock.lock()
    leaseCount = max(0, leaseCount - 1)
    lock.unlock()
    syncEngine()
  }

  private func syncEngine() {
    lock.lock()
    let shouldRun = isEnabled && leaseCount > 0
    let running = engine?.isRunning == true
    lock.unlock()
    if shouldRun, !running {
      startEngine()
    } else if !shouldRun, running {
      stopEngine()
    }
  }

  private func startEngine() {
    lock.lock()
    guard engine == nil else {
      lock.unlock()
      return
    }
    let engine = AVAudioEngine()
    let hardware = engine.outputNode.outputFormat(forBus: 0)
    let sampleRate = hardware.sampleRate > 0 ? hardware.sampleRate : 44_100
    let channelCount = hardware.channelCount > 0 ? hardware.channelCount : 2
    guard
      let format = AVAudioFormat(
        standardFormatWithSampleRate: sampleRate,
        channels: channelCount
      )
    else {
      lock.unlock()
      return
    }
    source = NoiseSource(kind: kind, sampleRate: sampleRate, seed: 21)
    let source = AVAudioSourceNode { [weak self] _, _, frameCount, audioBufferList in
      guard let self else { return noErr }
      let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
      guard let first = abl.first, let data = first.mData else { return noErr }
      let frames = min(Int(frameCount), Int(first.mDataByteSize) / MemoryLayout<Float>.size)
      let firstChannel = data.assumingMemoryBound(to: Float.self)
      self.source.fill(UnsafeMutableBufferPointer(start: firstChannel, count: frames))
      for buffer in abl.dropFirst() {
        guard let channel = buffer.mData?.assumingMemoryBound(to: Float.self) else { continue }
        let count = min(frames, Int(buffer.mDataByteSize) / MemoryLayout<Float>.size)
        channel.update(from: firstChannel, count: count)
      }
      return noErr
    }
    engine.attach(source)
    engine.connect(source, to: engine.mainMixerNode, format: format)
    engine.mainMixerNode.outputVolume = 0.55
    self.engine = engine
    self.sourceNode = source
    lock.unlock()
    do {
      try engine.start()
    } catch {
      stopEngine()
    }
  }

  private func stopEngine() {
    lock.lock()
    let engine = self.engine
    let source = self.sourceNode
    self.engine = nil
    self.sourceNode = nil
    lock.unlock()
    engine?.stop()
    if let source, let engine {
      engine.detach(source)
    }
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
