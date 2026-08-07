import AppKit
import MosaicFeatures
import SwiftUI

@MainActor
final class MosaicWindowController: NSWindowController {
  convenience init() {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1_120, height: 760),
      styleMask: [.closable, .miniaturizable, .resizable, .titled],
      backing: .buffered,
      defer: false
    )
    window.center()
    window.contentViewController = NSHostingController(rootView: MosaicRootView())
    window.setFrameAutosaveName("Mosaic.MainWindow")
    window.title = "Mosaic"

    self.init(window: window)
  }
}
