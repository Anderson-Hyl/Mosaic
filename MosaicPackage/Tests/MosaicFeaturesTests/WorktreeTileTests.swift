import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import MosaicCore
import MosaicPersistence
import Testing

@testable import MosaicFeatures

@Suite
@MainActor
struct WorktreeMenuTests {
  @Test
  func theCreateMenuOffersWorktreeWithoutANewKind() {
    let items = CanvasWorkspaceViewController.createMenuEntries(
      region: nil,
      isPresentingMaximize: false
    ).compactMap(\.item)
    let worktree = items.first { $0.id == CanvasWorkspaceViewController.worktreeItemID }
    #expect(worktree?.title == "Worktree…")
    #expect(items.contains { $0.id == CanvasNodeKind.git.rawValue })
    #expect(items.contains { $0.id == CanvasNodeKind.files.rawValue })
  }
}

@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
@MainActor
struct WorktreeTileTests {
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
  func requestingAWorktreeOpensTheSheetAndCreatesNothing() async throws {
    let store = try await readyStore()
    let before = store.state.canvas.nodes.count
    let at = CanvasPoint(x: 120, y: 80)

    await store.send(.worktreeRequested(at: at)) {
      $0.worktreeSheet = WorktreeSheetTarget(
        placement: at,
        defaultDirectory: $0.roomDirectory ?? $0.activeWorkspaceDirectory
      )
    }

    #expect(store.state.canvas.nodes.count == before)
    await store.finish()
  }

  @Test
  func cancellingTheWorktreeSheetCreatesNothing() async throws {
    let store = try await readyStore()
    let before = store.state.canvas.nodes.count
    await store.send(.worktreeRequested(at: .zero))
    await store.send(.worktreeSheetCancelled) {
      $0.worktreeSheet = nil
    }
    #expect(store.state.canvas.nodes.count == before)
    await store.finish()
  }

  @Test
  func aReadyWorktreeOpensAWorkspaceWithFilesGitAndATerminal() async throws {
    let store = try await readyStore()
    let at = CanvasPoint(x: 2_400, y: 2_400)
    let path = "/tmp/mosaic-worktree-checkout"
    await store.send(.worktreeRequested(at: at))
    await store.send(.worktreeReady(path: path, name: "feature-login", at: at, agent: nil)) {
      $0.worktreeSheet = nil
    }
    await store.receive(\.canvas.focusRegion)
    await store.receive(\.outlineLoaded)

    let region = try #require(store.state.canvas.workspaces.first { $0.name == "feature-login" })
    #expect(region.directoryPath == path)
    #expect(store.state.activeWorkspaceID == region.id)
    #expect(store.state.activeWorkspaceDirectory == path)

    let inside = store.state.canvas.nodes.filter { $0.workspaceID == region.id }
    let filesTile = try #require(inside.first { $0.kind == .files })
    let gitTile = try #require(inside.first { $0.kind == .git })
    let shell = try #require(inside.first { $0.kind == .terminal })
    #expect(inside.contains { $0.kind == .agent } == false)
    #expect(filesTile.title == "feature-login")
    #expect(gitTile.title == "feature-login")
    #expect(FilesTileConfiguration.parse(content: filesTile.content).rootPath == path)
    #expect(GitTileConfiguration.parse(content: gitTile.content).rootPath == path)
    #expect(shell.title == defaultTitle(for: .terminal))
    assertClusterDoesNotOverlap(files: filesTile.frame, git: gitTile.frame, shell: shell.frame)
    await store.finish()
  }

  @Test
  func aReadyWorktreeOpensAnAgentTileWhenOneWasChosen() async throws {
    let store = try await readyStore()
    let at = CanvasPoint(x: 2_200, y: 2_200)
    let path = "/tmp/mosaic-worktree-agent"
    await store.send(.worktreeRequested(at: at))
    await store.send(.worktreeReady(path: path, name: "feature-agent", at: at, agent: .claude)) {
      $0.worktreeSheet = nil
    }
    await store.receive(\.canvas.focusRegion)
    await store.receive(\.outlineLoaded)

    let region = try #require(store.state.canvas.workspaces.first { $0.name == "feature-agent" })
    let inside = store.state.canvas.nodes.filter { $0.workspaceID == region.id }
    let agent = try #require(inside.first { $0.kind == .agent })
    #expect(inside.contains { $0.kind == .terminal } == false)
    #expect(agent.title == AgentTool.claude.title)
    #expect(agent.content == AgentTool.claude.rawValue)
    #expect(store.state.canvas.focusedNodeID == agent.id)
    await store.finish()
  }

  @Test
  func submittingCreatesASiblingCheckoutAndOpensTheCluster() async throws {
    try await withTemporaryGitRepository { repo in
      let store = try await readyStore()
      let at = CanvasPoint(x: 2_200, y: 2_200)
      await store.send(.worktreeRequested(at: at))
      await store.send(
        .worktreeSheetSubmitted(
          WorktreeDraft(
            repositoryPath: repo.path,
            baseBranch: "",
            worktreeName: "feature-tile"
          )
        )
      )
      await store.receive(\.worktreeReady)
      await store.receive(\.canvas.focusRegion)
      await store.receive(\.outlineLoaded)
      let expected = try GitWorktree.path(
        repositoryRoot: try GitWorktree.repositoryRoot(at: repo.path),
        worktreeName: "feature-tile"
      )
      #expect(FileManager.default.fileExists(atPath: expected))
      let region = try #require(store.state.canvas.workspaces.first { $0.directoryPath == expected })
      let inside = store.state.canvas.nodes.filter { $0.workspaceID == region.id }
      #expect(inside.contains { $0.kind == .files })
      #expect(inside.contains { $0.kind == .git })
      #expect(inside.contains { $0.kind == .terminal })
      #expect(FilesTileConfiguration.parse(content: try #require(inside.first { $0.kind == .files }).content).rootPath
        == expected)
      #expect(GitTileConfiguration.parse(content: try #require(inside.first { $0.kind == .git }).content).rootPath
        == expected)
      await store.finish()
    }
  }

  @Test
  func submittingWithAnAgentOpensThatAgentInTheCheckout() async throws {
    try await withTemporaryGitRepository { repo in
      let store = try await readyStore()
      let at = CanvasPoint(x: 2_300, y: 2_300)
      await store.send(.worktreeRequested(at: at))
      await store.send(
        .worktreeSheetSubmitted(
          WorktreeDraft(
            repositoryPath: repo.path,
            baseBranch: "",
            worktreeName: "feature-grok",
            agent: .grok
          )
        )
      )
      await store.receive(\.worktreeReady)
      await store.receive(\.canvas.focusRegion)
      await store.receive(\.outlineLoaded)
      let expected = try GitWorktree.path(
        repositoryRoot: try GitWorktree.repositoryRoot(at: repo.path),
        worktreeName: "feature-grok"
      )
      let region = try #require(store.state.canvas.workspaces.first { $0.directoryPath == expected })
      let inside = store.state.canvas.nodes.filter { $0.workspaceID == region.id }
      let agent = try #require(inside.first { $0.kind == .agent })
      #expect(inside.contains { $0.kind == .terminal } == false)
      #expect(agent.content == AgentTool.grok.rawValue)
      await store.finish()
    }
  }

  @Test
  func aWorktreeFailureKeepsTheSheetOpen() async throws {
    try await withTemporaryGitRepository { repo in
      let store = try await readyStore()
      let destination = try GitWorktree.path(
        repositoryRoot: try GitWorktree.repositoryRoot(at: repo.path),
        worktreeName: "taken"
      )
      try FileManager.default.createDirectory(atPath: destination, withIntermediateDirectories: true)
      await store.send(.worktreeRequested(at: .zero))
      await store.send(
        .worktreeSheetSubmitted(
          WorktreeDraft(
            repositoryPath: repo.path,
            baseBranch: "",
            worktreeName: "taken"
          )
        )
      )
      await store.receive(\.worktreeFailed)
      #expect(store.state.worktreeSheet != nil, "failure must not dismiss the sheet")
      #expect(store.state.worktreeSheetError != nil)
      #expect(store.state.canvas.nodes.filter { $0.kind == .files }.isEmpty)
      await store.finish()
    }
  }

  @Test
  func aWorktreeFailureWhenTheBranchExistsKeepsTheSheetOpen() async throws {
    try await withTemporaryGitRepository { repo in
      _ = try runGit(["-C", repo.path, "branch", "music"])
      let store = try await readyStore()
      await store.send(.worktreeRequested(at: .zero))
      await store.send(
        .worktreeSheetSubmitted(
          WorktreeDraft(
            repositoryPath: repo.path,
            baseBranch: "",
            worktreeName: "music"
          )
        )
      )
      await store.receive(\.worktreeFailed)
      #expect(store.state.worktreeSheet != nil, "failure must not dismiss the sheet")
      let message = try #require(store.state.worktreeSheetError)
      #expect(message.contains("music"))
      #expect(message.contains("already exists"))
      await store.finish()
    }
  }

  @Test
  func aWorktreeFailureWhenTheBaseIsMissingKeepsTheSheetOpen() async throws {
    try await withTemporaryGitRepository { repo in
      let store = try await readyStore()
      await store.send(.worktreeRequested(at: .zero))
      await store.send(
        .worktreeSheetSubmitted(
          WorktreeDraft(
            repositoryPath: repo.path,
            baseBranch: "no-such-base",
            worktreeName: "from-missing"
          )
        )
      )
      await store.receive(\.worktreeFailed)
      #expect(store.state.worktreeSheet != nil)
      let message = try #require(store.state.worktreeSheetError)
      #expect(message.contains("no-such-base"))
      await store.finish()
    }
  }

  @Test
  func requestingWithoutARoomIsANoop() async {
    let store = TestStore(initialState: AppFeature.State()) { AppFeature() }
    store.exhaustivity = .off
    await store.send(.worktreeRequested(at: .zero))
    #expect(store.state.worktreeSheet == nil)
    await store.finish()
  }

  private func withTemporaryGitRepository(_ body: (URL) async throws -> Void) async throws {
    let parent = FileManager.default.temporaryDirectory
      .appendingPathComponent("mosaic-tile-worktree-\(UUID().uuidString)", isDirectory: true)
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

  private func assertClusterDoesNotOverlap(files: CanvasRect, git: CanvasRect, shell: CanvasRect) {
    #expect(files.intersects(git) == false)
    #expect(files.intersects(shell) == false)
    #expect(git.intersects(shell) == false)
  }
}

@Suite
struct WorktreeClusterTests {
  @Test
  func theClusterLaysOutThreeTilesInsideTheWorkspaceWithoutOverlap() {
    let workspace = CanvasRect(x: 100, y: 200, width: WorktreeCluster.workspaceSize.width, height: WorktreeCluster.workspaceSize.height)
    let plan = WorktreeCluster.plan(in: workspace)
    #expect(plan.workspaceFrame == workspace)
    #expect(plan.filesFrame.intersects(plan.gitFrame) == false)
    #expect(plan.filesFrame.intersects(plan.shellFrame) == false)
    #expect(plan.gitFrame.intersects(plan.shellFrame) == false)
    for frame in [plan.filesFrame, plan.gitFrame, plan.shellFrame] {
      #expect(workspace.contains(frame.center))
      #expect(frame.minY >= workspace.minY + WorkspaceLayout.titleInset)
      #expect(frame.maxX <= workspace.maxX)
      #expect(frame.maxY <= workspace.maxY)
    }
  }

  @Test
  func theClusterWalksOffOccupiedGround() {
    let occupied = CanvasRect(x: 0, y: 0, width: WorktreeCluster.workspaceSize.width, height: WorktreeCluster.workspaceSize.height)
    let plan = WorktreeCluster.plan(near: occupied.center, avoiding: [occupied])
    #expect(plan.workspaceFrame.intersects(occupied) == false)
  }
}
