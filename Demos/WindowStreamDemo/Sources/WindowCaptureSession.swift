import AppKit
import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit

/// Owns one `SCStream` for a chosen window (or system-picker filter) and fans
/// frames out to a preview. Deliberately tiny: start / stop. No Mosaic types.
@MainActor
final class WindowCaptureSession: NSObject {
  struct Stats: Equatable, Sendable {
    var fps: Double = 0
    var frameWidth: Int = 0
    var frameHeight: Int = 0
    var windowTitle: String = ""
    var appName: String = ""
    var status: String = "idle"
  }

  private(set) var stats = Stats() {
    didSet { onStatsChanged?(stats) }
  }

  var onStatsChanged: ((Stats) -> Void)?
  var onFrame: ((CVPixelBuffer) -> Void)?
  var onError: ((String) -> Void)?

  private var stream: SCStream?
  private var output: Output?
  private let sampleQueue = DispatchQueue(
    label: "dev.mosaic.WindowStreamDemo.sample",
    qos: .userInteractive
  )

  private var frameCount = 0
  private var fpsWindowStart = CACurrentMediaTime()

  var isRunning: Bool { stream != nil }

  static func availableWindows() async throws -> [SCWindow] {
    let content = try await SCShareableContent.excludingDesktopWindows(
      false,
      onScreenWindowsOnly: true
    )
    let ownPID = ProcessInfo.processInfo.processIdentifier
    return content.windows
      .filter { window in
        guard window.isOnScreen else { return false }
        guard window.frame.width >= 80, window.frame.height >= 80 else { return false }
        if let pid = window.owningApplication?.processID, pid == ownPID {
          return false
        }
        let title = window.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let app = window.owningApplication?.applicationName ?? ""
        return !(title.isEmpty && app.isEmpty)
      }
      .sorted {
        displayName(for: $0).localizedCaseInsensitiveCompare(displayName(for: $1))
          == .orderedAscending
      }
  }

  static func displayName(for window: SCWindow) -> String {
    let app = window.owningApplication?.applicationName ?? "Unknown"
    let title = window.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if title.isEmpty { return app }
    return "\(app) — \(title)"
  }

  func start(window: SCWindow) async {
    let filter = SCContentFilter(desktopIndependentWindow: window)
    let scale = filter.pointPixelScale
    var width = max(2, Int(window.frame.width * CGFloat(scale)))
    var height = max(2, Int(window.frame.height * CGFloat(scale)))
    width -= width % 2
    height -= height % 2

    await start(
      filter: filter,
      width: width,
      height: height,
      title: window.title ?? "",
      appName: window.owningApplication?.applicationName ?? ""
    )
  }

  func start(filter: SCContentFilter, title: String = "Selected content") async {
    let scale = filter.pointPixelScale
    let size = filter.contentRect.size
    var width = max(2, Int(size.width * CGFloat(scale)))
    var height = max(2, Int(size.height * CGFloat(scale)))
    width -= width % 2
    height -= height % 2
    if width < 4 || height < 4 {
      width = 1280
      height = 800
    }
    await start(filter: filter, width: width, height: height, title: title, appName: "")
  }

  func stop() async {
    guard let stream else {
      stats.status = "idle"
      return
    }
    self.stream = nil
    self.output = nil
    do {
      try await stream.stopCapture()
    } catch {}
    stats.status = "idle"
    stats.fps = 0
  }

  private func start(
    filter: SCContentFilter,
    width: Int,
    height: Int,
    title: String,
    appName: String
  ) async {
    await stop()

    stats = Stats(
      fps: 0,
      frameWidth: 0,
      frameHeight: 0,
      windowTitle: title,
      appName: appName,
      status: "starting…"
    )

    let config = SCStreamConfiguration()
    config.width = width
    config.height = height
    config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
    config.queueDepth = 5
    config.pixelFormat = kCVPixelFormatType_32BGRA
    config.showsCursor = true
    config.capturesAudio = false

    let output = Output(session: self)
    self.output = output

    do {
      let stream = SCStream(filter: filter, configuration: config, delegate: output)
      try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: sampleQueue)
      try await stream.startCapture()
      self.stream = stream
      stats.status = "streaming"
      frameCount = 0
      fpsWindowStart = CACurrentMediaTime()
    } catch {
      self.stream = nil
      self.output = nil
      stats.status = "error"
      onError?(error.localizedDescription)
    }
  }

  nonisolated fileprivate func handleSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
    guard
      CMSampleBufferIsValid(sampleBuffer),
      let attachments = CMSampleBufferGetSampleAttachmentsArray(
        sampleBuffer,
        createIfNecessary: false
      ) as? [[SCStreamFrameInfo: Any]],
      let rawStatus = attachments.first?[.status] as? Int,
      let status = SCFrameStatus(rawValue: rawStatus),
      status == .complete,
      let pixelBuffer = sampleBuffer.imageBuffer
    else { return }

    let width = CVPixelBufferGetWidth(pixelBuffer)
    let height = CVPixelBufferGetHeight(pixelBuffer)
    let box = PixelBufferBox(pixelBuffer)
    Task { @MainActor in
      self.noteFrame(width: width, height: height)
      self.onFrame?(box.buffer)
    }
  }

  nonisolated fileprivate func handleStreamError(_ error: Error) {
    let message = error.localizedDescription
    Task { @MainActor in
      self.stats.status = "error"
      self.onError?(message)
    }
  }

  private func noteFrame(width: Int, height: Int) {
    frameCount += 1
    stats.frameWidth = width
    stats.frameHeight = height
    let now = CACurrentMediaTime()
    let elapsed = now - fpsWindowStart
    if elapsed >= 0.5 {
      stats.fps = Double(frameCount) / elapsed
      frameCount = 0
      fpsWindowStart = now
    }
  }
}

private final class PixelBufferBox: @unchecked Sendable {
  let buffer: CVPixelBuffer
  init(_ buffer: CVPixelBuffer) { self.buffer = buffer }
}

private final class Output: NSObject, SCStreamOutput, SCStreamDelegate {
  weak var session: WindowCaptureSession?

  init(session: WindowCaptureSession) {
    self.session = session
  }

  func stream(
    _ stream: SCStream,
    didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
    of type: SCStreamOutputType
  ) {
    guard type == .screen else { return }
    session?.handleSampleBuffer(sampleBuffer)
  }

  func stream(_ stream: SCStream, didStopWithError error: Error) {
    session?.handleStreamError(error)
  }
}
