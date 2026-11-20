import AppKit
import Dependencies
import MosaicCore
import MosaicFeatures
import MosaicPersistence

@main
@MainActor
enum MosaicApplication {
  /// Held for the life of the process; see `MosaicInstanceLock`.
  private static var instanceLock: MosaicInstanceLock?

  static func main() {
    // Before the database opens: a second copy hands off to the first and exits.
    guard let lock = MosaicInstanceLock.acquire(at: MosaicInstanceLock.defaultFile) else {
      activateRunningCopy()
      exit(0)
    }
    instanceLock = lock

    prepareDependencies {
      try! $0.bootstrapDatabase()
    }

    let application = NSApplication.shared
    let applicationDelegate = MosaicApplicationDelegate()
    application.delegate = applicationDelegate
    application.setActivationPolicy(.regular)
    application.mainMenu = buildMainMenu(delegate: applicationDelegate)
    application.run()
  }

  /// Brings the copy that holds the lock forward. Same bundle id means same
  /// build flavour, so Debug and Release never pick each other.
  private static func activateRunningCopy() {
    guard let identifier = Bundle.main.bundleIdentifier else { return }
    let me = ProcessInfo.processInfo.processIdentifier
    NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
      .first { $0.processIdentifier != me }?
      .activate()
  }

  /// Minimal main menu. Without one, none of the standard key equivalents
  /// exist — no ⌘Q, no ⌘C/⌘V in notes and terminals, no ⌃⌘S for the sidebar.
  /// Actions are nil-targeted so the responder chain routes them: Edit items
  /// reach whichever text view or terminal is first responder, and
  /// `toggleSidebar(_:)` walks up to the split view controller.
  private static func buildMainMenu(delegate: MosaicApplicationDelegate) -> NSMenu {
    let mainMenu = NSMenu()

    let appMenu = NSMenu()
    let about = NSMenuItem(
      title: "About Mosaic",
      action: #selector(MosaicApplicationDelegate.showAbout(_:)),
      keyEquivalent: ""
    )
    about.target = delegate
    appMenu.addItem(about)
    if let updater = delegate.appUpdater {
      appMenu.addItem(updater.makeMenuItem())
    }
    appMenu.addItem(.separator())
    appMenu.addItem(
      withTitle: "Hide Mosaic",
      action: #selector(NSApplication.hide(_:)),
      keyEquivalent: "h"
    )
    appMenu.addItem(.separator())
    let lock = NSMenuItem(
      title: "Lock Mosaic",
      action: #selector(MosaicRootViewController.mosaicLock(_:)),
      keyEquivalent: "l"
    )
    lock.keyEquivalentModifierMask = [.control, .command]
    appMenu.addItem(lock)
    appMenu.addItem(.separator())
    appMenu.addItem(
      withTitle: "Quit Mosaic",
      action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q"
    )
    let appItem = NSMenuItem()
    appItem.submenu = appMenu
    mainMenu.addItem(appItem)

    let fileMenu = NSMenu(title: "File")
    let newItem = NSMenuItem(
      title: "New…",
      action: #selector(MosaicRootViewController.mosaicNew(_:)),
      keyEquivalent: "n"
    )
    newItem.keyEquivalentModifierMask = [.command]
    fileMenu.addItem(newItem)
    let connectWorkspace = NSMenuItem(
      title: "Connect as New Workspace",
      action: #selector(MosaicRootViewController.mosaicConnectAsNewWorkspace(_:)),
      keyEquivalent: "g"
    )
    connectWorkspace.keyEquivalentModifierMask = [.command]
    fileMenu.addItem(connectWorkspace)
    fileMenu.addItem(.separator())
    let closeTile = NSMenuItem(
      title: "Close Tile",
      action: #selector(MosaicRootViewController.mosaicCloseTile(_:)),
      keyEquivalent: "w"
    )
    closeTile.keyEquivalentModifierMask = [.command]
    fileMenu.addItem(closeTile)
    let fileItem = NSMenuItem()
    fileItem.submenu = fileMenu
    mainMenu.addItem(fileItem)

    let editMenu = NSMenu(title: "Edit")
		editMenu.addItem(withTitle: "Undo", action: #selector(MosaicRootViewController.undo(_:)), keyEquivalent: "z")
		editMenu.addItem(withTitle: "Redo", action: #selector(MosaicRootViewController.redo(_:)), keyEquivalent: "Z")
    editMenu.addItem(.separator())
    editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    editMenu.addItem(
      withTitle: "Select All",
      action: #selector(NSText.selectAll(_:)),
      keyEquivalent: "a"
    )
    let editItem = NSMenuItem()
    editItem.submenu = editMenu
    mainMenu.addItem(editItem)

    let viewMenu = NSMenu(title: "View")
    // Our own action rather than `toggleSidebar(_:)`: that one only acts on a
    // split view item with sidebar *behavior*, and Mosaic's sidebar is a plain
    // item so it can own its background.
    let toggleSidebar = NSMenuItem(
      title: "Toggle Sidebar",
      action: #selector(MosaicRootViewController.toggleMosaicSidebar(_:)),
      keyEquivalent: "\\"
    )
    toggleSidebar.keyEquivalentModifierMask = [.command]
    viewMenu.addItem(toggleSidebar)
    let toggleInspector = NSMenuItem(
      title: "Show Inspector",
      action: #selector(MosaicRootViewController.toggleMosaicInspector(_:)),
      keyEquivalent: "i"
    )
    toggleInspector.keyEquivalentModifierMask = [.option, .command]
    viewMenu.addItem(toggleInspector)
    viewMenu.addItem(.separator())
    let zoomIn = NSMenuItem(
      title: "Zoom In",
      action: #selector(MosaicRootViewController.mosaicZoomIn(_:)),
      keyEquivalent: "="
    )
    zoomIn.keyEquivalentModifierMask = [.command]
    viewMenu.addItem(zoomIn)
    let zoomOut = NSMenuItem(
      title: "Zoom Out",
      action: #selector(MosaicRootViewController.mosaicZoomOut(_:)),
      keyEquivalent: "-"
    )
    zoomOut.keyEquivalentModifierMask = [.command]
    viewMenu.addItem(zoomOut)
    let fit = NSMenuItem(
      title: "Fit",
      action: #selector(MosaicRootViewController.mosaicFit(_:)),
      keyEquivalent: "0"
    )
    fit.keyEquivalentModifierMask = [.command]
    viewMenu.addItem(fit)
    let switchTile = NSMenuItem(
      title: "Switch Tile",
      action: #selector(MosaicRootViewController.mosaicSwitchTile(_:)),
      keyEquivalent: ""
    )
    viewMenu.addItem(switchTile)
    let overview = NSMenuItem(
      title: "Overview",
      action: #selector(MosaicRootViewController.mosaicToggleOverview(_:)),
      keyEquivalent: "o"
    )
    overview.keyEquivalentModifierMask = [.option]
    viewMenu.addItem(overview)
    let lobby = NSMenuItem(
      title: "Go to Lobby",
      action: #selector(MosaicRootViewController.mosaicGoHome(_:)),
      keyEquivalent: "h"
    )
    lobby.keyEquivalentModifierMask = [.option]
    viewMenu.addItem(lobby)
    let jump = NSMenuItem(
      title: "Jump to…",
      action: #selector(MosaicRootViewController.mosaicJumpPalette(_:)),
      keyEquivalent: "k"
    )
    jump.keyEquivalentModifierMask = [.command]
    viewMenu.addItem(jump)
    let toggleMaximize = NSMenuItem(
      title: "Toggle Maximize",
      action: #selector(MosaicRootViewController.mosaicToggleMaximize(_:)),
      keyEquivalent: "m"
    )
    toggleMaximize.keyEquivalentModifierMask = [.command, .shift]
    viewMenu.addItem(toggleMaximize)
    // The pop-out window answers this one itself (Return to Canvas), so it is
    // sent down the responder chain rather than to a fixed target.
    let popOut = NSMenuItem(
      title: "Open in New Window",
      action: #selector(MosaicRootViewController.mosaicTogglePopOut(_:)),
      keyEquivalent: "n"
    )
    popOut.keyEquivalentModifierMask = [.option, .command]
    viewMenu.addItem(popOut)
    viewMenu.addItem(.separator())
    let moveToOpenSpace = NSMenuItem(
      title: "Move to Open Space",
      action: #selector(MosaicRootViewController.mosaicMoveToOpenSpace(_:)),
      keyEquivalent: "e"
    )
    moveToOpenSpace.keyEquivalentModifierMask = [.command, .shift]
    viewMenu.addItem(moveToOpenSpace)
    let radial = NSMenuItem(
      title: "Arrange Workspace Radially",
      action: #selector(MosaicRootViewController.mosaicArrangeWorkspaceRadially(_:)),
      keyEquivalent: "l"
    )
    radial.keyEquivalentModifierMask = [.command, .option]
    viewMenu.addItem(radial)
    viewMenu.addItem(.separator())
    let soundtrack = NSMenuItem(
      title: "Soundtrack…",
      action: #selector(MosaicRootViewController.mosaicSoundtrack(_:)),
      keyEquivalent: "u"
    )
    soundtrack.keyEquivalentModifierMask = [.command]
    viewMenu.addItem(soundtrack)
    let viewItem = NSMenuItem()
    viewItem.submenu = viewMenu
    mainMenu.addItem(viewItem)

    let windowMenu = NSMenu(title: "Window")
    windowMenu.addItem(
      withTitle: "Minimize",
      action: #selector(NSWindow.performMiniaturize(_:)),
      keyEquivalent: "m"
    )
    windowMenu.addItem(
      withTitle: "Zoom",
      action: #selector(NSWindow.performZoom(_:)),
      keyEquivalent: ""
    )
    let windowItem = NSMenuItem()
    windowItem.submenu = windowMenu
    mainMenu.addItem(windowItem)
    NSApplication.shared.windowsMenu = windowMenu

    let helpMenu = NSMenu(title: "Help")
    let whatsNew = NSMenuItem(
      title: "What's New in Mosaic",
      action: #selector(MosaicApplicationDelegate.showWhatsNew(_:)),
      keyEquivalent: ""
    )
    whatsNew.target = delegate
    helpMenu.addItem(whatsNew)
    helpMenu.addItem(.separator())
    let feedback = NSMenuItem(
      title: "Send Feedback by Email…",
      action: #selector(MosaicApplicationDelegate.sendFeedback(_:)),
      keyEquivalent: ""
    )
    feedback.target = delegate
    helpMenu.addItem(feedback)
    let helpItem = NSMenuItem()
    helpItem.submenu = helpMenu
    mainMenu.addItem(helpItem)
    NSApplication.shared.helpMenu = helpMenu

    return mainMenu
  }
}
