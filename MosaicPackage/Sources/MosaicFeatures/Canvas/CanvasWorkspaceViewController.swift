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

@MainActor
public final class CanvasWorkspaceViewController: NSViewController {
  private let store: StoreOf<CanvasFeature>
  private var theme: MosaicTheme
  private var workspaceView: CanvasWorkspaceNSView?
  /// Owned above this controller — terminal sessions outlive it.
  private let terminalSessions: TerminalSessionStore
  /// Creating a workspace belongs to the app feature, not the canvas one.
  public var onCreateWorkspace: (() -> Void)?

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
      nodeContentChanged: { [weak self] id, content in
        self?.store.send(.nodeContentChanged(id, content))
      },
      deleteSelectionRequested: { [weak self] in
        self?.deleteSelection()
      },
      nodesReordered: { [weak self] order in
        self?.store.send(.nodesReordered(order))
      },
      regionsReordered: { [weak self] regions in
        self?.store.send(.regionsChanged(regions))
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
    workspaceView = workspace
    view = workspace
  }

  public override func viewDidLoad() {
    super.viewDidLoad()
    observe { [weak self] in
      guard let self else { return }
      self.workspaceView?.theme = self.theme
      self.workspaceView?.apply(snapshot: self.store.sceneSnapshot)
    }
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

  private func presentCreateMenu(at worldPoint: CanvasPoint, event: NSEvent) {
    guard let canvasView = workspaceView?.canvasView else {
      menuLogger.error("presentCreateMenu: no canvas view; menu not shown")
      return
    }
    menuLogger.notice("presentCreateMenu world=(\(worldPoint.x), \(worldPoint.y))")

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
      .item(
        MosaicContextMenuItem(
          id: CanvasNodeKind.agent.rawValue,
          title: "Agent",
          systemImage: "cpu"
        )
      ),
      .item(
        MosaicContextMenuItem(
          id: CanvasNodeKind.web.rawValue,
          title: "Web",
          systemImage: "globe"
        )
      ),
      .separator,
      .item(
        MosaicContextMenuItem(
          id: CanvasNodeKind.placeholder.rawValue,
          title: "Placeholder",
          systemImage: "rectangle.dashed"
        )
      ),
      .separator,
      // Not a tile: creating a workspace is how the canvas offers the same
      // action the sidebar does.
      .item(
        MosaicContextMenuItem(
          id: Self.newWorkspaceItemID,
          title: "New workspace…",
          systemImage: "folder.badge.plus"
        )
      ),
    ]

    // Right-clicking inside a region also offers that region's layout, one
    // level down, as in Campus.
    if let region = store.workspaces.region(containing: CanvasRect(
      x: worldPoint.x, y: worldPoint.y, width: 1, height: 1
    )) {
      entries.append(.separator)
      entries.append(
        .item(
          MosaicContextMenuItem(
            id: Self.layoutMenuID,
            title: "Layout",
            systemImage: "square.grid.2x2",
            submenu: WorkspaceLayout.allCases.map { layout in
              .item(
                MosaicContextMenuItem(
                  id: "\(Self.layoutPrefix)\(layout.rawValue)",
                  title: layout.title,
                  systemImage: layout.systemImage,
                  isChecked: layout == region.layout
                )
              )
            }
          )
        )
      )
      contextRegionID = region.id
    } else {
      contextRegionID = nil
    }

    MosaicContextMenu.present(
      entries: entries,
      showsSearch: false,
      theme: theme,
      relativeTo: canvasView,
      event: event,
      onSelect: { [weak self] id in
        guard let self else { return }
        if id == Self.newWorkspaceItemID {
          self.onCreateWorkspace?()
          return
        }
        if id.hasPrefix(Self.layoutPrefix),
          let regionID = self.contextRegionID,
          let layout = WorkspaceLayout(rawValue: String(id.dropFirst(Self.layoutPrefix.count)))
        {
          self.store.send(.regionLayoutChanged(id: regionID, layout: layout))
          return
        }
        guard let kind = CanvasNodeKind(rawValue: id) else { return }
        self.store.send(.createTile(kind: kind, at: worldPoint))
      }
    )
  }

  static let newWorkspaceItemID = "mosaic.new-workspace"
  static let layoutMenuID = "mosaic.layout"
  static let layoutPrefix = "mosaic.layout."
  /// Region the open context menu belongs to, so a layout pick knows its target.
  private var contextRegionID: UUID?
}
