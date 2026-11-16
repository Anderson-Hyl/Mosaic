import Foundation
import MosaicCore

/// Runs the read-only `prime-agent list --json`. It never starts, attaches to
/// or modifies a session, and never calls a model.
public enum PrimeSessionLister {
  static func executableURL(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL? {
    let candidates = [
      home.appendingPathComponent(".local/bin/prime-agent").path,
      "/opt/homebrew/bin/prime-agent",
      "/usr/local/bin/prime-agent",
    ]
    return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
      .map { URL(fileURLWithPath: $0) }
  }

  /// Blocking; call off the main thread. nil on any failure or timeout.
  public static func list(timeout: TimeInterval = 5) -> [PrimeSessionDiscovery.ListedSession]? {
    guard let executable = executableURL() else { return nil }
    let process = Process()
    process.executableURL = executable
    process.arguments = ["list", "--json"]
    process.environment = PrimeReviewInvocation.sanitizedEnvironment(ProcessInfo.processInfo.environment)
    let output = Pipe()
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    process.standardInput = FileHandle.nullDevice
    let finished = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in finished.signal() }
    do { try process.run() } catch { return nil }
    let box = OutputBox()
    let readDone = DispatchSemaphore(value: 0)
    DispatchQueue(label: "mosaic.prime-list.read").async {
      box.data = output.fileHandleForReading.readDataToEndOfFile()
      readDone.signal()
    }
    if finished.wait(timeout: .now() + timeout) == .timedOut {
      process.terminate()
      return nil
    }
    readDone.wait()
    guard process.terminationStatus == 0 else { return nil }
    return PrimeSessionDiscovery.parse(box.data)
  }

  private final class OutputBox: @unchecked Sendable { var data = Data() }
}
