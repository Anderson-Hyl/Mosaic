import Foundation
import Testing

@testable import MosaicCore

@Suite
@MainActor
struct MosaicLockFlagTests {
  @Test
  func lockBitRoundTripsThroughAFile() throws {
    let previous = MosaicLockFlag.fileURL
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("mosaic-lock-\(UUID().uuidString)")
    MosaicLockFlag.fileURL = url
    defer {
      MosaicLockFlag.isLocked = false
      MosaicLockFlag.fileURL = previous
      try? FileManager.default.removeItem(at: url)
    }

    MosaicLockFlag.isLocked = false
    #expect(MosaicLockFlag.isLocked == false)
    #expect(FileManager.default.fileExists(atPath: url.path) == false)

    MosaicLockFlag.isLocked = true
    #expect(MosaicLockFlag.isLocked)
    #expect(FileManager.default.fileExists(atPath: url.path))

    MosaicLockFlag.isLocked = false
    #expect(MosaicLockFlag.isLocked == false)
    #expect(FileManager.default.fileExists(atPath: url.path) == false)
  }
}
