import AppKit
import MosaicComponents
import MosaicCore

enum WhatsNew {
  static let contentRevision = "tour-v3"

  @MainActor
  static var pages: [MosaicTourPage] {
    [
      MosaicTourPage(
        media: .named("WhatsNewGround"),
        title: "Every thread has a home",
        body: "Keep a session, its diff, and its notes connected in one workspace."
      ),
      MosaicTourPage(
        media: .named("WhatsNewWaiting"),
        title: "See who needs you",
        body: "When an agent asks for a decision, the waiting pill takes you straight to its session."
      ),
      MosaicTourPage(
        media: .named("WhatsNewBeside"),
        title: "Review changes in context",
        body:
          "Keep the conversation, the Git diff, and your decision side by side.",
        artworkStyle: .layered
      ),
      MosaicTourPage(
        media: .named("WhatsNewGlance"),
        title: "One shortcut. Back in context.",
        body: "Press ⌥O to see your work. Pick a tile to return straight to its session.",
        artworkStyle: .layered
      ),
    ]
  }

  static var currentVersion: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
  }

  static var skipsAutomaticPresentation: Bool {
    UserDefaults.standard.bool(forKey: "MosaicSkipWhatsNew")
      || UserDefaults.standard.bool(forKey: "MosaicDebugSynthesizeRightClick")
      || ProcessInfo.processInfo.environment["MOSAIC_SKIP_WHATS_NEW"] == "1"
  }
}
