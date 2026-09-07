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
  func selectionAndBaseRoundTrip() {
    let configuration = GitTileConfiguration(
      baseRef: "main",
      selectedItem: "commit:abc1234"
    )
    let again = GitTileConfiguration.parse(content: configuration.contentValue)
    #expect(again == configuration)
    #expect(GitSelection.parse(itemID: configuration.selectedItem!) == .commit(sha: "abc1234"))
  }

  @Test
  func probePathPrefersPin() {
    #expect(
      GitTileConfiguration().resolvedProbePath(base: "/base") == "/base"
    )
    #expect(
      GitTileConfiguration(rootPath: "/pinned").resolvedProbePath(base: "/base") == "/pinned"
    )
    #expect(GitTileConfiguration().isPinned == false)
    #expect(GitTileConfiguration(rootPath: "/pinned").isPinned)
    #expect(GitTileConfiguration(rootPath: "  ").isPinned == false)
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
struct GitInspectParseTests {
  @Test
  func hubCaptionUsesBranchAndDirtyCountOnly() {
    let clean = GitSnapshot(repositoryRoot: "/tmp/repo", branch: "main")
    #expect(GitInspect.hubCaption(from: clean) == "main")

    let dirty = GitSnapshot(
      repositoryRoot: "/tmp/repo",
      branch: "feature",
      statusLines: [" M a.swift", "?? b.swift"]
    )
    #expect(GitInspect.hubCaption(from: dirty) == "feature · 2")

    let detached = GitSnapshot(
      repositoryRoot: "/tmp/repo",
      branch: "abc1234",
      isDetached: true
    )
    #expect(GitInspect.hubCaption(from: detached) == "detached abc1234")

    let errored = GitSnapshot(repositoryRoot: "/tmp/repo", error: "Not a git repository")
    #expect(GitInspect.hubCaption(from: errored) == nil)
  }

  @Test
  func onelineLogSplitsShaAndSubject() {
    let commits = GitInspect.parseOnelineLog(
      """
      4abb4232 Present ghost picker as sheet
      d0fb8471 Report the ghost
      abcdef0
      """
    )
    #expect(commits.count == 3)
    #expect(commits[0].sha == "4abb4232")
    #expect(commits[0].subject == "Present ghost picker as sheet")
    #expect(commits[2].sha == "abcdef0")
    #expect(commits[2].subject == "")
  }

  @Test
  func leftRightCountIsBehindThenAhead() {
    #expect(GitInspect.parseLeftRightCount("74\t23")?.behind == 74)
    #expect(GitInspect.parseLeftRightCount("74\t23")?.ahead == 23)
    #expect(GitInspect.parseLeftRightCount("0 7")?.ahead == 7)
    #expect(GitInspect.parseLeftRightCount("nope") == nil)
  }

  @Test
  func nameStatusReadsRenamesAsTheNewPath() {
    let files = GitInspect.parseNameStatus(
      """
      A\tAdded.swift
      M\tChanged.swift
      D\tGone.swift
      R100\told.swift\tnew.swift
      """
    )
    #expect(files.map(\.code) == ["A", "M", "D", "R"])
    #expect(files.map(\.path) == ["Added.swift", "Changed.swift", "Gone.swift", "new.swift"])
  }

  @Test
  func baseRefCandidatesPreferConfiguredThenOriginThenMain() {
    let refs = GitInspect.baseRefCandidates(
      preferred: "develop",
      originHead: "origin/main",
      upstream: "origin/feature"
    )
    #expect(refs.first == "develop")
    #expect(refs.contains("origin/main"))
    #expect(refs.contains("main"))
    #expect(refs.contains("master"))
    #expect(refs.last == "origin/feature")
    #expect(GitInspect.shortBaseName("origin/main") == "main")
    #expect(GitInspect.shortBaseName("master") == "master")
  }

  @Test
  func selectionIDsRoundTrip() {
    #expect(GitSelection.parse(itemID: "untracked:.agent/")?.relativePath == ".agent/")
    #expect(GitSelection.parse(itemID: "untracked:.agent/") == .untracked(path: ".agent/"))
    #expect(GitSelection.parse(itemID: "changed:Foo.swift") == .changed(path: "Foo.swift"))
    #expect(GitSelection.parse(itemID: "commit:4abb4232") == .commit(sha: "4abb4232"))
    #expect(GitSelection.parse(itemID: "commit:4abb4232")?.relativePath == nil)
    #expect(GitSelection.parse(itemID: "group:untracked") == nil)
  }

  @Test
  func unifiedDiffAssignsOldAndNewLineNumbers() {
    let lines = GitInspect.parseDiff(
      """
      diff --git a/File.swift b/File.swift
      --- a/File.swift
      +++ b/File.swift
      @@ -1,3 +1,4 @@
       keep
      -gone
      +new
      +also
       still
      """
    )
    let body = lines.filter { $0.kind != .header }
    #expect(body[0].kind == .hunk)
    #expect(body[1] == GitDiffLine(kind: .context, text: " keep", oldLine: 1, newLine: 1))
    #expect(body[2] == GitDiffLine(kind: .deletion, text: "-gone", oldLine: 2, newLine: nil))
    #expect(body[3] == GitDiffLine(kind: .addition, text: "+new", oldLine: nil, newLine: 2))
    #expect(body[4] == GitDiffLine(kind: .addition, text: "+also", oldLine: nil, newLine: 3))
    #expect(body[5] == GitDiffLine(kind: .context, text: " still", oldLine: 3, newLine: 4))
  }

  @Test
  func additionsWithoutAHunkHeaderStillNumberFromOne() {
    let lines = GitInspect.parseDiff(
      """
      +first
      +second
      """
    )
    #expect(lines[0] == GitDiffLine(kind: .addition, text: "+first", oldLine: nil, newLine: 1))
    #expect(lines[1] == GitDiffLine(kind: .addition, text: "+second", oldLine: nil, newLine: 2))
  }

  @Test
  func deletedFileDiffNumbersOnlyTheOldSide() {
    let lines = GitInspect.parseDiff(
      """
      @@ -1,2 +0,0 @@
      -import AppKit
      -import SwiftUI
      """
    )
    #expect(lines[1] == GitDiffLine(kind: .deletion, text: "-import AppKit", oldLine: 1, newLine: nil))
    #expect(lines[2] == GitDiffLine(kind: .deletion, text: "-import SwiftUI", oldLine: 2, newLine: nil))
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
    #expect(snap.baseRef != nil)
    if let base = snap.baseRef {
      #expect(!base.isEmpty)
    }
    if let commit = snap.branchCommits.first {
      let preview = GitInspect.preview(
        repositoryRoot: snap.repositoryRoot,
        selection: .commit(sha: commit.sha)
      )
      #expect(!preview.heading.isEmpty)
    }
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
