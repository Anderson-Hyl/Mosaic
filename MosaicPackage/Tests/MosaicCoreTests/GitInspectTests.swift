import Foundation
import Testing

@testable import MosaicCore

@Suite
struct GitTileConfigurationTests {
  @Test
  func emptyAndGarbageParseToDefault() {
    #expect(GitTileConfiguration.parse(content: "") == GitTileConfiguration())
    #expect(GitTileConfiguration.parse(content: "not json") == GitTileConfiguration())
    #expect(GitTileConfiguration().contentValue == "")
  }

  @Test
  func pinRoundTrips() {
    let configuration = GitTileConfiguration(rootPath: "/Users/me/repo")
    let again = GitTileConfiguration.parse(content: configuration.contentValue)
    #expect(again == configuration)
  }

  @Test
  func probePathPrefersPin() {
    #expect(
      GitTileConfiguration().resolvedProbePath(base: "/base") == "/base"
    )
    #expect(
      GitTileConfiguration(rootPath: "/pinned").resolvedProbePath(base: "/base") == "/pinned"
    )
  }
}

@Suite
struct GitPorcelainParseTests {
  @Test
  func branchWithUpstreamAndCounts() {
    var snapshot = GitSnapshot(repositoryRoot: "/tmp/repo")
    GitInspect.applyPorcelain(
      """
      ## main...origin/main [ahead 2, behind 1]
       M foo.swift
      ?? bar.swift
      """,
      to: &snapshot
    )
    #expect(snapshot.branch == "main")
    #expect(snapshot.upstream == "origin/main")
    #expect(snapshot.ahead == 2)
    #expect(snapshot.behind == 1)
    #expect(snapshot.statusLines.count == 2)
    #expect(snapshot.statusLines[0].contains("foo.swift"))
    #expect(!snapshot.isClean)
  }

  @Test
  func detachedHeader() {
    var snapshot = GitSnapshot(repositoryRoot: "/tmp/repo")
    GitInspect.applyPorcelain(
      """
      ## HEAD (no branch)
      """,
      to: &snapshot
    )
    #expect(snapshot.isDetached)
    #expect(snapshot.branch == nil)
    #expect(snapshot.isClean)
  }

  @Test
  func cleanBranchNoUpstream() {
    var snapshot = GitSnapshot(repositoryRoot: "/tmp/repo")
    GitInspect.applyPorcelain("## feature/x\n", to: &snapshot)
    #expect(snapshot.branch == "feature/x")
    #expect(snapshot.upstream == nil)
    #expect(snapshot.isClean)
    #expect(snapshot.headline.contains("clean"))
  }

  @Test
  func statusLinesParseIntoEntries() {
    let entries = GitInspect.statusEntries(from: [
      " M foo.swift",
      "?? bar.swift",
      "R  old.swift -> new.swift",
    ])
    #expect(entries.map(\.path) == ["foo.swift", "bar.swift", "new.swift"])
    #expect(entries[1].isUntracked)
  }
}

@Suite
struct GitInspectLiveTests {
  @Test
  func snapshotOfThisPackageLooksLikeARepo() throws {
    // Walk up from this source file to the package root / repo.
    let here = URL(fileURLWithPath: #filePath)
    var dir = here.deletingLastPathComponent()
    var found: String?
    for _ in 0..<8 {
      let git = dir.appendingPathComponent(".git")
      if FileManager.default.fileExists(atPath: git.path) {
        found = dir.path
        break
      }
      dir = dir.deletingLastPathComponent()
    }
    let root = try #require(found)
    let snap = GitInspect.snapshot(probePath: root)
    #expect(snap.error == nil)
    #expect(!snap.repositoryRoot.isEmpty)
    #expect(snap.branch != nil || snap.isDetached)
  }

  @Test
  func nonRepoReportsError() throws {
    let tmp = FileManager.default.temporaryDirectory
      .appendingPathComponent("mosaic-not-git-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tmp) }
    let snap = GitInspect.snapshot(probePath: tmp.path)
    #expect(snap.error != nil)
  }
}
