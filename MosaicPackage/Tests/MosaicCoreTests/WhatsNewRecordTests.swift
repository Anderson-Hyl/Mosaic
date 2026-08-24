import Foundation
import Testing

@testable import MosaicCore

@Suite
@MainActor
struct WhatsNewRecordTests {
  @Test
  func presentsUntilTheCurrentMarketingVersionIsRecorded() throws {
    try withRecordFile { _ in
      #expect(WhatsNewRecord.lastPresentedVersion == nil)
      #expect(WhatsNewRecord.shouldPresent(currentVersion: "0.1.0"))

      WhatsNewRecord.markPresented(currentVersion: "0.1.0")
      #expect(WhatsNewRecord.lastPresentedVersion == "0.1.0")
      #expect(WhatsNewRecord.shouldPresent(currentVersion: "0.1.0") == false)
      #expect(WhatsNewRecord.shouldPresent(currentVersion: "0.1.1"))
    }
  }

  @Test
  func emptyCurrentVersionNeverPresents() throws {
    try withRecordFile { _ in
      #expect(WhatsNewRecord.shouldPresent(currentVersion: "") == false)
      WhatsNewRecord.markPresented(currentVersion: "")
      #expect(WhatsNewRecord.lastPresentedVersion == nil)
    }
  }

  @Test
  func clearingTheRecordPresentsAgain() throws {
    try withRecordFile { url in
      WhatsNewRecord.markPresented(currentVersion: "0.1.0")
      WhatsNewRecord.lastPresentedVersion = nil
      #expect(FileManager.default.fileExists(atPath: url.path) == false)
      #expect(WhatsNewRecord.shouldPresent(currentVersion: "0.1.0"))
    }
  }

  private func withRecordFile(_ body: (URL) throws -> Void) throws {
    let previous = WhatsNewRecord.fileURL
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("mosaic-whats-new-\(UUID().uuidString)")
    WhatsNewRecord.fileURL = url
    defer {
      WhatsNewRecord.lastPresentedVersion = nil
      WhatsNewRecord.fileURL = previous
      try? FileManager.default.removeItem(at: url)
    }
    try body(url)
  }
}
