import AppKit
import MosaicCore
import TourKit

enum WhatsNew {
  static let pages: [TourPage] = [
    TourPage(
      imageName: "WhatsNewGround",
      title: "Every session has its own ground",
      description: "Tabs hide everything but one. Mosaic lays the work out so nothing has to wait off-screen."
    ),
    TourPage(
      imageName: "WhatsNewWaiting",
      title: "See who is waiting",
      description: "A bell you missed in another tab is a pill you can click. Jump to the oldest ask."
    ),
    TourPage(
      imageName: "WhatsNewBeside",
      title: "The answer stays beside the question",
      description: "Diff, session, and notes live on the same strand. You don't hunt scrollback."
    ),
    TourPage(
      imageName: "WhatsNewGlance",
      title: "Look around without leaving",
      description: "Hold ⌥O to peek the whole room. Status stays readable when the pixels recede."
    ),
  ]

  static var currentVersion: String {
    Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
  }

  static var skipsAutomaticPresentation: Bool {
    UserDefaults.standard.bool(forKey: "MosaicSkipWhatsNew")
      || UserDefaults.standard.bool(forKey: "MosaicDebugSynthesizeRightClick")
      || ProcessInfo.processInfo.environment["MOSAIC_SKIP_WHATS_NEW"] == "1"
  }
}
