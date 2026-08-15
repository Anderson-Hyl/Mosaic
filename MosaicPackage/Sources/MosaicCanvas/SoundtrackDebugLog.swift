import Foundation
import os

public enum SoundtrackDebugLog: Sendable {
  public static let filePath = "/tmp/mosaic-soundtrack.log"

  private static let logger = Logger(
    subsystem: "com.stareraadaspace.mosaic",
    category: "Soundtrack"
  )

  public static func notice(_ message: String) {
    emit("N", message)
    logger.notice("\(message, privacy: .public)")
  }

  public static func error(_ message: String) {
    emit("E", message)
    logger.error("\(message, privacy: .public)")
  }

  private static func emit(_ level: String, _ message: String) {
    let line = "\(timestamp()) [\(level)] \(message)\n"
    guard let data = line.data(using: .utf8) else { return }
    let url = URL(fileURLWithPath: filePath)
    do {
      if FileManager.default.fileExists(atPath: filePath) {
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
      } else {
        try data.write(to: url, options: .atomic)
      }
    } catch {
      logger.error("log file write failed \(error.localizedDescription, privacy: .public)")
    }
  }

  private static func timestamp() -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.string(from: Date())
  }
}
