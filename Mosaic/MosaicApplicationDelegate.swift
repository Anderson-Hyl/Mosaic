import AppKit
import MosaicComponents
import MosaicControl
import MosaicCore

@MainActor
final class MosaicApplicationDelegate: NSObject, NSApplicationDelegate {
  private var windowController: MosaicWindowController?
  private let whatsNew = MosaicTourWindowController()
  private var whatsNewObserver: NSObjectProtocol?
  private var hasShownMainWindow = false
  #if DEBUG
    private var control: ControlServer?
  #endif

  func applicationDidFinishLaunching(_ notification: Notification) {
    let windowController = MosaicWindowController()
    self.windowController = windowController
    if !presentWhatsNewOnLaunch() {
      showMainWindow()
    }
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
        },
        workspaceShortcut: { [weak windowController] digit in
          windowController?.rootController?.driverSelectWorkspace(shortcutDigit: digit) ?? false
        },
        setInspectorPresented: { [weak windowController] presented in
          windowController?.rootController?.driverSetInspectorPresented(presented)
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

  @objc func sendFeedback(_ sender: Any?) {
    Feedback.openIssueDraft()
  }

  @objc func showWhatsNew(_ sender: Any?) {
    presentWhatsNew(marking: WhatsNew.contentRevision)
  }

  private func showMainWindow() {
    guard !hasShownMainWindow, let windowController else { return }
    hasShownMainWindow = true
    windowController.showWindow(nil)
    NSApp.activate()
  }

  /// True when the tour took the screen: the canvas waits behind it until the
  /// reader is done, so a first launch opens on the tour and nothing else.
  private func presentWhatsNewOnLaunch() -> Bool {
    guard !WhatsNew.skipsAutomaticPresentation else { return false }
    let revision = WhatsNew.contentRevision
    guard WhatsNewRecord.shouldPresent(currentRevision: revision) else { return false }
    let window = presentWhatsNew(marking: revision) { [weak self] in
      MainActor.assumeIsolated { self?.showMainWindow() }
    }
    // Synchronous on purpose: a queued block lands a runloop turn later, and
    // by then AppKit has already seen the tour close as the last window.
    whatsNewObserver = NotificationCenter.default.addObserver(
      forName: NSWindow.willCloseNotification,
      object: window,
      queue: nil
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.finishLaunchTour() }
    }
    return true
  }

  private func finishLaunchTour() {
    if let whatsNewObserver {
      NotificationCenter.default.removeObserver(whatsNewObserver)
      self.whatsNewObserver = nil
    }
    showMainWindow()
  }

  @discardableResult
  private func presentWhatsNew(
    marking revision: String,
    onDismiss: (() -> Void)? = nil
  ) -> NSWindow {
    whatsNew.present(
      pages: WhatsNew.pages,
      theme: MosaicTheme(tint: MosaicBrand.tint),
      continueButtonTitle: "Continue",
      finishButtonTitle: "Start using Mosaic",
      onFinish: {
        WhatsNewRecord.markPresented(currentRevision: revision)
        onDismiss?()
      },
      onClose: {
        WhatsNewRecord.markPresented(currentRevision: revision)
        onDismiss?()
      }
    )
  }
}
