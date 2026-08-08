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
      self.outline = outline
      self.workspaceEditor = workspaceEditor
      self.isRoomEditorPresented = isRoomEditorPresented
    }

    /// Live tile count for the active workspace, so the sidebar badge tracks
    /// edits without a database round-trip.
    public var outlineWithLiveCounts: [RoomOutline] {
      guard let activeWorkspaceID else { return outline }
      let liveCount = canvas.nodes.count
      return outline.map { room in
        var room = room
        room.workspaces = room.workspaces.map { workspace in
          guard workspace.id == activeWorkspaceID else { return workspace }
          var workspace = workspace
          workspace.tileCount = liveCount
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
        // Flush the outgoing workspace before loading the incoming one, or its
        // edits since the last save would be lost.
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
        state.canvas = CanvasFeature.State(
          nodes: IdentifiedArray(uniqueElements: snapshot.nodes),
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
              directoryPath: draft.directoryPath
            )
          }
          if let outline {
            await send(.outlineLoaded(outline))
          }
        }

      case let .roomLoaded(snapshot):
        state.roomID = snapshot.roomID
        state.activeWorkspaceID = snapshot.workspaceID
        state.activeWorkspaceDirectory = snapshot.workspaceDirectory
        state.canvas = CanvasFeature.State(
          nodes: IdentifiedArray(uniqueElements: snapshot.nodes),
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
    let nodes = Array(state.canvas.nodes)

    return .run { _ in
      await withErrorReporting {
        try await RoomStore.persistCanvas(
          roomID: roomID,
          workspaceID: workspaceID,
          viewport: viewport,
          backgroundStyle: backgroundStyle,
          nodes: nodes
        )
      }
    }
    .cancellable(id: CancelID.persistCanvas, cancelInFlight: true)
  }
}
