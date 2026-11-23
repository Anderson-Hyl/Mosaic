import CryptoKit
import Foundation
import Testing

@testable import MosaicCore

struct ExplanationChartTests {
  private func submission(
    title: String = "Wake",
    summary: String = "The scan joins the walk.",
    tone: String = "changed",
    path: String = "A.swift",
    start: Int = 1,
    end: Int = 2,
    excerpt: String? = "nope",
    views: Int = 1,
    steps: Int = 1
  ) -> String {
    let excerptField = excerpt.map { ",\"excerpt\":\"\($0.replacingOccurrences(of: "\"", with: "\\\""))\"" } ?? ""
    let refs = "[{\"path\":\"\(path)\",\"startLine\":\(start),\"endLine\":\(end)\(excerptField)}]"
    let step = "{\"text\":\"Old walk, then the detached scan.\",\"tone\":\"\(tone)\",\"refs\":\(refs)}"
    let stepList = Array(repeating: step, count: steps).joined(separator: ",")
    let view = "{\"title\":\"After\",\"steps\":[\(stepList)]}"
    let viewList = Array(repeating: view, count: views).joined(separator: ",")
    return "{\"title\":\"\(title)\",\"summary\":\"\(summary)\",\"views\":[\(viewList)]}"
  }

  private func freeze(
    _ json: String,
    patch: String = "diff --git a/A.swift b/A.swift\n",
    root: URL = URL(fileURLWithPath: "/tmp/explain-\(UUID().uuidString)", isDirectory: true),
    read: @escaping (URL) throws -> Data = { _ in Data("alpha\nbeta\n".utf8) }
  ) throws -> ExplanationChart {
    try ExplanationChart.freeze(submission: Data(json.utf8), patch: patch, root: root, read: read)
  }

  @Test func excerptHashIsTheFileBytes() throws {
    let bytes = Data("alpha\nbeta\n".utf8)
    let chart = try freeze(submission())
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.excerpt == "alpha\nbeta\n")
    #expect(cited.sha256 == "sha256:" + SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined())
    #expect(!cited.excerpt.contains("nope"))
    #expect(chart.patchSHA256.hasPrefix("sha256:"))
  }

  @Test func lineMismatchNamesTheFileAndLines() throws {
    do {
      _ = try freeze(submission(start: 4, end: 5), read: { _ in Data("one\n".utf8) })
      Issue.record("The range is outside the file.")
    } catch let error as ExplanationChartError {
      let message = error.errorDescription ?? ""
      #expect(message.contains("A.swift"))
      #expect(message.contains("4"))
      #expect(message.contains("5"))
    }
  }

  @Test func twoMismatchesAreBothReported() throws {
    let json = """
    {"title":"Wake","summary":"Both files.","views":[{"title":"After","steps":[{"text":"Join.","tone":"changed","refs":[
      {"path":"A.swift","startLine":9,"endLine":9},
      {"path":"B.swift","startLine":3,"endLine":4}
    ]}]}]}
    """
    do {
      _ = try freeze(json, read: { _ in Data("only\n".utf8) })
      Issue.record("Both ranges are outside the file.")
    } catch let error as ExplanationChartError {
      let message = error.errorDescription ?? ""
      #expect(message.contains("A.swift"))
      #expect(message.contains("B.swift"))
    }
  }

  @Test func parentAndSymlinkPathsStayInsideTheWorkingTree() throws {
    let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let root = temp.appendingPathComponent("root", isDirectory: true)
    let outside = temp.appendingPathComponent("outside", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: temp) }
    try Data("secret\n".utf8).write(to: outside.appendingPathComponent("secret.txt"))
    try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("linked"), withDestinationURL: outside)
    for path in ["../outside/secret.txt", "linked/secret.txt"] {
      do {
        _ = try ExplanationChart.freeze(
          submission: Data(submission(path: path, start: 1, end: 1).utf8),
          patch: "diff\n",
          root: root
        )
        Issue.record("\(path) left the working tree.")
      } catch let error as ExplanationChartError {
        let message = error.errorDescription ?? ""
        #expect(message.contains("outside the working tree"))
        #expect(!message.contains("secret\n"))
      }
    }
  }

  @Test func badToneAndLongSpanAreRefused() throws {
    #expect(throws: ExplanationChartError.badTone) {
      try freeze(submission(tone: "running"))
    }
    let wide = String(repeating: "x\n", count: 41)
    do {
      _ = try freeze(submission(start: 1, end: 41), read: { _ in Data(wide.utf8) })
      Issue.record("41 lines is over the span limit.")
    } catch let error as ExplanationChartError {
      #expect(error.errorDescription?.contains("40") == true)
    }
  }

  @Test func emptyDiffAndEmptyTitleAreRefused() throws {
    #expect(throws: ExplanationChartError.emptyDiff) {
      try freeze(submission(), patch: "")
    }
    #expect(throws: ExplanationChartError.emptyTitle) {
      try freeze(submission(title: "  "))
    }
    #expect(throws: ExplanationChartError.viewCount) {
      try freeze(submission(views: 3))
    }
  }

  @Test func pageEscapesMarkupAndMarksTheChartInferred() throws {
    let bytes = Data("</template><script>alert(2)</script>\n".utf8)
    let chart = try freeze(
      submission(summary: "<script>alert(1)</script>", start: 1, end: 1),
      read: { _ in bytes }
    )
    let html = chart.pageHTML()
    #expect(html.contains(ExplanationChart.basis))
    #expect(html.contains("&lt;script&gt;alert(1)&lt;/script&gt;"))
    #expect(html.contains("&lt;/template&gt;"))
    #expect(!html.contains("<script>alert"))
    #expect(html.contains(chart.patchSHA256))
    #expect(html.contains("class=\"node changed\""))
    let scripts = html.components(separatedBy: "<script>").count - 1
    #expect(scripts == 1)
  }

  @Test func captureFreezesTheWorkingTree() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    #expect(throws: ExplanationChartError.notARepository) {
      try ExplanationDiff.capture(workingDirectory: root.path)
    }
    try git(root, "init", "-b", "main")
    try git(root, "config", "user.email", "t@example.com")
    try git(root, "config", "user.name", "Test")
    let file = root.appendingPathComponent("Note.swift")
    try "let value = 1\n".write(to: file, atomically: true, encoding: .utf8)
    try git(root, "add", "Note.swift")
    try git(root, "-c", "commit.gpgsign=false", "commit", "-m", "init")
    #expect(throws: ExplanationChartError.emptyDiff) {
      try ExplanationDiff.capture(workingDirectory: root.path)
    }
    try "let value = 2\n".write(to: file, atomically: true, encoding: .utf8)
    let patch = try ExplanationDiff.capture(workingDirectory: root.path)
    #expect(patch.contains("let value = 2"))
    let chart = try ExplanationChart.freeze(
      submission: Data(submission(path: "Note.swift", start: 1, end: 1).utf8),
      patch: patch,
      root: root
    )
    #expect(chart.views.first?.steps.first?.refs.first?.excerpt == "let value = 2\n")
    #expect(chart.views.first?.steps.first?.refs.first?.before == "let value = 1\n")
  }

  @Test func frozenDiffSuppliesTheLinesBeforeTheEdit() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try git(root, "init", "-b", "main")
    try git(root, "config", "user.email", "t@example.com")
    try git(root, "config", "user.name", "Test")
    let file = root.appendingPathComponent("Note.swift")
    try "one\ntwo\nthree\n".write(to: file, atomically: true, encoding: .utf8)
    try git(root, "add", "Note.swift")
    try git(root, "-c", "commit.gpgsign=false", "commit", "-m", "init")
    try "one\nthree\n".write(to: file, atomically: true, encoding: .utf8)
    let patch = try ExplanationDiff.capture(workingDirectory: root.path)
    let chart = try ExplanationChart.freeze(
      submission: Data(submission(path: "Note.swift", start: 1, end: 2).utf8),
      patch: patch,
      root: root
    )
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.excerpt == "one\nthree\n")
    #expect(cited.before == "one\ntwo\nthree\n")
    let html = chart.pageHTML()
    #expect(html.contains("data-plays=\"yes\""))
    #expect(html.contains("再看一次"))
    #expect(html.contains("class=\"line remove\""))
    #expect(html.contains("class=\"src\">two</span>"))
    #expect(html.contains("class=\"n old\">2</span>"))
    #expect(html.contains("Old walk, then the detached scan."))
    #expect(!html.contains("<script>alert"))
    #expect(html.components(separatedBy: "<script>").count - 1 == 1)
    let script = html.components(separatedBy: "<script>").last ?? ""
    #expect(script.contains("button.addEventListener(\"click\""))
    #expect(script.contains("replay.addEventListener"))
    #expect(script.contains("clearTimeout"))
    #expect(script.contains("is-reduced"))
    #expect(script.contains("1000"))
    #expect(html.contains("aria-live=\"polite\""))
    #expect(html.contains("type=\"button\" class=\"replay\""))
  }

  @Test func rangeOutsideTheDiffKeepsTheSameLines() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try git(root, "init", "-b", "main")
    try git(root, "config", "user.email", "t@example.com")
    try git(root, "config", "user.name", "Test")
    let file = root.appendingPathComponent("Note.swift")
    let original = (1...9).map { "L\($0)" }.joined(separator: "\n") + "\n"
    try original.write(to: file, atomically: true, encoding: .utf8)
    try git(root, "add", "Note.swift")
    try git(root, "-c", "commit.gpgsign=false", "commit", "-m", "init")
    try original.replacingOccurrences(of: "L1\n", with: "Z1\n").write(to: file, atomically: true, encoding: .utf8)
    let patch = try ExplanationDiff.capture(workingDirectory: root.path)
    let chart = try ExplanationChart.freeze(
      submission: Data(submission(path: "Note.swift", start: 9, end: 9).utf8),
      patch: patch,
      root: root
    )
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.excerpt == "L9\n")
    #expect(cited.before == cited.excerpt)
    #expect(!chart.pageHTML().contains("data-plays=\"yes\""))
  }

  @Test func aGapBetweenHunksDoesNotPlay() throws {
    let patch = """
    diff --git a/A.swift b/A.swift
    --- a/A.swift
    +++ b/A.swift
    @@ -1 +1 @@
    -a
    +A
    @@ -3 +3 @@
    -c
    +C
    """
    let chart = try freeze(
      submission(start: 1, end: 3),
      patch: patch,
      read: { _ in Data("A\nb\nC\n".utf8) }
    )
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.excerpt == "A\nb\nC\n")
    #expect(cited.before == nil)
    let html = chart.pageHTML()
    #expect(!html.contains("data-plays=\"yes\""))
    #expect(!html.contains("再看一次"))
    #expect(html.contains("A\nb\nC"))
    #expect(html.contains("Old walk, then the detached scan."))
  }

  @Test func misalignedHunkStaysStillAndStillOpens() throws {
    let patch = """
    diff --git a/A.swift b/A.swift
    --- a/A.swift
    +++ b/A.swift
    @@ -1 +1 @@
    -OLD
    +OTHER
    """
    let chart = try freeze(submission(start: 1, end: 1), patch: patch, read: { _ in Data("NEW\n".utf8) })
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.excerpt == "NEW\n")
    #expect(cited.before == nil)
    #expect(!chart.pageHTML().contains("data-plays=\"yes\""))
  }

  @Test func playbackEscapesTheRemovedLineAndLeavesLaterRefsStill() throws {
    let patch = """
    diff --git a/A.swift b/A.swift
    --- a/A.swift
    +++ b/A.swift
    @@ -1 +1 @@
    -<script>alert(3)</script>
    +safe
    """
    let json = """
    {"title":"Wake","summary":"Both.","views":[{"title":"After","steps":[{"text":"Join.","tone":"changed","refs":[
      {"path":"A.swift","startLine":1,"endLine":1},
      {"path":"B.swift","startLine":1,"endLine":1}
    ]}]}]}
    """
    let chart = try freeze(json, patch: patch) { url in
      url.lastPathComponent == "B.swift" ? Data("stay\n".utf8) : Data("safe\n".utf8)
    }
    let refs = try #require(chart.views.first?.steps.first?.refs)
    #expect(refs[0].before == "<script>alert(3)</script>\n")
    #expect(refs[1].before == "stay\n")
    let html = chart.pageHTML()
    #expect(html.contains("&lt;script&gt;alert(3)&lt;/script&gt;"))
    #expect(!html.contains("<script>alert"))
    #expect(html.components(separatedBy: "<script>").count - 1 == 1)
    #expect(html.contains("<pre>stay\n</pre>"))
    #expect(html.contains("再看一次"))
  }

  @Test func captureReadsPastThePipeBuffer() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try git(root, "init", "-b", "main")
    try git(root, "config", "user.email", "t@example.com")
    try git(root, "config", "user.name", "Test")
    let file = root.appendingPathComponent("Wide.swift")
    try "let value = 1\n".write(to: file, atomically: true, encoding: .utf8)
    try git(root, "add", "Wide.swift")
    try git(root, "-c", "commit.gpgsign=false", "commit", "-m", "init")
    let wide = String(repeating: "let value = 2\n", count: 8_000)
    try wide.write(to: file, atomically: true, encoding: .utf8)
    let patch = try ExplanationDiff.capture(workingDirectory: root.path)
    #expect(patch.utf8.count > 65_536)
    #expect(patch.contains("let value = 2"))
  }

  @Test func singleLineReplaceKeepsContextLineNumbers() throws {
    let patch = """
    diff --git a/A.swift b/A.swift
    --- a/A.swift
    +++ b/A.swift
    @@ -1,3 +1,3 @@
     keep
    -old
    +new
     tail
    """
    let chart = try freeze(submission(start: 1, end: 3), patch: patch, read: { _ in Data("keep\nnew\ntail\n".utf8) })
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.before == "keep\nold\ntail\n")
    #expect(cited.playback == [
      ExplanationPlaybackLine(role: .context, text: "keep", oldLine: 1, newLine: 1),
      ExplanationPlaybackLine(role: .deletion, text: "old", oldLine: 2, newLine: nil),
      ExplanationPlaybackLine(role: .addition, text: "new", oldLine: nil, newLine: 2),
      ExplanationPlaybackLine(role: .context, text: "tail", oldLine: 3, newLine: 3),
    ])
    let html = chart.pageHTML()
    #expect(html.contains("class=\"mark\" aria-hidden=\"true\">−</span>"))
    #expect(html.contains("class=\"mark\" aria-hidden=\"true\">+</span>"))
    #expect(cited.sha256 == "sha256:" + SHA256.hash(data: Data("keep\nnew\ntail\n".utf8)).map { String(format: "%02x", $0) }.joined())
    #expect(chart.patchSHA256 == "sha256:" + SHA256.hash(data: Data(patch.utf8)).map { String(format: "%02x", $0) }.joined())
  }

  @Test func pureAdditionPlaysFromAnEmptyOldSide() throws {
    let patch = """
    diff --git a/A.swift b/A.swift
    --- /dev/null
    +++ b/A.swift
    @@ -0,0 +1,2 @@
    +one
    +two
    """
    let chart = try freeze(submission(start: 1, end: 2), patch: patch, read: { _ in Data("one\ntwo\n".utf8) })
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.before == "")
    #expect(cited.playback?.map(\.role) == [.addition, .addition])
    #expect(cited.playback?.map(\.newLine) == [1, 2])
    #expect(cited.playback?.allSatisfy { $0.oldLine == nil } == true)
    #expect(chart.pageHTML().contains("data-plays=\"yes\""))
  }

  @Test func duplicateLinesStayInHunkOrder() throws {
    let patch = """
    diff --git a/A.swift b/A.swift
    --- a/A.swift
    +++ b/A.swift
    @@ -1,2 +1,2 @@
    -foo
    -foo
    +bar
    +foo
    """
    let chart = try freeze(submission(start: 1, end: 2), patch: patch, read: { _ in Data("bar\nfoo\n".utf8) })
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.playback?.map(\.role) == [.deletion, .deletion, .addition, .addition])
    #expect(cited.playback?.filter { $0.role == .deletion }.map(\.text) == ["foo", "foo"])
    #expect(chart.pageHTML().contains("class=\"line keep\"") == false)
  }

  @Test func aContentLineThatStartsWithPlusIsNotAFileHeader() throws {
    let patch = """
    diff --git a/A.swift b/A.swift
    --- a/A.swift
    +++ b/A.swift
    @@ -1 +1 @@
    -old
    ++++ still code
    """
    let chart = try freeze(submission(start: 1, end: 1), patch: patch, read: { _ in Data("+++ still code\n".utf8) })
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.before == "old\n")
    #expect(cited.playback?.map(\.text) == ["old", "+++ still code"])
  }

  @Test func halfAChangeBlockStaysStill() throws {
    let patch = """
    diff --git a/A.swift b/A.swift
    --- a/A.swift
    +++ b/A.swift
    @@ -1,4 +1,4 @@
    -a
    -b
    -c
    -d
    +A
    +B
    +C
    +D
    """
    let chart = try freeze(submission(start: 1, end: 2), patch: patch, read: { _ in Data("A\nB\nC\nD\n".utf8) })
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.excerpt == "A\nB\n")
    #expect(cited.before == nil)
    #expect(cited.playback == nil)
    #expect(!chart.pageHTML().contains("data-plays=\"yes\""))
  }

  @Test func contiguousHunksDoNotPlay() throws {
    let patch = """
    diff --git a/A.swift b/A.swift
    --- a/A.swift
    +++ b/A.swift
    @@ -1 +1 @@
    -a
    +A
    @@ -2 +2 @@
    -b
    +B
    """
    let chart = try freeze(submission(start: 1, end: 2), patch: patch, read: { _ in Data("A\nB\n".utf8) })
    #expect(chart.views.first?.steps.first?.refs.first?.before == nil)
    #expect(!chart.pageHTML().contains("data-plays=\"yes\""))
  }

  @Test func aDeletionOnTheLeadingEdgeStaysStill() throws {
    let patch = """
    diff --git a/A.swift b/A.swift
    --- a/A.swift
    +++ b/A.swift
    @@ -4,3 +4,2 @@
     four
    -gone
     six
    """
    let chart = try freeze(submission(start: 5, end: 5), patch: patch, read: { _ in
      Data("1\n2\n3\nfour\nsix\n".utf8)
    })
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.excerpt == "six\n")
    #expect(cited.before == nil)
  }

  @Test func anOldSideLongerThanFortyLinesStaysStill() throws {
    let deletes = (1...41).map { "-old\($0)" }.joined(separator: "\n")
    let patch = """
    diff --git a/A.swift b/A.swift
    --- a/A.swift
    +++ b/A.swift
    @@ -1,41 +1 @@
    \(deletes)
    +new
    """
    let chart = try freeze(submission(start: 1, end: 1), patch: patch, read: { _ in Data("new\n".utf8) })
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.excerpt == "new\n")
    #expect(cited.before == nil)
    #expect(!chart.pageHTML().contains("data-plays=\"yes\""))
  }

  @Test func fortyLinesCanStillPlay() throws {
    let root = try repository()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("Wide.swift")
    let original = (1...40).map { "L\($0)" }.joined(separator: "\n") + "\n"
    try original.write(to: file, atomically: true, encoding: .utf8)
    try git(root, "add", "Wide.swift")
    try git(root, "-c", "commit.gpgsign=false", "commit", "-m", "init")
    let edited = original.replacingOccurrences(of: "L1\n", with: "Z1\n")
    try edited.write(to: file, atomically: true, encoding: .utf8)
    let patch = try ExplanationDiff.capture(workingDirectory: root.path)
    let chart = try ExplanationChart.freeze(
      submission: Data(submission(path: "Wide.swift", start: 1, end: 40).utf8),
      patch: patch,
      root: root
    )
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.excerpt == edited)
    #expect(cited.playback?.contains { $0.role == .deletion && $0.text == "L1" } == true)
    #expect(cited.playback?.contains { $0.role == .addition && $0.newLine == 1 } == true)
    #expect(cited.playback?.first?.oldLine == 1)
    #expect(cited.playback?.first?.newLine == nil)
  }

  @Test func sameNameFilesStayStill() throws {
    let patch = """
    diff --git a/one/A.swift b/one/A.swift
    --- a/one/A.swift
    +++ b/one/A.swift
    @@ -1 +1 @@
    -a
    +A
    diff --git a/two/A.swift b/two/A.swift
    --- a/two/A.swift
    +++ b/two/A.swift
    @@ -1 +1 @@
    -b
    +B
    """
    let chart = try freeze(submission(path: "A.swift", start: 1, end: 1), patch: patch, read: { _ in Data("A\n".utf8) })
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.before == cited.excerpt)
    #expect(cited.playback == nil)
  }

  @Test func aTaskSubdirectoryPrefixStillMatchesOneFile() throws {
    let patch = """
    diff --git a/sub/Note.swift b/sub/Note.swift
    --- a/sub/Note.swift
    +++ b/sub/Note.swift
    @@ -1 +1 @@
    -old
    +new
    """
    let chart = try freeze(submission(path: "Note.swift", start: 1, end: 1), patch: patch, read: { _ in Data("new\n".utf8) })
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.before == "old\n")
    #expect(cited.playback?.map(\.newLine) == [nil, 1])
  }

  @Test func aRenameLabelsTheOldPath() throws {
    let patch = """
    diff --git a/Old.swift b/New.swift
    --- a/Old.swift
    +++ b/New.swift
    @@ -1 +1 @@
    -a
    +b
    """
    let chart = try freeze(submission(path: "New.swift", start: 1, end: 1), patch: patch, read: { _ in Data("b\n".utf8) })
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.previousPath == "Old.swift")
    #expect(chart.pageHTML().contains("Old.swift → New.swift:1"))
  }

  @Test func anUntrackedCitationBesideATrackedDiffStaysStill() throws {
    let patch = """
    diff --git a/A.swift b/A.swift
    --- a/A.swift
    +++ b/A.swift
    @@ -1 +1 @@
    -a
    +A
    """
    let json = """
    {"title":"Wake","summary":"Both.","views":[{"title":"After","steps":[{"text":"Join.","tone":"changed","refs":[
      {"path":"B.swift","startLine":1,"endLine":1}
    ]}]}]}
    """
    let chart = try freeze(json, patch: patch, read: { _ in Data("plain\n".utf8) })
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.excerpt == "plain\n")
    #expect(cited.before == "plain\n")
    #expect(cited.playback == nil)
  }

  @Test func aReasonContainingTemplateMarkupStaysEscaped() throws {
    let json = """
    {"title":"Wake","summary":"Safe.","views":[{"title":"After","steps":[{"text":"</template><script>alert(9)</script>","tone":"changed","refs":[
      {"path":"A.swift","startLine":1,"endLine":1}
    ]}]}]}
    """
    let chart = try freeze(json, read: { _ in Data("alpha\n".utf8) })
    let html = chart.pageHTML()
    #expect(html.contains("&lt;/template&gt;"))
    #expect(html.contains("&lt;script&gt;alert(9)&lt;/script&gt;"))
    #expect(html.components(separatedBy: "<script>").count - 1 == 1)
  }

  @Test func anAsideStaysAStaticExcerpt() throws {
    let patch = """
    diff --git a/A.swift b/A.swift
    --- a/A.swift
    +++ b/A.swift
    @@ -1 +1 @@
    -old
    +new
    diff --git a/B.swift b/B.swift
    --- a/B.swift
    +++ b/B.swift
    @@ -1 +1 @@
    -left
    +right
    """
    let json = """
    {"title":"Wake","summary":"Both.","views":[{"title":"After","steps":[{"text":"Main.","tone":"changed","refs":[
      {"path":"A.swift","startLine":1,"endLine":1}
    ],"aside":{"text":"Side.","refs":[{"path":"B.swift","startLine":1,"endLine":1}]}}]}]}
    """
    let chart = try freeze(json, patch: patch) { url in
      url.lastPathComponent == "B.swift" ? Data("right\n".utf8) : Data("new\n".utf8)
    }
    let html = chart.pageHTML()
    #expect(html.components(separatedBy: "data-plays=\"yes\"").count - 1 == 1)
    #expect(html.contains("<pre>right\n</pre>"))
    #expect(chart.views.first?.steps.first?.aside?.refs.first?.playback?.isEmpty == false)
  }

  @Test func carriageReturnsStillPlay() throws {
    let root = try repository()
    defer { try? FileManager.default.removeItem(at: root) }
    try git(root, "config", "core.autocrlf", "false")
    try git(root, "config", "core.safecrlf", "false")
    let file = root.appendingPathComponent("Note.swift")
    try "one\r\ntwo\r\nthree\r\n".write(to: file, atomically: true, encoding: .utf8)
    try git(root, "add", "Note.swift")
    try git(root, "-c", "commit.gpgsign=false", "commit", "-m", "init")
    try "one\r\nthree\r\n".write(to: file, atomically: true, encoding: .utf8)
    let patch = try ExplanationDiff.capture(workingDirectory: root.path)
    let chart = try ExplanationChart.freeze(
      submission: Data(submission(path: "Note.swift", start: 1, end: 2).utf8),
      patch: patch,
      root: root
    )
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.excerpt == "one\r\nthree\r\n")
    #expect(cited.before == "one\r\ntwo\r\nthree\r\n")
    #expect(cited.playback?.contains { $0.role == .deletion && $0.text == "two" } == true)
  }

  @Test func aMissingFinalNewlineStillPlays() throws {
    let root = try repository()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("Note.swift")
    try "alpha\nbeta".write(to: file, atomically: true, encoding: .utf8)
    try git(root, "add", "Note.swift")
    try git(root, "-c", "commit.gpgsign=false", "commit", "-m", "init")
    try "alpha\nBETA".write(to: file, atomically: true, encoding: .utf8)
    let patch = try ExplanationDiff.capture(workingDirectory: root.path)
    let chart = try ExplanationChart.freeze(
      submission: Data(submission(path: "Note.swift", start: 1, end: 2).utf8),
      patch: patch,
      root: root
    )
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.excerpt == "alpha\nBETA")
    #expect(cited.before == "alpha\nbeta")
    #expect(cited.playback?.contains { $0.role == .addition && $0.text == "BETA" } == true)
  }

  @Test func aFileEditedAfterTheDiffDropsTheAnimation() throws {
    let root = try repository()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("Note.swift")
    try "let value = 1\n".write(to: file, atomically: true, encoding: .utf8)
    try git(root, "add", "Note.swift")
    try git(root, "-c", "commit.gpgsign=false", "commit", "-m", "init")
    try "let value = 2\n".write(to: file, atomically: true, encoding: .utf8)
    let patch = try ExplanationDiff.capture(workingDirectory: root.path)
    try "let value = 3\n".write(to: file, atomically: true, encoding: .utf8)
    let chart = try ExplanationChart.freeze(
      submission: Data(submission(path: "Note.swift", start: 1, end: 1).utf8),
      patch: patch,
      root: root
    )
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.excerpt == "let value = 3\n")
    #expect(cited.before == nil)
    #expect(cited.playback == nil)
    #expect(chart.pageHTML().contains("let value = 3"))
  }

  @Test func theHistoricalTileEnvironmentBeatPlaysItsFirstCitation() throws {
    let repo = try #require(repositoryRoot())
    let path = "MosaicPackage/Sources/MosaicCanvas/TerminalSessionStore.swift"
    let after = try gitOutput(repo, "show", "088a914:\(path)")
    let patch = try gitOutput(repo, "show", "--format=", "-U3", "088a914", "--", path)
    let json = """
    {"title":"Wake","summary":"The child process keeps the tile id.","views":[{"title":"After","steps":[
      {"text":"让子进程继承磁贴 ID","tone":"changed","refs":[
        {"path":"\(path)","startLine":242,"endLine":246},
        {"path":"\(path)","startLine":725,"endLine":731}
      ]},
      {"text":"Probe the trees.","tone":"unchanged","refs":[]}
    ]}]}
    """
    let chart = try ExplanationChart.freeze(
      submission: Data(json.utf8),
      patch: patch,
      root: repo,
      read: { _ in Data(after.utf8) }
    )
    let step = try #require(chart.views.first?.steps.first)
    let first = try #require(step.refs.first)
    #expect(first.excerpt.contains("environment: Self.environment(for: id),"))
    #expect(first.before?.contains("environment: nil,") == true)
    #expect(first.playback?.contains {
      $0.role == .deletion && $0.text.contains("environment: nil,") && $0.oldLine == 244
    } == true)
    #expect(first.playback?.contains {
      $0.role == .addition && $0.text.contains("environment: Self.environment(for: id),") && $0.newLine == 244
    } == true)
    #expect(first.playback?.contains {
      $0.role == .context && $0.text.contains("args: configuration.arguments") && $0.oldLine == 243 && $0.newLine == 243
    } == true)
    #expect(first.playback?.contains {
      $0.role == .context && $0.text.contains("execName: nil") && $0.oldLine == 245 && $0.newLine == 245
    } == true)
    let second = try #require(step.refs.dropFirst().first)
    #expect(second.excerpt.contains("tileIDEnvironmentKey"))
    #expect(second.playback == nil)
    let html = chart.pageHTML()
    #expect(html.components(separatedBy: "data-plays=\"yes\"").count - 1 == 1)
    #expect(html.contains("<pre>\(escapeForTest(second.excerpt))</pre>"))
    #expect(html.contains("让子进程继承磁贴 ID"))
    #expect(html.contains("再看一次"))
    #expect(html.contains("No source lines cited."))
  }

  @Test func captureIgnoresNoPrefixAndMnemonicPrefixGitConfig() throws {
    let root = try repository()
    defer { try? FileManager.default.removeItem(at: root) }
    try git(root, "config", "diff.noprefix", "true")
    try git(root, "config", "diff.mnemonicPrefix", "true")
    let file = root.appendingPathComponent("Note.swift")
    try "let value = 1\n".write(to: file, atomically: true, encoding: .utf8)
    try git(root, "add", "Note.swift")
    try git(root, "-c", "commit.gpgsign=false", "commit", "-m", "init")
    try "let value = 2\n".write(to: file, atomically: true, encoding: .utf8)
    let patch = try ExplanationDiff.capture(workingDirectory: root.path)
    let chart = try ExplanationChart.freeze(
      submission: Data(submission(path: "Note.swift", start: 1, end: 1).utf8),
      patch: patch,
      root: root,
      repoPrefix: ExplanationDiff.repositoryPrefix(workingDirectory: root.path)
    )
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.before == "let value = 1\n")
    #expect(cited.playback?.map(\.role) == [.deletion, .addition])
  }

  @Test func mixedQuotedAndUnquotedRenameHeadersPlay() throws {
    let patchToUnicode = """
    diff --git a/Old.md "b/\\344\\270\\255\\346\\226\\207.md"
    --- a/Old.md
    +++ "b/\\344\\270\\255\\346\\226\\207.md"
    @@ -1 +1 @@
    -old
    +new
    """
    let chart1 = try ExplanationChart.freeze(
      submission: Data(submission(path: "中文.md", start: 1, end: 1).utf8),
      patch: patchToUnicode,
      root: URL(fileURLWithPath: "/tmp/explain-\(UUID().uuidString)", isDirectory: true),
      repoPrefix: "",
      read: { _ in Data("new\n".utf8) }
    )
    let cited1 = try #require(chart1.views.first?.steps.first?.refs.first)
    #expect(cited1.previousPath == "Old.md")
    #expect(cited1.before == "old\n")
    #expect(cited1.playback?.map(\.role) == [.deletion, .addition])

    let patchFromUnicode = """
    diff --git "a/\\344\\270\\255\\346\\226\\207.md" b/New.md
    --- "a/\\344\\270\\255\\346\\226\\207.md"
    +++ b/New.md
    @@ -1 +1 @@
    -old
    +new
    """
    let chart2 = try ExplanationChart.freeze(
      submission: Data(submission(path: "New.md", start: 1, end: 1).utf8),
      patch: patchFromUnicode,
      root: URL(fileURLWithPath: "/tmp/explain-\(UUID().uuidString)", isDirectory: true),
      repoPrefix: "",
      read: { _ in Data("new\n".utf8) }
    )
    let cited2 = try #require(chart2.views.first?.steps.first?.refs.first)
    #expect(cited2.previousPath == "中文.md")
    #expect(cited2.before == "old\n")
    #expect(cited2.playback?.map(\.role) == [.deletion, .addition])
  }

  @Test func pathContainingSpaceBSlashPlays() throws {
    let patch = """
    diff --git a/dir b/Note.swift b/dir b/Note.swift
    --- a/dir b/Note.swift
    +++ b/dir b/Note.swift
    @@ -1 +1 @@
    -old
    +new
    """
    let chart = try ExplanationChart.freeze(
      submission: Data(submission(path: "dir b/Note.swift", start: 1, end: 1).utf8),
      patch: patch,
      root: URL(fileURLWithPath: "/tmp/explain-\(UUID().uuidString)", isDirectory: true),
      repoPrefix: "",
      read: { _ in Data("new\n".utf8) }
    )
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.previousPath == nil)
    #expect(cited.before == "old\n")
    #expect(cited.playback?.map(\.role) == [.deletion, .addition])
  }

  @Test func repoPrefixPreventsCrossFileSuffixMismatch() throws {
    let root = try repository()
    defer { try? FileManager.default.removeItem(at: root) }
    let sub1 = root.appendingPathComponent("sub1", isDirectory: true)
    let sub2 = root.appendingPathComponent("sub2", isDirectory: true)
    try FileManager.default.createDirectory(at: sub1, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: sub2, withIntermediateDirectories: true)
    try "same\n".write(to: root.appendingPathComponent("A.swift"), atomically: true, encoding: .utf8)
    try "old1\n".write(to: sub1.appendingPathComponent("A.swift"), atomically: true, encoding: .utf8)
    try "old2\n".write(to: sub2.appendingPathComponent("A.swift"), atomically: true, encoding: .utf8)
    try git(root, "add", ".")
    try git(root, "-c", "commit.gpgsign=false", "commit", "-m", "init")
    try "same\n".write(to: sub1.appendingPathComponent("A.swift"), atomically: true, encoding: .utf8)
    try "new2\n".write(to: sub2.appendingPathComponent("A.swift"), atomically: true, encoding: .utf8)

    // At repo root, citing unchanged A.swift must not match modified sub1/A.swift.
    let rootPatch = try ExplanationDiff.capture(workingDirectory: root.path)
    let rootPrefix = ExplanationDiff.repositoryPrefix(workingDirectory: root.path)
    #expect(rootPrefix == "")
    let rootChart = try ExplanationChart.freeze(
      submission: Data(submission(path: "A.swift", start: 1, end: 1).utf8),
      patch: rootPatch,
      root: root,
      repoPrefix: rootPrefix
    )
    let rootCited = try #require(rootChart.views.first?.steps.first?.refs.first)
    #expect(rootCited.before == "same\n")
    #expect(rootCited.playback == nil)

    // Inside sub1/, citing A.swift resolves uniquely to sub1/A.swift even though sub2/A.swift also changed.
    let sub1Patch = try ExplanationDiff.capture(workingDirectory: sub1.path)
    let sub1Prefix = ExplanationDiff.repositoryPrefix(workingDirectory: sub1.path)
    #expect(sub1Prefix == "sub1/")
    let sub1Chart = try ExplanationChart.freeze(
      submission: Data(submission(path: "A.swift", start: 1, end: 1).utf8),
      patch: sub1Patch,
      root: sub1,
      repoPrefix: sub1Prefix
    )
    let sub1Cited = try #require(sub1Chart.views.first?.steps.first?.refs.first)
    #expect(sub1Cited.before == "old1\n")
    #expect(sub1Cited.playback?.map(\.role) == [.deletion, .addition])
  }

  @Test func trailingNoNewlineAtEndOfHunkPreservesBefore() throws {
    let patch = """
    diff --git a/A.swift b/A.swift
    --- a/A.swift
    +++ b/A.swift
    @@ -1,3 +1,2 @@
     keep
    -mid
     end
    \\ No newline at end of file
    """
    let chart = try freeze(submission(start: 1, end: 2), patch: patch, read: { _ in Data("keep\nend".utf8) })
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.before == "keep\nmid\nend")
    #expect(cited.playback?.contains { $0.role == .deletion && $0.text == "mid" } == true)
  }

  @Test func trailingEdgeDeletionStaysStill() throws {
    let patch = """
    diff --git a/A.swift b/A.swift
    --- a/A.swift
    +++ b/A.swift
    @@ -1,3 +1,2 @@
     one
     two
    -gone
    """
    let chart = try freeze(submission(start: 1, end: 2), patch: patch, read: { _ in Data("one\ntwo\n".utf8) })
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.excerpt == "one\ntwo\n")
    #expect(cited.before == nil)
    #expect(cited.playback == nil)
  }

  @Test func unchangedOldLineBeforeZeroNewCountHunkKeepsLineNumber() throws {
    let patch = """
    diff --git a/A.swift b/A.swift
    --- a/A.swift
    +++ b/A.swift
    @@ -3,2 +2,0 @@
    -del1
    -del2
    """
    let chart = try freeze(submission(start: 1, end: 3), patch: patch, read: { _ in Data("L1\nL2\nL5\n".utf8) })
    let cited = try #require(chart.views.first?.steps.first?.refs.first)
    #expect(cited.before == "L1\nL2\ndel1\ndel2\nL5\n")
    #expect(cited.playback == [
      ExplanationPlaybackLine(role: .context, text: "L1", oldLine: 1, newLine: 1),
      ExplanationPlaybackLine(role: .context, text: "L2", oldLine: 2, newLine: 2),
      ExplanationPlaybackLine(role: .deletion, text: "del1", oldLine: 3, newLine: nil),
      ExplanationPlaybackLine(role: .deletion, text: "del2", oldLine: 4, newLine: nil),
      ExplanationPlaybackLine(role: .context, text: "L5", oldLine: 5, newLine: 3),
    ])

    let twoHunkPatch = """
    diff --git a/A.swift b/A.swift
    --- a/A.swift
    +++ b/A.swift
    @@ -2,2 +1,0 @@
    -del1
    -del2
    @@ -6 +4 @@
    -old4
    +new4
    """
    let chart2 = try freeze(submission(start: 3, end: 4), patch: twoHunkPatch, read: { _ in Data("L1\nL2\nL3\nnew4\n".utf8) })
    let cited2 = try #require(chart2.views.first?.steps.first?.refs.first)
    #expect(cited2.playback?.first == ExplanationPlaybackLine(role: .context, text: "L3", oldLine: 5, newLine: 3))
  }

  @Test func unbornHeadDoesNotReportNotARepository() throws {
    let root = try repository()
    defer { try? FileManager.default.removeItem(at: root) }
    do {
      _ = try ExplanationDiff.capture(workingDirectory: root.path)
      Issue.record("An unborn HEAD should fail git diff HEAD.")
    } catch let error as ExplanationChartError {
      #expect(error != .notARepository)
    }
  }

  @Test func htmlExcludesHiddenLinesFromSelectionAndResetsWithoutRewind() throws {
    let patch = """
    diff --git a/A.swift b/A.swift
    --- a/A.swift
    +++ b/A.swift
    @@ -1 +1 @@
    -old
    +new
    """
    let chart = try freeze(submission(start: 1, end: 1), patch: patch, read: { _ in Data("new\n".utf8) })
    let html = chart.pageHTML()
    #expect(html.contains(".stage.is-after .line.remove .src { user-select: none; }"))
    #expect(html.contains(".line.add .src { user-select: none; }"))
    #expect(html.contains(".stage.is-resetting"))
    #expect(html.contains("class=\"code-scroll\""))
    #expect(html.contains("@media (prefers-color-scheme: dark)"))
    #expect(html.contains("var(--add-bg)"))
    #expect(html.contains("var(--del-bg)"))
    #expect(html.contains("aria-controls=\"excerpt\""))
    #expect(html.contains("aria-pressed=\"false\""))
    #expect(html.contains("data-template=\"s0\""))
  }

  private func escapeForTest(_ text: String) -> String {
    text.replacingOccurrences(of: "&", with: "&amp;")
      .replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;")
      .replacingOccurrences(of: "\"", with: "&quot;")
  }

  private func repository() throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try git(root, "init", "-b", "main")
    try git(root, "config", "user.email", "t@example.com")
    try git(root, "config", "user.name", "Test")
    return root
  }

  private func repositoryRoot() -> URL? {
    var url = URL(fileURLWithPath: #filePath)
    while url.path != "/" {
      url.deleteLastPathComponent()
      if FileManager.default.fileExists(atPath: url.appendingPathComponent(".git").path) {
        return url
      }
    }
    return nil
  }

  private func gitOutput(_ root: URL, _ arguments: String...) throws -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    process.arguments = ["-C", root.path] + arguments
    let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    FileManager.default.createFile(atPath: output.path, contents: nil)
    let handle = try FileHandle(forWritingTo: output)
    process.standardOutput = handle
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    try handle.close()
    defer { try? FileManager.default.removeItem(at: output) }
    guard process.terminationStatus == 0, let text = String(data: try Data(contentsOf: output), encoding: .utf8) else {
      throw ExplanationChartError.diffFailed("git \(arguments.joined(separator: " ")) failed")
    }
    return text
  }

  private func git(_ root: URL, _ arguments: String...) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    process.arguments = ["-C", root.path] + arguments
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    if process.terminationStatus != 0 {
      throw ExplanationChartError.diffFailed("git \(arguments.joined(separator: " ")) exited \(process.terminationStatus).")
    }
  }
}
