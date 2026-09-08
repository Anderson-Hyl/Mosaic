import AppKit
import Sparkle

/// Runs the production AppUpdater against Sparkle itself in a disposable bundle.
@main
@MainActor
enum AppUpdaterChecks {
  static func main() throws {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.finishLaunching()
    let domain = Bundle.main.object(forInfoDictionaryKey: "SUDefaultsDomain") as! String
    defer { UserDefaults.standard.removePersistentDomain(forName: domain) }

    let updater = AppUpdater.makeForCurrentApp()
    if CommandLine.arguments.contains("--disabled") {
      precondition(updater == nil, "Debug and foreign bundle IDs must not create an updater")
      print("PASS: no updater")
      return
    }
    guard let updater else { preconditionFailure("Release updater was not created") }
    let item = updater.makeMenuItem()
    let controller = item.target as! SPUStandardUpdaterController
    let menu = NSMenu()
    menu.addItem(item)
    let root = NSMenu()
    let appItem = NSMenuItem()
    appItem.submenu = menu
    root.addItem(appItem)
    app.mainMenu = root
    menu.update()
    precondition(!item.isEnabled && !updater.hasStarted)

    let tour = NSWindow(
      contentRect: NSRect(x: 100, y: 100, width: 200, height: 100),
      styleMask: [.titled], backing: .buffered, defer: false
    )
    tour.isReleasedWhenClosed = false
    tour.title = "Updater test tour"
    updater.tourWindow = tour
    updater.startIfNeeded()
    precondition(!updater.hasStarted, "First-launch tour must delay startup")
    updater.tourWindow = nil
    updater.startIfNeeded()
    updater.startIfNeeded()
    precondition(updater.hasStarted)
    wait { controller.updater.canCheckForUpdates }
    menu.update()
    precondition(item.isEnabled, "Standard controller must enable the menu after startup")

    // A Help replay after startup must block both foreground and background checks.
    updater.tourWindow = tour
    for check in [SPUUpdateCheck.updates, .updatesInBackground, .updateInformation] {
      do {
        try updater.updater(controller.updater, mayPerform: check)
        preconditionFailure("Tour allowed an update check")
      } catch {
        precondition((error as NSError).localizedDescription.contains("tour"))
      }
    }
    tour.orderFront(nil)
    updater.standardUserDriverWillShowModalAlert()
    precondition(!tour.isVisible)
    updater.standardUserDriverDidShowModalAlert()
    precondition(tour.isVisible, "An in-flight modal must restore the same tour")
    updater.standardUserDriverWillShowModalAlert()
    updater.tourWindow = nil
    updater.standardUserDriverDidShowModalAlert()
    precondition(!tour.isVisible, "A closed tour must not reopen after a modal")
    tour.close()

    let alerts = AlertRecorder()
    let timer = Timer(timeInterval: 0.05, repeats: true) { _ in
      MainActor.assumeIsolated { alerts.dismissIfPresent() }
    }
    RunLoop.main.add(timer, forMode: .common)
    RunLoop.main.add(timer, forMode: .modalPanel)
    defer { timer.invalidate() }

    // Real target/action, HTTP feed parsing and standard no-update/error UI.
    precondition(app.sendAction(item.action!, to: item.target, from: item))
    wait { alerts.count > 0 && controller.updater.canCheckForUpdates }
    menu.update()
    precondition(item.isEnabled && !updater.isInstallingUpdate)
    print("PASS: delayed start, menu validation, Tour guards, modal restoration, manual check")
    print("ALERT: \(alerts.text)")
  }

  private static func wait(until condition: () -> Bool) {
    let deadline = Date().addingTimeInterval(12)
    while !condition(), Date() < deadline {
      RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
    precondition(condition(), "Updater did not finish before the deadline")
  }
}

@MainActor
private final class AlertRecorder {
  var count = 0
  var text = ""

  func dismissIfPresent() {
    guard let window = NSApp.modalWindow else { return }
    count += 1
    func labels(in view: NSView) -> [String] {
      (view as? NSTextField).map { [$0.stringValue] } ?? view.subviews.flatMap { labels(in: $0) }
    }
    text = window.contentView.map { labels(in: $0).joined(separator: " | ") } ?? ""
    NSApp.stopModal(withCode: .alertFirstButtonReturn)
  }
}
