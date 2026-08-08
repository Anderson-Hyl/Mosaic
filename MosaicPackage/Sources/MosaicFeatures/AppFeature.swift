import ComposableArchitecture
import Foundation
import IdentifiedCollections
import IssueReporting
import MosaicCore
import MosaicPersistence

/// Which room a pending new workspace belongs to, and what folder to start from.
public struct WorkspaceEditorTarget: Equatable, Sendable {
  public var roomID: UUID
  public var defaultDirectory: String?

  public init(roomID: UUID, defaultDirectory: String? = nil) {
    self.roomID = roomID
    self.defaultDirectory = defaultDirectory
  }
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
    public var activeWorkspaceID: UUID?
    /// Project folder of the active workspace. Terminal tiles start here.
    public var activeWorkspaceDirectory: String?
    /// Project folder of the room. Tiles outside every region inherit it.
    public var roomDirectory: String?
    /// The sidebar tree. Tiles are counted here, never listed.
    public var outline: [RoomOutline]
    /// Non-nil while the new-workspace sheet is up; carries the target room.
    public var workspaceEditor: WorkspaceEditorTarget?
    /// True while the new-room sheet is up.
    public var isRoomEditorPresented: Bool

    public init(
      phase: Phase = .launching,
      canvas: CanvasFeature.State = CanvasFeature.State(),
      tint: MosaicRGBA = MosaicBrand.tint,
      roomID: UUID? = nil,
      activeWorkspaceID: UUID? = nil,
      activeWorkspaceDirectory: String? = nil,
      roomDirectory: String? = nil,
      outline: [RoomOutline] = [],
      workspaceEditor: WorkspaceEditorTarget? = nil,
      isRoomEditorPresented: Bool = false
    ) {
      self.phase = phase
      self.canvas = canvas
      self.tint = tint
      self.roomID = roomID
      self.activeWorkspaceID = activeWorkspaceID
      self.activeWorkspaceDirectory = activeWorkspaceDirectory
      self.roomDirectory = roomDirectory
      self.outline = outline
      self.workspaceEditor = workspaceEditor
      self.isRoomEditorPresented = isRoomEditorPresented
    }

    /// Live tile counts for the room on screen, so badges track drags without a
    /// database round-trip.
    ///
    /// Membership is geometric, so a tile is counted by which region contains
    /// it — dragging a tile in or out moves the number immediately. Only the
    /// loaded room can be counted this way; other rooms keep their stored count.
    public var outlineWithLiveCounts: [RoomOutline] {
      guard let roomID else { return outline }
      let regions = canvas.workspaces
      var counts: [UUID: Int] = [:]
      for node in canvas.nodes {
        guard let region = regions.region(containing: node.frame) else { continue }
        counts[region.id, default: 0] += 1
      }
      return outline.map { room in
        guard room.id == roomID else { return room }
        var room = room
        room.workspaces = room.workspaces.map { workspace in
          var workspace = workspace
          workspace.tileCount = counts[workspace.id] ?? 0
          return workspace
        }
        return room
      }
    }
  }

  public enum Action {
    case viewAppeared
    case roomLoaded(RoomSnapshot)
    case roomLoadFailed
    case outlineLoaded([RoomOutline])
    case tintChanged(MosaicRGBA)
    case persistContentDebounced
    /// Sidebar picked a workspace.
    case workspaceSelected(roomID: UUID, workspaceID: UUID)
    case workspaceActivated(RoomSnapshot)
    case createRoomTapped
    /// Opens the new-workspace sheet.
    case createWorkspaceTapped(roomID: UUID)
    case workspaceEditorSubmitted(WorkspaceDraft)
    case workspaceEditorCancelled
    case roomEditorSubmitted(RoomDraft)
    case roomEditorCancelled
    case canvas(CanvasFeature.Action)
  }

  public enum CancelID: Hashable, Sendable {
    case persistCanvas
    case persistContent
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
    let step = newRegionSize.width + margin
    let verticalStep = newRegionSize.height + margin
    // Ring 0 is the viewport centre itself, so an empty canvas behaves as before.
    for ring in 0..<12 {
      for dy in -ring...ring {
        for dx in -ring...ring where abs(dx) == ring || abs(dy) == ring || ring == 0 {
          let candidate = newRegionFrame(
            centeredOn: CanvasPoint(
              x: center.x + Double(dx) * step,
              y: center.y + Double(dy) * verticalStep
            )
          )
          let padded = candidate.expanded(by: margin / 2)
          if !occupied.contains(where: { $0.intersects(padded) }) {
            return candidate
          }
        }
      }
    }
    return newRegionFrame(centeredOn: center)
  }

  /// Typing shouldn't hit SQLite on every keystroke.
  static let contentPersistDebounce: Duration = .milliseconds(600)

  @Dependency(\.continuousClock) var clock

  public init() {}

  public var body: some ReducerOf<Self> {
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
          // After the seed, so a first launch sees the room it just created.
          let outline = await withErrorReporting {
            try await RoomStore.loadOutline()
          }
          if let outline {
            await send(.outlineLoaded(outline))
          }
        }

      case let .outlineLoaded(outline):
        state.outline = outline
        return .none

      case let .workspaceSelected(roomID, workspaceID):
        guard workspaceID != state.activeWorkspaceID else { return .none }

        // Same room, same canvas. Only the focus and the camera move — the
        // tiles are already all here.
        if roomID == state.roomID {
          state.activeWorkspaceID = workspaceID
          state.activeWorkspaceDirectory =
            state.outline
            .first { $0.id == roomID }?
            .workspaces.first { $0.id == workspaceID }?.directoryPath

          var effects: [Effect<Action>] = [
            .run { _ in
              // Persist the choice so it survives relaunch.
              await withErrorReporting {
                _ = try await RoomStore.activateWorkspace(
                  roomID: roomID,
                  workspaceID: workspaceID
                )
              }
            }
          ]
          // A workspace that was never placed on the canvas has nothing to
          // point the camera at.
          if let region = state.canvas.workspaces.first(where: { $0.id == workspaceID }) {
            effects.append(.send(.canvas(.focusRegion(region))))
          }
          return .merge(effects)
        }

        // A different room means a different canvas, so flush this one first.
        let outgoing = persistCanvasEffect(state: state)
        return .concatenate(
          outgoing,
          .run { send in
            let activated = await withErrorReporting {
              try await RoomStore.activateWorkspace(roomID: roomID, workspaceID: workspaceID)
            }
            if let snapshot = activated ?? nil {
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

      case let .workspaceActivated(snapshot):
        state.roomID = snapshot.roomID
        state.activeWorkspaceID = snapshot.workspaceID
        state.activeWorkspaceDirectory = snapshot.workspaceDirectory
        state.roomDirectory = snapshot.roomDirectory
        state.canvas = CanvasFeature.State(
          nodes: IdentifiedArray(uniqueElements: snapshot.nodes),
          workspaces: snapshot.workspaces,
          viewport: snapshot.viewport,
          selection: [],
          focusedNodeID: nil,
          backgroundStyle: snapshot.backgroundStyle
        )
        return .none

      case .createRoomTapped:
        // Opens the sheet; nothing is created until it is submitted.
        state.isRoomEditorPresented = true
        return .none

      case .roomEditorCancelled:
        state.isRoomEditorPresented = false
        return .none

      case let .roomEditorSubmitted(draft):
        state.isRoomEditorPresented = false
        let name = draft.name.isEmpty ? "New Room" : draft.name
        let directory = draft.directoryPath
        return .run { send in
          let outline = await withErrorReporting {
            try await RoomStore.createRoom(
              name: name,
              workspaceName: name,
              directoryPath: directory
            )
          }
          if let outline {
            await send(.outlineLoaded(outline))
          }
        }

      case let .createWorkspaceTapped(roomID):
        // Opens the sheet; nothing is created until it is submitted.
        state.workspaceEditor = WorkspaceEditorTarget(
          roomID: roomID,
          defaultDirectory: state.activeWorkspaceDirectory
        )
        return .none

      case .workspaceEditorCancelled:
        state.workspaceEditor = nil
        return .none

      case let .workspaceEditorSubmitted(draft):
        guard let target = state.workspaceEditor else { return .none }
        state.workspaceEditor = nil
        let roomID = target.roomID
        // Somewhere free rather than on top of what is already there.
        let regionFrame = Self.freeRegionFrame(
          near: state.canvas.viewport.center,
          avoiding: state.canvas.workspaces.map(\.frame) + state.canvas.nodes.map(\.frame)
        )
        return .run { send in
          let outline = await withErrorReporting { () -> [RoomOutline] in
            if draft.opensAsNewRoom {
              // A room bound to the folder, rather than a workspace in this one.
              return try await RoomStore.createRoom(
                name: draft.name.isEmpty ? "New Room" : draft.name,
                workspaceName: draft.name.isEmpty ? "Workspace" : draft.name,
                directoryPath: draft.directoryPath
              )
            }
            return try await RoomStore.createWorkspace(
              roomID: roomID,
              name: draft.name.isEmpty ? "New Workspace" : draft.name,
              directoryPath: draft.directoryPath,
              frame: regionFrame
            )
          }
          if let outline {
            await send(.outlineLoaded(outline))
          }
          // The new region has to appear on the canvas, not just in the tree.
          let regions = await withErrorReporting {
            try await RoomStore.loadRegions(roomID: roomID)
          }
          if let regions {
            await send(.canvas(.regionsChanged(regions)))
            // Move the camera onto it, since it was placed away from the centre.
            if let placed = regions.first(where: { $0.frame == regionFrame }) {
              await send(.canvas(.focusRegion(placed)))
            }
          }
        }

      case let .roomLoaded(snapshot):
        state.roomID = snapshot.roomID
        state.activeWorkspaceID = snapshot.workspaceID
        state.activeWorkspaceDirectory = snapshot.workspaceDirectory
        state.roomDirectory = snapshot.roomDirectory
        state.canvas = CanvasFeature.State(
          nodes: IdentifiedArray(uniqueElements: snapshot.nodes),
          workspaces: snapshot.workspaces,
          viewport: snapshot.viewport,
          selection: [],
          focusedNodeID: nil,
          backgroundStyle: snapshot.backgroundStyle
        )
        state.phase = .ready
        return .none

      case .roomLoadFailed:
        state.phase = .ready
        return .none

      case let .tintChanged(tint):
        state.tint = tint
        return .none

      case .canvas(.createTile):
        return persistCanvasEffect(state: state)

      case .canvas(.deleteSelection),
        .canvas(.viewportSettled),
        .canvas(.nodesMoved),
        .canvas(.backgroundStyleChanged):
        return persistCanvasEffect(state: state)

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

      case .canvas:
        return .none
      }
    }
  }

  private func persistCanvasEffect(state: State) -> Effect<Action> {
    guard
      let roomID = state.roomID,
      let workspaceID = state.activeWorkspaceID
    else {
      return .none
    }

    let viewport = state.canvas.viewport
    let backgroundStyle = state.canvas.backgroundStyle
    let workspaces = state.canvas.workspaces
    let nodes = Array(state.canvas.nodes)

    return .run { _ in
      await withErrorReporting {
        try await RoomStore.persistCanvas(
          roomID: roomID,
          workspaceID: workspaceID,
          viewport: viewport,
          backgroundStyle: backgroundStyle,
          workspaces: workspaces,
          nodes: nodes
        )
      }
    }
    .cancellable(id: CancelID.persistCanvas, cancelInFlight: true)
  }
}
