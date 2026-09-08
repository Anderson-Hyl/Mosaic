import AppKit
import Testing

@MainActor
@Suite("MarketingAssets", .serialized)
struct HomepageSnapshotTests {
  @Test(.enabled(if: MarketingCapture.isEnabled))
  func heroHubs() async throws {
    try await MarketingAssetRecorder.record(shot: .heroHubs)
  }

  @Test(.enabled(if: MarketingCapture.isEnabled))
  func hubMembership() async throws {
    try await MarketingAssetRecorder.record(shot: .hubMembership)
  }

  @Test(.enabled(if: MarketingCapture.isEnabled))
  func hubFolded() async throws {
    try await MarketingAssetRecorder.record(shot: .hubFolded)
  }

  @Test(.enabled(if: MarketingCapture.isEnabled))
  func attentionWaiting() async throws {
    try await MarketingAssetRecorder.record(shot: .attentionWaiting)
  }

  @Test(.enabled(if: MarketingCapture.isEnabled))
  func overview() async throws {
    try await MarketingAssetRecorder.record(shot: .overview)
  }

  @Test(.enabled(if: MarketingCapture.isEnabled))
  func sessionDiff() async throws {
    try await MarketingAssetRecorder.record(shot: .sessionDiff)
  }

  @Test(.enabled(if: MarketingCapture.isEnabled))
  func lobby() async throws {
    try await MarketingAssetRecorder.record(shot: .lobby)
  }

  @Test(.enabled(if: MarketingCapture.isEnabled))
  func tileMaximized() async throws {
    try await MarketingAssetRecorder.record(shot: .tileMaximized)
  }

  @Test(.enabled(if: MarketingCapture.isEnabled))
  func tourGround() async throws {
    try await MarketingAssetRecorder.record(shot: .tourGround)
  }

  @Test(.enabled(if: MarketingCapture.isEnabled))
  func tourWaiting() async throws {
    try await MarketingAssetRecorder.record(shot: .tourWaiting)
  }

  @Test(.enabled(if: MarketingCapture.isEnabled))
  func tourBeside() async throws {
    try await MarketingAssetRecorder.record(shot: .tourBeside)
  }

  @Test(.enabled(if: MarketingCapture.isEnabled))
  func tourGlance() async throws {
    try await MarketingAssetRecorder.record(shot: .tourGlance)
  }
}

@MainActor
enum MarketingAssetRecorder {
  static let demoRoot = URL(fileURLWithPath: "/tmp/mosaic-demo", isDirectory: true)

  private static var isRecording = false
  private static var waiters: [CheckedContinuation<Void, Never>] = []

  static func record(
    shot: MarketingShot,
    file: StaticString = #filePath,
    testName: String = #function,
    line: UInt = #line
  ) async throws {
    while isRecording {
      await withCheckedContinuation { waiters.append($0) }
    }
    isRecording = true
    defer {
      isRecording = false
      if !waiters.isEmpty {
        waiters.removeFirst().resume()
      }
    }

    let appearances: [(String, NSAppearance.Name)] = [
      ("dark", .darkAqua),
      ("light", .aqua),
    ]
    for (label, appearance) in appearances {
      let scene = try MarketingScene.make(fixtureRoot: MarketingAssetRecorder.demoRoot, compactDiff: shot.isTour)
      let stage = try MarketingCapture(
        shot: shot, appearance: appearance, scene: scene,
        size: shot == .tourGlance ? NSSize(width: 440, height: 288) : nil
      )
      defer {
        stage.tearDown()
        try? FileManager.default.removeItem(at: scene.fixtureRoot)
      }
      try await stage.show()
      let artwork = try await stage.tourArtwork()
      try stage.recordSnapshot(
        captured: artwork,
        named: "\(shot.rawValue)-\(label)",
        file: file,
        testName: testName,
        line: line
      )
    }
  }
}
