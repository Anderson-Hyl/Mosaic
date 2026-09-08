import AppKit
import MosaicComponents
import MosaicCore

enum WhatsNew {
  static let contentRevision = "hub-v1"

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
        body: "The waiting pill counts explicit asks. Click it to jump to the oldest."
      ),
      MosaicTourPage(
        media: .named("WhatsNewBeside"),
        title: "Keep the answer nearby",
        body:
          "Inspect the change beside the conversation, then leave the decision where it belongs."
      ),
      MosaicTourPage(
        media: .named("WhatsNewGlance"),
        title: "Return without searching",
        body: "Press ⌥O for an overview. Choose a tile to return to its context."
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
