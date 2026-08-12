import Foundation
import Testing

@testable import MosaicFeatures

/// Real `git` against temporary repositories — the worktree path layout and
/// branch creation are the product contract for the new-room sheet.
@Suite(.serialized)
struct GitWorktreeTests {
  @Test func sanitizeNameStripsUnsafeCharacters() {
    #expect(GitWorktree.sanitizeName("  feature/foo bar  ") == "feature/foo-bar")
    #expect(GitWorktree.sanitizeName("...") == "")
    #expect(GitWorktree.sanitizeName("ok_branch-1") == "ok_branch-1")
  }

  @Test func normalizedBaseBranchTreatsPlaceholdersAsHead() {
    #expect(GitWorktree.normalizedBaseBranch("") == nil)
    #expect(GitWorktree.normalizedBaseBranch("  ") == nil)
    #expect(GitWorktree.normalizedBaseBranch("Current HEAD") == nil)
    #expect(GitWorktree.normalizedBaseBranch("HEAD") == nil)
    #expect(GitWorktree.normalizedBaseBranch("main") == "main")
  }

  @Test func pathSitsBesideTheRepository() throws {
    let path = try GitWorktree.path(
      repositoryRoot: "/Users/me/code/mosaic",
      worktreeName: "feature-x"
    )
    #expect(path == "/Users/me/code/mosaic-feature-x")
  }

  @Test func listBaseBranchesLeadsWithCurrentHEADThenLocalsAndRemotes() throws {
    try withTemporaryGitRepository { repo in
      _ = try runGit(["-C", repo.path, "branch", "develop"])
      _ = try runGit(["-C", repo.path, "remote", "add", "origin", repo.path])
      _ = try runGit(["-C", repo.path, "update-ref", "refs/remotes/origin/main", "HEAD"])

      let items = GitWorktree.listBaseBranches(repositoryPath: repo.path)
      #expect(items.first == GitWorktree.currentHEADTitle)
      #expect(items.contains("develop"))
      #expect(items.contains("origin/main") || items.contains(where: { $0.contains("origin/") }))
    }
  }

  @Test func addCreatesSiblingWorktreeAndBranch() throws {
    try withTemporaryGitRepository { repo in
      let destination = try GitWorktree.add(
        repositoryPath: repo.path,
        baseBranch: "",
        worktreeName: "feature-x"
      )
      let expected = try GitWorktree.path(
        repositoryRoot: try GitWorktree.repositoryRoot(at: repo.path),
        worktreeName: "feature-x"
      )
      #expect(destination == expected)
      #expect(FileManager.default.fileExists(atPath: destination))

      let branch = try runGit(["-C", destination, "branch", "--show-current"])
      #expect(branch == "feature-x")

      let root = try GitWorktree.repositoryRoot(at: destination)
      #expect(root == destination)

      // Clean up the linked worktree so the temp parent can be removed.
      _ = try? runGit(["-C", repo.path, "worktree", "remove", "--force", destination])
    }
  }

  @Test func addFromNamedBaseBranch() throws {
    try withTemporaryGitRepository { repo in
      _ = try runGit(["-C", repo.path, "branch", "develop"])
      let destination = try GitWorktree.add(
        repositoryPath: repo.path,
        baseBranch: "develop",
        worktreeName: "from-develop"
      )
      defer {
        _ = try? runGit(["-C", repo.path, "worktree", "remove", "--force", destination])
      }
      let base = try runGit(["-C", destination, "merge-base", "HEAD", "develop"])
      let develop = try runGit(["-C", repo.path, "rev-parse", "develop"])
      #expect(base == develop)
    }
  }

  @Test func addFailsWhenDestinationExists() throws {
    try withTemporaryGitRepository { repo in
      let destination = try GitWorktree.path(
        repositoryRoot: repo.path,
        worktreeName: "clash"
      )
      try FileManager.default.createDirectory(
        atPath: destination,
        withIntermediateDirectories: true
      )
      defer { try? FileManager.default.removeItem(atPath: destination) }

      #expect(throws: GitWorktree.Failure.self) {
        try GitWorktree.add(
          repositoryPath: repo.path,
          baseBranch: "",
          worktreeName: "clash"
        )
      }
    }
  }

  // MARK: - Helpers

  private func withTemporaryGitRepository(_ body: (URL) throws -> Void) throws {
    let parent = FileManager.default.temporaryDirectory
      .appendingPathComponent("mosaic-worktree-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: parent) }

    let repo = parent.appendingPathComponent("repo", isDirectory: true)
    try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
    _ = try runGit(["-C", repo.path, "init"])
    _ = try runGit(["-C", repo.path, "config", "user.email", "test@example.com"])
    _ = try runGit(["-C", repo.path, "config", "user.name", "Test"])
    // Need a commit so worktree add -b has a base.
    let readme = repo.appendingPathComponent("README")
    try "hello\n".write(to: readme, atomically: true, encoding: .utf8)
    _ = try runGit(["-C", repo.path, "add", "README"])
    _ = try runGit(["-C", repo.path, "commit", "-m", "init"])

    try body(repo)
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
