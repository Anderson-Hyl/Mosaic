import ComposableArchitecture
import Foundation
import IdentifiedCollections
import IssueReporting
import MosaicCanvas
import MosaicCore
import MosaicPersistence

/// Which room a pending new workspace belongs to, and what folder to start from.
public struct WorkspaceEditorTarget: Equatable, Sendable {
  public var roomID: UUID
  public var defaultDirectory: String?
  public var frame: CanvasRect?
  public var hubAnchor: CanvasPoint?
  public var memberIDs: [CanvasNodeID]
  public var allowsOpenAsNewRoom: Bool
  public var transferSummary: WorkspaceTransferSummary?

  public init(
    roomID: UUID,
    defaultDirectory: String? = nil,
    frame: CanvasRect? = nil,
    hubAnchor: CanvasPoint? = nil,
    memberIDs: [CanvasNodeID] = [],
    allowsOpenAsNewRoom: Bool = true,
    transferSummary: WorkspaceTransferSummary? = nil
  ) {
    self.roomID = roomID
    self.defaultDirectory = defaultDirectory
    self.frame = frame
    self.hubAnchor = hubAnchor
    self.memberIDs = memberIDs
    self.allowsOpenAsNewRoom = allowsOpenAsNewRoom
    self.transferSummary = transferSummary
  }
}

public struct ContextNoticeProbe: Equatable, Sendable {
  public var nodeIDs: [CanvasNodeID]
  public var workspaceID: UUID

  public init(nodeIDs: [CanvasNodeID], workspaceID: UUID) {
    self.nodeIDs = nodeIDs
    self.workspaceID = workspaceID
  }
}

/// The workspace a pending delete confirmation acts on, and how much it holds.
public struct WorkspaceDeleteTarget: Equatable, Sendable {
  public var workspaceID: UUID
  public var name: String
    /// Explicit members of the workspace — what the "also delete" option
    /// would remove.
  public var tileCount: Int

  public init(workspaceID: UUID, name: String, tileCount: Int) {
    self.workspaceID = workspaceID
    self.name = name
    self.tileCount = tileCount
  }
}

/// What undo restores: the durable canvas structure. Viewport, selection and
/// focus are deliberately absent — undo moves things back, not the camera.
public struct CanvasMemento: Equatable, Sendable {
  public var nodes: IdentifiedArrayOf<CanvasNode>
  /// Durable workspace identity captured for undo. The compatibility
  /// presentation below is retained only so the current rectangle canvas can
  /// restore its size/layout without making those fields workspace truth.
  public var workspaceDomains: [CanvasWorkspace]
  public var workspaces: [CanvasWorkspacePresentation]
  /// When set, restoring this snapshot also reverses or reapplies a split
  /// into a new room. Tile ids stay, so PTYs do not restart.
  public var split: CanvasSplit?

  public init(
    nodes: IdentifiedArrayOf<CanvasNode>,
    workspaces: [CanvasWorkspacePresentation],
    split: CanvasSplit? = nil
  ) {
    self.nodes = nodes
    self.workspaceDomains = workspaces.map(\.workspace)
    self.workspaces = workspaces
    self.split = split
  }

  public init(
    nodes: IdentifiedArrayOf<CanvasNode>,
    workspaceDomains: [CanvasWorkspace],
    workspacePresentations: [CanvasWorkspacePresentation] = [],
    split: CanvasSplit? = nil
  ) {
    self.nodes = nodes
    self.workspaceDomains = workspaceDomains
    self.workspaces = workspaceDomains.map { workspace in
      let presentation = workspacePresentations.first { $0.id == workspace.id }
      return CanvasWorkspacePresentation(
        workspace: workspace,
        frame: presentation?.frame ?? .zero,
        layout: presentation?.layout ?? .freeform,
        wallpaper: presentation?.wallpaper ?? .none
      )
    }
    self.split = split
  }
}

/// One "Split to New Room" edit: the room that was created and the tiles
/// that left this canvas.
public struct CanvasSplit: Equatable, Sendable {
  public var roomID: UUID
  public var name: String
  public var directoryPath: String?
  public var tileIDs: [UUID]

  public init(roomID: UUID, name: String, directoryPath: String? = nil, tileIDs: [UUID]) {
    self.roomID = roomID
    self.name = name
    self.directoryPath = directoryPath
    self.tileIDs = tileIDs
  }

  public var nodeIDs: [CanvasNodeID] {
    tileIDs.map { CanvasNodeID(rawValue: $0) }
  }

  public func containsTiles(in nodes: IdentifiedArrayOf<CanvasNode>) -> Bool {
    tileIDs.contains { nodes[id: CanvasNodeID(rawValue: $0)] != nil }
  }
}

/// Pre-edit snapshot staged until the full reducer chain finishes.
///
/// Committed only when nodes/workspaces actually change, so a rejected agent
/// command (unknown id, bad digit, no-op) never invents a no-op undo step.
struct PendingUndoCapture: Equatable, Sendable {
  var memento: CanvasMemento
  var deletionToastMessage: String?
}

/// A surface the user just named: a page or another app's window.
public enum BoundSurface: Equatable, Sendable {
  case web(WebAddress)
  case window(WindowStreamBinding)

  public var kind: CanvasNodeKind {
    switch self {
    case .web: .web
    case .window: .windowStream
    }
  }
}

/// The tile a pending window-picker sheet will bind, or a create placement
/// when `nodeID` is nil. `binding` is what the tile currently shows.
public struct WindowPickerTarget: Equatable, Sendable {
  public var nodeID: CanvasNodeID?
  public var placement: CanvasPoint?
  public var binding: WindowStreamBinding?

  public init(
    nodeID: CanvasNodeID? = nil,
    placement: CanvasPoint? = nil,
    binding: WindowStreamBinding? = nil
  ) {
    self.nodeID = nodeID
    self.placement = placement
    self.binding = binding
  }
}

/// The tile a pending URL sheet will rebind, or a create placement when
/// `nodeID` is nil. `address` prefills the field.
public struct WebAddressTarget: Equatable, Sendable {
  public var nodeID: CanvasNodeID?
  public var placement: CanvasPoint?
  public var address: WebAddress?

  public init(
    nodeID: CanvasNodeID? = nil,
    placement: CanvasPoint? = nil,
    address: WebAddress? = nil
  ) {
    self.nodeID = nodeID
    self.placement = placement
    self.address = address
  }
}

/// The workspace a pending rename sheet edits, with what it currently says.
public struct WorkspaceRenameTarget: Equatable, Sendable {
  public var workspaceID: UUID
  public var name: String
  public var summary: String

  public init(workspaceID: UUID, name: String, summary: String) {
    self.workspaceID = workspaceID
    self.name = name
    self.summary = summary
  }
}

/// The tile a pending rename sheet edits, with what its title bar says now.
/// Notes are never a target: a note names itself from its first line, and a
/// written title would be overwritten by the next keystroke.
public struct TileRenameTarget: Equatable, Sendable {
  public var nodeID: CanvasNodeID
  public var title: String

  public init(nodeID: CanvasNodeID, title: String) {
    self.nodeID = nodeID
    self.title = title
  }
}

/// Semantic operations arriving from the MCP surface (`MosaicAgentServer`).
///
/// Ids are chosen by the caller so a tool can name what it created without a
/// round-trip; commands mutate through the same reducer paths user edits use,
/// which is what keeps the app the single writer of canvas state.
///
/// Two shapes appear below, and the difference decides `isUndoableEdit`:
/// a command that *forwards* to an existing action (`.canvas(.nodesMoved)`,
/// `.workspaceDeleteConfirmed`) inherits that action's memento and persistence
/// and is deliberately absent from the undo list, or one edit would push two.
/// A command that mutates here is listed there itself.
public enum AgentCommand: Equatable, Sendable {
  // MARK: Rooms
  case createRoom(
    id: UUID, workspaceID: UUID, name: String, workspaceName: String,
    directoryPath: String?, opens: Bool
  )
  /// `workspaceID` nil opens the room with no active workspace — valid for a
  /// room that only holds free tiles.
  case openRoom(roomID: UUID, workspaceID: UUID?)
  case updateRoom(name: String, directoryPath: String?)
  case pinRoom(roomID: UUID, tint: WorkspaceAccent?)
  case deleteRoom(roomID: UUID)

  // MARK: Workspaces
  case createWorkspace(
    id: UUID, roomID: UUID, name: String, directoryPath: String?, shortcutDigit: Int? = nil
  )
  case updateWorkspace(
    id: UUID, name: String?, summary: String?,
    accent: WorkspaceAccent?,
    shortcutDigit: Int? = nil,
    isFolded: Bool? = nil,
    anchor: CanvasPoint? = nil
  )
  case deleteWorkspace(id: UUID, deleteTiles: Bool)
  case focusWorkspace(workspaceID: UUID)

  // MARK: Tiles
  case createTile(
    id: CanvasNodeID, kind: CanvasNodeKind, workspaceID: UUID?, title: String, content: String
  )
  case updateTile(id: CanvasNodeID, title: String?, content: String?)
  case moveTile(id: CanvasNodeID, frame: CanvasRect?, raise: Bool)
  case deleteTile(id: CanvasNodeID)
  /// Points the user's camera at a tile — the tile-level counterpart of
  /// `focusWorkspace`, so a tool can show what it just wrote.
  case focusTile(id: CanvasNodeID)
  /// Assigns (or, with nil, removes) a tile's ⌘-digit camera shortcut.
  case setTileShortcut(id: CanvasNodeID, digit: Int?)
  /// Shows a terminal tile in its own window (`poppedOut` true) or puts it
  /// back on the canvas. `alwaysOnTop` nil leaves the window level as is.
  case popOutTile(id: CanvasNodeID, poppedOut: Bool, alwaysOnTop: Bool?)

  // MARK: Presentation
  /// What the user is looking at: a tile fullscreen, or (nil) the canvas.
  /// Workspace ids are accepted by the MCP tool as focus/open compatibility.
  case present(FullscreenTarget?)
  case selectTiles(ids: Set<CanvasNodeID>)
  /// Moves the canvas camera. `settled` true (the default for a single cut)
  /// persists the viewport as the room's saved camera; false updates the live
  /// view only — for high-frequency interpolation frames that must not thrash
  /// the database.
  case setCamera(viewport: CanvasViewport, settled: Bool)
  case setBackgroundStyle(CanvasBackgroundStyle)
  case undo
  case redo
  /// Cover the windows with rain until the user unlocks. There is no unlock
  /// command — that stays Touch ID / password.
  case lock
}

/// A terminal tile shown in its own window instead of on the canvas.
/// Runtime-only: not SQLite, not undo; every tile is back on the canvas after
/// a relaunch. The window outlives a room switch.
public struct PoppedOutTile: Equatable, Sendable {
  public var isAlwaysOnTop: Bool

  public init(isAlwaysOnTop: Bool = false) {
    self.isAlwaysOnTop = isAlwaysOnTop
  }
}

/// "Show me this tile" for a tile in its own window: the root raises the
/// window and consumes the request by revision.
public struct PopOutFocusRequest: Equatable, Sendable {
  public var tileID: CanvasNodeID
  public var revision: Int
}

/// What an agent can put on screen fullscreen.
public enum FullscreenTarget: Equatable, Sendable {
  case tile(CanvasNodeID)
  case workspace(UUID)
}

/// Where a workspace-activation came from, which decides whether the camera
/// moves. The sidebar is *navigation* — jump to the workspace and fit it. A
/// click on the canvas is *use* — the workspace is already under the cursor,
/// and yanking the viewport out from under a click would read as a glitch.
public enum WorkspaceSelectionSource: Equatable, Sendable {
  case sidebar
  case canvas
}

/// The transient "Deleted … — Undo" card shown after a destructive edit.
/// Runtime-only; the view layer times out its dismissal.
public struct UndoToast: Equatable, Sendable {
  public var message: String
  /// Bumped on every deletion, so two deletions with identical wording still
  /// read as a fresh card — the dismissal timer restarts.
  public var revision: Int

  public init(message: String, revision: Int = 1) {
    self.message = message
    self.revision = revision
  }
}

/// Prefill for the room settings sheet — the canvas pill and the sidebar's
/// "Room Settings" row both open the same editor, so the target is always
/// explicit rather than implied by "whatever is active".
public struct RoomSettingsTarget: Equatable, Sendable {
  public var roomID: UUID
  public var name: String
  public var directoryPath: String?
  public var isLobby: Bool

  public init(
    roomID: UUID,
    name: String,
    directoryPath: String?,
    isLobby: Bool = false
  ) {
    self.roomID = roomID
    self.name = name
    self.directoryPath = directoryPath
    self.isLobby = isLobby
  }
}

/// Where a ⌘N / File ▸ New pick will land once a row is chosen.
public struct NewItemSheetTarget: Equatable, Sendable {
  public var placement: CanvasPoint

  public init(placement: CanvasPoint) {
    self.placement = placement
  }
}

/// Prefill for the close-room confirmation: name and sizes for the copy.
public struct RoomCloseTarget: Equatable, Sendable {
  public var roomID: UUID
  public var name: String
  public var workspaceCount: Int
  public var tileCount: Int

  public init(roomID: UUID, name: String, workspaceCount: Int, tileCount: Int) {
    self.roomID = roomID
    self.name = name
    self.workspaceCount = workspaceCount
    self.tileCount = tileCount
  }
}

/// A revisioned, runtime-only camera request emitted by the canonical
/// workspace navigation path. AppFeature owns intent; AppKit supplies the live
/// viewport and view size when consuming it.
public struct WorkspaceCameraRequest: Equatable, Sendable {
  public enum Target: Equatable, Sendable {
    case fitWorkspace(CanvasRect)
    case revealMember(CanvasRect, insetPoints: Double)
  }

  public var revision: Int
  public var target: Target

  public init(revision: Int, target: Target) {
    self.revision = revision
    self.target = target
  }
}

/// Cross-room workspace navigation is continued only after the destination
/// room snapshot has replaced the canvas. Runtime-only by design.
struct PendingWorkspaceFocus: Equatable, Sendable {
  var roomID: UUID
  var workspaceID: UUID
}

@Reducer
public struct AppFeature {
  @ObservableState
  public struct State: Equatable {
    public enum Phase: Equatable {
      case launching
      case ready
    }

    public var phase: Phase
    public var canvas: CanvasFeature.State
    public var tint: MosaicRGBA
    /// Room → Workspace → Tile
    public var roomID: UUID?
    /// Name of the loaded room, shown on the canvas's room pill.
    public var roomName: String?
    public var isLobby: Bool
    public var activeWorkspaceID: UUID?
    /// Logical workspace expansion. Presentation may temporarily collapse at
    /// the existing thumbnail tier without rewriting this value.
    public var expandedWorkspaceID: UUID?
    /// Per-member exceptions to durable fold. Runtime-only and room-scoped.
    public var revealedWorkspaceMemberIDs: Set<CanvasNodeID>
    /// One-shot camera intent consumed by the mounted AppKit canvas.
    public var workspaceCameraRequest: WorkspaceCameraRequest?
    var workspaceCameraRevision: Int
    var pendingWorkspaceFocus: PendingWorkspaceFocus?
    /// Project folder of the active workspace. Terminal tiles start here.
    public var activeWorkspaceDirectory: String?
    /// Project folder of the room. Tiles outside every region inherit it.
    public var roomDirectory: String?
    /// Apple Music catalog binding for the app. Playback is a session.
    public var soundtrack: RoomSoundtrack?
    /// The sidebar tree. Tiles are counted here, never listed.
    public var outline: [RoomOutline]
    /// Non-nil while the new-workspace sheet is up; carries the target room.
    public var workspaceEditor: WorkspaceEditorTarget?
    /// Worktree create failure shown on the still-open workspace sheet.
    public var workspaceEditorError: String?
    /// Non-nil while the rename-workspace sheet is up.
    public var workspaceRename: WorkspaceRenameTarget?
    /// Non-nil while the rename-tile sheet is up.
    public var tileRename: TileRenameTarget?
    /// Non-nil while the delete-workspace confirmation is up.
    public var workspaceDelete: WorkspaceDeleteTarget?
    /// Non-nil while the window picker is up. `nodeID` is the tile to rebind,
    /// or nil when the picker is creating a tile.
    public var windowPicker: WindowPickerTarget?
    /// Non-nil while the URL sheet is up. Same `nodeID` rule as the picker.
    public var webAddressSheet: WebAddressTarget?
    /// Non-nil while the ⌘N / File ▸ New sheet is up.
    public var newItemSheet: NewItemSheetTarget?
    public var agentIdentityPlacement: CanvasPoint?
    public var tileProfileTarget: CanvasNodeID?
    /// Non-nil while the Worktree… sheet is up.
    public var worktreeSheet: WorktreeSheetTarget?
    /// Worktree create failure shown on the still-open tile sheet.
    public var worktreeSheetError: String?
    /// True while the new-room sheet is up.
    public var isRoomEditorPresented: Bool
    /// Tiles waiting to follow the new-room sheet into a split. Empty when
    /// the sheet is an ordinary New Room.
    public var pendingGraduateTileIDs: [CanvasNodeID]
    /// Worktree (or other) create failure shown on the still-open room sheet.
    public var roomEditorError: String?
    /// True while the soundtrack picker is up.
    public var isSoundtrackPickerPresented: Bool
    /// Non-nil while the room-settings sheet is up.
    public var roomSettings: RoomSettingsTarget?
    /// Non-nil while the close-room confirmation is up.
    public var roomClose: RoomCloseTarget?
    /// Undo history of the canvas structure, newest last. `redoStack` holds
    /// what undo stepped back over; any fresh edit clears it.
    public var undoStack: [CanvasMemento]
    public var redoStack: [CanvasMemento]
    /// Terminal tiles shown in their own window. Survives room switches; the
    /// loaded canvas gets a mirror in `canvas.poppedOutTileIDs`.
    public var poppedOutTiles: [CanvasNodeID: PoppedOutTile] = [:]
    /// Maximize, ⌘-digit, Jump, focus and present on a popped-out tile raise
    /// its window instead.
    public var popOutFocusRequest: PopOutFocusRequest?
    var popOutFocusRevision = 0
    /// Non-nil while the post-deletion undo card is up.
    public var undoToast: UndoToast?
    /// Membership connect that may need a live-session directory toast.
    public var pendingContextNoticeProbe: ContextNoticeProbe?
    /// Active directory-mismatch toast payload for the root to present.
    public var contextNotice: WorkspaceContextNotice?
    public var workspaceRoomMoveFailure: WorkspaceRoomMoveError?
    /// Pre-edit snapshot for the action currently running the reducer chain.
    /// Staged before child reducers; committed only if structure changed.
    var pendingUndoCapture: PendingUndoCapture?
    /// Sidebar picked a free tile in another room. Applied when that room's
    /// canvas lands, so the highlight does not fall back to the room header.
    var pendingSidebarFocusTileID: CanvasNodeID?
    /// App-level lock overlay. Local, not canvas state.
    public var isAppLocked: Bool
    public var lockVisual: LockVisual
    /// Per-room focus stacks. Runtime only — a relaunch is empty.
    public var focusMRU: TileFocusMRU
    /// In-flight ⌥Tab walk. Nil when the HUD is down.
    public var focusWalk: TileFocusWalk?
    /// In-flight room overview. Nil when looking at the canvas normally.
    public var overview: TileOverview?
    /// Jump palette overlay. Runtime only — not persisted, not undoable.
    public var isJumpPalettePresented: Bool
    /// After a palette pick in another room, maximize once that canvas lands.
    var pendingPaletteMaximize: Bool
    /// File the user just pointed at in Files or Git. Runtime only.
    public var pathFocus: RoomPathFocus?
    public var tasks: [MosaicTask]
    public var taskStart: TaskStartTarget?
    public var taskError: String?
    var taskStartRequestID: UUID?
    var pendingTaskOwner: CanvasNodeID?
    var pendingTaskStart: TaskStartTarget?
    var pendingTaskRoomID: UUID?
    var pendingTaskRequestID: UUID?
    var pendingTaskOriginalOwner: CanvasNode?
    var newTaskSessionOwner: CanvasNodeID?
    public var taskLaunchRequested: UUID?
    var completedTaskReviewTileIDs: Set<CanvasNodeID> = []
    var taskReviewReceipts: [UUID: String] = [:]

    public init(
      phase: Phase = .launching,
      canvas: CanvasFeature.State = CanvasFeature.State(),
      tint: MosaicRGBA = MosaicBrand.tint,
      roomID: UUID? = nil,
      roomName: String? = nil,
      isLobby: Bool = false,
      activeWorkspaceID: UUID? = nil,
      activeWorkspaceDirectory: String? = nil,
      roomDirectory: String? = nil,
      soundtrack: RoomSoundtrack? = nil,
      outline: [RoomOutline] = [],
      workspaceEditor: WorkspaceEditorTarget? = nil,
      workspaceEditorError: String? = nil,
      workspaceRename: WorkspaceRenameTarget? = nil,
      tileRename: TileRenameTarget? = nil,
      workspaceDelete: WorkspaceDeleteTarget? = nil,
      windowPicker: WindowPickerTarget? = nil,
      webAddressSheet: WebAddressTarget? = nil,
      newItemSheet: NewItemSheetTarget? = nil,
      worktreeSheet: WorktreeSheetTarget? = nil,
      worktreeSheetError: String? = nil,
      isRoomEditorPresented: Bool = false,
      pendingGraduateTileIDs: [CanvasNodeID] = [],
      roomEditorError: String? = nil,
      isSoundtrackPickerPresented: Bool = false,
      roomSettings: RoomSettingsTarget? = nil,
      roomClose: RoomCloseTarget? = nil,
      undoStack: [CanvasMemento] = [],
      redoStack: [CanvasMemento] = [],
      undoToast: UndoToast? = nil,
      pendingContextNoticeProbe: ContextNoticeProbe? = nil,
      contextNotice: WorkspaceContextNotice? = nil,
      isAppLocked: Bool = false,
      lockVisual: LockVisual = .digitalRain,
      focusMRU: TileFocusMRU = TileFocusMRU(),
      focusWalk: TileFocusWalk? = nil,
      overview: TileOverview? = nil,
      isJumpPalettePresented: Bool = false,
      pathFocus: RoomPathFocus? = nil,
      expandedWorkspaceID: UUID? = nil,
      revealedWorkspaceMemberIDs: Set<CanvasNodeID> = [],
      workspaceCameraRequest: WorkspaceCameraRequest? = nil,
      tasks: [MosaicTask] = [],
      taskStart: TaskStartTarget? = nil,
      taskError: String? = nil
    ) {
      self.phase = phase
      self.canvas = canvas
      self.tint = tint
      self.roomID = roomID
      self.roomName = roomName
      self.isLobby = isLobby
      self.activeWorkspaceID = activeWorkspaceID
      self.expandedWorkspaceID = expandedWorkspaceID
      self.revealedWorkspaceMemberIDs = revealedWorkspaceMemberIDs
      self.workspaceCameraRequest = workspaceCameraRequest
      self.workspaceCameraRevision = workspaceCameraRequest?.revision ?? 0
      self.pendingWorkspaceFocus = nil
      self.activeWorkspaceDirectory = activeWorkspaceDirectory
      self.roomDirectory = roomDirectory
      self.soundtrack = soundtrack
      self.outline = outline
      self.workspaceEditor = workspaceEditor
      self.workspaceEditorError = workspaceEditorError
      self.workspaceRename = workspaceRename
      self.tileRename = tileRename
      self.workspaceDelete = workspaceDelete
      self.windowPicker = windowPicker
      self.webAddressSheet = webAddressSheet
      self.newItemSheet = newItemSheet
      self.worktreeSheet = worktreeSheet
      self.worktreeSheetError = worktreeSheetError
      self.isRoomEditorPresented = isRoomEditorPresented
      self.pendingGraduateTileIDs = pendingGraduateTileIDs
      self.roomEditorError = roomEditorError
      self.isSoundtrackPickerPresented = isSoundtrackPickerPresented
      self.roomSettings = roomSettings
      self.roomClose = roomClose
      self.undoStack = undoStack
      self.redoStack = redoStack
      self.undoToast = undoToast
      self.pendingContextNoticeProbe = pendingContextNoticeProbe
      self.contextNotice = contextNotice
      self.pendingUndoCapture = nil
      self.isAppLocked = isAppLocked
      self.lockVisual = lockVisual
      self.focusMRU = focusMRU
      self.focusWalk = focusWalk
      self.overview = overview
      self.isJumpPalettePresented = isJumpPalettePresented
      self.pendingPaletteMaximize = false
      self.pathFocus = pathFocus
      self.tasks = tasks
      self.canvas.taskSessionTileIDs = Set(tasks.map(\.sessionTileID))
      self.taskStart = taskStart
      self.taskError = taskError
    }

    /// Any store-owned modal is up. Wallpaper is presented locally and is
    /// checked at the view layer.
    public var isModalSheetPresented: Bool {
      workspaceEditor != nil
        || workspaceRename != nil
        || tileRename != nil
        || workspaceDelete != nil
        || windowPicker != nil
        || webAddressSheet != nil
        || taskStart != nil
        || newItemSheet != nil
        || agentIdentityPlacement != nil
        || tileProfileTarget != nil
        || worktreeSheet != nil
        || roomSettings != nil
        || roomClose != nil
        || isSoundtrackPickerPresented
        || isRoomEditorPresented
        || isJumpPalettePresented
    }

    /// Live tile counts for the room on screen, so badges track membership
    /// edits without a database round-trip. Only the loaded room can be counted
    /// this way; other rooms keep their stored count.
    /// Free-tile row order is independent of canvas draw order: raising a tile
    /// on click must not reshuffle the sidebar.
    public var outlineWithLiveCounts: [RoomOutline] {
      guard let roomID else { return outline }
      let workspaceIDs = Set(canvas.workspaces.map(\.id))
      var counts: [UUID: Int] = [:]
      var freeByID: [UUID: FreeTileOutline] = [:]
      for node in canvas.nodes {
        if let workspaceID = node.workspaceID, workspaceIDs.contains(workspaceID) {
          counts[workspaceID, default: 0] += 1
        } else {
          freeByID[node.id.rawValue] = FreeTileOutline(
            id: node.id.rawValue,
            title: node.title,
            kind: node.kind
          )
        }
      }
      return outline.map { room in
        guard room.id == roomID else { return room }
        var room = room
        room.workspaces = room.workspaces.map { workspace in
          var workspace = workspace
          workspace.tileCount = counts[workspace.id] ?? 0
          if let folded = canvas.workspaceDomains.first(where: { $0.id == workspace.id })?.isFolded {
            workspace.isFolded = folded
          }
          return workspace
        }
        var free: [FreeTileOutline] = []
        var remaining = freeByID
        for prior in room.freeTiles {
          if let current = remaining.removeValue(forKey: prior.id) {
            free.append(current)
          }
        }
        free.append(
          contentsOf: remaining.values.sorted { $0.id.uuidString < $1.id.uuidString }
        )
        room.freeTiles = free
        return room
      }
    }

    /// Steps the canvas structure to a remembered state, pruning runtime
    /// references (selection, focus, presentation) that no longer resolve.
    public mutating func restore(_ memento: CanvasMemento) {
      let currentFold = Dictionary(
        uniqueKeysWithValues: canvas.workspaceDomains.map { ($0.id, $0.isFolded) }
      )
      let taskOwners = Set(tasks.map(\.sessionTileID) + [pendingTaskOwner].compactMap { $0 })
      let currentOwners = Dictionary(uniqueKeysWithValues: canvas.nodes.compactMap { node in
        taskOwners.contains(node.id) ? (node.id, node.agentConfiguration) : nil
      })
      canvas.nodes = memento.nodes
      let completedReviews = completedTaskReviewTileIDs
      canvas.nodes.removeAll { completedReviews.contains($0.id) }
      for id in taskOwners {
        guard var owner = canvas.nodes[id: id],
          var configuration = currentOwners[id] ?? owner.agentConfiguration
        else { continue }
        configuration.requiresExplicitResume = true
        if owner.profile != nil { configuration.profile = nil }
        owner.kind = .agent
        owner.content = configuration.contentValue
        canvas.nodes[id: id] = owner
      }
      var restoredWorkspaces = memento.workspaces
      for index in restoredWorkspaces.indices {
        if let isFolded = currentFold[restoredWorkspaces[index].id] {
          restoredWorkspaces[index].isFolded = isFolded
        }
      }
      canvas.workspaces = restoredWorkspaces
      if let roomID,
        let roomIndex = outline.firstIndex(where: { $0.id == roomID })
      {
        let memberCounts = Dictionary(
          grouping: memento.nodes.compactMap(\.workspaceID),
          by: { $0 }
        ).mapValues(\.count)
        outline[roomIndex].workspaces = restoredWorkspaces.map { presentation in
          let workspace = presentation.workspace
          return WorkspaceOutline(
            id: workspace.id,
            roomID: roomID,
            name: workspace.name,
            summary: workspace.summary,
            directoryPath: workspace.directoryPath,
            anchor: workspace.anchor,
            shortcutDigit: workspace.shortcutDigit,
            isFolded: workspace.isFolded,
            tileCount: memberCounts[workspace.id] ?? 0,
            accent: workspace.accent
          )
        }
      }
      canvas.selection = canvas.selection.filter { canvas.nodes[id: $0] != nil }
      if let focused = canvas.focusedNodeID, canvas.nodes[id: focused] == nil {
        canvas.focusedNodeID = nil
      }
      if let maximized = canvas.maximizedNodeID, canvas.nodes[id: maximized] == nil {
        canvas.maximizedNodeID = nil
      }
      if let immersion = canvas.taskImmersion {
        if canvas.nodes[id: immersion.sessionTileID] == nil {
          canvas.exitTaskImmersion(restoringOrigin: true)
        } else if let review = immersion.reviewTileID, canvas.nodes[id: review] == nil {
          canvas.showTaskSurface(nil)
        }
      }
      if let maximizedRegion = canvas.maximizedRegionID,
        !memento.workspaces.contains(where: {
          $0.id == maximizedRegion && $0.frame.width > 0 && $0.frame.height > 0
        })
      {
        canvas.maximizedRegionID = nil
      }
      if let active = activeWorkspaceID,
        !memento.workspaces.contains(where: { $0.id == active })
      {
        activeWorkspaceID = nil
        activeWorkspaceDirectory = nil
      }
      if let expandedWorkspaceID,
        !restoredWorkspaces.contains(where: { $0.id == expandedWorkspaceID })
      {
        self.expandedWorkspaceID = nil
      }
      let nodeIDs = Set(memento.nodes.map(\.id))
      revealedWorkspaceMemberIDs.formIntersection(nodeIDs)
    }

    mutating func issueWorkspaceCameraRequest(_ target: WorkspaceCameraRequest.Target) {
      workspaceCameraRevision &+= 1
      workspaceCameraRequest = WorkspaceCameraRequest(
        revision: workspaceCameraRevision,
        target: target
      )
    }
  }

  public enum Action {
    case viewAppeared
    case roomLoaded(RoomSnapshot)
    case tasksLoaded([MosaicTask])
    case taskImmersionRequested(ownerID: CanvasNodeID, viewport: CanvasViewport)
    /// Open in New Window: the tile's terminal moves into its own window.
    case tilePopOutRequested(CanvasNodeID)
    /// The window closed, or Return to Canvas: the terminal goes back.
    case tilePopInRequested(CanvasNodeID)
    case tilePopOutAlwaysOnTopChanged(CanvasNodeID, Bool)
    case popOutFocusRequestConsumed(revision: Int)
    case taskReviewDelivered(TaskReviewCompletion)
    /// Runtime-only status line for a Prime review; never removes a review tile.
    case taskPrimeReviewReceipt(taskID: UUID, summary: String)
    case taskStartRequested(CanvasNodeID)
    case taskStartAtPointRequested(CanvasPoint, viewport: CanvasViewport)
    case taskStartCancelled
    case taskPiSubmitted(title: String, goal: String, workingDirectory: String)
    case taskCodexSubmitted(title: String, goal: String, workingDirectory: String)
    case taskGrokSubmitted(title: String, goal: String, workingDirectory: String)
    case taskClaudeSubmitted(title: String, goal: String, workingDirectory: String)
    case taskKiroSubmitted(title: String, goal: String, workingDirectory: String)
    case taskGenericSubmitted(title: String, goal: String, workingDirectory: String, command: String)
    case taskLaunchConsumed
    case taskSessionConfirmed(ownerID: CanvasNodeID, configuration: AgentTileConfiguration)
    case taskSubmitted(
      title: String, goal: String, sessionTileID: CanvasNodeID,
      displayedConfiguration: AgentTileConfiguration? = nil
    )
    case taskCreated(MosaicTask, AgentTileConfiguration)
    case taskFailed(String, ownerID: CanvasNodeID, configuration: AgentTileConfiguration)
    case taskCreationCleanedUp(UUID)
    /// Continue in Task could not resume with the bridge: delete the Task it
    /// just created and put the owner back to `restored`.
    case taskContinueRolledBack(MosaicTask, restored: CanvasNode)
    case taskReviewReceived(id: CanvasNodeID, taskID: UUID)
    case explanationOpened(id: CanvasNodeID, taskID: UUID, url: String, title: String)
    case roomLoadFailed
    case soundtrackLoaded(RoomSoundtrack?)
    case outlineLoaded([RoomOutline])
    case tintChanged(MosaicRGBA)
    case persistContentDebounced
    /// Mirrors the current renderer rollout mode from the mounted canvas.
    /// Consume only the matching one-shot camera revision.
    case workspaceCameraRequestConsumed(revision: Int)
    /// Esc owned by hub navigation: collapse presentation, keep active/fold.
    case workspaceFocusExited
    /// A workspace became the active one — from the sidebar (navigate + fit
    /// the camera) or from a click on its canvas region (no camera move).
    /// `workspaceID` nil focuses the room without an active workspace (free
    /// tiles only, or an explicit deselect of the region highlight).
    case workspaceSelected(roomID: UUID, workspaceID: UUID?, source: WorkspaceSelectionSource)
    /// Explicit navigation from a Hub double-click or Return, separate from selection.
    case workspaceHubNavigationRequested(workspaceID: UUID)
    /// One finite mouse-up from a controller-local hub drag.
    case workspaceHubMoveCommitted(
      workspaceID: UUID,
      anchor: CanvasPoint,
      memberFrameUpdates: [CanvasNodeFrameUpdate] = []
    )
    /// Durable, non-undoable fold preference. Nil means the active workspace.
    case workspaceFoldToggleRequested(workspaceID: UUID? = nil)
    /// Idempotent reveal used by direct navigation into a folded workspace.
    case workspaceMemberRevealEnsured(workspaceID: UUID, nodeID: CanvasNodeID)
    /// Folded chip click: reveal an unrevealed member or safely re-hide it.
    case workspaceMemberRevealToggled(workspaceID: UUID, nodeID: CanvasNodeID)
    /// Shared port/chip/signpost/Tab navigation route.
    case workspaceMemberNavigationRequested(workspaceID: UUID, nodeID: CanvasNodeID)
    case inspectorAddTileTapped(workspaceID: UUID, kind: CanvasNodeKind, agent: AgentTool? = nil)
    case workspaceWireCreateTileTapped(workspaceID: UUID, kind: CanvasNodeKind, agent: AgentTool?, point: CanvasPoint)
    /// Circle wire released on a free tile: it joins the workspace in place.
    case workspaceWireConnectTileTapped(workspaceID: UUID, nodeID: CanvasNodeID)
    case workspaceHubDropConnectTapped(
      workspaceID: UUID, nodeIDs: [CanvasNodeID], frameUpdates: [CanvasNodeFrameUpdate]
    )
    case workspaceFocusAbandoned
    /// A free tile picked in the sidebar: point the camera at it and fit it,
    /// the same move picking a workspace makes.
    case tileSelected(roomID: UUID, tileID: CanvasNodeID)
    case sidebarTileFocusAbandoned
    /// A click on open canvas, outside every region: no workspace is active.
    case workspaceDeselected
    /// Canonical atomic membership update. Workspace membership is an app-level
    /// fact shared by the canvas, sidebar, and agent surfaces; CanvasFeature
    /// only owns presentation geometry and never exposes a second mutator.
    case setWorkspaceMembership(
      nodeIDs: [CanvasNodeID],
      workspaceID: UUID?,
      frameUpdates: [CanvasNodeFrameUpdate] = [],
      workspaceUpdates: [CanvasWorkspacePresentation]? = nil
    )
    /// Assigns a workspace-local ⌘⇧-digit shortcut, independent from tile
    /// shortcuts. Nil clears it.
    case setWorkspaceShortcut(workspaceID: UUID, digit: Int?)
    case workspaceActivated(RoomSnapshot)
    case createRoomTapped
    /// Selection context menu: open the new-room sheet, then move these tiles.
    case graduateSplitTapped(tileIDs: [CanvasNodeID])
    /// Selection context menu: wrap the selected tiles in a workspace region.
    case encloseSelectionAsWorkspace
    case tilesGraduated(outline: [RoomOutline], split: CanvasSplit)
    /// Redo of a split: the room is already recreated; apply the post-split canvas.
    case graduateHistoryApplied(CanvasMemento, outline: [RoomOutline])
    /// File ▸ New / ⌘N: the same create list as the right-click menu.
    case newItemTapped(at: CanvasPoint)
    case newItemSheetCancelled
    case agentIdentityRequested(at: CanvasPoint)
    case agentIdentityCancelled
    case tileProfileRequested(CanvasNodeID)
    case tileProfileSubmitted(AgentProfile?)
    case primeSessionBindRequested(CanvasNodeID, PrimeSessionDiscovery.ListedSession)
    case primeSessionCleared(CanvasNodeID)
    /// Opens the new-workspace sheet. A non-nil frame comes from a ⌘-drag
    /// marquee and pins where the region will sit.
    case createWorkspaceTapped(roomID: UUID, frame: CanvasRect?)
    case workspaceEditorSubmitted(WorkspaceDraft)
    case workspaceEditorCancelled
    /// Worktree path resolved; place area or room and dismiss the sheet.
    case workspaceEditorWorktreeReady(
      name: String, directoryPath: String, opensAsNewRoom: Bool
    )
    case workspaceEditorFailed(String)
    case workspaceEditorErrorConsumed
    /// Opens the rename sheet for a workspace, prefilled from the canvas state.
    case renameWorkspaceTapped(workspaceID: UUID)
    case workspaceRenameSubmitted(name: String, summary: String)
    case workspaceRenameCancelled
    /// "Rename tile…" in a tile's gear menu or the sidebar's tile row.
    case renameTileTapped(CanvasNodeID)
    case tileRenameSubmitted(title: String)
    case tileRenameCancelled
    /// Apply / Clear in a files tile's configuration card — durable tile
    /// state, stepped over by ⌘Z like the web homepage.
    case filesConfigurationSubmitted(
      nodeID: CanvasNodeID, configuration: FilesTileConfiguration
    )
    case gitFollowContainer(CanvasNodeID)
    case gitMoveIntoWorkspace(nodeID: CanvasNodeID, workspaceID: UUID)
    case gitBindContainerSubmitted(nodeID: CanvasNodeID, directoryPath: String)
    /// The close button on a region: opens the delete confirmation.
    case closeWorkspaceTapped(workspaceID: UUID)
    /// Confirmed deletion; `deleteTiles` decides what happens to the tiles
    /// that were inside.
    case workspaceDeleteConfirmed(deleteTiles: Bool)
    case workspaceDeleteCancelled
    /// Gear / sidebar: carry tiles or a workspace onto another room's canvas.
    case moveTilesToRoom(tileIDs: [CanvasNodeID], destinationRoomID: UUID)
    case moveWorkspaceToRoom(workspaceID: UUID, destinationRoomID: UUID)
    case movedToRoom([RoomOutline])
    case workspaceRoomMoveFailed(WorkspaceRoomMoveError)
    case workspaceRoomMoveFailureConsumed(WorkspaceRoomMoveError)
    /// A window-stream tile asking which window to show — its centre button,
    /// or "Change window…" in its settings menu.
    case windowPickerRequested(CanvasNodeID)
    /// A window was picked. The binding is durable tile state; actually opening
    /// the stream is the view layer's job, since the window id it needs is a
    /// runtime handle that never enters the store.
    case windowPickerSubmitted(nodeID: CanvasNodeID, binding: WindowStreamBinding)
    case windowPickerCancelled
    /// Create-menu Web… / Window…: present the sheet before a tile exists.
    case bindSurfaceRequested(kind: CanvasNodeKind, at: CanvasPoint?)
    /// One-shot create of a web or window tile that already carries its binding.
    case createBoundSurface(
      id: CanvasNodeID,
      surface: BoundSurface,
      at: CanvasPoint?,
      workspaceID: UUID?,
      title: String
    )
    /// A browser page (or several) dropped on the canvas. One undo step.
    case pagesDropped(addresses: [WebAddress], at: CanvasPoint)
    case webAddressSheetCancelled
    /// Create-menu Worktree…: present the sheet before any tile exists.
    case worktreeRequested(at: CanvasPoint)
    case worktreeSheetSubmitted(WorktreeDraft)
    case worktreeSheetCancelled
    /// Checkout exists; open the worktree cluster and dismiss.
    case worktreeReady(path: String, name: String, at: CanvasPoint, agent: AgentTool?)
    case worktreeFailed(String)
    case worktreeErrorConsumed
    case canvasFilesDropped(files: [DroppedFile], at: CanvasPoint, optionHeld: Bool)
    case folderHubDropped(path: String, title: String, at: CanvasPoint)
    case contextNoticeProbeConsumed
    case contextNoticePresented(WorkspaceContextNotice)
    case contextNoticeConsumed
    case contextNoticeActionTapped
    /// "Disconnect" in a window-stream tile's settings menu: forget the window
    /// and go back to offering the picker.
    case windowStreamUnbound(CanvasNodeID)
    /// Address-bar Return (or agent) setting a web tile's homepage. Distinct
    /// from following a link: only this rewrites durable tile state and is
    /// stepped over by ⌘Z.
    case webAddressSubmitted(nodeID: CanvasNodeID, address: WebAddress)
    /// Opens room settings for a specific room — canvas pill or sidebar.
    case roomSettingsTapped(roomID: UUID)
    case roomSettingsSubmitted(name: String, directoryPath: String?)
    case roomSettingsCancelled
    case soundtrackPickerTapped
    case soundtrackPickerDismissed
    case soundtrackSet(RoomSoundtrack?)
    case roomPinChanged(roomID: UUID, tint: WorkspaceAccent?)
    case closeRoomTapped(roomID: UUID)
    case roomCloseConfirmed
    case roomCloseCancelled
    /// Chrome house / View ▸ Go to Lobby. No-op when already there.
    case goHomeTapped
    /// ⌘Z / ⇧⌘Z on the canvas: step the durable structure back or forward.
    case undoRequested
    case redoRequested
    /// The undo card timed out or was clicked away without undoing.
    case undoToastDismissed
    case roomEditorSubmitted(RoomDraft)
    case roomEditorCancelled
    /// Worktree path resolved; room can be created and the sheet dismissed.
    case roomEditorWorktreeReady(name: String, directoryPath: String)
    /// Worktree create failed; sheet stays open with the message.
    case roomEditorFailed(String)
    /// Root delivered `roomEditorError` to the sheet — clear so observe does not loop.
    case roomEditorErrorConsumed
    /// A semantic command from the MCP surface.
    case agent(AgentCommand)
    case canvas(CanvasFeature.Action)
    case lockMosaic(LockVisual = .digitalRain)
    case unlockMosaic
    case mru(MRUAction)
    case overview(OverviewAction)
    case jumpPalette(JumpPaletteAction)
    case pathFocusSet(path: String, source: CanvasNodeID)
    case prepareForTermination
  }

  public enum CancelID: Hashable, Sendable {
    case persistCanvas
    case persistContent
  }

  /// What a tile's text column is allowed to hold, by kind.
  ///
  /// A note's body is free text. An agent tile's is not a body at all — it
  /// names the CLI the tile enters (and, when Mosaic did not choose the
  /// session id, that id). A web tile's names the page it opens, so anything
  /// that is not a known tool, a session binding, or an http(s) address is
  /// dropped rather than stored as something nobody vetted. Particle rain
  /// stores its weather. Every other kind is a window onto something outside
  /// the tile and carries nothing.
  static func storedContent(for kind: CanvasNodeKind, _ content: String) -> String {
    switch kind {
    case .note, .sticky, .text: content
    case .agent: AgentTileConfiguration.parse(content: content)?.contentValue ?? ""
    case .web: WebAddress(content)?.contentValue ?? ""
    // Normalized: garbage decodes to the default configuration, which
    // collapses back to empty content.
    case .files: FilesTileConfiguration.parse(content: content).contentValue
    case .git: GitTileConfiguration.parse(content: content).contentValue
    case .drops: RainTileConfiguration.parse(content: content).contentValue
    default: ""
    }
  }

  /// Default size of a freshly placed workspace region.
  static let newRegionSize = CanvasSize(width: 640, height: 420)

  static func newRegionFrame(centeredOn center: CanvasPoint) -> CanvasRect {
    CanvasRect(
      x: center.x - newRegionSize.width / 2,
      y: center.y - newRegionSize.height / 2,
      width: newRegionSize.width,
      height: newRegionSize.height
    )
  }

  /// First spot near `center` that overlaps nothing, searched outward in a
  /// square spiral. Dropping a region on top of existing work would bury it.
  static func freeRegionFrame(
    near center: CanvasPoint,
    avoiding occupied: [CanvasRect],
    margin: Double = 40
  ) -> CanvasRect {
    CanvasFeature.freeFrame(size: newRegionSize, near: center, avoiding: occupied, margin: margin)
  }

  /// Typing shouldn't hit SQLite on every keystroke.
  static let contentPersistDebounce: Duration = .milliseconds(600)

  /// History depth. Beyond this the oldest edit falls off.
  static let undoLimit = 50

  /// The actions that *edit* the durable canvas structure — what undo can
  /// step back over. Loads and refreshes (`regionsLoaded`, `roomLoaded`) are
  /// deliberately absent: they replace state wholesale and belong to no edit.
  static func isUndoableEdit(_ action: Action) -> Bool {
    switch action {
    case .canvas(.createTile),
      .inspectorAddTileTapped,
      .workspaceWireCreateTileTapped,
      .workspaceWireConnectTileTapped,
      .workspaceHubDropConnectTapped,
      .canvas(.cloneTile),
      .canvas(.filesDropped),
      .canvas(.deleteSelection),
      .canvas(.closeNode),
      .canvas(.nodesMoved),
      .canvas(.moveToOpenSpace),
      .canvas(.nodesReordered),
      .canvas(.regionsChanged),
      .canvas(.regionLayoutChanged),
      .canvas(.regionAccentChanged),
      .canvas(.regionWallpaperChanged),
      .canvas(.setTileShortcut),
      .canvas(.stickyColorChanged),
      .setWorkspaceMembership,
      .setWorkspaceShortcut,
      .workspaceHubMoveCommitted,
      .filesConfigurationSubmitted,
      .gitFollowContainer,
      .gitMoveIntoWorkspace,
      .gitBindContainerSubmitted,
      .workspaceRenameSubmitted,
      .tileRenameSubmitted,
      .tileProfileSubmitted,
      .primeSessionBindRequested,
      .primeSessionCleared,
      .workspaceDeleteConfirmed,
      .tilesGraduated,
      .windowPickerSubmitted,
      .windowStreamUnbound,
      .webAddressSubmitted,
      .createBoundSurface,
      .pagesDropped,
      .workspaceEditorSubmitted,
      .encloseSelectionAsWorkspace,
      .workspaceEditorWorktreeReady,
      .worktreeReady,
      .folderHubDropped,
      .agent(.createTile),
      .agent(.updateTile),
      .agent(.setTileShortcut):
      return true
    default:
      return false
    }
  }

  /// What the undo card should say for a deletion, or nil when the action
  /// deletes nothing. Read *before* the canvas child reducer runs.
  // TODO: localize once a String Catalog is in place.
  static func deletionToastMessage(for action: Action, state: State) -> String? {
    switch action {
    case .canvas(.deleteSelection):
      let doomed = state.canvas.nodes.filter { state.canvas.selection.contains($0.id) }
      guard let first = doomed.first else { return nil }
      return doomed.count == 1
        ? "Deleted “\(displayTitle(of: first))”"
        : "Deleted \(doomed.count) tiles"
    case let .canvas(.closeNode(id)):
      guard let node = state.canvas.nodes[id: id] else { return nil }
      return "Deleted “\(displayTitle(of: node))”"
    case .workspaceDeleteConfirmed:
      guard let target = state.workspaceDelete else { return nil }
      let name = target.name.isEmpty ? "Untitled Workspace" : target.name
      return "Deleted workspace “\(name)”"
    default:
      return nil
    }
  }

  private static func displayTitle(of node: CanvasNode) -> String {
    node.title.isEmpty ? node.kind.rawValue.capitalized : node.title
  }

  /// Applies the canonical all-or-nothing membership edit at the app
  /// boundary. Validation is completed before any node is assigned so invalid
  /// batches cannot create partial state, undo, or persistence effects.
  @discardableResult
  private static func applyWorkspaceMembership(
    nodeIDs: [CanvasNodeID],
    workspaceID: UUID?,
    frameUpdates: [CanvasNodeFrameUpdate] = [],
    workspaceUpdates: [CanvasWorkspacePresentation]? = nil,
    state: inout State
  ) -> Bool {
    // A batch is validated in full before the first node is touched. The
    // loaded canvas is one room, so a workspace present in this projection is
    // necessarily same-room; RoomStore repeats that check inside SQLite for
    // stale or malicious callers.
    guard state.roomID != nil, !nodeIDs.isEmpty else { return false }
    guard workspaceID == nil || state.canvas.workspaces.contains(where: { $0.id == workspaceID })
    else { return false }
    let ids = Set(nodeIDs)
    guard ids.count == nodeIDs.count,
      ids.allSatisfy({ state.canvas.nodes[id: $0] != nil })
    else { return false }
    let membershipChanged = ids.contains {
      state.canvas.nodes[id: $0]?.workspaceID != workspaceID
    }
    let frameIDs = Set(frameUpdates.map(\.id))
    guard frameIDs.count == frameUpdates.count,
      frameIDs.allSatisfy({ state.canvas.nodes[id: $0] != nil })
    else { return false }
    if let workspaceUpdates {
      let workspaceIDs = Set(workspaceUpdates.map(\.id))
      guard workspaceIDs.count == workspaceUpdates.count,
        workspaceIDs == Set(state.canvas.workspaces.map(\.id))
      else { return false }
    }
    let framesChanged = frameUpdates.contains {
      state.canvas.nodes[id: $0.id]?.frame != $0.frame
    }
    let workspacePresentationChanged = workspaceUpdates.map { $0 != state.canvas.workspaces } ?? false
    guard membershipChanged || framesChanged || workspacePresentationChanged else {
      return false
    }
    let domains = state.canvas.workspaceDomains
    let roomDirectory = state.roomDirectory
    for id in ids {
      guard var node = state.canvas.nodes[id: id] else { continue }
      let previousWorkspaceID = node.workspaceID
      if workspaceID == nil,
        previousWorkspaceID != nil,
        node.kind == .files || node.kind == .git
      {
        let previous = TileDirectory.inherited(
          workspaceID: previousWorkspaceID,
          workspaces: domains,
          room: roomDirectory
        )
        if let previous {
          node.content = TileDirectory.pinningInherited(
            kind: node.kind,
            content: node.content,
            directory: previous
          )
        }
      }
      node.workspaceID = workspaceID
      state.canvas.nodes[id: id] = node
    }
    for update in frameUpdates {
      state.canvas.nodes[id: update.id]?.frame = update.frame
    }
    if let workspaceUpdates {
      state.canvas.workspaces = workspaceUpdates
    }
    if membershipChanged, let workspaceID {
      state.pendingContextNoticeProbe = ContextNoticeProbe(
        nodeIDs: Array(ids),
        workspaceID: workspaceID
      )
    }
    return true
  }

  private static func connectFreeTiles(
    nodeIDs: [CanvasNodeID],
    workspaceID: UUID,
    frameUpdates: [CanvasNodeFrameUpdate] = [],
    state: inout State
  ) -> Bool {
    guard state.phase == .ready, state.roomID != nil,
      !state.isAppLocked, state.overview == nil, !state.isModalSheetPresented,
      !state.canvas.isPresentingMaximize,
      state.canvas.workspaceDomains.filter({ $0.id == workspaceID }).count == 1,
      !nodeIDs.isEmpty,
      Set(nodeIDs).count == nodeIDs.count,
      nodeIDs.allSatisfy({ state.canvas.nodes[id: $0]?.workspaceID == nil }),
      applyWorkspaceMembership(
        nodeIDs: nodeIDs, workspaceID: workspaceID, frameUpdates: frameUpdates, state: &state)
    else { return false }
    state.expandedWorkspaceID = workspaceID
    if state.canvas.workspaceDomains.first(where: { $0.id == workspaceID })?.isFolded == true {
      state.revealedWorkspaceMemberIDs.formUnion(nodeIDs)
    }
    return true
  }

  @Dependency(\.continuousClock) var clock
  @Dependency(\.canvasSaveSequence) var canvasSaveSequence

  public init() {}

  public var body: some ReducerOf<Self> {
    // Stage the pre-edit structure (and deletion card copy) before any child
    // mutates. Commit happens after the main reducer — only if structure moved.
    Reduce { state, action in
      guard Self.isUndoableEdit(action) else { return .none }
      state.pendingUndoCapture = PendingUndoCapture(
        memento: CanvasMemento(
          nodes: state.canvas.nodes,
          workspaces: state.canvas.workspaces
        ),
        deletionToastMessage: Self.deletionToastMessage(for: action, state: state)
      )
      return .none
    }

    Scope(state: \.canvas, action: \.canvas) {
      CanvasFeature()
    }

    Reduce { state, action in
      switch action {
      case .viewAppeared:
        return .run { send in
          let snapshot = await withErrorReporting {
            try await RoomStore.loadOrCreateActiveRoom()
          }
          if let snapshot {
            await send(.roomLoaded(snapshot))
          } else {
            await send(.roomLoadFailed)
          }
          let soundtrack = await withErrorReporting {
            try await AppSettingsStore.loadSoundtrack()
          }
          await send(.soundtrackLoaded(soundtrack ?? nil))
          let tasks = await withErrorReporting {
            try await TaskStore.list()
          }
          if let tasks { await send(.tasksLoaded(tasks)) }
          // After the seed, so a first launch sees the room it just created.
          let outline = await withErrorReporting {
            try await RoomStore.loadOutline()
          }
          if let outline {
            await send(.outlineLoaded(outline))
          }
        }

      case let .soundtrackLoaded(soundtrack):
        state.soundtrack = soundtrack
        return .none

      case let .outlineLoaded(outline):
        state.outline = outline
        return .none

      case let .workspaceCameraRequestConsumed(revision):
        guard state.workspaceCameraRequest?.revision == revision else { return .none }
        state.workspaceCameraRequest = nil
        return .none

      case .workspaceFocusExited:
        state.expandedWorkspaceID = nil
        return .none

      case let .workspaceSelected(roomID, workspaceID, source):
        state.canvas.exitTaskImmersion(restoringOrigin: false)
        if roomID != state.roomID {
          state.taskStart = nil
          state.taskStartRequestID = nil
          state.taskError = nil
        }
        if let workspaceID {
          if roomID == state.roomID {
            return focusWorkspaceInLoadedRoom(
              workspaceID,
              state: &state,
              fit: source == .sidebar
            )
          }
          state.pendingWorkspaceFocus = PendingWorkspaceFocus(
            roomID: roomID,
            workspaceID: workspaceID
          )
          let outgoing = persistCanvasEffect(state: state, cancellable: false)
          return .concatenate(
            outgoing,
            .run { send in
              let activated = await withErrorReporting {
                try await RoomStore.activateWorkspace(
                  roomID: roomID,
                  workspaceID: workspaceID
                )
              }
              if let snapshot = activated {
                await send(.workspaceActivated(snapshot))
              } else {
                await send(.workspaceFocusAbandoned)
              }
              let outline = await withErrorReporting {
                try await RoomStore.loadOutline()
              }
              if let outline {
                await send(.outlineLoaded(outline))
              }
            }
          )
        }

        if roomID == state.roomID {
          state.activeWorkspaceID = nil
          state.activeWorkspaceDirectory = nil
          state.expandedWorkspaceID = nil
          if source == .sidebar, let focused = state.canvas.focusedNodeID,
            let node = state.canvas.nodes[id: focused],
            node.workspaceID == nil
          {
            state.canvas.focusedNodeID = nil
          }
          return persistActiveWorkspaceEffect(roomID: roomID, workspaceID: nil)
        }

        let outgoing = persistCanvasEffect(state: state, cancellable: false)
        return .concatenate(
          outgoing,
          .run { send in
            let activated = await withErrorReporting {
              try await RoomStore.activateWorkspace(roomID: roomID, workspaceID: nil)
            }
            if let snapshot = activated {
              await send(.workspaceActivated(snapshot))
            }
            let outline = await withErrorReporting {
              try await RoomStore.loadOutline()
            }
            if let outline {
              await send(.outlineLoaded(outline))
            }
          }
        )

      case .workspaceFocusAbandoned:
        state.pendingWorkspaceFocus = nil
        return .none

      case let .workspaceHubNavigationRequested(workspaceID):
        return focusWorkspaceInLoadedRoom(workspaceID, state: &state)

      case let .workspaceHubMoveCommitted(workspaceID, anchor, memberFrameUpdates):
        guard state.roomID != nil,
          anchor.x.isFinite,
          anchor.y.isFinite
        else { return .none }
        let matches = state.canvas.workspaces.indices.filter {
          state.canvas.workspaces[$0].id == workspaceID
        }
        guard matches.count == 1,
          let index = matches.first,
          state.canvas.workspaces[index].anchor != nil
        else { return .none }
        let updateIDs = Set(memberFrameUpdates.map(\.id))
        guard updateIDs.count == memberFrameUpdates.count else { return .none }
        for update in memberFrameUpdates {
          guard let node = state.canvas.nodes[id: update.id],
            node.workspaceID == workspaceID,
            update.frame.width == node.frame.width,
            update.frame.height == node.frame.height,
            update.frame.minX.isFinite,
            update.frame.minY.isFinite
          else { return .none }
        }
        let members = state.canvas.nodes.filter { $0.workspaceID == workspaceID }
        if !memberFrameUpdates.isEmpty {
          guard updateIDs == Set(members.map(\.id)) else { return .none }
        }
        let anchorChanged = state.canvas.workspaces[index].anchor != anchor
        let framesChanged = memberFrameUpdates.contains {
          state.canvas.nodes[id: $0.id]?.frame != $0.frame
        }
        guard anchorChanged || framesChanged else { return .none }
        state.canvas.workspaces[index].anchor = anchor
        for update in memberFrameUpdates {
          state.canvas.nodes[id: update.id]?.frame = update.frame
        }
        if let roomID = state.roomID,
          let roomIndex = state.outline.firstIndex(where: { $0.id == roomID }),
          let workspaceIndex = state.outline[roomIndex].workspaces.firstIndex(where: {
            $0.id == workspaceID
          })
        {
          state.outline[roomIndex].workspaces[workspaceIndex].anchor = anchor
        }
        return persistCanvasEffect(state: state)

      case let .workspaceFoldToggleRequested(requestedID):
        guard state.overview == nil,
          let workspaceID = requestedID ?? state.activeWorkspaceID
        else { return .none }
        let matches = state.canvas.workspaces.indices.filter {
          state.canvas.workspaces[$0].id == workspaceID
        }
        guard matches.count == 1, let index = matches.first else { return .none }
        let folds = !state.canvas.workspaces[index].isFolded
        state.canvas.workspaces[index].isFolded = folds
        let memberIDs = Set(
          state.canvas.nodes.lazy
            .filter { $0.workspaceID == workspaceID }
            .map(\.id)
        )
        if folds {
          let newlyHidden = memberIDs.subtracting(state.revealedWorkspaceMemberIDs)
          Self.endPresentation(of: newlyHidden, state: &state)
        } else {
          state.revealedWorkspaceMemberIDs.subtract(memberIDs)
        }
        return persistCanvasEffect(state: state)

      case let .workspaceMemberRevealEnsured(workspaceID, nodeID):
        guard Self.isFoldedMember(
          workspaceID: workspaceID,
          nodeID: nodeID,
          state: state
        ) else { return .none }
        state.revealedWorkspaceMemberIDs.insert(nodeID)
        return .none

      case let .workspaceMemberRevealToggled(workspaceID, nodeID):
        guard Self.isFoldedMember(
          workspaceID: workspaceID,
          nodeID: nodeID,
          state: state
        ) else { return .none }
        if state.revealedWorkspaceMemberIDs.remove(nodeID) != nil {
          Self.endPresentation(of: [nodeID], state: &state)
        } else {
          state.revealedWorkspaceMemberIDs.insert(nodeID)
        }
        return .none

      case let .workspaceWireCreateTileTapped(workspaceID, kind, agent, point):
        guard state.phase == .ready, state.roomID != nil,
          !state.isAppLocked, state.overview == nil, !state.isModalSheetPresented,
          !state.canvas.isPresentingMaximize,
          state.canvas.workspaceDomains.filter({ $0.id == workspaceID }).count == 1,
          let workspace = state.canvas.workspaceDomains.first(where: { $0.id == workspaceID }),
          WorkspaceMemberCreation.choices.contains(where: { $0.kind == kind && $0.agent == agent }),
          let frame = WorkspaceMemberCreation.frame(kind: kind, workspace: workspace,
            workspaces: state.canvas.workspaceDomains, nodes: Array(state.canvas.nodes), near: point)
        else { return .none }
        @Dependency(\.uuid) var uuid
        let id = CanvasNodeID(rawValue: uuid())
        state.canvas.nodes.append(CanvasFeature.newTile(id: id, kind: kind, frame: frame,
          agent: agent, workspaceID: workspaceID))
        state.expandedWorkspaceID = workspaceID
        state.canvas.selection = [id]
        state.canvas.focusedNodeID = id
        Self.ensureFocusedMemberIsPresented(state: &state)
        state.issueWorkspaceCameraRequest(.revealMember(frame, insetPoints: WorkspaceHubProjection.comfortableInsetPoints))
        return persistCanvasEffect(state: state)

      case let .workspaceWireConnectTileTapped(workspaceID, nodeID):
        guard Self.connectFreeTiles(
          nodeIDs: [nodeID], workspaceID: workspaceID, state: &state)
        else { return .none }
        return persistCanvasEffect(state: state)

      case let .workspaceHubDropConnectTapped(workspaceID, nodeIDs, frameUpdates):
        guard Self.connectFreeTiles(
          nodeIDs: nodeIDs, workspaceID: workspaceID, frameUpdates: frameUpdates, state: &state)
        else { return .none }
        return persistCanvasEffect(state: state)

      case let .inspectorAddTileTapped(workspaceID, kind, agent):
        guard state.phase == .ready, !state.isAppLocked,
          state.overview == nil, !state.isModalSheetPresented,
          case let .workspace(subject) = state.inspectorSubject,
          subject.value.id == workspaceID,
          state.canvas.workspaceDomains.filter({ $0.id == workspaceID }).count == 1,
          WorkspaceMemberCreation.choices.contains(where: { $0.kind == kind && $0.agent == agent }),
          let frame = WorkspaceMemberCreation.frame(kind: kind, workspace: subject.value,
            workspaces: state.canvas.workspaceDomains, nodes: Array(state.canvas.nodes)) else { return .none }
        @Dependency(\.uuid) var uuid
        let id = CanvasNodeID(rawValue: uuid())
        let node = CanvasFeature.newTile(id: id, kind: kind, frame: frame, agent: agent, workspaceID: workspaceID)
        state.canvas.nodes.append(node)
        state.canvas.selection = [id]
        state.canvas.focusedNodeID = id
        state.canvas.maximizedNodeID = nil
        state.canvas.maximizedRegionID = nil
        Self.ensureFocusedMemberIsPresented(state: &state)
        state.issueWorkspaceCameraRequest(.revealMember(frame, insetPoints: WorkspaceHubProjection.comfortableInsetPoints))
        return persistCanvasEffect(state: state)

      case let .workspaceMemberNavigationRequested(workspaceID, nodeID):
        guard let roomID = state.roomID,
          let node = state.canvas.nodes[id: nodeID],
          node.workspaceID == workspaceID,
          state.canvas.workspaceDomains.filter({ $0.id == workspaceID }).count == 1
        else { return .none }
        if state.canvas.workspaceDomains.first(where: { $0.id == workspaceID })?.isFolded == true {
          state.revealedWorkspaceMemberIDs.insert(nodeID)
        }
        state.cancelOverview()
        state.canvas.maximizedNodeID = nil
        state.canvas.maximizedRegionID = nil
        state.activeWorkspaceID = workspaceID
        state.expandedWorkspaceID = workspaceID
        state.activeWorkspaceDirectory = state.canvas.workspaceDomains.first {
          $0.id == workspaceID
        }?.directoryPath
        state.canvas.focusedNodeID = nodeID
        state.canvas.selection = [nodeID]
        state.recordFocus(nodeID)
        state.issueWorkspaceCameraRequest(
          .revealMember(
            node.frame,
            insetPoints: WorkspaceHubProjection.comfortableInsetPoints
          )
        )
        return persistActiveWorkspaceEffect(roomID: roomID, workspaceID: workspaceID)

      case let .tileSelected(roomID, tileID):
        if roomID != state.roomID, Self.requestPopOutFocus(tileID, state: &state) {
          return .none
        }
        if roomID == state.roomID {
          guard state.canvas.nodes[id: tileID] != nil else { return .none }
          return .send(.canvas(.focusTile(tileID, fit: true)))
        }
        // The tile is in another room, so the canvas has to be swapped for its
        // one first — and flushed on the way out, as a room switch always is.
        // Focus is applied inside `workspaceActivated` (not a trailing
        // `.send`) so the sidebar never sees a loaded room with no tile
        // focused and lights the room header instead.
        state.pendingSidebarFocusTileID = tileID
        let outgoing = persistCanvasEffect(state: state, cancellable: false)
        return .concatenate(
          outgoing,
          .run { send in
            let activated = await withErrorReporting {
              try await RoomStore.activateWorkspace(roomID: roomID, workspaceID: nil)
            }
            if let snapshot = activated {
              await send(.workspaceActivated(snapshot))
            } else {
              await send(.sidebarTileFocusAbandoned)
            }
            let outline = await withErrorReporting {
              try await RoomStore.loadOutline()
            }
            if let outline {
              await send(.outlineLoaded(outline))
            }
          }
        )

      case .workspaceDeselected:
        // Runtime-only: the DB keeps the last active workspace for relaunch,
        // this only releases the highlight and the terminal default folder.
        state.activeWorkspaceID = nil
        state.activeWorkspaceDirectory = nil
        state.expandedWorkspaceID = nil
        return .none

      case let .setWorkspaceMembership(nodeIDs, workspaceID, frameUpdates, workspaceUpdates):
        guard Self.applyWorkspaceMembership(
          nodeIDs: nodeIDs,
          workspaceID: workspaceID,
          frameUpdates: frameUpdates,
          workspaceUpdates: workspaceUpdates,
          state: &state
        ) else { return .none }
        let hidden = WorkspaceHubProjection.hiddenMemberIDs(
          workspaces: state.canvas.workspaceDomains,
          nodes: Array(state.canvas.nodes),
          revealedIDs: state.revealedWorkspaceMemberIDs
        )
        Self.endPresentation(of: hidden.intersection(Set(nodeIDs)), state: &state)
        return persistCanvasEffect(state: state)

      case let .setWorkspaceShortcut(workspaceID, digit):
        guard CanvasWorkspace.isValidShortcut(digit),
          let index = state.canvas.workspaces.firstIndex(where: { $0.id == workspaceID })
        else { return .none }
        let previousIndex =
          digit.flatMap { assigned in
            state.canvas.workspaces.firstIndex(where: {
              $0.id != workspaceID && $0.shortcutDigit == assigned
            })
          }
        guard state.canvas.workspaces[index].shortcutDigit != digit || previousIndex != nil
        else { return .none }
        if let previousIndex {
          state.canvas.workspaces[previousIndex].shortcutDigit = nil
        }
        state.canvas.workspaces[index].shortcutDigit = digit
        if let roomID = state.roomID,
          let roomIndex = state.outline.firstIndex(where: { $0.id == roomID })
        {
          if let previousIndex {
            let previousID = state.canvas.workspaces[previousIndex].id
            if let outlineIndex = state.outline[roomIndex].workspaces.firstIndex(where: {
              $0.id == previousID
            }) {
              state.outline[roomIndex].workspaces[outlineIndex].shortcutDigit = nil
            }
          }
          if let outlineIndex = state.outline[roomIndex].workspaces.firstIndex(where: {
            $0.id == workspaceID
          }) {
            state.outline[roomIndex].workspaces[outlineIndex].shortcutDigit = digit
          }
        }
        return persistCanvasEffect(state: state)

      case .sidebarTileFocusAbandoned:
        state.pendingSidebarFocusTileID = nil
        state.pendingPaletteMaximize = false
        return .none

      case let .workspaceActivated(snapshot):
        let pendingWorkspaceFocus = state.pendingWorkspaceFocus
        if state.roomID != snapshot.roomID {
          state.taskStart = nil
          state.taskError = nil
        }
        state.roomID = snapshot.roomID
        state.roomName = snapshot.roomName
        state.isLobby = snapshot.isLobby
        state.activeWorkspaceID = snapshot.workspaceID
        state.activeWorkspaceDirectory = snapshot.workspaceDirectory
        state.roomDirectory = snapshot.roomDirectory
        state.canvas = CanvasFeature.State(
          nodes: IdentifiedArray(uniqueElements: snapshot.nodes),
          workspaceDomains: snapshot.workspaces,
          workspacePresentations: snapshot.workspacePresentations,
          viewport: snapshot.viewport,
          selection: [],
          focusedNodeID: nil,
          backgroundStyle: snapshot.backgroundStyle,
          viewSize: state.canvas.viewSize
        )
        state.canvas.taskSessionTileIDs = Set(state.tasks.map(\.sessionTileID))
        state.canvas.poppedOutTileIDs = Set(state.poppedOutTiles.keys)
        let completedReviews = state.completedTaskReviewTileIDs
        state.canvas.nodes.removeAll { completedReviews.contains($0.id) }
        state.expandedWorkspaceID = nil
        state.revealedWorkspaceMemberIDs.removeAll()
        state.workspaceCameraRequest = nil
        state.pendingWorkspaceFocus = nil
        let pending = state.pendingSidebarFocusTileID
        let maximizePending = state.pendingPaletteMaximize
        state.pendingSidebarFocusTileID = nil
        state.pendingPaletteMaximize = false
        if let pending {
          state.canvas.focusTile(pending, fit: true)
          Self.ensureFocusedMemberIsPresented(state: &state)
          state.recordFocus(pending)
        }
        // A walk belongs to the room it started in.
        state.cancelFocusWalk()
        state.cancelOverview()
        state.pathFocus = nil
        // A different room is a different history — and the undo card offered
        // a step from the history that just ended.
        state.undoStack = []
        state.redoStack = []
        state.undoToast = nil
        state.pendingUndoCapture = nil
        if let pendingWorkspaceFocus,
          pendingWorkspaceFocus.roomID == snapshot.roomID,
          pendingWorkspaceFocus.workspaceID == snapshot.workspaceID
        {
          return focusWorkspaceInLoadedRoom(
            pendingWorkspaceFocus.workspaceID,
            state: &state,
            persistIdentity: false
          )
        }
        if let pending, maximizePending {
          return .send(.canvas(.toggleMaximized(pending)))
        }
        return .none

      case .createRoomTapped:
        // Opens the sheet; nothing is created until it is submitted.
        state.isRoomEditorPresented = true
        state.roomEditorError = nil
        state.pendingGraduateTileIDs = []
        return .none

      case let .graduateSplitTapped(tileIDs):
        guard state.roomID != nil, !state.isModalSheetPresented else { return .none }
        let present = tileIDs.filter { state.canvas.nodes[id: $0] != nil }
        guard !present.isEmpty else { return .none }
        state.pendingGraduateTileIDs = present
        state.isRoomEditorPresented = true
        state.roomEditorError = nil
        return .none

      case .roomEditorCancelled:
        state.isRoomEditorPresented = false
        state.roomEditorError = nil
        state.pendingGraduateTileIDs = []
        return .none

      case let .roomEditorSubmitted(draft):
        state.roomEditorError = nil
        switch draft.source {
        case .folder:
          state.isRoomEditorPresented = false
          let name = draft.name.isEmpty ? "New Room" : draft.name
          let directory = draft.directoryPath
          return finishRoomEditor(state: &state, name: name, directoryPath: directory)

        case let .gitWorktree(repositoryPath, baseBranch, worktreeName):
          // Keep the sheet up until git finishes so failures can be shown on it.
          let name = draft.name.isEmpty ? worktreeName : draft.name
          let repo = repositoryPath
          return .run { send in
            do {
              guard let repo, !repo.isEmpty else {
                throw GitWorktree.Failure("Choose a git repository folder.")
              }
              let path = try await Task.detached {
                try GitWorktree.add(
                  repositoryPath: repo,
                  baseBranch: baseBranch,
                  worktreeName: worktreeName
                )
              }.value
              await send(
                .roomEditorWorktreeReady(
                  name: name.isEmpty ? "New Room" : name,
                  directoryPath: path
                )
              )
            } catch {
              await send(.roomEditorFailed(GitWorktree.Failure.message(from: error)))
            }
          }
        }

      case let .roomEditorWorktreeReady(name, directoryPath):
        state.isRoomEditorPresented = false
        state.roomEditorError = nil
        return finishRoomEditor(
          state: &state,
          name: name.isEmpty ? "New Room" : name,
          directoryPath: directoryPath
        )

      case let .roomEditorFailed(message):
        guard state.isRoomEditorPresented else { return .none }
        state.roomEditorError = message
        return .none

      case .roomEditorErrorConsumed:
        state.roomEditorError = nil
        return .none

      case let .newItemTapped(at):
        guard state.roomID != nil, !state.isModalSheetPresented else { return .none }
        state.newItemSheet = NewItemSheetTarget(placement: at)
        return .none

      case .newItemSheetCancelled:
        state.newItemSheet = nil
        return .none

      case let .agentIdentityRequested(at):
        guard state.roomID != nil, !state.isModalSheetPresented else { return .none }
        state.agentIdentityPlacement = at
        return .none

      case .agentIdentityCancelled:
        state.agentIdentityPlacement = nil
        state.tileProfileTarget = nil
        return .none

      case let .tileProfileRequested(id):
        guard state.roomID != nil, !state.isModalSheetPresented,
          state.canvas.nodes[id: id] != nil else { return .none }
        state.tileProfileTarget = id
        return .none

      case let .tileProfileSubmitted(profile):
        guard let id = state.tileProfileTarget, var node = state.canvas.nodes[id: id] else { return .none }
        state.tileProfileTarget = nil
        // Move legacy Agent snapshots out of provider configuration. Keep its
        // binding intact; changing a profile never restarts a live process.
        if node.kind == .agent, var configuration = node.agentConfiguration {
          configuration.profile = nil
          node.content = configuration.contentValue
        }
        node.profile = profile
        if node.kind == .text {
          node.frame.size = TextTileMetrics.fittedSize(for: node.content, width: node.frame.width,
            hasProfile: profile != nil)
        }
        state.canvas.nodes[id: id] = node
        return persistCanvasEffect(state: state)

      case let .primeSessionBindRequested(id, session):
        // The user's pick is the only evidence. Validate against the current
        // canvas so a stale picker row cannot bind a taken or invalid session.
        guard state.roomID != nil, !state.isModalSheetPresented,
          var node = state.canvas.nodes[id: id],
          var configuration = node.agentConfiguration,
          case let .success(reference) = PrimeManualBinding.validate(
            tileID: id, session: session, nodes: Array(state.canvas.nodes), taskOwners: Set(state.tasks.map(\.sessionTileID)))
        else { return .none }
        // Identity only; a picker edit never restarts a live process. The tile
        // owns its profile, as in `bindHostedAgent`.
        configuration = configuration.bindingPrimeSession(reference)
        configuration.profile = node.profile == nil ? node.effectiveProfile : nil
        node.content = configuration.contentValue
        state.canvas.nodes[id: id] = node
        return persistCanvasEffect(state: state)

      case let .primeSessionCleared(id):
        guard state.roomID != nil, !state.isModalSheetPresented,
          var node = state.canvas.nodes[id: id],
          PrimeManualBinding.isClearable(node, taskOwners: Set(state.tasks.map(\.sessionTileID))),
          let configuration = node.agentConfiguration
        else { return .none }
        var cleared = configuration.forgettingSession()
        cleared.profile = node.profile == nil ? node.effectiveProfile : nil
        node.content = cleared.contentValue
        state.canvas.nodes[id: id] = node
        return persistCanvasEffect(state: state)

      case let .createWorkspaceTapped(roomID, frame):
        // Opens the sheet; nothing is created until it is submitted.
        // Prefer the room's project folder (settings) over a focused workspace
        // so Folder / Git folder fields match what the room is bound to.
        state.workspaceEditor = WorkspaceEditorTarget(
          roomID: roomID,
          defaultDirectory: state.roomDirectory ?? state.activeWorkspaceDirectory,
          frame: frame
        )
        state.workspaceEditorError = nil
        return .none

      case .workspaceEditorCancelled:
        state.workspaceEditor = nil
        state.workspaceEditorError = nil
        return .none

      case let .renameWorkspaceTapped(workspaceID):
        // Prefilled from the canvas region, which carries the same name and
        // summary the database does — the canvas is the loaded room.
        guard
          let region = state.canvas.workspaces.first(where: { $0.id == workspaceID })
        else { return .none }
        state.workspaceRename = WorkspaceRenameTarget(
          workspaceID: workspaceID,
          name: region.name,
          summary: region.summary
        )
        return .none

      case .workspaceRenameCancelled:
        state.workspaceRename = nil
        return .none

      case let .workspaceRenameSubmitted(name, summary):
        guard let target = state.workspaceRename else { return .none }
        state.workspaceRename = nil
        // The canvas snapshot is the working copy; update it in place so the
        // title strip changes immediately, then write through.
        if let index = state.canvas.workspaces.firstIndex(where: { $0.id == target.workspaceID }) {
          state.canvas.workspaces[index].name = name
          state.canvas.workspaces[index].summary = summary
        }
        let persist = persistCanvasEffect(state: state)
        return .merge(
          persist,
          .run { send in
            // The sidebar reads the outline, so refresh it with the new name.
            let outline = await withErrorReporting {
              try await RoomStore.renameWorkspace(
                workspaceID: target.workspaceID,
                name: name,
                summary: summary
              )
            }
            if let outline {
              await send(.outlineLoaded(outline))
            }
          }
        )

      case let .renameTileTapped(nodeID):
        // A self-titling tile names itself from its first line; a written
        // title would be overwritten by the next keystroke.
        guard let node = state.canvas.nodes[id: nodeID], !node.kind.isSelfTitling
        else { return .none }
        state.tileRename = TileRenameTarget(nodeID: nodeID, title: node.title)
        return .none

      case .tileRenameCancelled:
        state.tileRename = nil
        return .none

      case let .tileRenameSubmitted(title):
        guard let target = state.tileRename else { return .none }
        state.tileRename = nil
        guard let node = state.canvas.nodes[id: target.nodeID] else { return .none }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let renamed = trimmed.isEmpty ? defaultTitle(for: node.kind) : trimmed
        guard renamed != node.title else { return .none }
        state.canvas.nodes[id: target.nodeID]?.title = renamed
        return persistCanvasEffect(state: state)

      case let .filesConfigurationSubmitted(nodeID, configuration):
        guard let node = state.canvas.nodes[id: nodeID], node.kind == .files else { return .none }
        let content = configuration.contentValue
        guard content != node.content else { return .none }
        state.canvas.nodes[id: nodeID]?.content = content
        return persistCanvasEffect(state: state)

      case let .gitFollowContainer(nodeID):
        guard clearGitPin(nodeID: nodeID, state: &state) else { return .none }
        return persistCanvasEffect(state: state)

      case let .gitMoveIntoWorkspace(nodeID, workspaceID):
        guard let node = state.canvas.nodes[id: nodeID], node.kind == .git,
          let region = state.canvas.workspaces.first(where: { $0.id == workspaceID })
        else { return .none }
        if !Self.applyWorkspaceMembership(
          nodeIDs: [nodeID],
          workspaceID: workspaceID,
          state: &state
        ), node.workspaceID != workspaceID {
          return .none
        }
        clearGitPin(nodeID: nodeID, state: &state)
        return persistCanvasEffect(state: state)

      case let .gitBindContainerSubmitted(nodeID, directoryPath):
        guard let node = state.canvas.nodes[id: nodeID], node.kind == .git else { return .none }
        let path = (directoryPath as NSString).standardizingPath
        guard !path.isEmpty else { return .none }
        clearGitPin(nodeID: nodeID, state: &state)
        if let workspaceID = node.workspaceID,
          let index = state.canvas.workspaces.firstIndex(where: { $0.id == workspaceID })
        {
          let region = state.canvas.workspaces[index]
          state.canvas.workspaces[index].directoryPath = path
          if state.activeWorkspaceID == region.id {
            state.activeWorkspaceDirectory = path
          }
          if let roomID = state.roomID,
            let roomIndex = state.outline.firstIndex(where: { $0.id == roomID }),
            let workspaceIndex = state.outline[roomIndex].workspaces.firstIndex(where: {
              $0.id == region.id
            })
          {
            state.outline[roomIndex].workspaces[workspaceIndex].directoryPath = path
          }
          return persistCanvasEffect(state: state)
        }
        guard let roomID = state.roomID else { return persistCanvasEffect(state: state) }
        state.roomDirectory = path
        if let roomIndex = state.outline.firstIndex(where: { $0.id == roomID }) {
          state.outline[roomIndex].directoryPath = path
        }
        let name = state.roomName ?? "Untitled Room"
        let persist = persistCanvasEffect(state: state)
        return .merge(
          persist,
          .run { send in
            let outline = await withErrorReporting {
              try await RoomStore.updateRoom(
                roomID: roomID,
                name: name,
                directoryPath: path
              )
            }
            if let outline {
              await send(.outlineLoaded(outline))
            }
          }
        )

      case let .workspaceEditorSubmitted(draft):
        guard state.workspaceEditor != nil else { return .none }
        if let summary = state.workspaceEditor?.transferSummary,
          !summary.matches(nodes: Array(state.canvas.nodes)) {
          state.workspaceEditorError = "Tile membership changed while this sheet was open. Cancel and select the tiles again."
          return .none
        }
        state.workspaceEditorError = nil
        switch draft.source {
        case .empty, .folder:
          let name = draft.name
          let path = draft.directoryPath
          let opensAsNewRoom = draft.source == .empty ? false : draft.opensAsNewRoom
          return finishWorkspaceEditor(
            state: &state,
            name: name,
            directoryPath: path,
            opensAsNewRoom: opensAsNewRoom
          )

        case let .gitWorktree(repositoryPath, baseBranch, worktreeName):
          // Keep the sheet up until git finishes so failures can be shown on it.
          let name = draft.name.isEmpty ? worktreeName : draft.name
          let opensAsNewRoom = draft.opensAsNewRoom
          return .run { send in
            do {
              let path = try await Task.detached {
                try GitWorktree.add(
                  repositoryPath: repositoryPath,
                  baseBranch: baseBranch,
                  worktreeName: worktreeName
                )
              }.value
              await send(
                .workspaceEditorWorktreeReady(
                  name: name.isEmpty ? "New Workspace" : name,
                  directoryPath: path,
                  opensAsNewRoom: opensAsNewRoom
                )
              )
            } catch {
              await send(.workspaceEditorFailed(GitWorktree.Failure.message(from: error)))
            }
          }
        }

      case let .workspaceEditorWorktreeReady(name, directoryPath, opensAsNewRoom):
        guard state.workspaceEditor != nil else { return .none }
        state.workspaceEditorError = nil
        return finishWorkspaceEditor(
          state: &state,
          name: name,
          directoryPath: directoryPath,
          opensAsNewRoom: opensAsNewRoom
        )

      case let .workspaceEditorFailed(message):
        guard state.workspaceEditor != nil else { return .none }
        state.workspaceEditorError = message
        return .none

      case .workspaceEditorErrorConsumed:
        state.workspaceEditorError = nil
        return .none

      case let .closeWorkspaceTapped(workspaceID):
        // Only asks. The region and its live tile count are read here so the
        // confirmation can say exactly what is at stake.
        guard
          let region = state.canvas.workspaces.first(where: { $0.id == workspaceID })
        else { return .none }
        let tileCount = state.canvas.nodes.filter { $0.workspaceID == workspaceID }.count
        state.workspaceDelete = WorkspaceDeleteTarget(
          workspaceID: workspaceID,
          name: region.name,
          tileCount: tileCount
        )
        return .none

      case .workspaceDeleteCancelled:
        state.workspaceDelete = nil
        return .none

      case let .moveTilesToRoom(tileIDs, destinationRoomID):
        return moveToRoomEffect(
          state: state,
          nextActiveWorkspaceID: state.activeWorkspaceID
        ) {
          try await RoomStore.moveTiles(
            tileIDs: tileIDs.map(\.rawValue),
            toRoom: destinationRoomID
          )
        }

      case let .moveWorkspaceToRoom(workspaceID, destinationRoomID):
        let nextActive: UUID?
        if destinationRoomID == state.roomID {
          nextActive = workspaceID
        } else if state.activeWorkspaceID == workspaceID {
          nextActive = nil
        } else {
          nextActive = state.activeWorkspaceID
        }
        return moveToRoomEffect(
          state: state,
          nextActiveWorkspaceID: nextActive
        ) {
          try await RoomStore.moveWorkspace(
            workspaceID: workspaceID,
            toRoom: destinationRoomID
          )
        }

      case let .movedToRoom(outline):
        state.outline = outline
        state.undoStack = []
        state.redoStack = []
        state.pendingUndoCapture = nil
        return .none

      case let .workspaceRoomMoveFailed(failure):
        state.workspaceRoomMoveFailure = failure
        return .none

      case let .workspaceRoomMoveFailureConsumed(failure):
        if state.workspaceRoomMoveFailure == failure {
          state.workspaceRoomMoveFailure = nil
        }
        return .none

      case .encloseSelectionAsWorkspace:
        guard let roomID = state.roomID, !state.isModalSheetPresented else { return .none }
        var quickCreate = false
        switch WorkspaceCreationSelection.resolve(
          selection: state.canvas.selection, nodes: Array(state.canvas.nodes),
          workspaceIDs: Set(state.canvas.workspaceDomains.map(\.id))
        ) {
        case .empty, .invalid:
          return .none
        case let .existing(id):
          return focusWorkspaceInLoadedRoom(id, state: &state, fit: false)
        case .free:
          quickCreate = true
        case .mixed:
          break
        }
        let selected = state.canvas.nodes.filter { state.canvas.selection.contains($0.id) }
        guard !selected.isEmpty else { return .none }
        let occupied =
          state.canvas.workspaces.map(\.frame) + state.canvas.nodes.map(\.frame)
        let hubFrame = WorkspaceBirth.hubFrame(
          selection: selected.map(\.frame),
          occupied: occupied
        )
        if quickCreate {
          guard let hubFrame else { return .none }
          let defaults = WorkspaceQuickCreation.defaults(
            nodes: Array(selected), workspaces: state.canvas.workspaceDomains,
            roomDirectory: state.roomDirectory
          )
          Self.appendCanvasWorkspace(
            state: &state, roomID: roomID, name: defaults.name,
            directoryPath: defaults.directory, anchor: hubFrame.center,
            frame: hubFrame, memberIDs: selected.map(\.id)
          )
          state.canvas.selection = []
          state.canvas.focusedNodeID = nil
          return persistCanvasEffect(state: state)
        }
        let majority = TileDirectory.majority(
          nodes: Array(selected),
          workspaces: state.canvas.workspaceDomains,
          room: state.roomDirectory
        )
        state.workspaceEditor = WorkspaceEditorTarget(
          roomID: roomID,
          defaultDirectory: majority ?? state.roomDirectory ?? state.activeWorkspaceDirectory,
          hubAnchor: hubFrame?.center,
          memberIDs: selected.map(\.id),
          allowsOpenAsNewRoom: false,
          transferSummary: WorkspaceTransferSummary.make(
            nodes: Array(selected),
            workspaces: state.canvas.workspaceDomains
          )
        )
        state.workspaceEditorError = nil
        return .none

      case let .tilesGraduated(outline, split):
        let doomed = Set(split.nodeIDs)
        let present = doomed.filter { state.canvas.nodes[id: $0] != nil }
        guard !present.isEmpty else {
          state.outline = outline
          return .none
        }
        state.pendingUndoCapture?.memento.split = split
        for id in present {
          _ = state.canvas.nodes.remove(id: id)
        }
        state.canvas.selection.subtract(present)
        if let focused = state.canvas.focusedNodeID, present.contains(focused) {
          state.canvas.focusedNodeID = nil
        }
        if let maximized = state.canvas.maximizedNodeID, present.contains(maximized) {
          state.canvas.maximizedNodeID = nil
        }
        state.outline = outline
        state.pruneFocusMRU()
        return persistCanvasEffect(state: state)

      case let .graduateHistoryApplied(memento, outline):
        state.restore(memento)
        state.outline = outline
        state.pruneFocusMRU()
        return persistCanvasEffect(state: state)

      case let .workspaceDeleteConfirmed(deleteTiles):
        guard let target = state.workspaceDelete,
          state.canvas.workspaces.contains(where: { $0.id == target.workspaceID })
        else {
          state.workspaceDelete = nil
          return .none
        }
        state.workspaceDelete = nil

        // Membership is explicit and live. A tile can be visually outside the
        // legacy region and still belongs to this workspace.
        let doomedTileIDs =
          deleteTiles
          ? state.canvas.nodes.filter { $0.workspaceID == target.workspaceID }.map(\.id)
          : []
        if !deleteTiles {
          let inheritedDirectory = TileDirectory.inherited(
            workspaceID: target.workspaceID,
            workspaces: state.canvas.workspaceDomains,
            room: state.roomDirectory
          )
          for id in state.canvas.nodes.map(\.id) {
            guard var node = state.canvas.nodes[id: id], node.workspaceID == target.workspaceID
            else { continue }
            if let inheritedDirectory {
              node.content = TileDirectory.pinningInherited(
                kind: node.kind, content: node.content, directory: inheritedDirectory
              )
            }
            node.workspaceID = nil
            state.canvas.nodes[id: id] = node
          }
        }
        state.canvas.workspaces.removeAll { $0.id == target.workspaceID }
        if !doomedTileIDs.isEmpty {
          let doomed = Set(doomedTileIDs)
          state.canvas.nodes.removeAll { doomed.contains($0.id) }
          state.canvas.selection.subtract(doomed)
          if let focused = state.canvas.focusedNodeID, doomed.contains(focused) {
            state.canvas.focusedNodeID = nil
          }
          if let maximized = state.canvas.maximizedNodeID, doomed.contains(maximized) {
            state.canvas.maximizedNodeID = nil
          }
        }
        if state.canvas.maximizedRegionID == target.workspaceID {
          state.canvas.maximizedRegionID = nil
        }
        if state.activeWorkspaceID == target.workspaceID {
          state.activeWorkspaceID = nil
          state.activeWorkspaceDirectory = nil
        }
        if state.expandedWorkspaceID == target.workspaceID {
          state.expandedWorkspaceID = nil
        }
        state.revealedWorkspaceMemberIDs.subtract(doomedTileIDs)

        let workspaceID = target.workspaceID
        let tileIDs = doomedTileIDs.map(\.rawValue)
        return .merge(
          persistCanvasEffect(state: state),
          .run { send in
            let outline = await withErrorReporting {
              try await RoomStore.deleteWorkspace(
                workspaceID: workspaceID,
                deletingTiles: tileIDs
              )
            }
            if let outline {
              await send(.outlineLoaded(outline))
            }
          }
        )

      case let .windowPickerRequested(nodeID):
        guard let node = state.canvas.nodes[id: nodeID], node.kind == .windowStream else {
          return .none
        }
        state.windowPicker = WindowPickerTarget(
          nodeID: nodeID,
          binding: WindowStreamBinding(content: node.content)
        )
        return .none

      case .windowPickerCancelled:
        state.windowPicker = nil
        return .none

      case let .bindSurfaceRequested(kind, at):
        switch kind {
        case .web:
          state.webAddressSheet = WebAddressTarget(
            nodeID: nil,
            placement: at,
            address: nil
          )
        case .windowStream:
          state.windowPicker = WindowPickerTarget(
            nodeID: nil,
            placement: at,
            binding: nil
          )
        default:
          break
        }
        return .none

      case .webAddressSheetCancelled:
        state.webAddressSheet = nil
        return .none

      case let .worktreeRequested(at):
        guard state.roomID != nil else { return .none }
        state.worktreeSheet = WorktreeSheetTarget(
          placement: at,
          defaultDirectory: state.roomDirectory ?? state.activeWorkspaceDirectory
        )
        state.worktreeSheetError = nil
        return .none

      case .worktreeSheetCancelled:
        state.worktreeSheet = nil
        state.worktreeSheetError = nil
        return .none

      case let .worktreeSheetSubmitted(draft):
        guard let target = state.worktreeSheet else { return .none }
        state.worktreeSheetError = nil
        let placement = target.placement
        return .run { send in
          do {
            let path = try await Task.detached {
              try GitWorktree.add(
                repositoryPath: draft.repositoryPath,
                baseBranch: draft.baseBranch,
                worktreeName: draft.worktreeName
              )
            }.value
            let name = GitWorktree.sanitizeName(draft.worktreeName)
            await send(
              .worktreeReady(
                path: path,
                name: name.isEmpty ? "Worktree" : name,
                at: placement,
                agent: draft.agent
              )
            )
          } catch {
            await send(.worktreeFailed(GitWorktree.Failure.message(from: error)))
          }
        }

      case let .worktreeReady(path, name, at, agent):
        state.worktreeSheet = nil
        state.worktreeSheetError = nil
        guard state.roomID != nil else { return .none }
        return installWorktreeCluster(
          state: &state,
          path: path,
          name: name,
          at: at,
          agent: agent
        )

      case let .worktreeFailed(message):
        guard state.worktreeSheet != nil else { return .none }
        state.worktreeSheetError = message
        return .none

      case .worktreeErrorConsumed:
        state.worktreeSheetError = nil
        return .none

      case let .canvasFilesDropped(files, at, optionHeld):
        guard state.roomID != nil else { return .none }
        if !optionHeld,
          files.count == 1,
          let file = files.first,
          file.kind == .files
        {
          return .send(
            .folderHubDropped(path: file.path, title: file.title, at: at)
          )
        }
        return .send(.canvas(.filesDropped(files, at: at)))

      case let .folderHubDropped(path, title, at):
        guard let roomID = state.roomID else { return .none }
        let hubSize = ExpandedWorkspaceLayout.minimumSize
        let occupied =
          state.canvas.workspaces.map(\.frame) + state.canvas.nodes.map(\.frame)
        let frame = CanvasRect(
          x: at.x - hubSize.width / 2,
          y: at.y - hubSize.height / 2,
          width: hubSize.width,
          height: hubSize.height
        )
        let resolvedFrame =
          occupied.contains(where: { $0.intersects(frame) })
          ? CanvasFeature.freeFrame(size: hubSize, near: at, avoiding: occupied)
          : frame
        let name = title.isEmpty ? "New Workspace" : title
        _ = Self.appendCanvasWorkspace(
          state: &state,
          roomID: roomID,
          name: name,
          directoryPath: path,
          anchor: resolvedFrame.center,
          frame: resolvedFrame
        )
        return persistCanvasEffect(state: state)

      case .contextNoticeProbeConsumed:
        state.pendingContextNoticeProbe = nil
        return .none

      case let .contextNoticePresented(notice):
        state.contextNotice = notice
        return .none

      case .contextNoticeConsumed:
        state.contextNotice = nil
        return .none

      case .contextNoticeActionTapped:
        guard let notice = state.contextNotice else { return .none }
        state.contextNotice = nil
        switch notice {
        case .shellRestart:
          return .none
        case let .agentNew(_, workspaceID, tool):
          return .send(
            .canvas(
              .createTile(
                kind: .agent,
                agent: tool,
                workspaceID: workspaceID,
                snapToWorkspaceLayout: false,
                placeInFrontColumn: true
              )
            )
          )
        }

      case let .createBoundSurface(id, surface, at, workspaceID, title):
        state.windowPicker = nil
        state.webAddressSheet = nil
        guard state.roomID != nil, state.canvas.nodes[id: id] == nil else {
          return .none
        }
        guard workspaceID == nil
          || state.canvas.workspaces.contains(where: { $0.id == workspaceID })
        else { return .none }
        let kind = surface.kind
        let size = defaultSize(for: kind)
        let frame: CanvasRect
        if let at {
          frame = CanvasFeature.freeFrame(
            size: size,
            near: at,
            avoiding: state.canvas.nodes.map(\.frame)
          )
        } else {
          frame = Self.agentPlacementFrame(
            size: size,
            workspaceID: workspaceID,
            occupiesSlot: kind.occupiesLayoutSlot,
            in: state.canvas
          )
        }
        let content: String
        let resolvedTitle: String
        switch surface {
        case let .web(address):
          content = address.contentValue
          resolvedTitle = title.isEmpty ? address.displayName : title
        case let .window(binding):
          content = binding.contentValue
          resolvedTitle =
            title.isEmpty
            ? (binding.applicationName.isEmpty ? binding.displayName : binding.applicationName)
            : title
        }
        state.canvas.nodes.append(
          CanvasNode(
            id: id,
            kind: kind,
            title: resolvedTitle,
            frame: frame,
            content: content,
            workspaceID: workspaceID
          )
        )
        state.canvas.selection = [id]
        state.canvas.focusedNodeID = id
        return persistCanvasEffect(state: state)

      case let .pagesDropped(addresses, at):
        guard state.roomID != nil, !addresses.isEmpty else { return .none }
        @Dependency(\.uuid) var uuid
        var claimed: [CanvasRect] = []
        var created: [CanvasNodeID] = []
        for (index, address) in addresses.enumerated() {
          var id = CanvasNodeID(rawValue: uuid())
          while state.canvas.nodes[id: id] != nil {
            id = CanvasNodeID(rawValue: uuid())
          }
          let cascade = Double(index) * CanvasFeature.multiDropCascade
          let center = CanvasPoint(x: at.x + cascade, y: at.y + cascade)
          let frame = CanvasFeature.freeFrame(
            size: defaultSize(for: .web),
            near: center,
            avoiding: state.canvas.nodes.map(\.frame) + claimed
          )
          claimed.append(frame)
          created.append(id)
          state.canvas.nodes.append(
            CanvasNode(
              id: id,
              kind: .web,
              title: address.displayName,
              frame: frame,
              content: address.contentValue,
              workspaceID: nil
            )
          )
        }
        state.canvas.selection = Set(created)
        state.canvas.focusedNodeID = created.last
        return persistCanvasEffect(state: state)

      case let .windowPickerSubmitted(nodeID, binding):
        state.windowPicker = nil
        guard let node = state.canvas.nodes[id: nodeID], node.kind == .windowStream else {
          return .none
        }
        // A window-stream tile has no body of its own, so the binding lives in
        // the text column every tile already has.
        state.canvas.nodes[id: nodeID]?.content = binding.contentValue
        // A tile still called "Window" takes the source's name, the way a
        // freshly-created tile would have been named had the window been known.
        if node.title == defaultTitle(for: .windowStream) || node.title.isEmpty {
          state.canvas.nodes[id: nodeID]?.title = binding.applicationName.isEmpty
            ? binding.displayName
            : binding.applicationName
        }
        state.canvas.selection = [nodeID]
        state.canvas.focusedNodeID = nodeID
        return persistCanvasEffect(state: state)

      case let .webAddressSubmitted(nodeID, address):
        guard let node = state.canvas.nodes[id: nodeID], node.kind == .web,
          node.taskReview == nil
        else { return .none }
        state.canvas.nodes[id: nodeID]?.content = address.contentValue
        // A tile still called "Web" takes the host name, the way a freshly
        // created window-stream tile takes the source app's name.
        if node.title == defaultTitle(for: .web) || node.title.isEmpty {
          state.canvas.nodes[id: nodeID]?.title = address.displayName
        }
        state.canvas.selection = [nodeID]
        state.canvas.focusedNodeID = nodeID
        return persistCanvasEffect(state: state)

      case let .windowStreamUnbound(nodeID):
        guard let node = state.canvas.nodes[id: nodeID],
          node.kind == .windowStream,
          !node.content.isEmpty
        else { return .none }
        state.canvas.nodes[id: nodeID]?.content = ""
        return persistCanvasEffect(state: state)

      case let .roomSettingsTapped(roomID):
        // Prefill from the outline so a non-active room can be edited without
        // loading its canvas first. Fall back to live state for the active one.
        if let room = state.outline.first(where: { $0.id == roomID }) {
          state.roomSettings = RoomSettingsTarget(
            roomID: roomID,
            name: room.name,
            directoryPath: room.directoryPath,
            isLobby: room.isLobby
          )
        } else if state.roomID == roomID {
          state.roomSettings = RoomSettingsTarget(
            roomID: roomID,
            name: state.roomName ?? "",
            directoryPath: state.roomDirectory,
            isLobby: state.isLobby
          )
        }
        return .none

      case .roomSettingsCancelled:
        state.roomSettings = nil
        return .none

      case let .roomPinChanged(roomID, tint):
        return .run { send in
          let outline = await withErrorReporting {
            try await RoomStore.setRoomPin(roomID: roomID, tint: tint)
          }
          if let outline {
            await send(.outlineLoaded(outline))
          }
        }

      case let .roomSettingsSubmitted(name, directoryPath):
        let roomID = state.roomSettings?.roomID ?? state.roomID
        guard let roomID else { return .none }
        let isLobby =
          state.roomSettings?.isLobby
          ?? state.outline.first(where: { $0.id == roomID })?.isLobby
          ?? (state.roomID == roomID && state.isLobby)
        state.roomSettings = nil
        if isLobby {
          return .none
        }
        if state.roomID == roomID {
          state.roomName = name
          state.roomDirectory = directoryPath
        }
        if let index = state.outline.firstIndex(where: { $0.id == roomID }) {
          state.outline[index].name = name
          state.outline[index].directoryPath = directoryPath
        }
        return .run { send in
          let outline = await withErrorReporting {
            try await RoomStore.updateRoom(
              roomID: roomID,
              name: name,
              directoryPath: directoryPath
            )
          }
          if let outline {
            await send(.outlineLoaded(outline))
          }
        }

      case .soundtrackPickerTapped:
        state.isSoundtrackPickerPresented = true
        return .none

      case .soundtrackPickerDismissed:
        state.isSoundtrackPickerPresented = false
        return .none

      case let .soundtrackSet(soundtrack):
        state.soundtrack = soundtrack
        return .run { _ in
          await withErrorReporting {
            try await AppSettingsStore.setSoundtrack(soundtrack)
          }
        }

      case let .closeRoomTapped(roomID):
        guard let room = state.outline.first(where: { $0.id == roomID }), !room.isLobby else {
          return .none
        }
        state.roomClose = RoomCloseTarget(
          roomID: roomID,
          name: room.name,
          workspaceCount: room.workspaces.count,
          tileCount: room.tileCount
        )
        return .none

      case .goHomeTapped:
        guard let lobby = state.outline.first(where: \.isLobby) else { return .none }
        guard lobby.id != state.roomID else { return .none }
        return .send(
          .workspaceSelected(roomID: lobby.id, workspaceID: nil, source: .sidebar)
        )

      case .roomCloseCancelled:
        state.roomClose = nil
        return .none

      case .roomCloseConfirmed:
        guard let target = state.roomClose else { return .none }
        if state.outline.first(where: { $0.id == target.roomID })?.isLobby == true {
          state.roomClose = nil
          return .none
        }
        let closedID = target.roomID
        let wasActive = state.roomID == closedID
        state.roomClose = nil
        return deleteRoom(id: closedID, wasActive: wasActive)

      case .undoRequested:
        // Whatever the card offered to undo is being undone (or there is
        // nothing to undo) — either way it has no further business on screen.
        state.undoToast = nil
        var current = CanvasMemento(
          nodes: state.canvas.nodes,
          workspaces: state.canvas.workspaces
        )
        // No-op edits can leave mementos identical to the present; they are
        // not steps. Split metadata is ignored here so a post-split canvas
        // still matches a snapshot of the same nodes.
        while let last = state.undoStack.last,
          last.nodes == current.nodes, last.workspaces == current.workspaces
        {
          state.undoStack.removeLast()
        }
        guard let memento = state.undoStack.popLast() else { return .none }
        current.split = memento.split
        state.redoStack.append(current)
        return applyHistory(memento, state: &state)

      case .undoToastDismissed:
        state.undoToast = nil
        return .none

      case .redoRequested:
        var current = CanvasMemento(
          nodes: state.canvas.nodes,
          workspaces: state.canvas.workspaces
        )
        while let last = state.redoStack.last,
          last.nodes == current.nodes, last.workspaces == current.workspaces
        {
          state.redoStack.removeLast()
        }
        guard let memento = state.redoStack.popLast() else { return .none }
        current.split = memento.split
        state.undoStack.append(current)
        return applyHistory(memento, state: &state)

      case let .agent(.createTile(id, kind, workspaceID, title, content)):
        guard state.roomID != nil, state.canvas.nodes[id: id] == nil else { return .none }
        guard workspaceID == nil
          || state.canvas.workspaces.contains(where: { $0.id == workspaceID })
        else { return .none }
        let size = defaultSize(for: kind)
        let frame = Self.agentPlacementFrame(
          size: size,
          workspaceID: workspaceID,
          occupiesSlot: kind.occupiesLayoutSlot,
          in: state.canvas
        )
        state.canvas.nodes.append(
          CanvasNode(
            id: id,
            kind: kind,
            title: title.isEmpty ? defaultTitle(for: kind) : title,
            frame: frame,
            // Only a note has a body; the other kinds are windows onto
            // something that lives outside the tile. An agent tile is the one
            // exception, and not really a body: it stores which CLI it enters,
            // so a tool that cannot write it can only make a toolless shell.
            content: Self.storedContent(for: kind, content),
            workspaceID: workspaceID,
            stickyColor: kind == .sticky ? .standard : nil
          )
        )
        // Creating is using: the new tile is what the user is now working on,
        // exactly as if they had made it from the canvas menu.
        state.canvas.selection = [id]
        state.canvas.focusedNodeID = id
        return persistCanvasEffect(state: state)

      case let .agent(.updateTile(id, title, content)):
        guard var node = state.canvas.nodes[id: id] else { return .none }
        if let title { node.title = title }
        // Every kind has a title; only self-titling kinds have a body to
        // rewrite — and the body brings the derived title with it, or the
        // next keystroke would overwrite whatever the tool set.
        if let content, node.kind.hasEditableBody {
          node.content = content
          if title == nil, node.kind.isSelfTitling {
            node.title = CanvasFeature.noteTitle(for: content, kind: node.kind)
          }
          if node.kind == .text {
            node.frame.size = TextTileMetrics.fittedSize(
              for: node.content,
              width: node.frame.width, hasProfile: node.effectiveProfile != nil
            )
          }
        }
        guard node != state.canvas.nodes[id: id] else { return .none }
        state.canvas.nodes[id: id] = node
        return persistCanvasEffect(state: state)

      case let .agent(.createWorkspace(id, roomID, name, directoryPath, shortcutDigit)):
        let isLoadedRoom = roomID == state.roomID
        let regionFrame =
          isLoadedRoom
          ? Self.freeRegionFrame(
            near: state.canvas.viewport.center,
            avoiding: state.canvas.workspaces.map(\.frame) + state.canvas.nodes.map(\.frame)
          )
          // Another room's canvas is not loaded — leave geometry zero. Opening
          // that room runs `placeUnplacedWorkspaces` so the region is drawable.
          : CanvasRect.zero
        return .run { send in
          let outline = await withErrorReporting {
            try await RoomStore.createWorkspace(
              id: id,
              roomID: roomID,
              name: name,
              directoryPath: directoryPath,
              frame: regionFrame,
              shortcutDigit: shortcutDigit
            )
          }
          if let outline {
            await send(.outlineLoaded(outline))
          }
          // Refreshing regions only makes sense for the canvas on screen.
          guard isLoadedRoom else { return }
          let regions = await withErrorReporting {
            try await RoomStore.loadRegions(roomID: roomID)
          }
          if let regions {
            await send(.canvas(.regionsLoaded(regions)))
            if let placed = regions.first(where: { $0.id == id }) {
              await send(.canvas(.focusRegion(placed, fit: true)))
            }
          }
        }

      case let .agent(.focusWorkspace(workspaceID)):
        return focusWorkspaceInLoadedRoom(workspaceID, state: &state)

      case let .agent(.focusTile(id)):
        guard state.canvas.nodes[id: id] != nil else { return .none }
        return .send(.canvas(.focusTile(id, fit: false)))

      case let .tilePopOutRequested(id):
        return Self.popOut(id, alwaysOnTop: nil, state: &state)

      case let .tilePopInRequested(id):
        guard state.poppedOutTiles.removeValue(forKey: id) != nil else { return .none }
        state.canvas.poppedOutTileIDs = Set(state.poppedOutTiles.keys)
        return .none

      case let .popOutFocusRequestConsumed(revision):
        if state.popOutFocusRequest?.revision == revision { state.popOutFocusRequest = nil }
        return .none

      case let .canvas(.toggleMaximized(id)):
        // CanvasFeature ignores it for a popped-out tile; looking at it means
        // its window.
        _ = Self.requestPopOutFocus(id, state: &state)
        return .none

      case let .tilePopOutAlwaysOnTopChanged(id, onTop):
        guard state.poppedOutTiles[id] != nil else { return .none }
        state.poppedOutTiles[id]?.isAlwaysOnTop = onTop
        return .none

      case let .agent(.popOutTile(id, poppedOut, alwaysOnTop)):
        guard poppedOut else { return .send(.tilePopInRequested(id)) }
        return Self.popOut(id, alwaysOnTop: alwaysOnTop, state: &state)

      case let .agent(.setTileShortcut(id, digit)):
        guard state.canvas.nodes[id: id] != nil else { return .none }
        guard digit.map(CanvasNode.shortcutDigits.contains) ?? true else { return .none }
        // Mutated here rather than forwarded to `.canvas(.setTileShortcut)` so
        // this action alone carries the edit — one memento, one undo step.
        state.canvas.setShortcut(digit, forNode: id)
        return persistCanvasEffect(state: state)

      case let .agent(.createRoom(id, workspaceID, name, workspaceName, directoryPath, opens)):
        return .run { send in
          let outline = await withErrorReporting {
            try await RoomStore.createRoom(
              id: id,
              workspaceID: workspaceID,
              name: name,
              workspaceName: workspaceName,
              directoryPath: directoryPath
            )
          }
          if let outline {
            await send(.outlineLoaded(outline))
          }
          // A room nobody is looking at is invisible work; opening it is what
          // makes the creation something the user can see.
          if opens {
            await send(.agent(.openRoom(roomID: id, workspaceID: workspaceID)))
          }
        }

      case let .agent(.openRoom(roomID, workspaceID)):
        // Same path the sidebar takes, including the outgoing room's flush.
        // workspaceID may be nil — a room of free tiles has nothing to activate.
        return .send(
          .workspaceSelected(roomID: roomID, workspaceID: workspaceID, source: .sidebar)
        )

      case let .agent(.updateRoom(name, directoryPath)):
        guard state.roomID != nil, !state.isLobby else { return .none }
        return .send(
          .roomSettingsSubmitted(
            name: name,
            directoryPath: directoryPath
          )
        )

      case let .agent(.pinRoom(roomID, tint)):
        return .send(.roomPinChanged(roomID: roomID, tint: tint))

      case let .agent(.deleteRoom(roomID)):
        guard let room = state.outline.first(where: { $0.id == roomID }), !room.isLobby else {
          return .none
        }
        let wasActive = state.roomID == roomID
        state.roomClose = nil
        return deleteRoom(id: roomID, wasActive: wasActive)

      case let .agent(.updateWorkspace(id, name, summary, accent, shortcutDigit, isFolded, anchor)):
        guard let region = state.canvas.workspaces.first(where: { $0.id == id })
        else { return .none }
        var effects: [Effect<Action>] = []
        if let accent, accent != region.accent {
          effects.append(.send(.canvas(.regionAccentChanged(id: id, accent: accent))))
        }
        if let shortcutDigit {
          guard CanvasWorkspace.isValidShortcut(shortcutDigit),
            !state.canvas.workspaces.contains(where: {
              $0.id != id && $0.shortcutDigit == shortcutDigit
            })
          else { return .none }
          effects.append(.send(.setWorkspaceShortcut(workspaceID: id, digit: shortcutDigit)))
        }
        if name != nil || summary != nil {
          state.workspaceRename = WorkspaceRenameTarget(
            workspaceID: id,
            name: name ?? region.name,
            summary: summary ?? region.summary
          )
          effects.append(
            .send(
              .workspaceRenameSubmitted(
                name: name ?? region.name,
                summary: summary ?? region.summary
              )
            )
          )
        }
        if let isFolded, isFolded != region.isFolded {
          effects.append(.send(.workspaceFoldToggleRequested(workspaceID: id)))
        }
        if let anchor, region.anchor != anchor {
          effects.append(
            .send(
              .workspaceHubMoveCommitted(
                workspaceID: id,
                anchor: anchor,
                memberFrameUpdates: []
              )
            )
          )
        }
        return .concatenate(effects)

      case let .agent(.deleteWorkspace(id, deleteTiles)):
        guard let region = state.canvas.workspaces.first(where: { $0.id == id })
        else { return .none }
        // The confirmation sheet's own path, filled in as the sheet would have:
        // the undo card, the tile sweep and the outline refresh all come free.
        state.workspaceDelete = WorkspaceDeleteTarget(
          workspaceID: id,
          name: region.name,
          tileCount: state.canvas.nodes.filter { $0.workspaceID == id }.count
        )
        return .send(.workspaceDeleteConfirmed(deleteTiles: deleteTiles))

      case let .agent(.moveTile(id, frame, raise)):
        guard let node = state.canvas.nodes[id: id] else { return .none }
        var effects: [Effect<Action>] = []
        if let frame, frame != node.frame {
          effects.append(.send(.canvas(.nodesMoved([CanvasNodeFrameUpdate(id: id, frame: frame)]))))
        }
        // Draw order is the array order, and last is on top — the same raise a
        // click performs.
        if raise, state.canvas.nodes.last?.id != id {
          let order = state.canvas.nodes.map(\.id).filter { $0 != id } + [id]
          effects.append(.send(.canvas(.nodesReordered(order))))
        }
        return .concatenate(effects)

      case let .agent(.deleteTile(id)):
        guard state.canvas.nodes[id: id] != nil else { return .none }
        // The tile's own close button: removes exactly this one, and offers the
        // undo card that every deletion gets.
        return .send(.canvas(.closeNode(id)))

      case let .agent(.present(target)):
        switch target {
        case let .tile(id):
          guard state.canvas.nodes[id: id] != nil else { return .none }
          // Raise its window; the Task view, if up, stays.
          if Self.requestPopOutFocus(id, state: &state) { return .none }
          if let immersion = state.canvas.taskImmersion {
            if id == immersion.sessionTileID {
              state.canvas.showTaskSurface(nil)
              return .none
            }
            state.canvas.exitTaskImmersion(restoringOrigin: false)
          }
          // `toggleMaximized` means "the button was pressed"; an agent asking
          // for fullscreen must not close it because it happens to be up.
          guard state.canvas.maximizedNodeID != id else { return .none }
          return .send(.canvas(.toggleMaximized(id)))
        case let .workspace(id):
          return focusWorkspaceInLoadedRoom(id, state: &state)
        case .none:
          guard state.canvas.isPresentingMaximize else { return .none }
          return .send(.canvas(.exitMaximized))
        }

      case let .agent(.selectTiles(ids)):
        let known = ids.filter { state.canvas.nodes[id: $0] != nil }
        return .send(.canvas(.selectionChanged(known)))

      case let .agent(.setCamera(viewport, settled)):
        // Settled frames take the durable path (`viewportSettled` → persist).
        // Transient frames only move the live camera.
        return .send(
          settled
            ? .canvas(.viewportSettled(viewport))
            : .canvas(.viewportMoved(viewport))
        )

      case let .agent(.setBackgroundStyle(style)):
        guard style != state.canvas.backgroundStyle else { return .none }
        return .send(.canvas(.backgroundStyleChanged(style)))

      case .agent(.undo):
        return .send(.undoRequested)

      case .agent(.redo):
        return .send(.redoRequested)

      case .agent(.lock):
        return .send(.lockMosaic())

      case let .lockMosaic(visual):
        state.isAppLocked = true
        state.lockVisual = visual
        state.cancelFocusWalk()
        return .none

      case .unlockMosaic:
        state.isAppLocked = false
        return .none

      case let .tasksLoaded(tasks):
        state.tasks = tasks
        state.canvas.taskSessionTileIDs = Set(tasks.map(\.sessionTileID))
        return .none

      case let .taskImmersionRequested(ownerID, viewport):
        guard state.phase == .ready, !state.isAppLocked, !state.isModalSheetPresented,
          let task = state.tasks.first(where: { $0.sessionTileID == ownerID }),
          let owner = state.canvas.nodes[id: ownerID],
          (try? TaskSessionBinding.configuration(for: owner)) != nil
        else { return .none }
        if state.canvas.taskImmersion?.taskID == task.id {
          state.canvas.showTaskSurface(nil)
          return .none
        }
        state.cancelFocusWalk()
        let originViewport = state.overview?.originViewport ?? viewport
        let originSelection = state.overview?.originSelection ?? state.canvas.selection
        let originFocused = state.overview?.originFocused ?? state.canvas.focusedNodeID
        state.cancelOverview()
        var immersion = TaskImmersion(
          taskID: task.id, title: task.title, sessionTileID: ownerID,
          originViewport: originViewport, originSelection: originSelection,
          originFocusedNodeID: originFocused
        )
        immersion.receipt = state.taskReviewReceipts[task.id]
        state.canvas.taskImmersion = immersion
        state.canvas.maximizedNodeID = nil
        state.canvas.maximizedRegionID = nil
        state.canvas.showTaskSurface(nil)
        state.canvas.viewport = originViewport
        return .none

      case let .taskPrimeReviewReceipt(taskID, summary):
        guard state.tasks.contains(where: { $0.id == taskID }) else { return .none }
        state.taskReviewReceipts[taskID] = summary
        if var immersion = state.canvas.taskImmersion, immersion.taskID == taskID {
          immersion.receipt = summary
          state.canvas.taskImmersion = immersion
        }
        return .none

      case let .taskReviewDelivered(completion):
        guard let task = state.tasks.first(where: { $0.id == completion.taskID }),
          task.sessionTileID == completion.ownerTileID
        else { return .none }
        if let review = state.canvas.nodes[id: completion.reviewTileID], review.taskReview?.taskID != task.id {
          return .none
        }
        let isOnLoadedCanvas = state.canvas.nodes[id: completion.reviewTileID] != nil
        let receipt: String
        switch completion.receipt.decision {
        case .approved: receipt = "Approved · Sent to this session"
        case .changesRequested: receipt = "Changes requested · Sent to this session"
        case .staleApproval: receipt = "Approval not applied · The review changed"
        }
        state.taskReviewReceipts[task.id] = receipt
        if var immersion = state.canvas.taskImmersion, immersion.taskID == task.id {
          immersion.receipt = receipt
          state.canvas.taskImmersion = immersion
          if immersion.reviewTileID == completion.reviewTileID {
            state.canvas.showTaskSurface(nil)
          }
        }
        state.completedTaskReviewTileIDs.insert(completion.reviewTileID)
        canvasSaveSequence.completeTaskReview(completion.reviewTileID, taskID: completion.taskID)
        state.canvas.nodes.remove(id: completion.reviewTileID)
        state.canvas.selection.remove(completion.reviewTileID)
        if state.canvas.focusedNodeID == completion.reviewTileID {
          state.canvas.focusedNodeID = nil
        }
        if state.canvas.maximizedNodeID == completion.reviewTileID {
          state.canvas.maximizedNodeID = nil
        }
        state.pruneFocusMRU()
        if isOnLoadedCanvas { return persistCanvasEffect(state: state) }
        return .run { _ in
          await withErrorReporting { try await TaskStore.removeCompletedReview(completion) }
        }

      case let .taskStartRequested(sourceID):
        guard let source = state.canvas.nodes[id: sourceID],
          source.kind == .terminal || source.kind == .agent
        else { return .none }
        @Dependency(\.uuid) var uuid
        state.taskError = nil
        state.taskStartRequestID = uuid()
        state.taskStart = TaskStartTarget(sourceTileID: sourceID)
        return .none

      case let .taskStartAtPointRequested(point, viewport):
        guard state.phase == .ready, state.roomID != nil, !state.isAppLocked,
          !state.isModalSheetPresented, !state.canvas.isPresentingMaximize,
          !state.canvas.isPresentingTask
        else { return .none }
        @Dependency(\.uuid) var uuid
        let requestID = uuid()
        state.taskError = nil
        state.taskStartRequestID = requestID
        state.taskStart = .canvas(id: requestID, placement: point, viewport: viewport)
        return .none

      case .taskStartCancelled:
        let cancelsPending = state.taskStartRequestID != nil
          && state.taskStartRequestID == state.pendingTaskRequestID
        state.taskStart = nil
        state.taskStartRequestID = nil
        state.taskError = nil
        guard cancelsPending, let pendingOwner = state.pendingTaskOwner else { return .none }
        if state.pendingTaskOriginalOwner == nil {
          state.canvas.nodes.remove(id: pendingOwner)
          state.canvas.selection.remove(pendingOwner)
          if state.canvas.focusedNodeID == pendingOwner { state.canvas.focusedNodeID = nil }
          if state.canvas.maximizedNodeID == pendingOwner { state.canvas.maximizedNodeID = nil }
          state.pruneFocusMRU()
        } else if let original = state.pendingTaskOriginalOwner,
          var owner = state.canvas.nodes[id: pendingOwner] {
          owner.content = original.content
          owner.profile = original.profile
          state.canvas.nodes[id: pendingOwner] = owner
        }
        return .none

      case let .taskPiSubmitted(title, goal, workingDirectory):
        return Self.newConversationTask(state: &state, tool: .pi, title: title, goal: goal, workingDirectory: workingDirectory)

      case let .taskCodexSubmitted(title, goal, workingDirectory):
        return Self.newConversationTask(state: &state, tool: .codex, title: title, goal: goal, workingDirectory: workingDirectory)

      case let .taskGrokSubmitted(title, goal, workingDirectory):
        return Self.newConversationTask(state: &state, tool: .grok, title: title, goal: goal, workingDirectory: workingDirectory)

      case let .taskClaudeSubmitted(title, goal, workingDirectory):
        return Self.newConversationTask(state: &state, tool: .claude, title: title, goal: goal, workingDirectory: workingDirectory)

      case let .taskKiroSubmitted(title, goal, workingDirectory):
        return Self.newConversationTask(state: &state, tool: .kiro, title: title, goal: goal, workingDirectory: workingDirectory)

      case let .taskGenericSubmitted(title, goal, workingDirectory, command):
        guard let parsed = GenericTaskCommand(command) else {
          state.taskError = "Enter a command such as `gemini` or `agy {prompt}`."
          return .none
        }
        return Self.newConversationTask(
          state: &state, tool: .generic, title: title, goal: goal, workingDirectory: workingDirectory,
          command: parsed.text)

      case .taskLaunchConsumed:
        state.taskLaunchRequested = nil
        return .none

      case let .taskSessionConfirmed(ownerID, configuration):
        guard let task = state.tasks.first(where: { $0.sessionTileID == ownerID }),
          var owner = state.canvas.nodes[id: task.sessionTileID],
          owner.agentConfiguration?.tool == configuration.tool,
          owner.agentConfiguration?.sessionID == configuration.sessionID
            || (configuration.tool.taskCapability?.idSource == .adoptedFromFirstToolCall
              && owner.agentConfiguration?.sessionID == nil && configuration.sessionID != nil),
          owner.agentConfiguration?.workingDirectory == configuration.workingDirectory,
          owner.agentConfiguration?.sessionFile == nil || owner.agentConfiguration?.sessionFile == configuration.sessionFile,
          configuration.requiresExplicitResume == true
        else { return .none }
        owner.content = configuration.contentValue
        state.canvas.nodes[id: ownerID] = owner
        return persistCanvasEffect(state: state)

      case let .taskSubmitted(title, goal, ownerID, displayedConfiguration):
        guard state.pendingTaskOwner == nil, let target = state.taskStart,
          let requestID = state.taskStartRequestID, let roomID = state.roomID,
          let source = state.canvas.nodes[id: target.sourceTileID ?? ownerID],
          source.kind == .terminal || source.kind == .agent
        else { return .none }
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let goal = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, !goal.isEmpty else {
          state.taskError = "Enter a title and goal."
          return .none
        }
        let expectedConfiguration: AgentTileConfiguration
        do {
          if state.newTaskSessionOwner == ownerID,
            let fresh = state.canvas.nodes[id: ownerID]?.agentConfiguration,
            fresh.tool.taskCapability?.idSource == .adoptedFromFirstToolCall,
            fresh.sessionID == nil, fresh.sessionFile == nil
          {
            // A new Codex owner has no id until its own first tool call reports it.
            expectedConfiguration = fresh
          } else {
            expectedConfiguration = try TaskSessionBinding.configuration(for: state.canvas.nodes[id: ownerID])
          }
          if expectedConfiguration.tool == .prime,
            TaskSessionBinding.primeReference(for: expectedConfiguration) == nil
          {
            throw TaskSessionError.unconfirmedSession
          }
          if expectedConfiguration.tool == .codex, state.newTaskSessionOwner != ownerID,
            TaskSessionBinding.codexReference(for: expectedConfiguration) == nil
          {
            throw TaskSessionError.unconfirmedSession
          }
          if expectedConfiguration.tool == .claude, state.newTaskSessionOwner != ownerID,
            TaskSessionBinding.claudeReference(for: expectedConfiguration) == nil
          {
            throw TaskSessionError.unconfirmedSession
          }
          if expectedConfiguration.tool == .generic, state.newTaskSessionOwner != ownerID {
            throw TaskSessionError.unconfirmedSession
          }
          if expectedConfiguration.tool == .kiro, state.newTaskSessionOwner != ownerID,
            TaskSessionBinding.kiroReference(for: expectedConfiguration) == nil
          {
            throw TaskSessionError.unconfirmedSession
          }
          if expectedConfiguration.tool == .grok, state.newTaskSessionOwner != ownerID,
            TaskSessionBinding.grokReference(for: expectedConfiguration) == nil
          {
            throw TaskSessionError.unconfirmedSession
          }
          if let displayedConfiguration {
            guard displayedConfiguration.tool == expectedConfiguration.tool,
              displayedConfiguration.sessionID == expectedConfiguration.sessionID,
              displayedConfiguration.workingDirectory == expectedConfiguration.workingDirectory,
              displayedConfiguration.sessionFile == expectedConfiguration.sessionFile
            else { throw TaskSessionError.sessionUnavailable }
          }
          guard !state.tasks.contains(where: { $0.sessionTileID == ownerID }) else {
            throw TaskSessionError.ownerAlreadyBound
          }
        } catch {
          state.taskError = error.localizedDescription
          return .none
        }
        @Dependency(\.uuid) var uuid
        @Dependency(\.date.now) var now
        let task = MosaicTask(
          id: uuid(), title: title, goal: goal, sourceTileID: source.id,
          sessionTileID: ownerID, createdAt: now
        )
        let newOwner = state.newTaskSessionOwner == ownerID ? state.canvas.nodes[id: ownerID] : nil
        let originalOwner = newOwner == nil ? state.canvas.nodes[id: ownerID] : nil
        state.pendingTaskOwner = ownerID
        state.pendingTaskStart = target
        state.pendingTaskRoomID = roomID
        state.pendingTaskRequestID = requestID
        state.pendingTaskOriginalOwner = originalOwner
        if var owner = state.canvas.nodes[id: ownerID] {
          var locked = expectedConfiguration
          locked.requiresExplicitResume = true
          if owner.profile != nil { locked.profile = nil }
          owner.content = locked.contentValue
          state.canvas.nodes[id: ownerID] = owner
        }
        let nodes = Array(state.canvas.nodes)
        let workspaces = state.canvas.workspaceDomains
        let viewport = state.canvas.viewport
        let background = state.canvas.backgroundStyle
        let token = canvasSaveSequence.next(roomID: roomID)
        return .run { send in
          do {
            if let newOwner {
              if newOwner.agentConfiguration?.tool == .codex {
                try await TaskStore.createCodex(task, roomID: roomID, owner: newOwner)
              } else if newOwner.agentConfiguration?.tool == .grok {
                try await TaskStore.createGrok(task, roomID: roomID, owner: newOwner)
              } else if newOwner.agentConfiguration?.tool == .claude {
                try await TaskStore.createClaude(task, roomID: roomID, owner: newOwner)
              } else if newOwner.agentConfiguration?.tool == .kiro {
                try await TaskStore.createKiro(task, roomID: roomID, owner: newOwner)
              } else if newOwner.agentConfiguration?.tool == .generic {
                try await TaskStore.createGeneric(task, roomID: roomID, owner: newOwner)
              } else {
                try await TaskStore.createPi(task, roomID: roomID, owner: newOwner)
              }
            } else {
              try await RoomStore.persistCanvas(
                roomID: roomID, viewport: viewport, backgroundStyle: background,
                workspaces: workspaces, nodes: nodes, saveToken: token
              )
              try await TaskStore.create(task, expectedConfiguration: expectedConfiguration)
            }
            await send(.taskCreated(task, expectedConfiguration))
          } catch {
            await send(.taskFailed(error.localizedDescription, ownerID: ownerID, configuration: expectedConfiguration))
          }
        }

      case let .taskCreated(task, expectedConfiguration):
        guard state.pendingTaskOwner == task.sessionTileID,
          let requestID = state.pendingTaskRequestID
        else { return .none }
        let target = state.pendingTaskStart
        let originalOwner = state.pendingTaskOriginalOwner
        let newOwner = state.newTaskSessionOwner == task.sessionTileID
        let isCurrent = requestID == state.taskStartRequestID
          && target == state.taskStart && state.pendingTaskRoomID == state.roomID
          && state.canvas.nodes[id: task.sessionTileID] != nil
        guard isCurrent else {
          if state.pendingTaskRoomID == state.roomID {
            if newOwner, state.canvas.nodes[id: task.sessionTileID] != nil {
              state.canvas.nodes.remove(id: task.sessionTileID)
              state.canvas.selection.remove(task.sessionTileID)
              if state.canvas.focusedNodeID == task.sessionTileID { state.canvas.focusedNodeID = nil }
              if state.canvas.maximizedNodeID == task.sessionTileID { state.canvas.maximizedNodeID = nil }
              state.pruneFocusMRU()
            } else if let originalOwner, var owner = state.canvas.nodes[id: task.sessionTileID] {
              owner.content = originalOwner.content
              owner.profile = originalOwner.profile
              state.canvas.nodes[id: task.sessionTileID] = owner
            }
          }
          return .run { send in
            await withErrorReporting {
              try await TaskStore.cancelCreation(
                taskID: task.id, ownerID: task.sessionTileID, originalOwner: originalOwner
              )
            }
            await send(.taskCreationCleanedUp(requestID))
          }
        }
        state.newTaskSessionOwner = nil
        state.pendingTaskOwner = nil
        state.pendingTaskStart = nil
        state.pendingTaskRoomID = nil
        state.pendingTaskRequestID = nil
        state.pendingTaskOriginalOwner = nil
        state.taskStartRequestID = nil
        if !state.tasks.contains(where: { $0.id == task.id }) { state.tasks.append(task) }
        state.canvas.taskSessionTileIDs = Set(state.tasks.map(\.sessionTileID))
        if state.taskStart == target {
          state.taskStart = nil
          state.taskError = nil
        }
        if newOwner { state.taskLaunchRequested = task.id }
        if var owner = state.canvas.nodes[id: task.sessionTileID] {
          var configuration = expectedConfiguration
          configuration.requiresExplicitResume = true
          if owner.profile != nil { configuration.profile = nil }
          owner.kind = .agent
          owner.content = configuration.contentValue
          state.canvas.nodes[id: owner.id] = owner
        }
        let save = persistCanvasEffect(state: state)
        if case let .canvas(_, _, viewport)? = target {
          return .merge(save, .send(.taskImmersionRequested(ownerID: task.sessionTileID, viewport: viewport)))
        }
        return save

      case let .taskFailed(message, ownerID, expectedConfiguration):
        guard state.pendingTaskOwner == ownerID,
          let requestID = state.pendingTaskRequestID
        else { return .none }
        let originalOwner = state.pendingTaskOriginalOwner
        let failedNewOwner = state.newTaskSessionOwner == ownerID
        let isSameRoom = state.pendingTaskRoomID == state.roomID
        let isCurrent = requestID == state.taskStartRequestID
          && state.pendingTaskStart == state.taskStart && isSameRoom
        state.newTaskSessionOwner = nil
        state.pendingTaskOwner = nil
        state.pendingTaskStart = nil
        state.pendingTaskRoomID = nil
        state.pendingTaskRequestID = nil
        state.pendingTaskOriginalOwner = nil
        if failedNewOwner, isSameRoom,
          state.canvas.nodes[id: ownerID]?.agentConfiguration == expectedConfiguration,
          !state.tasks.contains(where: { $0.sessionTileID == ownerID }) {
          state.canvas.nodes.remove(id: ownerID)
          state.canvas.selection.remove(ownerID)
          if state.canvas.focusedNodeID == ownerID { state.canvas.focusedNodeID = nil }
          state.pruneFocusMRU()
          if isCurrent { state.taskError = message }
          return persistCanvasEffect(state: state)
        }
        if !state.tasks.contains(where: { $0.sessionTileID == ownerID }),
          let originalOwner,
          var owner = state.canvas.nodes[id: ownerID] {
          owner.content = originalOwner.content
          owner.profile = originalOwner.profile
          state.canvas.nodes[id: ownerID] = owner
          if isCurrent { state.taskError = message }
          return persistCanvasEffect(state: state)
        }
        if let originalOwner, !isSameRoom {
          return .run { _ in
            await withErrorReporting { try await TaskStore.restoreOwner(ownerID, originalOwner: originalOwner) }
          }
        }
        guard isCurrent else { return .none }
        state.taskError = message
        return .none

      case let .taskContinueRolledBack(task, restored):
        state.tasks.removeAll { $0.id == task.id }
        state.canvas.taskSessionTileIDs = Set(state.tasks.map(\.sessionTileID))
        if var owner = state.canvas.nodes[id: task.sessionTileID] {
          owner.kind = restored.kind
          owner.content = restored.content
          owner.profile = restored.profile
          state.canvas.nodes[id: owner.id] = owner
        }
        let save = persistCanvasEffect(state: state)
        return .merge(save, .run { _ in
          await withErrorReporting {
            try await TaskStore.cancelCreation(
              taskID: task.id, ownerID: task.sessionTileID, originalOwner: restored)
          }
        })

      case let .taskCreationCleanedUp(requestID):
        guard state.pendingTaskRequestID == requestID else { return .none }
        let clearsForm = state.taskStartRequestID == requestID
        state.newTaskSessionOwner = nil
        state.pendingTaskOwner = nil
        state.pendingTaskStart = nil
        state.pendingTaskRoomID = nil
        state.pendingTaskRequestID = nil
        state.pendingTaskOriginalOwner = nil
        if clearsForm {
          state.taskStart = nil
          state.taskStartRequestID = nil
          state.taskError = nil
        }
        return .none

      case let .taskReviewReceived(id, taskID):
        guard state.roomID != nil, state.canvas.nodes[id: id] == nil,
          let task = state.tasks.first(where: { $0.id == taskID }),
          let owner = state.canvas.nodes[id: task.sessionTileID],
          (try? TaskSessionBinding.configuration(for: owner)) != nil,
          let frame = TaskReviewPlacement.frame(
            nextTo: owner.frame, avoiding: state.canvas.nodes.map(\.frame)
          )
        else {
          state.taskError = "The task session is not on this canvas, or no review space is available."
          return .none
        }
        state.canvas.nodes.append(CanvasNode(
          id: id, kind: .web, title: "Review · " + task.title, frame: frame,
          workspaceID: owner.workspaceID, taskReview: TaskReviewBinding(taskID: taskID)
        ))
        state.taskError = nil
        return persistCanvasEffect(state: state)

      case let .explanationOpened(id, taskID, url, title):
        guard state.roomID != nil, state.canvas.nodes[id: id] == nil,
          let task = state.tasks.first(where: { $0.id == taskID }),
          let owner = state.canvas.nodes[id: task.sessionTileID],
          (try? TaskSessionBinding.configuration(for: owner)) != nil,
          WebAddress(url) != nil,
          let frame = TaskReviewPlacement.frame(
            nextTo: owner.frame, avoiding: state.canvas.nodes.map(\.frame)
          )
        else {
          state.taskError = "The task session is not on this canvas, or no space is available for the explanation."
          return .none
        }
        state.canvas.nodes.append(CanvasNode(
          id: id, kind: .web, title: title, frame: frame,
          content: url, workspaceID: owner.workspaceID
        ))
        state.taskError = nil
        return persistCanvasEffect(state: state)

      case let .roomLoaded(snapshot):
        if state.roomID != snapshot.roomID {
          state.taskStart = nil
          state.taskStartRequestID = nil
          state.taskError = nil
        }
        state.roomID = snapshot.roomID
        state.roomName = snapshot.roomName
        state.isLobby = snapshot.isLobby
        state.activeWorkspaceID = snapshot.workspaceID
        state.activeWorkspaceDirectory = snapshot.workspaceDirectory
        state.roomDirectory = snapshot.roomDirectory
        state.cancelFocusWalk()
        state.cancelOverview()
        state.pathFocus = nil
        // A different room is a different history (also when arriving via close).
        state.undoStack = []
        state.redoStack = []
        state.pendingUndoCapture = nil
        state.expandedWorkspaceID = nil
        state.revealedWorkspaceMemberIDs.removeAll()
        state.pendingWorkspaceFocus = nil
        state.workspaceCameraRequest = nil
        state.canvas = CanvasFeature.State(
          nodes: IdentifiedArray(uniqueElements: snapshot.nodes),
          workspaceDomains: snapshot.workspaces,
          workspacePresentations: snapshot.workspacePresentations,
          viewport: snapshot.viewport,
          selection: [],
          focusedNodeID: nil,
          backgroundStyle: snapshot.backgroundStyle,
          viewSize: state.canvas.viewSize
        )
        state.canvas.taskSessionTileIDs = Set(state.tasks.map(\.sessionTileID))
        state.canvas.poppedOutTileIDs = Set(state.poppedOutTiles.keys)
        let completedReviews = state.completedTaskReviewTileIDs
        state.canvas.nodes.removeAll { completedReviews.contains($0.id) }
        state.phase = .ready
        return .none

      case .roomLoadFailed:
        state.phase = .ready
        return .none

      case let .tintChanged(tint):
        state.tint = tint
        return .none

      case .canvas(.createTile), .canvas(.cloneTile), .canvas(.filesDropped):
        return persistCanvasEffect(state: state)

      case .canvas(.deleteSelection), .canvas(.closeNode):
        state.pruneFocusMRU()
        return persistCanvasEffect(state: state)

      case let .mru(mruAction):
        return applyMRU(mruAction, state: &state)

      case let .overview(overviewAction):
        return applyOverview(overviewAction, state: &state)

      case let .jumpPalette(paletteAction):
        return applyJumpPalette(paletteAction, state: &state)

      case let .pathFocusSet(path, source):
        let roots = [state.activeWorkspaceDirectory, state.roomDirectory].compactMap { $0 }
        let next = RoomPathFocus.make(path: path, relativeTo: roots, sourceTileID: source)
        guard state.pathFocus != next else { return .none }
        state.pathFocus = next
        return .none

      case .canvas(.viewportSettled):
        if state.overview != nil || state.canvas.taskImmersion != nil { return .none }
        return persistCanvasEffect(state: state)

      case .canvas(.nodesMoved),
        .canvas(.moveToOpenSpace),
        .canvas(.backgroundStyleChanged),
        // Region geometry, tile draw order and a layout re-flow are all durable
        // canvas state. Without these the change only ever reached the database
        // if some *other* action happened to trigger a save afterwards — quit
        // right after picking a layout and it was gone.
        .canvas(.regionsChanged),
        // Loaded regions still persist their active workspace projection.
        .canvas(.regionsLoaded),
        .canvas(.nodesReordered),
        .canvas(.regionLayoutChanged),
        .canvas(.regionAccentChanged),
        .canvas(.regionWallpaperChanged),
        .canvas(.setTileShortcut),
        .canvas(.stickyColorChanged),
        .canvas(.bindHostedAgent):
        return persistCanvasEffect(state: state)

      case .canvas(.shortcutTriggered), .canvas(.focusTile):
        if state.overview != nil {
          state.cancelOverview()
        }
        Self.ensureFocusedMemberIsPresented(state: &state)
        Self.collapseWorkspaceForUnrelatedFocus(state: &state)
        // The camera went to the placeholder; the tile itself is its window.
        if case let .canvas(.focusTile(id, _)) = action {
          _ = Self.requestPopOutFocus(id, state: &state)
        } else if case let .canvas(.shortcutTriggered(digit)) = action,
          let id = state.canvas.nodes.first(where: { $0.shortcutDigit == digit })?.id
        {
          _ = Self.requestPopOutFocus(id, state: &state)
        }
        return persistCanvasEffect(state: state)

      case .canvas(.taskImmersionSurfaceRequested), .canvas(.taskImmersionExited):
        return .none

      case .canvas(.focusNode):
        Self.collapseWorkspaceForUnrelatedFocus(state: &state)
        return .none

      case .canvas(.nodeContentChanged):
        // Debounced on its own cancel ID so a burst of typing collapses into a
        // single write, without delaying geometry saves.
        let clock = clock
        return .run { send in
          try await clock.sleep(for: Self.contentPersistDebounce)
          await send(.persistContentDebounced)
        }
        .cancellable(id: CancelID.persistContent, cancelInFlight: true)

      case .persistContentDebounced:
        return persistCanvasEffect(state: state)

      case .prepareForTermination:
        canvasSaveSequence.invalidateAll()
        return .merge(
          .cancel(id: CancelID.persistCanvas),
          .cancel(id: CancelID.persistContent)
        )

      // High-frequency camera frames: live viewport only, no database write.
      case .canvas(.viewportMoved):
        return .none

      case .canvas:
        return .none
      }
    }

    Reduce { state, _ in
      state.canvas.suspendsTaskInputFocus = state.isJumpPalettePresented
        || state.focusWalk != nil || state.isModalSheetPresented || state.isAppLocked
      return .none
    }

    // Whitelist focus events land after the canvas child has updated
    // selection / focus, so a ⌘digit records the tile it just adopted.
    Reduce { state, action in
      state.recordFocusIfNeeded(for: action)
      return .none
    }

    // After canvas + app reducers: keep the staged memento only when structure
    // actually changed. Rejected or no-op "edits" drop the capture cleanly.
    Reduce { state, action in
      guard let capture = state.pendingUndoCapture else { return .none }
      state.pendingUndoCapture = nil
      let after = CanvasMemento(
        nodes: state.canvas.nodes,
        workspaces: state.canvas.workspaces
      )
      guard capture.memento != after else { return .none }
      guard capture.memento != state.undoStack.last else { return .none }
      state.undoStack.append(capture.memento)
      if state.undoStack.count > Self.undoLimit {
        state.undoStack.removeFirst()
      }
      state.redoStack.removeAll()
      if let message = capture.deletionToastMessage {
        state.undoToast = UndoToast(
          message: message,
          revision: (state.undoToast?.revision ?? 0) + 1
        )
      }
      return .none
    }
  }

  /// Places a workspace on the new checkout with Files, Git, and a shell.
  private func installWorktreeCluster(
    state: inout State,
    path: String,
    name: String,
    at: CanvasPoint,
    agent: AgentTool?
  ) -> Effect<Action> {
    guard let roomID = state.roomID else { return .none }
    let hubSize = ExpandedWorkspaceLayout.minimumSize
    let occupied =
      state.canvas.workspaces.map(\.frame) + state.canvas.nodes.map(\.frame)
    let frame = CanvasFeature.freeFrame(size: hubSize, near: at, avoiding: occupied)
    let shellKind: CanvasNodeKind = agent == nil ? .terminal : .agent
    let shellTitle = agent?.title ?? defaultTitle(for: .terminal)
    let shellContent = agent?.rawValue ?? ""
    let presentation = Self.appendCanvasWorkspace(
      state: &state,
      roomID: roomID,
      name: name,
      directoryPath: path,
      anchor: frame.center,
      frame: frame,
      birthTiles: [
        (kind: .files, title: name, content: FilesTileConfiguration(rootPath: path).contentValue),
        (kind: .git, title: name, content: GitTileConfiguration(rootPath: path).contentValue),
        (kind: shellKind, title: shellTitle, content: shellContent),
      ]
    )
    return .merge(
      persistCanvasEffect(state: state),
      .send(.canvas(.focusRegion(presentation, fit: true)))
    )
  }

  /// Inserts a room bound to `directoryPath`. User-created rooms stay free of a
  /// blank same-named workspace; free tiles inherit the room folder until the
  /// user adds an area.
  private static func createRoomEffect(name: String, directoryPath: String?) -> Effect<Action> {
    .run { send in
      let outline = await withErrorReporting {
        try await RoomStore.createRoom(
          name: name,
          workspaceName: name,
          directoryPath: directoryPath,
          includeStarterWorkspace: false
        )
      }
      if let outline {
        await send(.outlineLoaded(outline))
      }
    }
  }

  private func finishRoomEditor(
    state: inout State,
    name: String,
    directoryPath: String?
  ) -> Effect<Action> {
    let tileIDs = state.pendingGraduateTileIDs
    state.pendingGraduateTileIDs = []
    let present = tileIDs.filter { state.canvas.nodes[id: $0] != nil }
    guard !present.isEmpty else {
      return Self.createRoomEffect(name: name, directoryPath: directoryPath)
    }
    return splitToNewRoomEffect(
      state: state,
      tileIDs: present,
      name: name,
      directoryPath: directoryPath
    )
  }

  private func splitToNewRoomEffect(
    state: State,
    tileIDs: [CanvasNodeID],
    name: String,
    directoryPath: String?,
    roomID: UUID? = nil
  ) -> Effect<Action> {
    let persist = persistCanvasEffect(state: state, cancellable: false)
    let ids = tileIDs.map(\.rawValue)
    return .concatenate(
      persist,
      .run { send in
        let result = await withErrorReporting {
          try await RoomStore.splitTilesToNewRoom(
            tileIDs: ids,
            name: name,
            directoryPath: directoryPath,
            id: roomID
          )
        }
        guard let result else { return }
        await send(
          .tilesGraduated(
            outline: result.outline,
            split: CanvasSplit(
              roomID: result.roomID,
              name: name,
              directoryPath: directoryPath,
              tileIDs: ids
            )
          )
        )
      }
    )
  }

  private func deleteRoom(id: UUID, wasActive: Bool) -> Effect<Action> {
    .run { send in
      let result = await withErrorReporting {
        try await RoomStore.deleteRoom(roomID: id)
      }
      guard let result else { return }
      await send(.outlineLoaded(result.outline))
      if wasActive {
        await send(.roomLoaded(result.fallback))
      }
    }
  }

  private func applyHistory(_ memento: CanvasMemento, state: inout State) -> Effect<Action> {
    guard let split = memento.split else {
      state.restore(memento)
      return persistCanvasEffect(state: state)
    }
    if split.containsTiles(in: memento.nodes) {
      state.restore(memento)
      return unsplitEffect(split, state: state)
    }
    let persist = persistCanvasEffect(state: state, cancellable: false)
    return .concatenate(
      persist,
      .run { send in
        let result = await withErrorReporting {
          try await RoomStore.splitTilesToNewRoom(
            tileIDs: split.tileIDs,
            name: split.name,
            directoryPath: split.directoryPath,
            id: split.roomID
          )
        }
        guard let result else { return }
        await send(.graduateHistoryApplied(memento, outline: result.outline))
      }
    )
  }

  private func unsplitEffect(_ split: CanvasSplit, state: State) -> Effect<Action> {
    guard let sourceRoomID = state.roomID else {
      return persistCanvasEffect(state: state)
    }
    let frames = Dictionary(
      uniqueKeysWithValues: split.tileIDs.compactMap { id -> (UUID, CanvasRect)? in
        guard let node = state.canvas.nodes[id: CanvasNodeID(rawValue: id)] else { return nil }
        return (id, node.frame)
      }
    )
    let persist = persistCanvasEffect(state: state, cancellable: false)
    return .concatenate(
      .run { send in
        let outline = await withErrorReporting {
          try await RoomStore.unsplitTiles(
            fromRoom: split.roomID,
            into: sourceRoomID,
            frames: frames
          )
        }
        if let outline {
          await send(.outlineLoaded(outline))
        }
      },
      persist
    )
  }

  /// Dismisses the workspace sheet and creates either a room or a placed hub.
  private func finishWorkspaceEditor(
    state: inout State,
    name: String,
    directoryPath: String?,
    opensAsNewRoom: Bool
  ) -> Effect<Action> {
    guard let target = state.workspaceEditor else { return .none }
    if let summary = target.transferSummary,
      !summary.matches(nodes: Array(state.canvas.nodes)) {
      state.workspaceEditorError = "Tile membership changed while this sheet was open. Cancel and select the tiles again."
      return .none
    }
    state.workspaceEditor = nil
    state.workspaceEditorError = nil
    let roomID = target.roomID
    let openAsRoom = opensAsNewRoom && target.allowsOpenAsNewRoom
    let resolvedName =
      name.isEmpty
      ? (openAsRoom ? "New Room" : "New Workspace")
      : name
    if openAsRoom {
      return .run { send in
        let outline = await withErrorReporting {
          try await RoomStore.createRoom(
            name: resolvedName,
            workspaceName: resolvedName,
            directoryPath: directoryPath,
            includeStarterWorkspace: false
          )
        }
        if let outline {
          await send(.outlineLoaded(outline))
        }
      }
    }

    let isLoadedRoom = roomID == state.roomID
    let hubSize = ExpandedWorkspaceLayout.minimumSize
    let occupied =
      state.canvas.workspaces.map(\.frame) + state.canvas.nodes.map(\.frame)
    let frame: CanvasRect
    let anchor: CanvasPoint
    if let hubAnchor = target.hubAnchor {
      anchor = hubAnchor
      frame = CanvasRect(
        x: hubAnchor.x - hubSize.width / 2,
        y: hubAnchor.y - hubSize.height / 2,
        width: hubSize.width,
        height: hubSize.height
      )
    } else if let chosen = target.frame, !chosen.isEmpty {
      frame = chosen
      anchor = chosen.center
    } else if isLoadedRoom {
      frame = CanvasFeature.freeFrame(
        size: hubSize,
        near: state.canvas.viewport.center,
        avoiding: occupied
      )
      anchor = frame.center
    } else {
      frame = .zero
      anchor = .zero
    }

    guard isLoadedRoom else {
      return .run { send in
        let outline = await withErrorReporting {
          try await RoomStore.createWorkspace(
            roomID: roomID,
            name: resolvedName,
            directoryPath: directoryPath,
            frame: frame,
            anchor: frame == .zero ? nil : anchor
          )
        }
        if let outline {
          await send(.outlineLoaded(outline))
        }
      }
    }

    let shouldFit = target.frame == nil && target.hubAnchor == nil
    let presentation = Self.appendCanvasWorkspace(
      state: &state,
      roomID: roomID,
      name: resolvedName,
      directoryPath: directoryPath,
      anchor: anchor,
      frame: frame,
      memberIDs: target.memberIDs
    )
    if shouldFit {
      return .merge(
        persistCanvasEffect(state: state),
        .send(.canvas(.focusRegion(presentation, fit: true)))
      )
    }
    return persistCanvasEffect(state: state)
  }

  @discardableResult
  private static func appendCanvasWorkspace(
    state: inout State,
    roomID: UUID,
    name: String,
    directoryPath: String?,
    anchor: CanvasPoint,
    frame: CanvasRect,
    memberIDs: [CanvasNodeID] = [],
    birthTiles: [(kind: CanvasNodeKind, title: String, content: String)] = []
  ) -> CanvasWorkspacePresentation {
    @Dependency(\.uuid) var uuid
    let workspaceID = uuid()
    let presentation = CanvasWorkspacePresentation(
      id: workspaceID,
      name: name,
      directoryPath: directoryPath,
      anchor: anchor,
      frame: frame,
      layout: .freeform
    )
    state.canvas.workspaces.append(presentation)
    state.activeWorkspaceID = workspaceID
    state.activeWorkspaceDirectory = directoryPath
    state.expandedWorkspaceID = workspaceID

    if !memberIDs.isEmpty {
      _ = applyWorkspaceMembership(
        nodeIDs: memberIDs,
        workspaceID: workspaceID,
        state: &state
      )
    }

    var createdIDs: [CanvasNodeID] = []
    for birth in birthTiles {
      let id = CanvasNodeID(rawValue: uuid())
      let size = defaultSize(for: birth.kind)
      let members = state.canvas.nodes.filter {
        $0.workspaceID == workspaceID && !$0.frame.isEmpty
      }
      let tileFrame = WorkspaceHarnessGeometry.nextFrontColumnFrame(
        workspaceID: workspaceID,
        anchor: anchor,
        members: Array(members),
        size: size
      )
      state.canvas.nodes.append(
        CanvasNode(
          id: id,
          kind: birth.kind,
          title: birth.title,
          frame: tileFrame,
          content: birth.content,
          workspaceID: workspaceID
        )
      )
      createdIDs.append(id)
    }
    if !createdIDs.isEmpty {
      state.canvas.selection = Set(createdIDs)
      state.canvas.focusedNodeID = createdIDs.last
    }

    if let roomIndex = state.outline.firstIndex(where: { $0.id == roomID }) {
      let tileCount = memberIDs.count + createdIDs.count
      state.outline[roomIndex].workspaces.append(
        WorkspaceOutline(
          id: workspaceID,
          roomID: roomID,
          name: name,
          directoryPath: directoryPath,
          anchor: anchor,
          isFolded: false,
          tileCount: tileCount,
          accent: .standard
        )
      )
    }
    return presentation
  }

  private func moveToRoomEffect(
    state: State,
    nextActiveWorkspaceID: UUID?,
    move: @escaping @Sendable () async throws -> [RoomOutline]
  ) -> Effect<Action> {
    let currentRoomID = state.roomID
    let nextActive = nextActiveWorkspaceID
    let apply: Effect<Action> = .run { send in
      let outline: [RoomOutline]
      do {
        outline = try await move()
      } catch let failure as WorkspaceRoomMoveError {
        await send(.workspaceRoomMoveFailed(failure))
        return
      } catch {
        reportIssue(error)
        return
      }
      await send(.movedToRoom(outline))
      guard let currentRoomID else { return }
      let snapshot = await withErrorReporting {
        try await RoomStore.activateWorkspace(
          roomID: currentRoomID,
          workspaceID: nextActive
        )
      }
      if let snapshot {
        await send(.workspaceActivated(snapshot))
      }
    }
    guard currentRoomID != nil else { return apply }
    return .concatenate(persistCanvasEffect(state: state, cancellable: false), apply)
  }

  @discardableResult
  private func clearGitPin(nodeID: CanvasNodeID, state: inout State) -> Bool {
    guard let node = state.canvas.nodes[id: nodeID], node.kind == .git else { return false }
    var configuration = GitTileConfiguration.parse(content: node.content)
    guard configuration.isPinned else { return false }
    configuration.rootPath = nil
    state.canvas.nodes[id: nodeID]?.content = configuration.contentValue
    return true
  }

  static func agentPlacementFrame(
    size: CanvasSize,
    workspaceID: UUID?,
    occupiesSlot: Bool = true,
    in canvas: CanvasFeature.State
  ) -> CanvasRect {
    if let workspaceID,
      let workspace = canvas.workspaceDomains.first(where: { $0.id == workspaceID }),
      let anchor = workspace.anchor
    {
      let members = canvas.nodes.filter {
        $0.workspaceID == workspaceID && !$0.frame.isEmpty
      }
      return WorkspaceHarnessGeometry.nextFrontColumnFrame(
        workspaceID: workspaceID,
        anchor: anchor,
        members: Array(members),
        size: size
      )
    }
    return CanvasFeature.freeFrame(
      size: size,
      near: canvas.viewport.center,
      avoiding: canvas.nodes.map(\.frame)
    )
  }

  /// Validates and activates a harness workspace. Canvas selection keeps the
  /// camera still; explicit navigation also publishes the canonical Fit intent.
  private func focusWorkspaceInLoadedRoom(
    _ workspaceID: UUID,
    state: inout State,
    fit: Bool = true,
    persistIdentity: Bool = true
  ) -> Effect<Action> {
    guard let roomID = state.roomID else { return .none }
    let matches = state.canvas.workspaceDomains.filter { $0.id == workspaceID }
    guard matches.count == 1,
      let workspace = matches.first,
      let anchor = workspace.anchor,
      anchor.x.isFinite,
      anchor.y.isFinite
    else { return .none }
    let scene = WorkspaceHarnessGeometry.resolve(
      workspaces: state.canvas.workspaceDomains,
      nodes: Array(state.canvas.nodes)
    )
    guard let bounds = scene.workspaceBounds[workspaceID] else { return .none }

    state.cancelOverview()
    state.canvas.exitTaskImmersion(restoringOrigin: false)
    state.canvas.maximizedNodeID = nil
    state.canvas.maximizedRegionID = nil
    state.canvas.focusedNodeID = nil
    state.activeWorkspaceID = workspaceID
    state.activeWorkspaceDirectory = workspace.directoryPath
    state.expandedWorkspaceID = workspaceID
    if fit {
      state.issueWorkspaceCameraRequest(.fitWorkspace(bounds))
    } else {
      state.canvas.selection.removeAll()
      state.workspaceCameraRequest = nil
    }

    guard persistIdentity else { return .none }
    return persistActiveWorkspaceEffect(roomID: roomID, workspaceID: workspaceID)
  }


  private func persistActiveWorkspaceEffect(
    roomID: UUID,
    workspaceID: UUID?
  ) -> Effect<Action> {
    .run { _ in
      await withErrorReporting {
        _ = try await RoomStore.activateWorkspace(
          roomID: roomID,
          workspaceID: workspaceID
        )
      }
    }
  }

  /// A fresh Task conversation owner. Pi's id is chosen here; Codex's is adopted
  /// later from its own first tool call, so its owner starts without one.
  private static func newConversationTask(
    state: inout State, tool: AgentTool, title: String, goal: String, workingDirectory: String,
    command: String? = nil
  ) -> Effect<Action> {
    guard state.pendingTaskOwner == nil, state.newTaskSessionOwner == nil,
      state.roomID != nil, state.taskStartRequestID != nil, let target = state.taskStart,
      !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      !goal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      let directory = AgentSessionLocator.trimmedPath(workingDirectory),
      (directory as NSString).isAbsolutePath
    else {
      state.taskError = "Enter a title, goal, and absolute project folder."
      return .none
    }
    let frame: CanvasRect
    let workspaceID: UUID?
    switch target {
    case let .tile(sourceID):
      guard let source = state.canvas.nodes[id: sourceID],
        source.kind == .terminal || source.kind == .agent
      else { return .none }
      guard let available = TaskReviewPlacement.frame(nextTo: source.frame, avoiding: state.canvas.nodes.map(\.frame)) else {
        state.taskError = "No space is available for the task conversation."
        return .none
      }
      frame = available
      workspaceID = source.workspaceID
    case let .canvas(_, point, _):
      let available = CanvasFeature.freeFrame(
        size: TaskReviewPlacement.size, near: point, avoiding: state.canvas.nodes.map(\.frame),
        margin: TaskReviewPlacement.gap * 2
      )
      guard state.canvas.nodes.allSatisfy({ !available.intersects($0.frame.expanded(by: TaskReviewPlacement.gap)) }) else {
        state.taskError = "No space is available for the task conversation."
        return .none
      }
      frame = available
      workspaceID = nil
    }
    @Dependency(\.uuid) var uuid
    let ownerID = CanvasNodeID(rawValue: uuid())
    let configuration = AgentTileConfiguration(
      tool: tool, sessionID: tool.taskCapability?.idSource == .chosenAtLaunch ? uuid() : nil, workingDirectory: directory, requiresExplicitResume: true,
      command: command
    )
    state.canvas.nodes.append(CanvasNode(
      id: ownerID, kind: .agent, title: tool.title + " · " + title,
      frame: frame, content: configuration.contentValue, workspaceID: workspaceID
    ))
    state.newTaskSessionOwner = ownerID
    return .send(.taskSubmitted(
      title: title, goal: goal, sessionTileID: ownerID, displayedConfiguration: configuration
    ))
  }

  private static func isFoldedMember(
    workspaceID: UUID,
    nodeID: CanvasNodeID,
    state: State
  ) -> Bool {
    guard state.canvas.nodes[id: nodeID]?.workspaceID == workspaceID
    else { return false }
    let matches = state.canvas.workspaceDomains.filter { $0.id == workspaceID }
    return matches.count == 1 && matches[0].isFolded
  }

  /// Whether a tile can go into its own window: a terminal or agent tile on
  /// the loaded canvas that is not a Task owner. A Task shows its owner's
  /// terminal inside the Task view, which a second window would take away.
  static func canPopOut(_ id: CanvasNodeID, state: State) -> Bool {
    guard let node = state.canvas.nodes[id: id],
      node.kind == .terminal || node.kind == .agent
    else { return false }
    return !state.tasks.contains(where: { $0.sessionTileID == id })
  }

  /// Records a request to raise the tile's window. False when the tile is on
  /// the canvas.
  static func requestPopOutFocus(_ id: CanvasNodeID, state: inout State) -> Bool {
    guard state.poppedOutTiles[id] != nil else { return false }
    state.popOutFocusRevision += 1
    state.popOutFocusRequest = PopOutFocusRequest(tileID: id, revision: state.popOutFocusRevision)
    return true
  }

  private static func popOut(
    _ id: CanvasNodeID,
    alwaysOnTop: Bool?,
    state: inout State
  ) -> Effect<Action> {
    if var existing = state.poppedOutTiles[id] {
      if let alwaysOnTop { existing.isAlwaysOnTop = alwaysOnTop }
      state.poppedOutTiles[id] = existing
      return .none
    }
    guard canPopOut(id, state: state) else { return .none }
    state.poppedOutTiles[id] = PoppedOutTile(isAlwaysOnTop: alwaysOnTop ?? false)
    state.canvas.poppedOutTileIDs = Set(state.poppedOutTiles.keys)
    if state.canvas.maximizedNodeID == id {
      return .send(.canvas(.exitMaximized))
    }
    return .none
  }

  private static func endPresentation(
    of nodeIDs: Set<CanvasNodeID>,
    state: inout State
  ) {
    guard !nodeIDs.isEmpty else { return }
    if let immersion = state.canvas.taskImmersion {
      if nodeIDs.contains(immersion.sessionTileID) {
        state.canvas.exitTaskImmersion(restoringOrigin: false)
      } else if let reviewID = immersion.reviewTileID, nodeIDs.contains(reviewID) {
        state.canvas.showTaskSurface(nil)
      }
    }
    state.canvas.selection.subtract(nodeIDs)
    if let focused = state.canvas.focusedNodeID, nodeIDs.contains(focused) {
      state.canvas.focusedNodeID = nil
    }
    if let maximized = state.canvas.maximizedNodeID, nodeIDs.contains(maximized) {
      state.canvas.maximizedNodeID = nil
    }
  }

  private static func ensureFocusedMemberIsPresented(state: inout State) {
    guard let focused = state.canvas.focusedNodeID,
      let workspaceID = state.canvas.nodes[id: focused]?.workspaceID,
      state.canvas.workspaceDomains.first(where: { $0.id == workspaceID })?.isFolded == true
    else { return }
    state.revealedWorkspaceMemberIDs.insert(focused)
  }

  private static func collapseWorkspaceForUnrelatedFocus(state: inout State) {
    guard let expanded = state.expandedWorkspaceID else { return }
    guard let focused = state.canvas.focusedNodeID,
      state.canvas.nodes[id: focused]?.workspaceID == expanded
    else {
      state.expandedWorkspaceID = nil
      return
    }
  }

  private static func mruEligibleNodeIDs(state: State) -> Set<CanvasNodeID> {
    let all = Set(state.canvas.nodes.map(\.id))
    let hidden = WorkspaceHubProjection.hiddenMemberIDs(
      workspaces: state.canvas.workspaceDomains,
      nodes: Array(state.canvas.nodes),
      revealedIDs: state.revealedWorkspaceMemberIDs
    )
    return all.subtracting(hidden)
  }

  private func applyMRU(_ action: MRUAction, state: inout State) -> Effect<Action> {
    switch action {
    case .record:
      return .none

    case .bounce:
      guard let roomID = state.roomID,
        let target = state.focusMRU.bounce(
          in: roomID,
          eligible: Self.mruEligibleNodeIDs(state: state)
        )
      else { return .none }
      state.adoptFocusedTile(target)
      return .none

    case let .walkStart(viewport):
      guard let roomID = state.roomID else { return .none }
      let eligible = Self.mruEligibleNodeIDs(state: state)
      let ids = state.focusMRU.ids(in: roomID).filter { eligible.contains($0) }
      guard ids.count >= 2 else { return .none }
      state.focusWalk = TileFocusWalk(
        roomID: roomID,
        originViewport: viewport,
        originFocused: state.canvas.focusedNodeID,
        ids: ids,
        index: 1
      )
      return .none

    case .walkStep:
      guard var walk = state.focusWalk else { return .none }
      walk.step()
      state.focusWalk = walk
      return .none

    case .walkCommit:
      guard let walk = state.focusWalk else { return .none }
      let target = walk.highlightedID
      state.focusWalk = nil
      if let target {
        state.focusMRU.record(target, in: walk.roomID)
        state.adoptFocusedTile(target)
      }
      return .none

    case .walkCancel:
      guard let walk = state.focusWalk else { return .none }
      state.focusWalk = nil
      state.canvas.viewport = walk.originViewport
      if let immersion = state.canvas.taskImmersion {
        state.canvas.focusedNodeID = immersion.presentedNodeID
        state.canvas.selection = [immersion.presentedNodeID]
      } else {
        let focused = walk.originFocused.flatMap { state.canvas.nodes[id: $0] != nil ? $0 : nil }
        state.canvas.focusedNodeID = focused
        if let focused { state.canvas.selection = [focused] }
      }
      return .none
    }
  }

  private func applyOverview(_ action: OverviewAction, state: inout State) -> Effect<Action> {
    switch action {
    case let .enter(viewport):
      guard state.overview == nil else { return .none }
      let scene = WorkspaceHarnessGeometry.resolve(
        workspaces: state.canvas.workspaceDomains,
        nodes: Array(state.canvas.nodes)
      )
      let overview = WorkspaceHubProjection.overviewLayout(
        workspaces: state.canvas.workspaceDomains,
        nodes: Array(state.canvas.nodes),
        expandedLayouts: scene.expandedLayouts
      )
      let frame = overview.bounds.isEmpty ? nil : overview.bounds
      guard let frame else { return .none }
      state.cancelFocusWalk()
      state.overview = TileOverview(
        originViewport: viewport,
        originFocused: state.canvas.focusedNodeID,
        originSelection: state.canvas.selection
      )
      state.canvas.isOverviewing = true
      state.canvas.focusedNodeID = nil
      state.canvas.viewport = CanvasFeature.overviewViewport(
        fitting: frame,
        in: state.canvas.viewSize,
        fallback: viewport.zoom
      )
      return .none

    case .exitRestore:
      guard let session = state.overview else { return .none }
      state.overview = nil
      state.canvas.isOverviewing = false
      state.canvas.viewport = session.originViewport
      let survivingIDs = Set(state.canvas.nodes.map(\.id))
      state.canvas.focusedNodeID = session.originFocused.flatMap { survivingIDs.contains($0) ? $0 : nil }
      state.canvas.selection = session.originSelection.intersection(survivingIDs)
      if let immersion = state.canvas.taskImmersion {
        state.canvas.focusedNodeID = immersion.presentedNodeID
        state.canvas.selection = [immersion.presentedNodeID]
      }
      return .none

    case let .pick(id):
      guard state.canvas.nodes[id: id] != nil else { return .none }
      let originViewport = state.overview?.originViewport
      let keepOriginCamera = state.canvas.isPresentingMaximize
      state.overview = nil
      state.canvas.isOverviewing = false
      if keepOriginCamera, let originViewport {
        state.canvas.viewport = originViewport
      }
      state.canvas.focusTile(id, fit: true)
      state.recordFocus(id)
      return persistCanvasEffect(state: state)

    case let .pickWorkspace(workspaceID):
      guard state.roomID != nil,
        state.overview != nil
      else { return .none }
      // Canonical focus owns the transition out of Overview and deliberately
      // does not restore the origin camera first.
      return focusWorkspaceInLoadedRoom(
        workspaceID,
        state: &state
      )

    case let .toggle(viewport):
      if state.overview != nil {
        return applyOverview(.exitRestore, state: &state)
      }
      return applyOverview(.enter(viewport: viewport), state: &state)
    }
  }

  private func applyJumpPalette(_ action: JumpPaletteAction, state: inout State) -> Effect<Action> {
    switch action {
    case .opened:
      guard !state.isAppLocked, state.phase == .ready, state.roomID != nil else {
        return .none
      }
      if state.isJumpPalettePresented { return .none }
      guard !state.isModalSheetPresented else { return .none }
      state.cancelFocusWalk()
      state.isJumpPalettePresented = true
      return .none

    case .dismissed:
      state.isJumpPalettePresented = false
      return .none

    case let .pick(pick):
      state.isJumpPalettePresented = false
      switch pick {
      case let .tile(id, fullscreen):
        guard state.canvas.nodes[id: id] != nil else { return .none }
        if Self.requestPopOutFocus(id, state: &state) {
          state.recordFocus(id)
          return .none
        }
        state.cancelOverview()
        state.canvas.focusTile(id, fit: true)
        Self.ensureFocusedMemberIsPresented(state: &state)
        Self.collapseWorkspaceForUnrelatedFocus(state: &state)
        state.recordFocus(id)
        if fullscreen, !state.canvas.isPresentingMaximize, !state.canvas.isPresentingTask {
          return .merge(
            persistCanvasEffect(state: state),
            .send(.canvas(.toggleMaximized(id)))
          )
        }
        return persistCanvasEffect(state: state)

      case let .workspace(workspaceID):
        guard let roomID = state.roomID else { return .none }
        return .send(
          .workspaceSelected(
            roomID: roomID,
            workspaceID: workspaceID,
            source: .sidebar
          )
        )

      case let .elsewhere(_, tileID, _) where state.poppedOutTiles[tileID] != nil:
        // In its own window: no room switch needed to show it.
        _ = Self.requestPopOutFocus(tileID, state: &state)
        return .none

      case let .elsewhere(roomID, tileID, fullscreen):
        state.cancelOverview()
        state.pendingPaletteMaximize = fullscreen
        return .send(.tileSelected(roomID: roomID, tileID: tileID))

      case let .room(roomID):
        state.cancelOverview()
        return .send(
          .workspaceSelected(roomID: roomID, workspaceID: nil, source: .sidebar)
        )

      case .action(.worktree):
        return .send(.worktreeRequested(at: state.canvas.viewport.center))
      }
    }
  }

  /// Saves a room even when it has no active workspace. Tokens supersede older
  /// snapshots of the same room; the cancellation ID only handles shutdown.
  /// Room-switch flushes are awaited and remain outside that cancellation group.
  private func persistCanvasEffect(state: State, cancellable: Bool = true) -> Effect<Action> {
    guard let roomID = state.roomID else {
      return .none
    }

    let saveToken = canvasSaveSequence.next(roomID: roomID)
    let viewport = state.canvas.taskImmersion?.originViewport ?? state.overview?.originViewport ?? state.canvas.viewport
    let backgroundStyle = state.canvas.backgroundStyle
    let workspaces = state.canvas.workspaceDomains
    let workspacePresentations = state.canvas.workspacePresentations
    let nodes = Array(state.canvas.nodes)

    let effect: Effect<Action> = .run { _ in
      await withErrorReporting {
        try await RoomStore.persistCanvas(
          roomID: roomID,
          viewport: viewport,
          backgroundStyle: backgroundStyle,
          workspaces: workspaces,
          workspacePresentations: workspacePresentations,
          nodes: nodes,
          pruneMissingWorkspaces: true,
          saveToken: saveToken
        )
      }
    }
    guard cancellable else { return effect }
    // An older effect may start last. It must not cancel the newest snapshot;
    // the token chooses the current save regardless of task scheduling order.
    return effect.cancellable(id: CancelID.persistCanvas)
  }
}
