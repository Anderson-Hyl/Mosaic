import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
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
struct RoomEditorTests {
  private func readyStore() async throws -> TestStoreOf<AppFeature> {
    _ = try await RoomStore.seedDemoRoom()
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.viewAppeared)
    await store.receive(\.roomLoaded)
    await store.receive(\.outlineLoaded)
    return store
  }

  @Test
  func gitWorktreeSourceCreatesARoomBoundToTheCheckout() async throws {
    let store = try await readyStore()
    try await withTemporaryGitRepository { repo in
      await store.send(.createRoomTapped)
      await store.send(
        .roomEditorSubmitted(
          RoomDraft(
            name: "feature-room",
            source: .gitWorktree(
              repositoryPath: repo.path,
              baseBranch: "",
              worktreeName: "feature-room"
            )
          )
        )
      )
      await store.receive(\.roomEditorWorktreeReady)
      await store.receive(\.outlineLoaded)

      let expected = try GitWorktree.path(
        repositoryRoot: try GitWorktree.repositoryRoot(at: repo.path),
        worktreeName: "feature-room"
      )
      let created = try #require(store.state.outline.last)
      #expect(created.name == "feature-room")
      #expect(created.directoryPath == expected)
      #expect(FileManager.default.fileExists(atPath: expected))

      _ = try? runGit(["-C", repo.path, "worktree", "remove", "--force", expected])
    }
  }

  @Test
  func gitWorktreeFailureKeepsTheSheetOpen() async throws {
    let store = try await readyStore()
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

      await store.send(.createRoomTapped)
      await store.send(
        .roomEditorSubmitted(
          RoomDraft(
            name: "clash",
            source: .gitWorktree(
              repositoryPath: repo.path,
              baseBranch: "",
              worktreeName: "clash"
            )
          )
        )
      )
      await store.receive(\.roomEditorFailed)
      #expect(store.state.isRoomEditorPresented, "sheet stays so the user can fix the form")
      #expect(store.state.roomEditorError != nil)
    }
  }

  @Test
  func gitWorktreeFailureWhenBranchExistsKeepsTheSheetOpen() async throws {
    let store = try await readyStore()
    try await withTemporaryGitRepository { repo in
      _ = try runGit(["-C", repo.path, "branch", "feature"])
      await store.send(.createRoomTapped)
      await store.send(
        .roomEditorSubmitted(
          RoomDraft(
            name: "feature",
            source: .gitWorktree(
              repositoryPath: repo.path,
              baseBranch: "",
              worktreeName: "feature"
            )
          )
        )
      )
      await store.receive(\.roomEditorFailed)
      #expect(store.state.isRoomEditorPresented)
      let message = try #require(store.state.roomEditorError)
      #expect(message.contains("feature"))
      #expect(message.contains("already exists"))
    }
  }

  @Test
  func gitWorktreeFailureWhenBaseIsMissingKeepsTheSheetOpen() async throws {
    let store = try await readyStore()
    try await withTemporaryGitRepository { repo in
      await store.send(.createRoomTapped)
      await store.send(
        .roomEditorSubmitted(
          RoomDraft(
            name: "from-missing",
            source: .gitWorktree(
              repositoryPath: repo.path,
              baseBranch: "no-such-base",
              worktreeName: "from-missing"
            )
          )
        )
      )
      await store.receive(\.roomEditorFailed)
      #expect(store.state.isRoomEditorPresented)
      let message = try #require(store.state.roomEditorError)
      #expect(message.contains("no-such-base"))
    }
  }

  @Test
  func aFailureAfterCancelIsIgnored() async throws {
    let store = try await readyStore()
    await store.send(.createRoomTapped)
    await store.send(.roomEditorCancelled)
    await store.send(.roomEditorFailed("stale"))
    #expect(store.state.roomEditorError == nil)
    #expect(store.state.isRoomEditorPresented == false)
  }

  // MARK: - Git helpers

  private func withTemporaryGitRepository(_ body: (URL) async throws -> Void) async throws {
    let parent = FileManager.default.temporaryDirectory
      .appendingPathComponent("mosaic-room-worktree-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: parent) }

    let repo = parent.appendingPathComponent("repo", isDirectory: true)
    try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
    _ = try runGit(["-C", repo.path, "init"])
    _ = try runGit(["-C", repo.path, "config", "user.email", "test@example.com"])
    _ = try runGit(["-C", repo.path, "config", "user.name", "Test"])
    let readme = repo.appendingPathComponent("README")
    try "hello\n".write(to: readme, atomically: true, encoding: .utf8)
    _ = try runGit(["-C", repo.path, "add", "README"])
    _ = try runGit(["-C", repo.path, "commit", "-m", "init"])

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
