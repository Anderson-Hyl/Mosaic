import AppKit

@MainActor
final class MosaicApplicationDelegate: NSObject, NSApplicationDelegate {
  private var windowController: MosaicWindowController?

  func applicationDidFinishLaunching(_ notification: Notification) {
    let windowController = MosaicWindowController()
    self.windowController = windowController
    windowController.showWindow(nil)
    NSApp.activate()
  }

  func applicationShouldTerminateAfterLastWindowClosed(
    _ sender: NSApplication
  ) -> Bool {
    true
  }
}
