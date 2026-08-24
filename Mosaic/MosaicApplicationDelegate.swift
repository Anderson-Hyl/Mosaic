import AppKit
import MosaicControl
import MosaicCore
import TourKit

@MainActor
final class MosaicApplicationDelegate: NSObject, NSApplicationDelegate {
  private var windowController: MosaicWindowController?
  private let whatsNew = TourKitWindowController()
  #if DEBUG
    private var control: ControlServer?
  #endif

  func applicationDidFinishLaunching(_ notification: Notification) {
    let windowController = MosaicWindowController()
    self.windowController = windowController
    windowController.showWindow(nil)
    NSApp.activate()
    presentWhatsNewIfNeeded()
    #if DEBUG
      synthesizeRightClickIfRequested()
      // The chord surfaces need a direct line to the root controller: they
      // live on an NSEvent local monitor a synthesized key cannot reach.
      ControlCommand.chordDriver = ControlCommand.ChordDriver(
        overviewPeek: { [weak windowController] seconds in
          windowController?.rootController?.driverOverviewPeek(seconds: seconds) ?? false
        },
        overviewToggle: { [weak windowController] in
          windowController?.rootController?.driverOverviewToggle()
        },
        focusBounce: { [weak windowController] in
          windowController?.rootController?.driverFocusBounce() ?? false
        },
        dismissUndoToast: { [weak windowController] in
          windowController?.rootController?.driverDismissUndoToast() ?? false
        }
      )
      let control = ControlServer()
      control.start()
      self.control = control
    #endif
  }

  func applicationWillTerminate(_ notification: Notification) {
    windowController?.rootController?.prepareForTermination()
    windowController?.pauseRoomMusic()
    #if DEBUG
      control?.stop()
    #endif
  }

  #if DEBUG
    /// Agent/CI hook: `open Mosaic.app --args -MosaicDebugSynthesizeRightClick YES`
    /// dispatches a real right-click through the window after launch, so the
    /// context-menu path can be verified from logs without a human click.
    private func synthesizeRightClickIfRequested() {
      guard UserDefaults.standard.bool(forKey: "MosaicDebugSynthesizeRightClick") else {
        return
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
        guard
          let window = self?.windowController?.window,
          let content = window.contentView
        else { return }
        let canvasPoint = NSPoint(x: content.bounds.midX + 120, y: content.bounds.midY - 80)
        let windowPoint = content.convert(canvasPoint, to: nil)
        guard
          let event = NSEvent.mouseEvent(
            with: .rightMouseDown,
            location: windowPoint,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
          )
        else { return }
        window.sendEvent(event)

        // Self-report so the result is verifiable from outside the process,
        // then hide the app to prove the menu dismisses on deactivation.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
          Self.writeContextMenuReport(named: "mosaic-contextmenu-open.txt")
          NSApp.hide(nil)
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            Self.writeContextMenuReport(named: "mosaic-contextmenu-afterhide.txt")
            NSApp.unhideWithoutActivation()
          }
        }
      }
    }

    private static func writeContextMenuReport(named name: String) {
      let panels = NSApp.windows.filter {
        String(describing: type(of: $0)).contains("MosaicContextMenuPanel")
      }
      var lines = ["panelCount=\(panels.count)"]
      for panel in panels {
        lines.append(
          "visible=\(panel.isVisible) key=\(panel.isKeyWindow) "
            + "frame=\(String(describing: panel.frame))"
        )
      }
      let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
      try? lines.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
    }
  #endif

  func applicationShouldTerminateAfterLastWindowClosed(
    _ sender: NSApplication
  ) -> Bool {
    true
  }

  @objc func showAbout(_ sender: Any?) {
    NSApp.orderFrontStandardAboutPanel(options: [:])
  }

  @objc func showWhatsNew(_ sender: Any?) {
    presentWhatsNew(marking: WhatsNew.currentVersion)
  }

  private func presentWhatsNewIfNeeded() {
    guard !WhatsNew.skipsAutomaticPresentation else { return }
    let version = WhatsNew.currentVersion
    guard WhatsNewRecord.shouldPresent(currentVersion: version) else { return }
    presentWhatsNew(marking: version)
  }

  private func presentWhatsNew(marking version: String) {
    whatsNew.present(
      pages: WhatsNew.pages,
      continueButtonTitle: "Continue",
      finishButtonTitle: "Done",
      onFinish: { WhatsNewRecord.markPresented(currentVersion: version) },
      onClose: { WhatsNewRecord.markPresented(currentVersion: version) }
    )
  }
}
