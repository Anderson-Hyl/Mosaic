import AppKit
import MosaicComponents
import MosaicCore
import MosaicFeatures

@MainActor
final class MosaicWindowController: NSWindowController {
  convenience init() {
    let theme = MosaicTheme(tint: MosaicBrand.tint)
    let rootController = MosaicRootViewController()
    rootController.onSendFeedback = { Feedback.openEmailDraft() }

    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1_120, height: 760),
      styleMask: [.closable, .miniaturizable, .resizable, .titled],
      backing: .buffered,
      defer: false
    )
    window.center()
    window.contentViewController = rootController
    window.setFrameAutosaveName("Mosaic.MainWindow")
    window.title = "Mosaic"
    window.backgroundColor = theme.colors.elevatedBackground
    rootController.configureWindowChrome(window)

    self.init(window: window)
  }

  var rootController: MosaicRootViewController? {
    contentViewController as? MosaicRootViewController
  }

  func pauseRoomMusic() {
    rootController?.pauseRoomMusic()
  }
}
