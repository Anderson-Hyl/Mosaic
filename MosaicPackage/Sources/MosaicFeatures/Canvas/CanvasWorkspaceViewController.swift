import AppKit
import ComposableArchitecture
import MosaicCanvas
import MosaicComponents
import MosaicCore
import os

private let menuLogger = Logger(
  subsystem: "com.stareraadaspace.mosaic",
  category: "ContextMenu"
)

/// Borderless screen-filling window a maximized workspace or tile moves into.
/// Borderless windows refuse key status by default, and a fullscreen terminal
/// must be able to take the keyboard.
@MainActor
private final class MaximizeWindow: NSWindow {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
}

@MainActor
public final class CanvasWorkspaceViewController: NSViewController {
  private let store: StoreOf<CanvasFeature>
  private var theme: MosaicTheme
  private var workspaceView: CanvasWorkspaceNSView?
  /// Owned above this controller — terminal sessions outlive it.
  private let terminalSessions: TerminalSessionStore
  /// The dedicated window a maximize moves the workspace view into. Nil while
  /// the workspace lives in its normal split pane.
  private var maximizeWindow: NSWindow?
  private var presentationOptionsBeforeMaximize: NSApplication.PresentationOptions?
  /// Creating a workspace belongs to the app feature, not the canvas one.
  /// A non-nil frame comes from the ⌘-drag marquee.
  public var onCreateWorkspace: ((CanvasRect?) -> Void)?
  /// A region was clicked — nil for a click on open canvas, which releases
  /// the active workspace. Which workspace is "active" belongs to the app
  /// feature — it drives the sidebar highlight and the terminal default
  /// directory, neither of which `CanvasFeature` knows about.
  public var onRegionSelected: ((UUID?) -> Void)?
  /// The rename sheet lives with the other sheets, above this controller.
  public var onRenameWorkspace: ((UUID) -> Void)?
  /// The region's close button — deletion is confirmed above this controller.
  public var onCloseWorkspace: ((UUID) -> Void)?
  /// The room pill on the canvas.
  public var onRoomSettings: (() -> Void)? {
    didSet { workspaceView?.onRoomSettings = onRoomSettings }
  }

  /// The sidebar toggle pill on the canvas. The split item it collapses lives
  /// above this controller.
  public var onToggleSidebar: (() -> Void)? {
    didSet { workspaceView?.onToggleSidebar = onToggleSidebar }
  }

  /// Shown on the room pill; pushed down from the app feature.
  public var roomName: String? {
    didSet {
      guard roomName != oldValue else { return }
      workspaceView?.roomName = roomName
    }
  }

  /// The room's active workspace, pushed down from the app feature so its
  /// region can draw a border the others don't get. Not part of
  /// `CanvasFeature.State`: it is app-level context, not canvas geometry.
  public var activeWorkspaceID: UUID? {
    didSet {
      guard activeWorkspaceID != oldValue else { return }
      workspaceView?.canvasView.activeWorkspaceID = activeWorkspaceID
    }
  }

  public init(
    store: StoreOf<CanvasFeature>,
    theme: MosaicTheme = .standard,
    terminalSessions: TerminalSessionStore
  ) {
    self.store = store
    self.theme = theme
    self.terminalSessions = terminalSessions
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  public override func loadView() {
    let workspace = CanvasWorkspaceNSView(frame: .zero, terminalSessions: terminalSessions)
    workspace.theme = theme
    workspace.canvasView.callbacks = CanvasSceneCallbacks(
      viewportSettled: { [weak self] viewport in
        self?.store.send(.viewportSettled(viewport))
      },
      selectionChanged: { [weak self] selection in
        self?.store.send(.selectionChanged(selection))
      },
      nodesMoved: { [weak self] updates in
        self?.store.send(.nodesMoved(updates))
      },
      emptyCanvasContextMenu: { [weak self] worldPoint, event in
        self?.presentCreateMenu(at: worldPoint, event: event)
      },
      focusChanged: { [weak self] id in
        self?.store.send(.focusNode(id))
      },
      nodeContentChanged: { [weak self] id, content, richContent in
        self?.store.send(.nodeContentChanged(id, content, richContent))
      },
      deleteSelectionRequested: { [weak self] in
        self?.deleteSelection()
      },
      nodesReordered: { [weak self] order in
        self?.store.send(.nodesReordered(order))
      },
      regionsChanged: { [weak self] regions in
        self?.store.send(.regionsChanged(regions))
      },
      regionSelected: { [weak self] id in
        self?.onRegionSelected?(id)
      },
      viewSizeChanged: { [weak self] size in
        self?.store.send(.viewSizeChanged(size))
      },
      regionCloseRequested: { [weak self] id in
        self?.onCloseWorkspace?(id)
      },
      workspaceDraftRequested: { [weak self] frame in
        self?.onCreateWorkspace?(frame)
      },
      filesDropped: { [weak self] files, point in
        self?.store.send(.filesDropped(files, at: point))
      },
      maximizeToggleRequested: { [weak self] id in
        self?.store.send(.toggleMaximized(id))
      },
      closeNodeRequested: { [weak self] id in
        self?.closeNode(id)
      },
      regionMaximizeToggleRequested: { [weak self] id in
        self?.store.send(.toggleRegionMaximized(id))
      },
      regionLayoutMenuRequested: { [weak self] id, event in
        self?.presentLayoutMenu(forRegion: id, event: event)
      },
      exitMaximizedRequested: { [weak self] in
        self?.store.send(.exitMaximized)
      }
    )
    workspace.chromeView.onBackgroundStyleChange = { [weak self] style in
      self?.store.send(.backgroundStyleChanged(style))
    }
    workspace.chromeView.onCreateNote = { [weak self] in
      self?.store.send(.createTile(kind: .note))
    }
    workspace.chromeView.onDeleteSelection = { [weak self] in
      self?.deleteSelection()
    }
    workspace.onRoomSettings = onRoomSettings
    workspace.onToggleSidebar = onToggleSidebar
    workspace.roomName = roomName
    workspaceView = workspace

    // The workspace view moves between this container and the dedicated
    // fullscreen window, so the controller's own view is a stable shell the
    // split view keeps holding either way.
    let container = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    workspace.translatesAutoresizingMaskIntoConstraints = true
    workspace.frame = container.bounds
    workspace.autoresizingMask = [.width, .height]
    container.addSubview(workspace)
    view = container
  }

  public override func viewDidLoad() {
    super.viewDidLoad()
    workspaceView?.canvasView.activeWorkspaceID = activeWorkspaceID
    observe { [weak self] in
      guard let self else { return }
      self.workspaceView?.theme = self.theme
      // Apply before any window move: entering fullscreen captures the canvas
      // for the return thumbnail from the view as it still looks now.
      self.workspaceView?.apply(snapshot: self.store.sceneSnapshot)
      self.updateMaximizeWindow()
    }
  }

  // MARK: - Fullscreen window

  /// Moves the workspace view into a borderless window covering the whole
  /// screen while something is maximized, and back into the split pane when it
  /// ends. The view tree moves intact — running terminals, first responders
  /// and all — so fullscreen is a re-homing, never a rebuild.
  private func updateMaximizeWindow() {
    let presenting = store.isPresentingMaximize
    if presenting, maximizeWindow == nil {
      enterMaximizeWindow()
    } else if !presenting, maximizeWindow != nil {
      exitMaximizeWindow()
    }
  }

  private func enterMaximizeWindow() {
    guard let workspaceView,
      let screen = view.window?.screen ?? NSScreen.main
    else { return }

    // The size of the screen, deliberately not the system's fullscreen Space
    // and not the zoom button: a plain window over everything, gone the
    // moment the presentation ends. Minus the top safe area — on a notched
    // Mac that band belongs to the camera housing and the menu bar, and a
    // header drawn under it is a header nobody can see or click.
    let topInset = screen.safeAreaInsets.top
    let contentRect = NSRect(
      x: screen.frame.minX,
      y: screen.frame.minY,
      width: screen.frame.width,
      height: screen.frame.height - topInset
    )
    let window = MaximizeWindow(
      contentRect: contentRect,
      styleMask: [.borderless],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    window.hasShadow = false
    window.animationBehavior = .none
    window.collectionBehavior = [.fullScreenAuxiliary]

    workspaceView.removeFromSuperview()
    window.contentView = workspaceView
    window.makeKeyAndOrderFront(nil)

    // The menu bar and Dock step aside — returning on hover — so the
    // workspace really does cover the screen. Presentation options belong to
    // the *active* app; AppKit reserves the right to balk otherwise (which is
    // also why a headless test process must not flip them).
    if NSApp.isActive {
      presentationOptionsBeforeMaximize = NSApp.presentationOptions
      NSApp.presentationOptions = [.autoHideMenuBar, .autoHideDock]
    }
    maximizeWindow = window
  }

  private func exitMaximizeWindow() {
    guard let window = maximizeWindow, let workspaceView else { return }
    maximizeWindow = nil
    if let options = presentationOptionsBeforeMaximize {
      NSApp.presentationOptions = options
      presentationOptionsBeforeMaximize = nil
    }

    window.contentView = nil
    workspaceView.frame = view.bounds
    workspaceView.autoresizingMask = [.width, .height]
    view.addSubview(workspaceView)
    window.orderOut(nil)
    view.window?.makeKeyAndOrderFront(nil)
  }

  public func apply(theme: MosaicTheme) {
    self.theme = theme
    workspaceView?.theme = theme
    workspaceView?.apply(snapshot: store.sceneSnapshot)
  }

  /// Ends the sessions of the tiles being removed, then deletes them.
  ///
  /// Deliberately explicit rather than garbage-collecting sessions against the
  /// current snapshot: switching Room also empties the snapshot, and that must
  /// not kill anybody's shell.
  private func deleteSelection() {
    terminalSessions.closeSessions(for: store.selection)
    store.send(.deleteSelection)
  }

  /// The title bar's close button — one specific tile, regardless of whatever
  /// else is selected.
  private func closeNode(_ id: CanvasNodeID) {
    terminalSessions.closeSession(for: id)
    store.send(.closeNode(id))
  }

  private func presentCreateMenu(at worldPoint: CanvasPoint, event: NSEvent) {
    guard let canvasView = workspaceView?.canvasView else {
      menuLogger.error("presentCreateMenu: no canvas view; menu not shown")
      return
    }
    menuLogger.notice("presentCreateMenu world=(\(worldPoint.x), \(worldPoint.y))")

    let region = store.workspaces.region(containing: CanvasRect(
      x: worldPoint.x, y: worldPoint.y, width: 1, height: 1
    ))
    contextRegionID = region?.id
    let entries = Self.createMenuEntries(
      region: region,
      isPresentingMaximize: store.isPresentingMaximize
    )

    MosaicContextMenu.present(
      entries: entries,
      showsSearch: false,
      theme: theme,
      relativeTo: canvasView,
      event: event,
      onSelect: { [weak self] id in
        guard let self else { return }
        if id == Self.newWorkspaceItemID {
          self.onCreateWorkspace?(nil)
          return
        }
        if id == Self.fitWorkspaceItemID {
          if let regionID = self.contextRegionID,
            let region = self.store.workspaces.first(where: { $0.id == regionID })
          {
            self.store.send(.focusRegion(region, fit: true))
          }
          return
        }
        if id == Self.renameWorkspaceItemID {
          if let regionID = self.contextRegionID {
            self.onRenameWorkspace?(regionID)
          }
          return
        }
        if id.hasPrefix(Self.layoutPrefix),
          let regionID = self.contextRegionID,
          let layout = WorkspaceLayout(rawValue: String(id.dropFirst(Self.layoutPrefix.count)))
        {
          self.store.send(.regionLayoutChanged(id: regionID, layout: layout))
          return
        }
        if id.hasPrefix(Self.accentPrefix),
          let regionID = self.contextRegionID,
          let accent = WorkspaceAccent(rawValue: String(id.dropFirst(Self.accentPrefix.count)))
        {
          self.store.send(.regionAccentChanged(id: regionID, accent: accent))
          return
        }
        if id.hasPrefix(Self.agentPrefix),
          let tool = AgentTool(rawValue: String(id.dropFirst(Self.agentPrefix.count)))
        {
          self.store.send(.createTile(kind: .agent, at: worldPoint, agent: tool))
          return
        }
        guard let kind = CanvasNodeKind(rawValue: id) else { return }
        self.store.send(.createTile(kind: kind, at: worldPoint))
      }
    )
  }

  /// The right-click create menu: tile kinds first, then the workspace actions
  /// that apply where the click landed.
  static func createMenuEntries(
    region: CanvasWorkspaceRegion?,
    isPresentingMaximize: Bool
  ) -> [MosaicContextMenuEntry] {
    // Telegram-style flat list with separators between groups (no section chrome).
    var entries: [MosaicContextMenuEntry] = [
      .item(
        MosaicContextMenuItem(
          id: CanvasNodeKind.note.rawValue,
          title: "Note",
          systemImage: "note.text"
        )
      ),
      .item(
        MosaicContextMenuItem(
          id: CanvasNodeKind.terminal.rawValue,
          title: "Terminal",
          systemImage: "terminal"
        )
      ),
      .separator,
    ]
    entries.append(contentsOf: AgentTool.promoted.map { .item(agentItem($0)) })
    entries.append(
      .item(
        MosaicContextMenuItem(
          id: Self.agentMenuID,
          title: "Agent",
          systemImage: "cpu",
          submenu: AgentTool.allCases.map { .item(agentItem($0)) }
        )
      )
    )
    entries.append(
      .item(
        MosaicContextMenuItem(
          id: CanvasNodeKind.web.rawValue,
          title: "Web",
          systemImage: "globe"
        )
      )
    )
    entries.append(.separator)
    entries.append(
      .item(
        MosaicContextMenuItem(
          id: CanvasNodeKind.placeholder.rawValue,
          title: "Placeholder",
          systemImage: "rectangle.dashed"
        )
      )
    )

    // Not a tile: creating a workspace is how the canvas offers the same
    // action the sidebar does. Not offered fullscreen — its sheet presents in
    // the main window, which the fullscreen window is covering.
    if !isPresentingMaximize {
      entries.append(.separator)
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: Self.newWorkspaceItemID,
            title: "New workspace…",
            systemImage: "folder.badge.plus"
          )
        )
      )
    }

    // Right-clicking inside a region also offers that region's own actions,
    // one level down where they branch, as in Campus.
    guard let region else { return entries }
    entries.append(.separator)
    // Not offered fullscreen: the workspace already fills the window, and
    // the camera it would move is not on screen.
    if !isPresentingMaximize {
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: Self.fitWorkspaceItemID,
            title: "Fit workspace",
            systemImage: "rectangle.center.inset.filled"
          )
        )
      )
    }
    entries.append(
      .item(
        MosaicContextMenuItem(
          id: Self.renameWorkspaceItemID,
          title: "Rename workspace…",
          systemImage: "pencil"
        )
      )
    )
    entries.append(
      .item(
        MosaicContextMenuItem(
          id: Self.layoutMenuID,
          title: "Layout",
          systemImage: "square.grid.2x2",
          submenu: Self.layoutEntries(current: region.layout)
        )
      )
    )
    entries.append(
      .item(
        MosaicContextMenuItem(
          id: Self.accentMenuID,
          title: "Color",
          systemImage: "paintpalette",
          submenu: Self.accentEntries(current: region.accent)
        )
      )
    )
    return entries
  }

  /// Same row wherever an agent is offered: promoted to the top level, and
  /// again inside the Agent submenu.
  private static func agentItem(_ tool: AgentTool) -> MosaicContextMenuItem {
    MosaicContextMenuItem(
      id: "\(Self.agentPrefix)\(tool.rawValue)",
      title: tool.title,
      systemImage: tool.systemImage
    )
  }

  /// One entry per layout, the current one checked — shared by the context
  /// menu's Layout submenu and the title strip's quick picker.
  private static func layoutEntries(current: WorkspaceLayout) -> [MosaicContextMenuEntry] {
    WorkspaceLayout.allCases.map { layout in
      .item(
        MosaicContextMenuItem(
          id: "\(Self.layoutPrefix)\(layout.rawValue)",
          title: layout.title,
          systemImage: layout.systemImage,
          isChecked: layout == current
        )
      )
    }
  }

  /// One entry per title-strip color, drawn as a round swatch, the current
  /// one checked — Campus's color picker, one level down.
  private static func accentEntries(current: WorkspaceAccent) -> [MosaicContextMenuEntry] {
    WorkspaceAccent.allCases.map { accent in
      .item(
        MosaicContextMenuItem(
          id: "\(Self.accentPrefix)\(accent.rawValue)",
          title: accent.title,
          swatch: accent.rgba,
          isChecked: accent == current
        )
      )
    }
  }

  /// The title strip's layout button: straight to the picker, no create menu
  /// around it. Works the same on the canvas and in the fullscreen header.
  private func presentLayoutMenu(forRegion regionID: UUID, event: NSEvent) {
    guard let canvasView = workspaceView?.canvasView,
      let region = store.workspaces.first(where: { $0.id == regionID })
    else { return }
    MosaicContextMenu.present(
      entries: Self.layoutEntries(current: region.layout),
      showsSearch: false,
      theme: theme,
      relativeTo: canvasView,
      event: event,
      onSelect: { [weak self] id in
        guard id.hasPrefix(Self.layoutPrefix),
          let layout = WorkspaceLayout(rawValue: String(id.dropFirst(Self.layoutPrefix.count)))
        else { return }
        self?.store.send(.regionLayoutChanged(id: regionID, layout: layout))
      }
    )
  }

  static let newWorkspaceItemID = "mosaic.new-workspace"
  static let fitWorkspaceItemID = "mosaic.fit-workspace"
  static let renameWorkspaceItemID = "mosaic.rename-workspace"
  static let layoutMenuID = "mosaic.layout"
  static let layoutPrefix = "mosaic.layout."
  static let accentMenuID = "mosaic.accent"
  static let accentPrefix = "mosaic.accent."
  static let agentMenuID = "mosaic.agent"
  static let agentPrefix = "mosaic.agent."
  /// Region the open context menu belongs to, so a layout pick knows its target.
  private var contextRegionID: UUID?
}
