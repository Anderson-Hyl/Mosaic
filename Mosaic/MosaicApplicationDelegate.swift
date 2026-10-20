import AppKit
import MosaicComponents
import MosaicControl
import MosaicCore
import MosaicFeatures

@MainActor
final class MosaicApplicationDelegate: NSObject, NSApplicationDelegate {
  let appUpdater = AppUpdater.makeForCurrentApp()
  private var windowController: MosaicWindowController?
  private let whatsNew = MosaicTourWindowController()
  private var whatsNewObserver: NSObjectProtocol?
  private var hasShownMainWindow = false
  private var isConfirmingTermination = false
  #if !DEBUG
    private var hasPromptedInstallLocation = false
  #endif
  #if DEBUG
    private var control: ControlServer?
  #endif

  func applicationDidFinishLaunching(_ notification: Notification) {
    let windowController = MosaicWindowController()
    self.windowController = windowController
    if !presentWhatsNewOnLaunch() {
      showMainWindow()
      appUpdater?.startIfNeeded()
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
      // The loop's own decisions live on the canvas buttons. A script driving
      // this machine needs them as commands, and they stay outside MCP so a
      // model in a tile can never approve its own work.
      ControlCommand.loopDriver = ControlCommand.LoopDriver(
        setArmed: { [weak windowController] tile, enabled in
          try windowController?.rootController?.driverLoopSetArmed(tile, enabled: enabled) ?? false
        },
        advance: { [weak windowController] task in
          windowController?.rootController?.driverLoopAdvance(task)
        },
        select: { [weak windowController] task, revision in
          windowController?.rootController?.driverLoopSelect(task, revision: revision)
        },
        retry: { [weak windowController] task, feedback in
          windowController?.rootController?.driverLoopRetry(task, feedback: feedback)
        },
        reportIssue: { [weak windowController] task, step, text in
          windowController?.rootController?.driverLoopReportIssue(task, stepID: step, text: text)
        },
        deferIssue: { [weak windowController] task, issue in
          windowController?.rootController?.driverLoopDeferIssue(task, issueID: issue)
        },
        startRepair: { [weak windowController] task, issue in
          windowController?.rootController?.driverLoopStartRepair(task, issueID: issue)
        },
        startRecheck: { [weak windowController] task, step in
          windowController?.rootController?.driverLoopStartRecheck(task, stepID: step)
        },
        cancelRepair: { [weak windowController] task in
          windowController?.rootController?.driverLoopCancelRepair(task)
        },
        setDependencies: { [weak windowController] task, step, dependsOn, rationale in
          windowController?.rootController?.driverLoopSetDependencies(
            task, stepID: step, dependsOn: dependsOn, rationale: rationale
          )
        },
        resetDependencies: { [weak windowController] task, step in
          windowController?.rootController?.driverLoopResetDependencies(task, stepID: step)
        },
        setKey: { [weak windowController] task, step, isKey, rationale in
          windowController?.rootController?.driverLoopSetKey(
            task, stepID: step, isKey: isKey, rationale: rationale
          )
        },
        history: { [weak windowController] task in
          windowController?.rootController?.driverLoopHistory(task) ?? []
        },
        seedDemo: { [weak windowController] role in
          windowController?.rootController?.driverLoopSeedDemo(role)
        },
        tasks: { [weak windowController] in
          windowController?.rootController?.driverLoopTasks() ?? []
        },
        sessions: { [weak windowController] in
          windowController?.rootController?.driverLoopSessions() ?? []
        },
        decisionError: { [weak windowController] in
          windowController?.rootController?.driverLoopDecisionError() ?? ""
        },
        rendered: { [weak windowController] task in
          windowController?.rootController?.driverLoopRendered(task) ?? [:]
        },
        answerPermission: { [weak windowController] tile, allowed in
          windowController?.rootController?.driverLoopAnswerPermission(tile, allowed: allowed) ?? false
        },
        context: { [weak windowController] task in
          windowController?.rootController?.driverLoopContext(task) ?? ["ok": false, "error": "No task service."]
        },
        submitCommand: { [weak windowController] arguments in
          windowController?.rootController?.driverLoopSubmitCommand(arguments) ?? ["ok": false, "error": "No task service."]
        },
        operation: { [weak windowController] id in
          windowController?.rootController?.driverLoopOperation(id) ?? ["ok": false, "error": "No task service."]
        }
      )
      let control = ControlServer()
      control.start()
      self.control = control
    #endif
  }

  func applicationWillTerminate(_ notification: Notification) {
    windowController?.rootController?.tearDownSessions()
    windowController?.pauseRoomMusic()
    #if DEBUG
      control?.stop()
    #endif
  }

  func applicationShouldHandleReopen(
    _ sender: NSApplication,
    hasVisibleWindows flag: Bool
  ) -> Bool {
    if !flag {
      windowController?.restoreFromMenuBar()
    }
    return true
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if isConfirmingTermination {
      return .terminateLater
    }
    isConfirmingTermination = true
    Task { @MainActor in
      let allowed = await confirmTermination()
      isConfirmingTermination = false
      NSApp.reply(toApplicationShouldTerminate: allowed)
    }
    return .terminateLater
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
    false
  }

  @objc func showAbout(_ sender: Any?) {
    NSApp.orderFrontStandardAboutPanel(options: [:])
  }

  @objc func sendFeedback(_ sender: Any?) {
    Feedback.openEmailDraft()
  }

  @objc func showWhatsNew(_ sender: Any?) {
    presentWhatsNew(marking: WhatsNew.contentRevision)
  }

  private func showMainWindow() {
    guard !hasShownMainWindow, let windowController else { return }
    hasShownMainWindow = true
    windowController.showWindow(nil)
    NSApp.activate()
    presentInstallLocationPromptIfNeeded()
  }

  private func confirmTermination() async -> Bool {
    let census = windowController?.rootController?.liveSessionCensus() ?? LiveSessionCensus()
    let reason: TerminationReason = appUpdater?.isInstallingUpdate == true ? .updateInstall : .quit
    if let prompt = TerminationPrompt.liveSessions(census, reason: reason) {
      let alert = NSAlert()
      alert.messageText = prompt.message
      alert.informativeText = prompt.informative
      alert.alertStyle = .warning
      alert.addButton(withTitle: prompt.proceedTitle)
      alert.addButton(withTitle: reason == .updateInstall ? "Later" : "Cancel")
      if alert.runModal() != .alertFirstButtonReturn {
        return false
      }
    }
    let saved = await windowController?.rootController?.persistForTermination() ?? true
    if saved {
      return true
    }
    let alert = NSAlert()
    alert.messageText = "Couldn't Save Mosaic"
    alert.informativeText = "The canvas could not be written. Mosaic will stay open so you don't lose work."
    alert.alertStyle = .warning
    alert.addButton(withTitle: "OK")
    alert.runModal()
    return false
  }

  private func presentInstallLocationPromptIfNeeded() {
    #if DEBUG
      return
    #else
      guard !hasPromptedInstallLocation else { return }
      guard !UserDefaults.standard.bool(forKey: "MosaicSkipInstallLocationPrompt") else { return }
      guard ProcessInfo.processInfo.environment["MOSAIC_SKIP_INSTALL_LOCATION_PROMPT"] != "1"
      else { return }
      guard InstallLocation.inspect().needsMoveToApplications else { return }
      hasPromptedInstallLocation = true
      let alert = NSAlert()
      alert.messageText = "Move Mosaic to Applications"
      alert.informativeText =
        "Mosaic is running from a disk image. Copy it into Applications so it stays after you eject the image, and so later updates can install."
      alert.alertStyle = .informational
      alert.addButton(withTitle: "Open Applications")
      alert.addButton(withTitle: "Later")
      if alert.runModal() == .alertFirstButtonReturn {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications"))
      }
    #endif
  }

  /// True when the tour took the screen: the canvas waits behind it until the
  /// reader is done, so a first launch opens on the tour and nothing else.
  private func presentWhatsNewOnLaunch() -> Bool {
    guard !WhatsNew.skipsAutomaticPresentation else { return false }
    let revision = WhatsNew.contentRevision
    guard WhatsNewRecord.shouldPresent(currentRevision: revision) else { return false }
    presentWhatsNew(marking: revision) { [weak self] in
      MainActor.assumeIsolated { self?.showMainWindow() }
    }
    return true
  }

  private func finishTour() {
    if let whatsNewObserver {
      NotificationCenter.default.removeObserver(whatsNewObserver)
      self.whatsNewObserver = nil
    }
    appUpdater?.tourWindow = nil
    showMainWindow()
    // willClose arrives before the tour controller has removed its window.
    // Let that close finish before Sparkle can present a permission alert.
    DispatchQueue.main.async { [weak self] in
      self?.appUpdater?.startIfNeeded()
    }
  }

  @discardableResult
  private func presentWhatsNew(
    marking revision: String,
    onDismiss: (() -> Void)? = nil
  ) -> NSWindow {
    let window = whatsNew.present(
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
    appUpdater?.tourWindow = window
    if whatsNewObserver == nil {
      whatsNewObserver = NotificationCenter.default.addObserver(
        forName: NSWindow.willCloseNotification,
        object: window,
        queue: nil
      ) { [weak self] _ in
        MainActor.assumeIsolated { self?.finishTour() }
      }
    }
    return window
  }
}
