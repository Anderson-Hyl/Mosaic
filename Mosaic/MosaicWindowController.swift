import AppKit
import MosaicComponents
import MosaicCore
import MosaicFeatures

@MainActor
final class MosaicWindowController: NSWindowController, NSWindowDelegate {
  private var statusItem: NSStatusItem?

  convenience init() {
    let theme = MosaicTheme(tint: MosaicBrand.tint)
    let rootController = MosaicRootViewController()
    rootController.onSendFeedback = { Feedback.openEmailDraft() }

    let window = MosaicWindow(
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
    window.isReleasedWhenClosed = false
    rootController.configureWindowChrome(window)

    self.init(window: window)
    window.delegate = self
  }

  var rootController: MosaicRootViewController? {
    contentViewController as? MosaicRootViewController
  }

  var isParkedInMenuBar: Bool {
    statusItem != nil
  }

  override func showWindow(_ sender: Any?) {
    restoreFromMenuBar()
  }

  func restoreFromMenuBar() {
    removeStatusItem()
    guard let window else { return }
    if window.isMiniaturized {
      window.deminiaturize(nil)
    }
    window.makeKeyAndOrderFront(nil)
    NSApp.activate()
  }

  func pauseRoomMusic() {
    rootController?.pauseRoomMusic()
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    parkInMenuBar()
    return false
  }

  func windowDidBecomeKey(_ notification: Notification) {
    removeStatusItem()
  }

  private func parkInMenuBar() {
    window?.orderOut(nil)
    installStatusItem()
  }

  private func installStatusItem() {
    guard statusItem == nil else { return }
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = NSImage(
      systemSymbolName: "square.grid.2x2.fill",
      accessibilityDescription: "Mosaic"
    )
    item.button?.image?.isTemplate = true
    item.button?.toolTip = "Mosaic"
    item.button?.target = self
    item.button?.action = #selector(statusItemClicked(_:))
    item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    statusItem = item
  }

  private func removeStatusItem() {
    guard let statusItem else { return }
    NSStatusBar.system.removeStatusItem(statusItem)
    self.statusItem = nil
  }

  @objc private func statusItemClicked(_ sender: Any?) {
    if NSApp.currentEvent?.type == .rightMouseUp {
      statusItemMenu().popUp(
        positioning: nil,
        at: NSPoint(x: 0, y: statusItem?.button?.bounds.height ?? 0),
        in: statusItem?.button
      )
      return
    }
    restoreFromMenuBar()
  }

  @objc private func statusItemQuit(_ sender: Any?) {
    NSApp.terminate(nil)
  }

  private func statusItemMenu() -> NSMenu {
    let menu = NSMenu()
    let show = NSMenuItem(
      title: "Show Mosaic",
      action: #selector(showWindow(_:)),
      keyEquivalent: ""
    )
    show.target = self
    menu.addItem(show)
    menu.addItem(.separator())
    let quit = NSMenuItem(
      title: "Quit Mosaic",
      action: #selector(statusItemQuit(_:)),
      keyEquivalent: "q"
    )
    quit.target = self
    menu.addItem(quit)
    return menu
  }
}
