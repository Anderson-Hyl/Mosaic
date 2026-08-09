import AppKit
import CoreGraphics

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  private var window: NSWindow?
  private var controller: DemoViewController?

  func applicationDidFinishLaunching(_ notification: Notification) {
    // Register with TCC *before* listing windows. Without this (or an equivalent
    // ScreenCaptureKit call that prompts), modern macOS often never adds the app
    // to System Settings → Screen Recording — so the toggle list looks empty.
    requestScreenRecordingAccessIfNeeded()

    let controller = DemoViewController()
    self.controller = controller

    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 960, height: 640),
      styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered,
      defer: false
    )
    window.title = "Window Stream Demo"
    window.contentViewController = controller
    window.center()
    window.setFrameAutosaveName("WindowStreamDemo.main")
    window.makeKeyAndOrderFront(nil)
    NSApp.activate()
    self.window = window
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    true
  }

  func applicationWillTerminate(_ notification: Notification) {
    controller?.teardown()
  }

  /// `CGRequestScreenCaptureAccess` is what actually creates the TCC entry.
  /// Listing windows alone can fail with a generic error and leave no row in
  /// System Settings if the binary isn't a stable, signed .app.
  private func requestScreenRecordingAccessIfNeeded() {
    if CGPreflightScreenCaptureAccess() {
      return
    }
    // Returns true if already allowed; false if denied or still pending.
    // Either way, the system should now know about this bundle id.
    _ = CGRequestScreenCaptureAccess()
  }
}
