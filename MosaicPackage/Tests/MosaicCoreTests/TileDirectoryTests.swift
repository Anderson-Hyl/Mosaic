import Foundation
import Testing

@testable import MosaicCore

@Suite
struct TileDirectoryTests {
  @Test
  func pinningAnUnpinnedGitTileKeepsTheInheritedFolder() {
    let content = TileDirectory.pinningInherited(
      kind: .git,
      content: "",
      directory: "/tmp/source"
    )
    #expect(GitTileConfiguration.parse(content: content).rootPath == "/tmp/source")
  }

  @Test
  func pinningLeavesAnExistingGitPinAlone() {
    let pinned = GitTileConfiguration(rootPath: "/tmp/already").contentValue
    let content = TileDirectory.pinningInherited(
      kind: .git,
      content: pinned,
      directory: "/tmp/source"
    )
    #expect(content == pinned)
  }

  @Test
  func pinningAFilesTileKeepsItsSubdirectory() {
    let existing = FilesTileConfiguration(rootSubdirectory: "src").contentValue
    let content = TileDirectory.pinningInherited(
      kind: .files,
      content: existing,
      directory: "/tmp/source"
    )
    let configuration = FilesTileConfiguration.parse(content: content)
    #expect(configuration.rootPath == "/tmp/source")
    #expect(configuration.rootSubdirectory == "src")
  }

  @Test
  func pinningDoesNotTouchAgentOrTerminalContent() {
    #expect(
      TileDirectory.pinningInherited(kind: .agent, content: "codex", directory: "/tmp/source")
        == "codex"
    )
    #expect(
      TileDirectory.pinningInherited(kind: .terminal, content: "", directory: "/tmp/source")
        == ""
    )
  }
}
