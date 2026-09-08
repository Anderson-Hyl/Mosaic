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
  func tourGround() async throws {
    try await MarketingAssetRecorder.record(shot: .tourGround)
  }
}

@MainActor
enum MarketingAssetRecorder {
  static let demoRoot = URL(fileURLWithPath: "/tmp/mosaic-demo", isDirectory: true)

  static func record(
    shot: MarketingShot,
    file: StaticString = #filePath,
    testName: String = #function,
    line: UInt = #line
  ) async throws {
    let appearances: [(String, NSAppearance.Name)] = [
      ("dark", .darkAqua),
      ("light", .aqua),
    ]
    for (label, appearance) in appearances {
      let scene = try MarketingScene.make(fixtureRoot: MarketingAssetRecorder.demoRoot)
      let stage = try MarketingCapture(shot: shot, appearance: appearance, scene: scene)
      defer {
        stage.tearDown()
        try? FileManager.default.removeItem(at: scene.fixtureRoot)
      }
      try await stage.show()
      try stage.recordSnapshot(
        named: "\(shot.rawValue)-\(label)",
        file: file,
        testName: testName,
        line: line
      )
    }
  }
}
