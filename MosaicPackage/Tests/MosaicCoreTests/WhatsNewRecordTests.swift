import Foundation
import Testing

@testable import MosaicCore

@Suite
@MainActor
struct WhatsNewRecordTests {
  @Test
  func presentsUntilTheCurrentContentRevisionIsRecorded() throws {
    try withRecordFile { _ in
      #expect(WhatsNewRecord.lastPresentedRevision == nil)
      #expect(WhatsNewRecord.shouldPresent(currentRevision: "hub-v1"))

      WhatsNewRecord.markPresented(currentRevision: "hub-v1")
      #expect(WhatsNewRecord.lastPresentedRevision == "hub-v1")
      #expect(WhatsNewRecord.shouldPresent(currentRevision: "hub-v1") == false)
      #expect(WhatsNewRecord.shouldPresent(currentRevision: "hub-v2"))
    }
  }

  @Test
  func aStaleMarketingVersionPresentsTheNewRevision() throws {
    try withRecordFile { _ in
      WhatsNewRecord.markPresented(currentRevision: "0.1.0")
      #expect(WhatsNewRecord.shouldPresent(currentRevision: "hub-v1"))
      WhatsNewRecord.markPresented(currentRevision: "hub-v1")
      #expect(WhatsNewRecord.shouldPresent(currentRevision: "hub-v1") == false)
    }
  }

  @Test
  func emptyCurrentRevisionNeverPresents() throws {
    try withRecordFile { _ in
      #expect(WhatsNewRecord.shouldPresent(currentRevision: "") == false)
      WhatsNewRecord.markPresented(currentRevision: "")
      #expect(WhatsNewRecord.lastPresentedRevision == nil)
    }
  }

  @Test
  func clearingTheRecordPresentsAgain() throws {
    try withRecordFile { url in
      WhatsNewRecord.markPresented(currentRevision: "hub-v1")
      WhatsNewRecord.lastPresentedRevision = nil
      #expect(FileManager.default.fileExists(atPath: url.path) == false)
      #expect(WhatsNewRecord.shouldPresent(currentRevision: "hub-v1"))
    }
  }

  private func withRecordFile(_ body: (URL) throws -> Void) throws {
    let previous = WhatsNewRecord.fileURL
    let url = FileManager.default.temporaryDirectory
      .appendingPathComponent("mosaic-whats-new-\(UUID().uuidString)")
    WhatsNewRecord.fileURL = url
    defer {
      WhatsNewRecord.lastPresentedRevision = nil
      WhatsNewRecord.fileURL = previous
      try? FileManager.default.removeItem(at: url)
    }
    try body(url)
  }
}
