import AppKit
import ComposableArchitecture
import Dependencies
import MosaicCanvas
import MosaicComponents
import MosaicCore

@MainActor
public final class MosaicRootViewController: NSViewController {
  private let store: StoreOf<AppFeature>
  private var splitController: NSSplitViewController?
  private var sidebarController: SidebarViewController?
  private var canvasController: CanvasWorkspaceViewController?
  private var workspaceEditor: WorkspaceEditorViewController?
  private var workspaceRenameEditor: WorkspaceRenameViewController?
  private var workspaceDeleteConfirm: WorkspaceDeleteViewController?
  private var roomEditor: RoomEditorViewController?
  private var roomSettingsEditor: RoomSettingsViewController?
  private var windowPicker: WindowPickerViewController?
  private var roomCloseConfirm: RoomCloseViewController?
  private var launchingView: NSView?
  /// The "Deleted … — Undo" card, bottom-center over the canvas.
  private var undoToastView: MosaicToastView?
  /// Times the card out; view-level so feature tests never wait on a clock.
  private var undoToastDismissWork: DispatchWorkItem?
  /// What the card currently shows — the observe loop refires on unrelated
  /// state changes, and only a *new* toast may restart the dismissal timer.
  private var renderedUndoToast: UndoToast?
  /// Short status (e.g. "Copied") — no action button, auto-dismisses.
  private var statusToastView: MosaicToastView?
  private var statusToastDismissWork: DispatchWorkItem?
  /// Owned here, above the canvas controller, which gets rebuilt on phase
  /// changes and (later) Room switches. Terminal sessions must outlive that.
  private let terminalSessions = TerminalSessionStore()
  /// Window captures, owned here for the same reason: a canvas rebuild must not
  /// drop a tile's binding, and the store is what re-opens the stream.
  private let windowStreams = WindowStreamSessionStore()
  /// Web pages, owned here so a canvas rebuild does not drop scroll position,
  /// form text, or a half-finished login.
  private let webSessions = WebSessionStore()
  /// The in-process MCP surface; agents connect through the stdio shim.
  private var agentServer: MosaicAgentServer?
  /// ⌘1–⌘9 camera shortcuts. A monitor rather than `performKeyEquivalent`,
  /// because the fullscreen presentation lives in its own key window and the
  /// chord must keep working there.
  private var shortcutKeyMonitor: Any?

  /// How long the undo card stays up before dismissing itself.
  static let undoToastDuration: TimeInterval = 6

  public convenience init() {
    self.init(
      store: Store(initialState: AppFeature.State()) {
        AppFeature()
      }
    )
  }

  public init(store: StoreOf<AppFeature>) {
    self.store = store
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override func loadView() {
    let root = NSView(frame: NSRect(x: 0, y: 0, width: 1_120, height: 760))
    root.wantsLayer = true
    view = root
  }

  public override func viewDidLoad() {
    super.viewDidLoad()
    view.wantsLayer = true

    observe { [weak self] in
      guard let self else { return }
      self.render(phase: self.store.phase, tint: self.store.tint)
      // The room's folder is the fallback for tiles outside every region; a
      // tile inside one overrides it per session.
      self.terminalSessions.useWorkingDirectory(self.store.roomDirectory)
      // Which region draws the "selected" title band — app-level context the
      // canvas does not track on its own.
      self.canvasController?.activeWorkspaceID = self.store.activeWorkspaceID
      self.canvasController?.roomName = self.store.roomName
      self.presentWorkspaceEditorIfNeeded()
      self.renderUndoToast(self.store.undoToast, theme: MosaicTheme(tint: self.store.tint))
    }

    store.send(.viewAppeared)

    // Local, not view-based: the chord must work from whichever of our
    // windows is key, including the borderless fullscreen one.
    shortcutKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self, self.handleCameraShortcut(event) else { return event }
      return nil
    }

    // Only the real app serves agents; previews and tests have no business
    // opening sockets.
    @Dependency(\.context) var context
    if context == .live {
      let agentServer = MosaicAgentServer(
        store: store,
        terminalRuntime: .live(terminalSessions),
        windowRuntime: .live(windowStreams)
      )
      #if DEBUG
        agentServer.demoCommandDragWorkspace = { [weak self] frame, duration, dragSteps in
          await self?.canvasController?.demoSynthesizeCommandDragMarquee(
            frame: frame,
            duration: duration,
            dragSteps: dragSteps
          ) ?? false
        }
      #endif
      agentServer.start()
      self.agentServer = agentServer
    }
  }

  deinit {
    MainActor.assumeIsolated {
      if let shortcutKeyMonitor {
        NSEvent.removeMonitor(shortcutKeyMonitor)
      }
    }
  }

  /// ⌘1–⌘9 with no other modifiers, or nil for anything else.
  static func cameraShortcutDigit(from event: NSEvent) -> Int? {
    guard event.type == .keyDown,
      event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
      let characters = event.charactersIgnoringModifiers,
      characters.count == 1,
      let digit = Int(characters),
      CanvasNode.shortcutDigits.contains(digit)
    else { return nil }
    return digit
  }

  /// Consumes ⌘-digit when it names a tile in the loaded room and the canvas
  /// owns the screen — never while a sheet is capturing input, and never for
  /// somebody else's key window (the context menu panel, for one).
  private func handleCameraShortcut(_ event: NSEvent) -> Bool {
    guard let digit = Self.cameraShortcutDigit(from: event) else { return false }
    guard store.workspaceEditor == nil,
      store.workspaceRename == nil,
      store.workspaceDelete == nil,
      store.windowPicker == nil,
      store.roomSettings == nil,
      store.roomClose == nil,
      !store.isRoomEditorPresented
    else { return false }
    guard let keyWindow = NSApp.keyWindow,
      keyWindow === view.window || keyWindow.contentView is CanvasWorkspaceNSView
    else { return false }
    guard store.canvas.nodes.contains(where: { $0.shortcutDigit == digit }) else {
      return false
    }
    store.send(.canvas(.shortcutTriggered(digit: digit)))
    return true
  }

  private func render(phase: AppFeature.State.Phase, tint: MosaicRGBA) {
    let theme = MosaicTheme(tint: tint)
    view.layer?.backgroundColor = theme.colors.elevatedBackground.cgColor

    switch phase {
    case .launching:
      showLaunching(theme: theme)
    case .ready:
      showCanvas(theme: theme)
    }
  }

  private func showLaunching(theme: MosaicTheme) {
    if let splitController {
      splitController.view.removeFromSuperview()
      splitController.removeFromParent()
      self.splitController = nil
      canvasController = nil
      sidebarController = nil
    }

    if launchingView == nil {
      let container = NSView(frame: .zero)
      container.translatesAutoresizingMaskIntoConstraints = false

      let icon = NSImageView()
      icon.image = NSImage(
        systemSymbolName: "square.grid.3x3.square",
        accessibilityDescription: "Mosaic"
      )
      icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 36, weight: .regular)
      icon.contentTintColor = theme.colors.accent
      icon.translatesAutoresizingMaskIntoConstraints = false

      let title = NSTextField(labelWithString: "Mosaic")
      title.font = .systemFont(ofSize: 22, weight: .semibold)
      title.textColor = theme.colors.text
      title.alignment = .center

      // TODO: localize once a String Catalog is in place.
      let subtitle = NSTextField(labelWithString: "Preparing your local workspace…")
      subtitle.font = theme.fontRegular
      subtitle.textColor = theme.colors.grayText
      subtitle.alignment = .center

      let stack = NSStackView(views: [icon, title, subtitle])
      stack.orientation = .vertical
      stack.alignment = .centerX
      stack.spacing = theme.spacingM
      stack.translatesAutoresizingMaskIntoConstraints = false
      container.addSubview(stack)

      NSLayoutConstraint.activate([
        stack.centerXAnchor.constraint(equalTo: container.centerXAnchor),
        stack.centerYAnchor.constraint(equalTo: container.centerYAnchor),
      ])
      launchingView = container
    }

    guard let launchingView else { return }
    if launchingView.superview !== view {
      view.subviews.forEach { $0.removeFromSuperview() }
      launchingView.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(launchingView)
      NSLayoutConstraint.activate([
        launchingView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
        launchingView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        launchingView.topAnchor.constraint(equalTo: view.topAnchor),
        launchingView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      ])
    }
  }

  private func showCanvas(theme: MosaicTheme) {
    launchingView?.removeFromSuperview()
    launchingView = nil

    if let canvasController {
      canvasController.apply(theme: theme)
      sidebarController?.apply(theme: theme)
      applySplitDivider(theme: theme)
      return
    }

    let sidebar = SidebarViewController(store: store, theme: theme)
    sidebar.liveShellWarning = { [weak self] id in
      guard let self, self.terminalSessions.isRunning(id) else { return nil }
      // TODO: localize once a String Catalog is in place.
      if self.store.canvas.nodes[id: id]?.kind == .agent {
        return "An agent is still running in this tile. Deleting it ends the session."
      }
      return "A terminal is still running in this tile. Deleting it ends the session."
    }
    sidebar.onWillDeleteTile = { [weak self] id in
      guard let self else { return }
      self.terminalSessions.closeSession(for: id)
      self.windowStreams.close(id)
      self.webSessions.close(id)
    }
    let canvas = CanvasWorkspaceViewController(
      store: store.scope(state: \.canvas, action: \.canvas),
      theme: theme,
      terminalSessions: terminalSessions,
      windowStreams: windowStreams,
      webSessions: webSessions
    )
    canvas.onStatusMessage = { [weak self] message in
      guard let self else { return }
      self.showStatusToast(message, theme: MosaicTheme(tint: self.store.tint))
    }
    // Clicking anywhere in a region makes it the active workspace — the same
    // effect selecting it in the sidebar has, minus the camera move: the
    // region is already under the cursor. A click on open canvas releases it.
    canvas.onRegionSelected = { [weak self] workspaceID in
      guard let self else { return }
      guard let workspaceID else {
        self.store.send(.workspaceDeselected)
        return
      }
      guard let roomID = self.store.roomID else { return }
      self.store.send(
        .workspaceSelected(roomID: roomID, workspaceID: workspaceID, source: .canvas)
      )
    }
    // Right-clicking the canvas offers the same action the sidebar does; a
    // ⌘-drag marquee arrives here too, carrying the frame it sketched.
    canvas.onCreateWorkspace = { [weak self] frame in
      guard let roomID = self?.store.roomID else { return }
      self?.store.send(.createWorkspaceTapped(roomID: roomID, frame: frame))
    }
    canvas.onRenameWorkspace = { [weak self] workspaceID in
      self?.store.send(.renameWorkspaceTapped(workspaceID: workspaceID))
    }
    canvas.onCloseWorkspace = { [weak self] workspaceID in
      self?.store.send(.closeWorkspaceTapped(workspaceID: workspaceID))
    }
    canvas.onChooseWindow = { [weak self] nodeID in
      self?.store.send(.windowPickerRequested(nodeID))
    }
    canvas.onUnbindWindow = { [weak self] nodeID in
      self?.store.send(.windowStreamUnbound(nodeID))
    }
    canvas.onWebAddressSubmitted = { [weak self] nodeID, address in
      self?.store.send(.webAddressSubmitted(nodeID: nodeID, address: address))
    }
    canvas.onRoomSettings = { [weak self] in
      guard let self, let roomID = self.store.roomID else { return }
      self.store.send(.roomSettingsTapped(roomID: roomID))
    }
    canvas.onToggleSidebar = { [weak self] in
      self?.toggleMosaicSidebar(nil)
    }

    let split = NSSplitViewController()
    // A plain split item, not `sidebarWithViewController`: that one installs the
    // system's translucent sidebar material, which shows through as a grey
    // frame around our own panel. Owning the background is what lets the
    // sidebar float on the canvas colour.
    let sidebarItem = NSSplitViewItem(viewController: sidebar)
    sidebarItem.minimumThickness = 200
    sidebarItem.maximumThickness = 360
    sidebarItem.canCollapse = true
    sidebarItem.holdingPriority = .defaultLow
    split.addSplitViewItem(sidebarItem)
    split.addSplitViewItem(NSSplitViewItem(viewController: canvas))
    split.splitView.dividerStyle = .thin
    split.splitView.autosaveName = "Mosaic.Sidebar"

    addChild(split)
    split.view.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(split.view)
    NSLayoutConstraint.activate([
      split.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      split.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      split.view.topAnchor.constraint(equalTo: view.topAnchor),
      split.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      view.widthAnchor.constraint(greaterThanOrEqualToConstant: 900),
      view.heightAnchor.constraint(greaterThanOrEqualToConstant: 600),
    ])

    splitController = split
    sidebarController = sidebar
    canvasController = canvas
    applySplitDivider(theme: theme)
  }

  /// Presents sheets as child controllers covering the split, so they dim the
  /// whole window rather than sliding out of the title bar.
  private func presentWorkspaceEditorIfNeeded() {
    if let target = store.workspaceEditor, workspaceEditor == nil {
      let editor = WorkspaceEditorViewController(
        theme: MosaicTheme(tint: store.tint),
        defaultDirectory: target.defaultDirectory,
        onSubmit: { [weak self] draft in
          self?.store.send(.workspaceEditorSubmitted(draft))
        },
        onCancel: { [weak self] in
          self?.store.send(.workspaceEditorCancelled)
        }
      )
      install(sheet: editor)
      workspaceEditor = editor
    } else if store.workspaceEditor == nil, let editor = workspaceEditor {
      dismiss(sheet: editor)
      workspaceEditor = nil
    }

    if let rename = store.workspaceRename, workspaceRenameEditor == nil {
      let editor = WorkspaceRenameViewController(
        theme: MosaicTheme(tint: store.tint),
        name: rename.name,
        summary: rename.summary,
        onSubmit: { [weak self] name, summary in
          self?.store.send(.workspaceRenameSubmitted(name: name, summary: summary))
        },
        onCancel: { [weak self] in
          self?.store.send(.workspaceRenameCancelled)
        }
      )
      install(sheet: editor)
      workspaceRenameEditor = editor
    } else if store.workspaceRename == nil, let editor = workspaceRenameEditor {
      dismiss(sheet: editor)
      workspaceRenameEditor = nil
    }

    if let target = store.workspaceDelete, workspaceDeleteConfirm == nil {
      let confirm = WorkspaceDeleteViewController(
        theme: MosaicTheme(tint: store.tint),
        workspaceName: target.name,
        tileCount: target.tileCount,
        onConfirm: { [weak self] deleteTiles in
          guard let self else { return }
          if deleteTiles,
            let region = self.store.canvas.workspaces.first(where: {
              $0.id == target.workspaceID
            })
          {
            // Shells and captures die with their tiles — done here because the
            // session stores live at this level, above the canvas.
            let doomed = Set(
              self.store.canvas.nodes
                .filter { region.contains($0.frame) }
                .map(\.id)
            )
            self.terminalSessions.closeSessions(for: doomed)
            self.windowStreams.closeSessions(for: doomed)
            self.webSessions.closeSessions(for: doomed)
          }
          self.store.send(.workspaceDeleteConfirmed(deleteTiles: deleteTiles))
        },
        onCancel: { [weak self] in
          self?.store.send(.workspaceDeleteCancelled)
        }
      )
      install(sheet: confirm)
      workspaceDeleteConfirm = confirm
    } else if store.workspaceDelete == nil, let confirm = workspaceDeleteConfirm {
      dismiss(sheet: confirm)
      workspaceDeleteConfirm = nil
    }

    if let target = store.windowPicker, windowPicker == nil {
      let picker = WindowPickerViewController(
        theme: MosaicTheme(tint: store.tint),
        windowStreams: windowStreams,
        currentBinding: target.binding,
        onPicked: { [weak self] source in
          guard let self else { return }
          // Two halves, deliberately: the window id is a runtime handle that
          // never enters the store, so the stream is opened here, while the
          // durable binding goes through the reducer like any other tile edit.
          self.windowStreams.bind(target.nodeID, to: source)
          self.store.send(
            .windowPickerSubmitted(nodeID: target.nodeID, binding: source.binding)
          )
        },
        onCancel: { [weak self] in
          self?.store.send(.windowPickerCancelled)
        }
      )
      install(sheet: picker)
      windowPicker = picker
    } else if store.windowPicker == nil, let picker = windowPicker {
      dismiss(sheet: picker)
      windowPicker = nil
    }

    if let target = store.roomSettings, roomSettingsEditor == nil {
      let editor = RoomSettingsViewController(
        theme: MosaicTheme(tint: store.tint),
        name: target.name,
        directoryPath: target.directoryPath,
        onSubmit: { [weak self] name, directoryPath in
          self?.store.send(.roomSettingsSubmitted(name: name, directoryPath: directoryPath))
        },
        onCancel: { [weak self] in
          self?.store.send(.roomSettingsCancelled)
        }
      )
      install(sheet: editor)
      roomSettingsEditor = editor
    } else if store.roomSettings == nil, let editor = roomSettingsEditor {
      dismiss(sheet: editor)
      roomSettingsEditor = nil
    }

    if let target = store.roomClose, roomCloseConfirm == nil {
      let confirm = RoomCloseViewController(
        theme: MosaicTheme(tint: store.tint),
        roomName: target.name,
        workspaceCount: target.workspaceCount,
        tileCount: target.tileCount,
        onConfirm: { [weak self] in
          guard let self else { return }
          // Shells and pages for the room on screen die with it.
          if self.store.roomID == target.roomID {
            self.terminalSessions.closeAll()
            self.webSessions.closeAll()
          }
          self.store.send(.roomCloseConfirmed)
        },
        onCancel: { [weak self] in
          self?.store.send(.roomCloseCancelled)
        }
      )
      install(sheet: confirm)
      roomCloseConfirm = confirm
    } else if store.roomClose == nil, let confirm = roomCloseConfirm {
      dismiss(sheet: confirm)
      roomCloseConfirm = nil
    }

    if store.isRoomEditorPresented, roomEditor == nil {
      let editor = RoomEditorViewController(
        theme: MosaicTheme(tint: store.tint),
        defaultDirectory: store.activeWorkspaceDirectory,
        onSubmit: { [weak self] draft in
          self?.store.send(.roomEditorSubmitted(draft))
        },
        onCancel: { [weak self] in
          self?.store.send(.roomEditorCancelled)
        }
      )
      install(sheet: editor)
      roomEditor = editor
    } else if !store.isRoomEditorPresented, let editor = roomEditor {
      dismiss(sheet: editor)
      roomEditor = nil
    }
  }

  /// Brief status without an action (copy succeeded, etc.).
  private func showStatusToast(_ message: String, theme: MosaicTheme) {
    statusToastDismissWork?.cancel()
    if let existing = statusToastView {
      existing.message = message
      existing.apply(theme: theme)
    } else {
      let card = MosaicToastView(message: message)
      card.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(card)
      NSLayoutConstraint.activate([
        card.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        card.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -20),
      ])
      card.apply(theme: theme)
      statusToastView = card
    }
    // Lift above the undo card if both are up.
    if let status = statusToastView {
      view.addSubview(status, positioned: .above, relativeTo: undoToastView)
    }
    let work = DispatchWorkItem { [weak self] in
      self?.statusToastView?.removeFromSuperview()
      self?.statusToastView = nil
      self?.statusToastDismissWork = nil
    }
    statusToastDismissWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
  }

  /// Shows or hides the undo card to match the store. Every *new* toast —
  /// message or revision — restarts the dismissal timer, so a second deletion
  /// keeps the card up for a full round.
  private func renderUndoToast(_ toast: UndoToast?, theme: MosaicTheme) {
    guard let toast else {
      renderedUndoToast = nil
      undoToastDismissWork?.cancel()
      undoToastDismissWork = nil
      undoToastView?.removeFromSuperview()
      undoToastView = nil
      return
    }

    let card: MosaicToastView
    if let existing = undoToastView {
      card = existing
      existing.message = toast.message
    } else {
      // TODO: localize once a String Catalog is in place.
      card = MosaicToastView(message: toast.message, actionTitle: "Undo")
      card.onAction = { [weak self] in
        self?.store.send(.undoRequested)
      }
      card.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(card)
      NSLayoutConstraint.activate([
        card.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        card.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -20),
      ])
      undoToastView = card
    }
    card.apply(theme: theme)

    guard toast != renderedUndoToast else { return }
    renderedUndoToast = toast
    undoToastDismissWork?.cancel()
    let work = DispatchWorkItem { [weak self] in
      self?.store.send(.undoToastDismissed)
    }
    undoToastDismissWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.undoToastDuration, execute: work)
  }

  private func install(sheet: MosaicSheetViewController) {
    addChild(sheet)
    sheet.view.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(sheet.view)
    NSLayoutConstraint.activate([
      sheet.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      sheet.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      sheet.view.topAnchor.constraint(equalTo: view.topAnchor),
      sheet.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])
    view.window?.makeFirstResponder(sheet)
    sheet.viewDidAppear()
  }

  private func dismiss(sheet: MosaicSheetViewController) {
    sheet.view.removeFromSuperview()
    sheet.removeFromParent()
  }

  /// Edit ▸ Undo, reached through the responder chain. A text view being
  /// edited owns ⌘Z for its own typing — its undo manager runs first and the
  /// canvas history is not touched while a caret is active.
  @objc public func undo(_ sender: Any?) {
    if let text = view.window?.firstResponder as? NSTextView {
      text.undoManager?.undo()
      return
    }
    store.send(.undoRequested)
  }

  @objc public func redo(_ sender: Any?) {
    if let text = view.window?.firstResponder as? NSTextView {
      text.undoManager?.redo()
      return
    }
    store.send(.redoRequested)
  }

  /// Collapses or reveals the sidebar column. Not `toggleSidebar(_:)` — that
  /// only acts on an `NSSplitViewItem` with sidebar *behavior*, and ours is a
  /// plain item on purpose (the system sidebar material showed through as a
  /// grey frame around the floating panel). Reached from the View menu via
  /// the responder chain.
  @objc public func toggleMosaicSidebar(_ sender: Any?) {
    guard let item = splitController?.splitViewItems.first else { return }
    item.animator().isCollapsed = !item.isCollapsed
  }

  private func applySplitDivider(theme: MosaicTheme) {
    guard let splitController else { return }
    splitController.splitView.wantsLayer = true
    splitController.view.withEffectiveAppearance {
      // Same colour as the canvas, so the divider reads as a seam rather than a
      // grey band and the sidebar panel floats on it.
      splitController.splitView.layer?.backgroundColor = theme.colors.canvasBackground.cgColor
      splitController.view.layer?.backgroundColor = theme.colors.canvasBackground.cgColor
    }
  }
}
