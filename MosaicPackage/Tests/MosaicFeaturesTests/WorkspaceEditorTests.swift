import AppKit
import ComposableArchitecture
import CustomDump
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
  @Test func emptyEditorIgnoresPrefilledFolderAndNeedsNoInput() throws {
    _ = NSApplication.shared
    var submitted: [WorkspaceDraft] = []
    let editor = WorkspaceEditorViewController(theme: .standard,
      defaultDirectory: "/not-a-real-directory", onSubmit: { submitted.append($0) }, onCancel: {})
    editor.loadViewIfNeeded()
    editor.selectEmptyForPreview()
    editor.view.layoutSubtreeIfNeeded()
    let button = try #require(editor.confirmButton)
    #expect(button.isEnabled)
    button.onActivate?()
    expectNoDifference(submitted, [WorkspaceDraft(name: "", source: .empty, opensAsNewRoom: false)])
    expectNoDifference(submitted.first?.directoryPath, nil)
  }

  @Test func emptyWorkspaceDoesNotInheritEditorDirectoryOrCreateRoom() async throws {
    let store = try await readyStore()
    let roomID = try #require(store.state.roomID)
    let roomCount = store.state.outline.count
    await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil))
    await store.send(.workspaceEditorSubmitted(WorkspaceDraft(name: "Empty", source: .empty, opensAsNewRoom: true)))
    await store.finish()
    let room = try #require(store.state.outline.first { $0.id == roomID })
    let created = try #require(room.workspaces.last)
    expectNoDifference(created.name, "Empty")
    expectNoDifference(created.directoryPath, nil)
    expectNoDifference(store.state.outline.count, roomCount)
    expectNoDifference(store.state.roomID, roomID)
    expectNoDifference(store.state.canvas.nodes.filter { $0.workspaceID == created.id }.count, 0)
  }

  private func readyStore() async throws -> TestStoreOf<AppFeature> {
    _ = try await RoomStore.seedDemoRoom()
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
    let store = try await readyStore()
    let roomID = try #require(store.state.roomID)
    let before = store.state.outline.first { $0.id == store.state.roomID }?.workspaces.count

    await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil)) {
      $0.workspaceEditor = WorkspaceEditorTarget(
        roomID: roomID,
        defaultDirectory: $0.activeWorkspaceDirectory
      )
    }

    #expect(
      store.state.outline.first { $0.id == store.state.roomID }?.workspaces.count == before,
      "opening the sheet must not create anything yet"
    )
  }

  @Test
  func cancellingCreatesNothing() async throws {
    let store = try await readyStore()
    let roomID = try #require(store.state.roomID)
    let before = store.state.outline.first { $0.id == store.state.roomID }?.workspaces.count

    await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil))
    await store.send(.workspaceEditorCancelled) {
      $0.workspaceEditor = nil
    }

    #expect(
      store.state.outline.first { $0.id == store.state.roomID }?.workspaces.count == before
    )
  }

  @Test
  func submittingCreatesAWorkspaceWithItsDirectory() async throws {
    let store = try await readyStore()
    let roomID = try #require(store.state.roomID)

    await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil))
    await store.send(
      .workspaceEditorSubmitted(
        WorkspaceDraft(name: "API", directoryPath: "/tmp", opensAsNewRoom: false)
      )
    ) {
      $0.workspaceEditor = nil
    }

    let room = try #require(store.state.outline.first { $0.id == roomID })
    let created = try #require(room.workspaces.last)
    #expect(created.name == "API")
    #expect(
      created.directoryPath == "/tmp",
      "the directory is the point — terminals will start there"
    )
    #expect(store.state.canvas.workspaces.contains { $0.id == created.id && $0.directoryPath == "/tmp" })
    await store.finish()
  }

  @Test
  func submittingForAnotherRoomUsesStoreCreateWithoutMutatingLoadedCanvas() async throws {
    let store = try await readyStore()
    let loadedRoomID = try #require(store.state.roomID)
    let otherRoom = try #require(store.state.outline.first { $0.id != loadedRoomID })
    let canvasBefore = store.state.canvas.workspaces
    let loadedCountBefore =
      store.state.outline.first { $0.id == loadedRoomID }?.workspaces.count

    await store.send(.createWorkspaceTapped(roomID: otherRoom.id, frame: nil))
    await store.send(
      .workspaceEditorSubmitted(
        WorkspaceDraft(name: "Other Room Hub", directoryPath: "/tmp/other", opensAsNewRoom: false)
      )
    ) {
      $0.workspaceEditor = nil
    }
    await store.receive(\.outlineLoaded)

    #expect(store.state.canvas.workspaces == canvasBefore)
    #expect(
      store.state.outline.first { $0.id == loadedRoomID }?.workspaces.count == loadedCountBefore
    )
    let created = try #require(
      store.state.outline.first { $0.id == otherRoom.id }?.workspaces.last
    )
    #expect(created.name == "Other Room Hub")
    #expect(created.directoryPath == "/tmp/other")
    await store.finish()
  }

  /// The "Open as new room" toggle changes what gets created entirely.
  @Test
  func submittingAsNewRoomCreatesARoomInstead() async throws {
    let store = try await readyStore()
    let roomID = try #require(store.state.roomID)
    let workspacesBefore = store.state.outline.first { $0.id == roomID }?.workspaces.count

    await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil))
    await store.send(
      .workspaceEditorSubmitted(
        WorkspaceDraft(name: "Side Project", directoryPath: "/tmp", opensAsNewRoom: true)
      )
    )
    await store.receive(\.outlineLoaded)

    #expect(store.state.outline.count == 3, "a second room was created")
    #expect(
      store.state.outline.first { $0.id == roomID }?.workspaces.count == workspacesBefore,
      "and the current room gained nothing"
    )
    let newRoom = try #require(store.state.outline.first { $0.name == "Side Project" })
    #expect(newRoom.name == "Side Project")
    #expect(
      newRoom.directoryPath == "/tmp",
      "the room binds the folder; no blank starter workspace"
    )
    #expect(newRoom.workspaces.isEmpty, "open-as-room does not invent a same-named area")
  }

  @Test
  func gitWorktreeSourceCreatesAWorkspaceBoundToTheCheckout() async throws {
    let store = try await readyStore()
    let roomID = try #require(store.state.roomID)

    try await withTemporaryGitRepository { repo in
      await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil))
      await store.send(
        .workspaceEditorSubmitted(
          WorkspaceDraft(
            name: "feature-x",
            source: .gitWorktree(
              repositoryPath: repo.path,
              baseBranch: "",
              worktreeName: "feature-x"
            ),
            opensAsNewRoom: false
          )
        )
      )
      await store.receive(\.workspaceEditorWorktreeReady)

      let expected = try GitWorktree.path(
        repositoryRoot: try GitWorktree.repositoryRoot(at: repo.path),
        worktreeName: "feature-x"
      )
      let room = try #require(store.state.outline.first { $0.id == roomID })
      let created = try #require(room.workspaces.last)
      #expect(created.name == "feature-x")
      #expect(created.directoryPath == expected)
      #expect(FileManager.default.fileExists(atPath: expected))
      #expect(store.state.canvas.workspaces.contains { $0.directoryPath == expected })

      _ = try? runGit(["-C", repo.path, "worktree", "remove", "--force", expected])
      await store.finish()
    }
  }

  @Test
  func gitWorktreeFailureKeepsTheSheetOpen() async throws {
    let store = try await readyStore()
    let roomID = try #require(store.state.roomID)

    try await withTemporaryGitRepository { repo in
      let destination = try GitWorktree.path(
        repositoryRoot: try GitWorktree.repositoryRoot(at: repo.path),
        worktreeName: "clash"
      )
      try FileManager.default.createDirectory(
        atPath: destination,
        withIntermediateDirectories: true
      )
      defer { try? FileManager.default.removeItem(atPath: destination) }

      await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil))
      await store.send(
        .workspaceEditorSubmitted(
          WorkspaceDraft(
            name: "clash",
            source: .gitWorktree(
              repositoryPath: repo.path,
              baseBranch: "",
              worktreeName: "clash"
            ),
            opensAsNewRoom: false
          )
        )
      )
      await store.receive(\.workspaceEditorFailed)
      #expect(store.state.workspaceEditor != nil, "sheet stays so the user can fix the form")
      #expect(store.state.workspaceEditorError != nil)

      await store.send(.workspaceEditorErrorConsumed) {
        $0.workspaceEditorError = nil
      }
    }
  }

  @Test
  func gitWorktreeFailureWhenBranchExistsKeepsTheSheetOpen() async throws {
    let store = try await readyStore()
    let roomID = try #require(store.state.roomID)

    try await withTemporaryGitRepository { repo in
      _ = try runGit(["-C", repo.path, "branch", "music"])
      await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil))
      await store.send(
        .workspaceEditorSubmitted(
          WorkspaceDraft(
            name: "music",
            source: .gitWorktree(
              repositoryPath: repo.path,
              baseBranch: "",
              worktreeName: "music"
            ),
            opensAsNewRoom: false
          )
        )
      )
      await store.receive(\.workspaceEditorFailed)
      #expect(store.state.workspaceEditor != nil, "sheet stays so the user can fix the form")
      let message = try #require(store.state.workspaceEditorError)
      #expect(message.contains("music"))
      #expect(message.contains("already exists"))
    }
  }

  @Test
  func gitWorktreeFailureWhenBaseIsMissingKeepsTheSheetOpen() async throws {
    let store = try await readyStore()
    let roomID = try #require(store.state.roomID)

    try await withTemporaryGitRepository { repo in
      await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil))
      await store.send(
        .workspaceEditorSubmitted(
          WorkspaceDraft(
            name: "from-missing",
            source: .gitWorktree(
              repositoryPath: repo.path,
              baseBranch: "no-such-base",
              worktreeName: "from-missing"
            ),
            opensAsNewRoom: false
          )
        )
      )
      await store.receive(\.workspaceEditorFailed)
      #expect(store.state.workspaceEditor != nil)
      let message = try #require(store.state.workspaceEditorError)
      #expect(message.contains("no-such-base"))
    }
  }

  @Test
  func gitWorktreeFailureWhenRepoHasNoCommitsKeepsTheSheetOpen() async throws {
    let store = try await readyStore()
    let roomID = try #require(store.state.roomID)

    try await withTemporaryGitRepository(commit: false) { repo in
      await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil))
      await store.send(
        .workspaceEditorSubmitted(
          WorkspaceDraft(
            name: "feature",
            source: .gitWorktree(
              repositoryPath: repo.path,
              baseBranch: "",
              worktreeName: "feature"
            ),
            opensAsNewRoom: false
          )
        )
      )
      await store.receive(\.workspaceEditorFailed)
      #expect(store.state.workspaceEditor != nil)
      let message = try #require(store.state.workspaceEditorError)
      #expect(message.contains("no commits"))
    }
  }

  @Test
  func emptyNamesGetAFallback() async throws {
    let store = try await readyStore()
    let roomID = try #require(store.state.roomID)

    await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil))
    await store.send(
      .workspaceEditorSubmitted(
        WorkspaceDraft(name: "", directoryPath: nil, opensAsNewRoom: false)
      )
    )

    #expect(
      store.state.outline.first { $0.id == roomID }?.workspaces.last?.name == "New Workspace"
    )
    await store.finish()
  }

  /// Switching workspace has to carry the folder along, since that is what new
  /// terminals launch into.
  @Test
  func activeDirectoryFollowsTheSelectedWorkspace() async throws {
    let store = try await readyStore()
    let roomID = try #require(store.state.roomID)
    let seededDirectory = store.state.activeWorkspaceDirectory
    #expect(seededDirectory != nil, "the seeded workspace is bound to a folder")

    await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil))
    await store.send(
      .workspaceEditorSubmitted(
        WorkspaceDraft(name: "API", directoryPath: "/tmp", opensAsNewRoom: false)
      )
    )
    await store.receive(\.canvas.focusRegion)

    let created = try #require(
      store.state.outline.first { $0.id == roomID }?.workspaces.last
    )
    #expect(store.state.activeWorkspaceID == created.id)
    #expect(
      store.state.activeWorkspaceDirectory == "/tmp",
      "creating a workspace carries its folder, which is where new terminals open"
    )
    await store.send(.workspaceSelected(roomID: roomID, workspaceID: created.id, source: .sidebar))
    #expect(store.state.activeWorkspaceDirectory == "/tmp")
    await store.finish()
  }

  /// The sheet defaults to the room project folder (settings), not a focused
  /// workspace that may differ.
  @Test
  func theSheetStartsFromTheRoomDirectory() async throws {
    let store = try await readyStore()
    let roomID = try #require(store.state.roomID)
    let roomDirectory = try #require(store.state.roomDirectory)

    await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil))
    await store.send(
      .workspaceEditorSubmitted(
        WorkspaceDraft(name: "API", directoryPath: "/tmp", opensAsNewRoom: false)
      )
    )
    await store.receive(\.canvas.focusRegion)
    #expect(
      store.state.outline.first { $0.id == roomID }?.workspaces.last?.directoryPath == "/tmp"
    )
    #expect(store.state.activeWorkspaceDirectory == "/tmp")
    #expect(store.state.roomDirectory == roomDirectory)

    await store.send(.createWorkspaceTapped(roomID: roomID, frame: nil)) {
      $0.workspaceEditor = WorkspaceEditorTarget(
        roomID: roomID,
        defaultDirectory: roomDirectory
      )
    }
    await store.finish()
  }

  // MARK: - Git helpers

  private func withTemporaryGitRepository(
    commit: Bool = true,
    _ body: (URL) async throws -> Void
  ) async throws {
    let parent = FileManager.default.temporaryDirectory
      .appendingPathComponent("mosaic-ws-worktree-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: parent) }

    let repo = parent.appendingPathComponent("repo", isDirectory: true)
    try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
    _ = try runGit(["-C", repo.path, "init"])
    _ = try runGit(["-C", repo.path, "config", "user.email", "test@example.com"])
    _ = try runGit(["-C", repo.path, "config", "user.name", "Test"])
    if commit {
      let readme = repo.appendingPathComponent("README")
      try "hello\n".write(to: readme, atomically: true, encoding: .utf8)
      _ = try runGit(["-C", repo.path, "add", "README"])
      _ = try runGit(["-C", repo.path, "commit", "-m", "init"])
    }

    try await body(repo)
  }

  @discardableResult
  private func runGit(_ arguments: [String]) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    process.arguments = arguments
    let out = Pipe()
    let err = Pipe()
    process.standardOutput = out
    process.standardError = err
    try process.run()
    process.waitUntilExit()
    let stdout = String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
      .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let stderr = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
      .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    guard process.terminationStatus == 0 else {
      throw GitWorktree.Failure(stderr.isEmpty ? stdout : stderr)
    }
    return stdout
  }
}
