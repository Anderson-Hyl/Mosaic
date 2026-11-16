import Foundation
import Testing

@testable import MosaicCore

struct MosaicInstanceLockTests {
  private func lockFile() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("instance-lock-" + UUID().uuidString)
      .appendingPathComponent("instance.lock")
  }

  @Test func aSecondHolderIsRefusedUntilTheFirstReleases() throws {
    let file = lockFile()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    var first = MosaicInstanceLock.acquire(at: file)
    #expect(first != nil)
    #expect(MosaicInstanceLock.acquire(at: file) == nil)
    first = nil
    #expect(MosaicInstanceLock.acquire(at: file) != nil)
  }

  @Test func anotherProcessCannotTakeAHeldLock() throws {
    let file = lockFile()
    defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
    let held = try #require(MosaicInstanceLock.acquire(at: file))
    // /usr/bin/lockf -t 0 exits non-zero when the flock is already held.
    let probe = Process()
    probe.executableURL = URL(fileURLWithPath: "/usr/bin/lockf")
    probe.arguments = ["-t", "0", file.path, "/usr/bin/true"]
    probe.standardError = FileHandle.nullDevice
    try probe.run()
    probe.waitUntilExit()
    #expect(probe.terminationStatus != 0)
    _ = held
  }

  @Test func anUnopenableFileIsNotTreatedAsFree() {
    #expect(MosaicInstanceLock.acquire(at: URL(fileURLWithPath: "/dev/null/instance.lock")) == nil)
  }
}
