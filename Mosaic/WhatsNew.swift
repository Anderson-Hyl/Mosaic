import AppKit
import MosaicComponents
import MosaicCore

enum WhatsNew {
  @MainActor
  static var pages: [MosaicTourPage] {
    [
      MosaicTourPage(
        media: .named("WhatsNewGround"),
        title: "Every session has its own ground",
        body:
          "Tabs hide everything but one. Mosaic lays the work out so nothing has to wait off-screen."
      ),
      MosaicTourPage(
        media: .named("WhatsNewWaiting"),
        title: "See who is waiting",
        body: "A bell you missed in another tab is a pill you can click. Jump to the oldest ask."
      ),
      MosaicTourPage(
        media: .named("WhatsNewBeside"),
        title: "The answer stays beside the question",
        body: "Diff, session, and notes live on the same strand. You don't hunt scrollback."
      ),
      MosaicTourPage(
        media: .named("WhatsNewGlance"),
        title: "Look around without leaving",
        body: "Hold ⌥O to peek the whole room. Status stays readable when the pixels recede."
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
