import AppKit
import MosaicComponents
import MosaicCore
import Testing
@testable import MosaicCanvas

struct LoopPatchTests {
  @Test func numbersAdvanceOnTheCorrectSideAndResetAtEachHunk() {
    let patch = LoopPatch("""
      diff --git a/a.swift b/a.swift
      --- a/a.swift
      +++ b/a.swift
      @@ -9,3 +12,4 @@ func run()
       before
      -old
      +new
      +extra
       after
      @@ -40 +44 @@
      -last
      +replacement
      """)
    let source = patch.lines.filter { $0.kind == .context || $0.kind == .addition || $0.kind == .deletion }
    #expect(source.map(\.oldNumber) == [9, 10, nil, nil, 11, 40, nil])
    #expect(source.map(\.newNumber) == [12, nil, 13, 14, 15, nil, 44])
    #expect(patch.additions == 3)
    #expect(patch.deletions == 2)
    #expect(patch.lines.filter { $0.kind == .hunk }.count == 2)
  }

  @Test func whitespaceEmptyLinesAndNoNewlineMetadataAreLossless() {
    let raw = "@@ -1,2 +1,3 @@\n \t  context  \n-\told\n+\tnew  \n+\n\\ No newline at end of file\n"
    let patch = LoopPatch(raw)
    #expect(patch.raw == raw)
    #expect(patch.lines[1].source == "\t  context  ")
    #expect(patch.lines[3].source == "\tnew  ")
    #expect(patch.lines[4].source == "")
    #expect(patch.lines[4].newNumber == 3)
    #expect(patch.lines.last?.kind == .metadata)
    #expect(patch.lines.last?.newNumber == nil)
    #expect(patch.lines.count == 6)
  }

  @Test func binaryAndMalformedPatchesRemainReadableWithoutInventedLines() {
    let binary = LoopPatch("diff --git a/icon.png b/icon.png\nBinary files a/icon.png and b/icon.png differ\n")
    #expect(binary.isBinary)
    #expect(binary.additions == 0)
    #expect(binary.deletions == 0)
    #expect(binary.lines.allSatisfy { $0.oldNumber == nil && $0.newNumber == nil })
    let malformed = LoopPatch("@@ - + @@\n+raw payload\n")
    #expect(malformed.lines.map(\.source) == ["@@ - + @@", "+raw payload"])
    #expect(malformed.additions == 0)
    #expect(LoopPatch("").lines.isEmpty)
  }

  @Test func newFileStartsOnNewSideAndHeaderLikeSourceIsStillSource() {
    let patch = LoopPatch("--- /dev/null\n+++ b/a.txt\n@@ -0,0 +1,2 @@\n+++header-like source\n+\tsecond\n")
    #expect(patch.additions == 2)
    #expect(patch.lines[3].source == "++header-like source")
    #expect(patch.lines[3].oldNumber == nil)
    #expect(patch.lines[3].newNumber == 1)
    #expect(patch.lines[4].newNumber == 2)
  }
}

@MainActor
struct LoopDiffReadingTests {
  @Test func sourceUsesTrueMonospaceAndRetainsTabs() throws {
    _ = NSApplication.shared
    let patch = LoopPatch("@@ -1 +1 @@\n-\tbefore\n+\tafter  \n")
    let text = LoopDiffReadingView.attributed(patch, theme: .standard)
    let font = try #require(text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
    let narrow = ("iiii" as NSString).size(withAttributes: [.font: font]).width
    let wide = ("WWWW" as NSString).size(withAttributes: [.font: font]).width
    #expect(abs(narrow - wide) < 0.1)
    #expect(text.string.contains("\tafter  \n"))
    #expect(text.string.contains("  1     −"))
    #expect(text.string.contains("      1 +"))
  }

  @Test func identicalRerenderPreservesFileSelectionAndTextSelection() throws {
    _ = NSApplication.shared
    let groups = [LoopDiffGroup(title: "Behavior", intent: "Keep source readable.", files: [
      LoopDiffFile(path: "a.swift", patch: "@@ -1 +1 @@\n-old\n+new\n", noise: false),
      LoopDiffFile(path: "b.swift", patch: "@@ -20 +20 @@\n-old\n+new\n", noise: false),
    ])]
    let view = LoopDiffReadingView(frame: NSRect(x: 0, y: 0, width: 520, height: 260))
    view.configure(groups: groups, theme: .standard)
    let popup = try #require(descendants(view).compactMap { $0 as? NSPopUpButton }.first)
    popup.selectItem(at: 1)
    _ = popup.sendAction(popup.action, to: popup.target)
    let text = try #require(descendants(view).compactMap { $0 as? NSTextView }.first)
    let range = NSRange(location: 2, length: 4)
    text.setSelectedRange(range)
    view.configure(groups: groups, theme: .standard)
    #expect(popup.titleOfSelectedItem == "b.swift")
    #expect(text.selectedRange() == range)
  }

  @Test func discussingSelectionQuotesTheChosenFileAndCodeOnlyOnExplicitClick() throws {
    _ = NSApplication.shared
    let groups = [LoopDiffGroup(title: "Behavior", intent: "Fix the condition.", files: [
      LoopDiffFile(path: "Sources/Condition.swift", patch: "@@ -1 +1 @@\n-old\n+guard isReady else { return }\n", noise: false),
    ])]
    let view = LoopDiffReadingView(frame: NSRect(x: 0, y: 0, width: 560, height: 260))
    var received: [(String, String)] = []
    view.onQuoteSelection = { received.append(($0, $1)) }
    view.configure(groups: groups, theme: .standard)
    let text = try #require(descendants(view).compactMap { $0 as? NSTextView }.first)
    let button = try #require(descendants(view).compactMap { $0 as? NSButton }.first {
      $0.title == "Discuss selection"
    })
    let code = "guard isReady else { return }"
    text.setSelectedRange((text.string as NSString).range(of: code))
    #expect(received.isEmpty)
    button.performClick(nil)
    #expect(received.count == 1)
    #expect(received.first?.0 == "Sources/Condition.swift")
    #expect(received.first?.1 == code)
    #expect(groups[0].files[0].patch.hasSuffix("+guard isReady else { return }\n"))

    text.setSelectedRange(NSRange(location: 0, length: 0))
    button.performClick(nil)
    #expect(received.count == 1)
    #expect(descendants(view).compactMap { $0 as? NSTextField }.contains {
      $0.stringValue == "Select code in the diff, then click Discuss selection."
    })
  }

  @Test func quotedSelectionIsBoundedWithoutDamagingUnicode() {
    let selection = String(repeating: "中😀\tcode\n", count: 2000)
    let quote = LoopDiffReadingView.boundedQuote(selection)
    #expect(quote.utf8.count <= 8 * 1024)
    #expect(quote.hasSuffix("[Selection truncated to 8 KB.]"))
    #expect(!quote.contains("\u{FFFD}"))
    #expect(LoopDiffReadingView.boundedQuote("\tshort source  ") == "\tshort source  ")
  }

  private func descendants(_ view: NSView) -> [NSView] {
    view.subviews.flatMap { [$0] + descendants($0) }
  }
}
