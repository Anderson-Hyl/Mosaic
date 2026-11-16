import Darwin
import Foundation

/// One running Mosaic per data folder. Two copies of the same build share one
/// database and one MCP socket: each starts its own agent processes, and a
/// Task owner running in one copy reads as disconnected in the other.
///
/// The lock is an advisory `flock` on a file in the build's support folder.
/// The kernel drops it when the process exits, so a crash never leaves a
/// stale lock behind.
public final class MosaicInstanceLock {
  private let descriptor: Int32

  private init(descriptor: Int32) {
    self.descriptor = descriptor
  }

  deinit { close(descriptor) }

  /// The lock for `file`, or nil when another process already holds it.
  /// Also nil when the file cannot be opened, so a broken folder does not
  /// quietly allow a second copy.
  public static func acquire(at file: URL) -> MosaicInstanceLock? {
    try? FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    let descriptor = open(file.path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
    guard descriptor >= 0 else { return nil }
    guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
      close(descriptor)
      return nil
    }
    return MosaicInstanceLock(descriptor: descriptor)
  }

  /// This build's lock file.
  public static var defaultFile: URL {
    URL(fileURLWithPath: MosaicSupport.path(of: "instance.lock"))
  }
}
