import AppKit
import MosaicCanvas
import MosaicComponents
import MosaicCore
import SwiftTerm

/// The windows of terminal tiles shown outside the canvas.
///
/// A popped-out tile's terminal view is the same `LocalProcessTerminalView`
/// the tile showed: `TerminalSessionStore` owns it, and only its superview
/// changes. The process, scrollback and attention binding never notice.
/// The canvas draws a placeholder in the tile's place meanwhile.
///
/// State lives in `AppFeature.State.poppedOutTiles`; `sync` makes the windows
/// match it. Closing a window puts the terminal back on the canvas — it never
/// closes the tile.
@MainActor
final class TerminalPopOutWindows: NSObject {
  struct Tile: Equatable {
    var id: CanvasNodeID
    var title: String
    var isAlwaysOnTop: Bool
    /// The tile's screen rect when it is on screen, used to place a new
    /// window where the tile was.
    var screenFrame: NSRect?
    /// The tile's canvas size, for a window opened while it is off screen.
    var canvasSize: NSSize
    /// The user asked for it (button, menu, ⌥⌘N): the new window takes the
    /// keyboard. One an agent opens is shown without taking it, so typing in
    /// another tile never lands in this shell.
    var activates = false
  }

  /// The window was closed, or its process ended: return to the canvas.
  var onClosed: ((CanvasNodeID) -> Void)?
  var onAlwaysOnTopChanged: ((CanvasNodeID, Bool) -> Void)?

  private let sessions: TerminalSessionStore
  private var windows: [CanvasNodeID: PopOutWindow] = [:]
  private var attentionObserver: UUID?
  /// While Mosaic is locked every pop-out window is hidden, minimized ones
  /// included, and comes back as it was on unlock.
  private(set) var isLocked = false
  private var minimizedAtLock: Set<CanvasNodeID> = []

  init(sessions: TerminalSessionStore) {
    self.sessions = sessions
    super.init()
    attentionObserver = sessions.attention.observeAll { [weak self] in
      self?.refreshAttention()
    }
  }

  var openTileIDs: Set<CanvasNodeID> { Set(windows.keys) }

  func isOpen(_ id: CanvasNodeID) -> Bool { windows[id] != nil }

  /// Visible to the user: open, not hidden by the lock.
  func isShowing(_ id: CanvasNodeID) -> Bool { windows[id]?.isVisible == true }

  /// Hides every window while locked; on unlock puts each back, minimized
  /// again if it was.
  func setLocked(_ locked: Bool) {
    guard locked != isLocked else { return }
    isLocked = locked
    if locked {
      minimizedAtLock = Set(windows.filter { $0.value.isMiniaturized }.keys)
      for window in windows.values { window.orderOut(nil) }
    } else {
      for (id, window) in windows {
        window.orderFront(nil)
        if minimizedAtLock.contains(id) { window.miniaturize(nil) }
      }
      minimizedAtLock = []
    }
  }

  /// Makes the open windows match `tiles`. A tile whose session is gone —
  /// it was deleted, or its shell exited — closes and reports back.
  func sync(_ tiles: [Tile], theme: MosaicTheme, locked: Bool = false) {
    setLocked(locked)
    let wanted = Dictionary(uniqueKeysWithValues: tiles.map { ($0.id, $0) })
    for id in windows.keys where wanted[id] == nil {
      windows.removeValue(forKey: id)?.dismiss()
    }
    for tile in tiles {
      guard let terminal = sessions.session(for: tile.id), sessions.isRunning(tile.id) else {
        windows.removeValue(forKey: tile.id)?.dismiss()
        onClosed?(tile.id)
        continue
      }
      if let window = windows[tile.id] {
        window.update(tile: tile, theme: theme)
        window.adopt(terminal)
      } else {
        let window = PopOutWindow(tile: tile, theme: theme, sessions: sessions)
        window.onUserClose = { [weak self] id in
          self?.windows.removeValue(forKey: id)
          self?.onClosed?(id)
        }
        window.onProcessEnded = { [weak self] id in
          self?.windows.removeValue(forKey: id)?.dismiss()
          self?.onClosed?(id)
        }
        window.onAlwaysOnTopChanged = { [weak self] id, onTop in
          self?.onAlwaysOnTopChanged?(id, onTop)
        }
        windows[tile.id] = window
        window.adopt(terminal)
        if isLocked {
          // Opened while locked (an agent): shown on unlock.
        } else if tile.activates {
          window.makeKeyAndOrderFront(nil)
          window.focusTerminal()
        } else {
          window.orderFrontRegardless()
        }
      }
    }
  }

  /// The pill or the placeholder asked for this tile.
  @discardableResult
  func focus(_ id: CanvasNodeID) -> Bool {
    guard let window = windows[id] else { return false }
    // Answered, so nothing falls back to the covered canvas, but nothing shows.
    guard !isLocked else { return true }
    if window.isMiniaturized { window.deminiaturize(nil) }
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
    window.focusTerminal()
    return true
  }

  private func refreshAttention() {
    for window in windows.values { window.refreshAttention() }
  }
}

/// One popped-out terminal. Titled, resizable and on the normal level unless
/// the pin puts it on top.
@MainActor
private final class PopOutWindow: NSWindow, NSWindowDelegate {
  static let minimumSize = NSSize(width: 360, height: 220)
  static let padding: CGFloat = 8

  let tileID: CanvasNodeID
  var onUserClose: ((CanvasNodeID) -> Void)?
  var onProcessEnded: ((CanvasNodeID) -> Void)?
  var onAlwaysOnTopChanged: ((CanvasNodeID, Bool) -> Void)?

  private let sessions: TerminalSessionStore
  private let container = PopOutContainerView()
  private let attentionDot = TileAttentionDot()
  private let pinButton = NSButton()
  private weak var terminal: LocalProcessTerminalView?
  private var theme: MosaicTheme
  private var isDismissing = false
  private var isAlwaysOnTop = false
  private var paintedTheme: MosaicTheme?

  init(tile: TerminalPopOutWindows.Tile, theme: MosaicTheme, sessions: TerminalSessionStore) {
    self.tileID = tile.id
    self.theme = theme
    self.sessions = sessions
    let frame = Self.initialFrame(for: tile)
    super.init(
      contentRect: frame,
      styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered,
      defer: false
    )
    isReleasedWhenClosed = false
    delegate = self
    contentMinSize = Self.minimumSize
    tabbingMode = .disallowed
    identifier = NSUserInterfaceItemIdentifier("mosaic.popout.\(tile.id.rawValue.uuidString)")

    container.wantsLayer = true
    container.autoresizingMask = [.width, .height]
    container.onAppearanceChange = { [weak self] in self?.applyPalette() }
    contentView = container

    attentionDot.translatesAutoresizingMaskIntoConstraints = false
    pinButton.translatesAutoresizingMaskIntoConstraints = false
    pinButton.bezelStyle = .accessoryBarAction
    pinButton.isBordered = false
    pinButton.setButtonType(.toggle)
    pinButton.target = self
    pinButton.action = #selector(togglePin)
    let accessory = NSView()
    accessory.addSubview(attentionDot)
    accessory.addSubview(pinButton)
    NSLayoutConstraint.activate([
      attentionDot.leadingAnchor.constraint(equalTo: accessory.leadingAnchor, constant: 8),
      attentionDot.centerYAnchor.constraint(equalTo: accessory.centerYAnchor),
      attentionDot.widthAnchor.constraint(equalToConstant: TileAttentionDot.side),
      attentionDot.heightAnchor.constraint(equalToConstant: TileAttentionDot.side),
      pinButton.leadingAnchor.constraint(equalTo: attentionDot.trailingAnchor, constant: 10),
      pinButton.trailingAnchor.constraint(equalTo: accessory.trailingAnchor, constant: -8),
      pinButton.centerYAnchor.constraint(equalTo: accessory.centerYAnchor),
    ])
    accessory.frame = NSRect(x: 0, y: 0, width: 56, height: 28)
    let controller = NSTitlebarAccessoryViewController()
    controller.view = accessory
    controller.layoutAttribute = .trailing
    addTitlebarAccessoryViewController(controller)

    update(tile: tile, theme: theme)
    refreshAttention()
  }

  /// Where the tile was on screen, or the tile's size centered on the main
  /// window when it was off screen.
  static func initialFrame(for tile: TerminalPopOutWindows.Tile) -> NSRect {
    let visible = (NSApp.mainWindow?.screen ?? NSScreen.main)?.visibleFrame
      ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    var size = tile.screenFrame?.size ?? tile.canvasSize
    size.width = min(max(size.width, minimumSize.width), visible.width)
    size.height = min(max(size.height, minimumSize.height), visible.height)
    let origin: NSPoint
    if let screenFrame = tile.screenFrame, screenFrame.width >= minimumSize.width / 2 {
      origin = NSPoint(x: screenFrame.minX, y: screenFrame.maxY - size.height)
    } else {
      let anchor = NSApp.mainWindow?.frame ?? visible
      origin = NSPoint(x: anchor.midX - size.width / 2, y: anchor.midY - size.height / 2)
    }
    var frame = NSRect(origin: origin, size: size)
    // Keep it fully on the screen it opens on.
    frame.origin.x = min(max(frame.minX, visible.minX), visible.maxX - frame.width)
    frame.origin.y = min(max(frame.minY, visible.minY), visible.maxY - frame.height)
    return frame
  }

  func update(tile: TerminalPopOutWindows.Tile, theme: MosaicTheme) {
    title = tile.title
    self.theme = theme
    isAlwaysOnTop = tile.isAlwaysOnTop
    level = tile.isAlwaysOnTop ? .floating : .normal
    pinButton.state = tile.isAlwaysOnTop ? .on : .off
    pinButton.image = NSImage(
      systemSymbolName: tile.isAlwaysOnTop ? "pin.fill" : "pin",
      accessibilityDescription: tile.isAlwaysOnTop ? "Stop Keeping on Top" : "Keep on Top"
    )
    pinButton.toolTip = tile.isAlwaysOnTop ? "Stop keeping on top" : "Keep on top"
    pinButton.contentTintColor = tile.isAlwaysOnTop ? theme.colors.accent : theme.colors.grayText
    refreshAttention()
    if theme != paintedTheme { applyPalette() }
  }

  /// Parents the terminal here. A no-op when it already is.
  func adopt(_ view: LocalProcessTerminalView) {
    view.processDelegate = self
    terminal = view
    guard view.superview !== container else { return }
    view.removeFromSuperview()
    view.translatesAutoresizingMaskIntoConstraints = true
    view.frame = container.bounds.insetBy(dx: Self.padding, dy: Self.padding)
    view.autoresizingMask = [.width, .height]
    container.addSubview(view)
    applyPalette()
  }

  func focusTerminal() {
    guard let terminal else { return }
    makeFirstResponder(terminal)
  }

  func refreshAttention() {
    let status = sessions.attention.status(for: tileID)
    attentionDot.apply(status: status, theme: theme)
    attentionDot.toolTip = status == .quiet ? nil : String(describing: status).capitalized
  }

  /// Closed by sync (state says it is back on the canvas): let go of the
  /// terminal without reporting a user close.
  func dismiss() {
    isDismissing = true
    releaseTerminal()
    close()
  }

  private func releaseTerminal() {
    guard let terminal, terminal.superview === container else { return }
    terminal.removeFromSuperview()
    terminal.autoresizingMask = []
    self.terminal = nil
  }

  /// The same colours the tile paints on the canvas, resolved against this
  /// window's appearance — the tile cannot repaint a terminal it does not hold.
  private func applyPalette() {
    paintedTheme = theme
    if let terminal { TerminalPalette.apply(theme, to: terminal, resolvedIn: container) }
    container.withEffectiveAppearance {
      container.layer?.backgroundColor = theme.colors.background.cgColor
    }
    backgroundColor = theme.colors.background
  }

  // MARK: Menu

  /// View ▸ Return to Canvas (⌥⌘N) while this window is key.
  @objc func mosaicTogglePopOut(_ sender: Any?) {
    performClose(sender)
  }

  /// File ▸ Close Tile (⌘W) here closes the window, not the tile: a closed
  /// window puts the terminal back on the canvas.
  @objc func mosaicCloseTile(_ sender: Any?) {
    performClose(sender)
  }

  override func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
    switch menuItem.action {
    case #selector(mosaicTogglePopOut(_:)):
      menuItem.title = "Return to Canvas"
      return true
    case #selector(mosaicCloseTile(_:)):
      menuItem.title = "Close Window"
      return true
    default:
      return super.validateMenuItem(menuItem)
    }
  }

  @objc private func togglePin() {
    onAlwaysOnTopChanged?(tileID, !isAlwaysOnTop)
  }

  // MARK: NSWindowDelegate

  func windowWillClose(_ notification: Notification) {
    releaseTerminal()
    guard !isDismissing else { return }
    isDismissing = true
    onUserClose?(tileID)
  }

  func windowDidBecomeKey(_ notification: Notification) {
    guard isVisible else { return }
    // Looking at the window is looking at the tile.
    sessions.attention.focus(for: tileID)
    focusTerminal()
  }
}

extension PopOutWindow: @preconcurrency LocalProcessTerminalViewDelegate {
  func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
  func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
  func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
  func processTerminated(source: TerminalView, exitCode: Int32?) {
    // Back to the canvas, where the tile reaps the session and offers Restart.
    onProcessEnded?(tileID)
  }
}

/// Reports appearance changes (light / dark) so the terminal palette, which
/// SwiftTerm stores resolved, can be resolved again.
private final class PopOutContainerView: NSView {
  var onAppearanceChange: (() -> Void)?

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    onAppearanceChange?()
  }
}
