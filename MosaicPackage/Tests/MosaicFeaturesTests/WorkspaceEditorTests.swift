import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import MosaicPersistence
import Testing

@testable import MosaicFeatures

@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
@MainActor
struct WorkspaceEditorTests {
  private func readyStore() async -> TestStoreOf<AppFeature> {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)
    return store
  }

  /// Tapping "New workspace" opens the sheet; nothing is created until submit.
  @Test
  func tappingNewWorkspaceOnlyOpensTheSheet() async throws {
    let store = await readyStore()
    let roomID = try #require(store.state.roomID)
    let before = store.state.outline.first?.workspaces.count

    await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil)) {
      $0.workspaceEditor = WorkspaceEditorTarget(
        roomID: roomID,
        defaultDirectory: $0.activeWorkspaceDirectory
      )
    }

    #expect(
      store.state.outline.first?.workspaces.count == before,
      "opening the sheet must not create anything yet"
    )
  }

  @Test
  func cancellingCreatesNothing() async throws {
    let store = await readyStore()
    let roomID = try #require(store.state.roomID)
    let before = store.state.outline.first?.workspaces.count

    await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil))
    await store.send(.workspaceEditorCancelled) {
      $0.workspaceEditor = nil
    }

    #expect(store.state.outline.first?.workspaces.count == before)
  }

  @Test
  func submittingCreatesAWorkspaceWithItsDirectory() async throws {
    let store = await readyStore()
    let roomID = try #require(store.state.roomID)

    await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil))
    await store.send(
      .workspaceEditorSubmitted(
        WorkspaceDraft(name: "API", directoryPath: "/tmp", opensAsNewRoom: false)
      )
    ) {
      $0.workspaceEditor = nil
    }
    await store.receive(\.outlineLoaded)

    let room = try #require(store.state.outline.first { $0.id == roomID })
    let created = try #require(room.workspaces.last)
    #expect(created.name == "API")
    #expect(
      created.directoryPath == "/tmp",
      "the directory is the point — terminals will start there"
    )
  }

  /// The "Open as new room" toggle changes what gets created entirely.
  @Test
  func submittingAsNewRoomCreatesARoomInstead() async throws {
    let store = await readyStore()
    let roomID = try #require(store.state.roomID)
    let workspacesBefore = store.state.outline.first?.workspaces.count

    await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil))
    await store.send(
      .workspaceEditorSubmitted(
        WorkspaceDraft(name: "Side Project", directoryPath: "/tmp", opensAsNewRoom: true)
      )
    )
    await store.receive(\.outlineLoaded)

    #expect(store.state.outline.count == 2, "a second room was created")
    #expect(
      store.state.outline.first?.workspaces.count == workspacesBefore,
      "and the current room gained nothing"
    )
    let newRoom = try #require(store.state.outline.last)
    #expect(newRoom.name == "Side Project")
    #expect(newRoom.workspaces.first?.directoryPath == "/tmp")
  }

  @Test
  func emptyNamesGetAFallback() async throws {
    let store = await readyStore()
    let roomID = try #require(store.state.roomID)

    await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil))
    await store.send(
      .workspaceEditorSubmitted(
        WorkspaceDraft(name: "", directoryPath: nil, opensAsNewRoom: false)
      )
    )
    await store.receive(\.outlineLoaded)

    #expect(store.state.outline.first?.workspaces.last?.name == "New Workspace")
  }

  /// Switching workspace has to carry the folder along, since that is what new
  /// terminals launch into.
  @Test
  func activeDirectoryFollowsTheSelectedWorkspace() async throws {
    let store = await readyStore()
    let roomID = try #require(store.state.roomID)
    let seededDirectory = store.state.activeWorkspaceDirectory
    #expect(seededDirectory != nil, "the seeded workspace is bound to a folder")

    await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil))
    await store.send(
      .workspaceEditorSubmitted(
        WorkspaceDraft(name: "API", directoryPath: "/tmp", opensAsNewRoom: false)
      )
    )
    await store.receive(\.outlineLoaded)

    let created = try #require(store.state.outline.first?.workspaces.last)
    await store.send(.workspaceSelected(roomID: roomID, workspaceID: created.id, source: .sidebar))

    #expect(
      store.state.activeWorkspaceDirectory == "/tmp",
      "focusing a workspace carries its folder, which is where new terminals open"
    )
  }

  /// The sheet defaults to the folder you are already in.
  @Test
  func theSheetStartsFromTheCurrentWorkspaceFolder() async throws {
    let store = await readyStore()
    let roomID = try #require(store.state.roomID)

    await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil))
    await store.send(
      .workspaceEditorSubmitted(
        WorkspaceDraft(name: "API", directoryPath: "/tmp", opensAsNewRoom: false)
      )
    )
    await store.receive(\.outlineLoaded)
    let created = try #require(store.state.outline.first?.workspaces.last)
    await store.send(.workspaceSelected(roomID: roomID, workspaceID: created.id, source: .sidebar))

    await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil)) {
      $0.workspaceEditor = WorkspaceEditorTarget(roomID: roomID, defaultDirectory: "/tmp")
    }
  }
}
