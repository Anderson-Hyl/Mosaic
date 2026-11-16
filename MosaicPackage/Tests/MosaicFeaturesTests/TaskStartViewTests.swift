import AppKit
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicFeatures

@MainActor
struct TaskStartViewTests {
  @Test func projectFolderKeepsManualEntryBesideBrowse() throws {
    _ = NSApplication.shared
    var startedDirectories: [String] = []
    let editor = TaskStartViewController(
      theme: .standard, owners: [], sourceID: nil,
      workingDirectory: "/tmp",
      onStartPi: { _, _, directory in startedDirectories.append(directory) },
      onSubmit: { _, _, _, _ in Issue.record("Expected a new Pi conversation") },
      onCancel: {}
    )
    editor.loadViewIfNeeded()
    editor.view.layoutSubtreeIfNeeded()

    let views = descendants(of: editor.contentView)
    let row = try #require(views.compactMap { $0 as? NSStackView }.first { stack in
      stack.orientation == .horizontal
        && stack.arrangedSubviews.contains { $0 is MosaicTextField }
        && stack.arrangedSubviews.contains { $0 is MosaicButton }
    })
    let directory = try #require(row.arrangedSubviews.compactMap { $0 as? MosaicTextField }.first)
    let browse = try #require(row.arrangedSubviews.compactMap { $0 as? MosaicButton }.first)
    #expect(directory.text == "/tmp")
    #expect(directory.frame.width > browse.frame.width)
    #expect(browse.frame.width >= browse.intrinsicContentSize.width)
    #expect(browse.frame.minX >= directory.frame.maxX)
    #expect(browse.onActivate != nil)

    for field in views.compactMap({ $0 as? MosaicTextField }) where field !== directory {
      field.insertCharacters("Plan")
    }
    let confirm = try #require(editor.confirmButton)
    #expect(confirm.isEnabled)
    directory.text = ""
    directory.onChange?(directory.text)
    #expect(!confirm.isEnabled)
    directory.insertCharacters("/tmp/manual-project")
    #expect(confirm.isEnabled)
    confirm.onActivate?()
    #expect(startedDirectories == ["/tmp/manual-project"])
  }

  private func descendants(of view: NSView) -> [NSView] {
    view.subviews.flatMap { [$0] + descendants(of: $0) }
  }
}
