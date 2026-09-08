import AppKit
import Sparkle

/// The app owns Sparkle's weak delegates for the lifetime of the updater.
@MainActor
final class AppUpdater: NSObject, SPUUpdaterDelegate, @preconcurrency SPUStandardUserDriverDelegate {
  private lazy var controller = SPUStandardUpdaterController(
    startingUpdater: false,
    updaterDelegate: self,
    userDriverDelegate: self
  )
  private(set) var hasStarted = false
  private(set) var isInstallingUpdate = false
  weak var tourWindow: NSWindow?
  private weak var hiddenTourWindow: NSWindow?

  static func makeForCurrentApp() -> AppUpdater? {
    #if DEBUG
      return nil
    #else
      guard Bundle.main.bundleIdentifier == "com.stareraadaspace.mosaic" else { return nil }
      return AppUpdater()
    #endif
  }

  private override init() {
    super.init()
  }

  func makeMenuItem() -> NSMenuItem {
    let item = NSMenuItem(
      title: "Check for Updates…",
      action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
      keyEquivalent: ""
    )
    item.target = controller
    return item
  }

  func startIfNeeded() {
    guard !hasStarted, tourWindow == nil else { return }
    hasStarted = true
    controller.startUpdater()
  }

  func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
    guard tourWindow == nil else {
      throw NSError(
        domain: "com.stareraadaspace.mosaic.updates",
        code: 1,
        userInfo: [NSLocalizedDescriptionKey: "Close the Mosaic tour before checking for updates."]
      )
    }
  }

  // Sparkle may already be fetching when Help opens the floating tour.
  // Hide it only for the modal, then restore the same page without marking it read.
  func standardUserDriverWillShowModalAlert() {
    guard let tourWindow, tourWindow.isVisible else { return }
    hiddenTourWindow = tourWindow
    tourWindow.orderOut(nil)
  }

  func standardUserDriverDidShowModalAlert() {
    if let hiddenTourWindow, hiddenTourWindow === tourWindow {
      hiddenTourWindow.makeKeyAndOrderFront(nil)
    }
    hiddenTourWindow = nil
  }

  func updater(_ updater: SPUUpdater, willInstallUpdate item: SUAppcastItem) {
    // The ensuing applicationShouldTerminate request owns confirmation and
    // awaited persistence, including retries after the user cancels termination.
    isInstallingUpdate = true
  }

  func updater(
    _ updater: SPUUpdater,
    didFinishUpdateCycleFor updateCheck: SPUUpdateCheck,
    error: (any Error)?
  ) {
    isInstallingUpdate = false
  }
}
