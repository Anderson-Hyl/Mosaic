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

  @Test
  func majorityPrefersPluralityThenSelectionOrder() {
    let workspace = CanvasWorkspace(
      id: UUID(),
      name: "A",
      directory: "/tmp/a",
      anchor: CanvasPoint(x: 0, y: 0)
    )
    let nodes = [
      CanvasNode(
        id: CanvasNodeID(rawValue: UUID()),
        kind: .terminal,
        title: "1",
        frame: CanvasRect(x: 0, y: 0, width: 10, height: 10),
        workspaceID: workspace.id
      ),
      CanvasNode(
        id: CanvasNodeID(rawValue: UUID()),
        kind: .files,
        title: "2",
        frame: CanvasRect(x: 0, y: 0, width: 10, height: 10),
        content: FilesTileConfiguration(rootPath: "/tmp/b").contentValue
      ),
      CanvasNode(
        id: CanvasNodeID(rawValue: UUID()),
        kind: .terminal,
        title: "3",
        frame: CanvasRect(x: 0, y: 0, width: 10, height: 10),
        workspaceID: workspace.id
      ),
    ]
    #expect(
      TileDirectory.majority(nodes: nodes, workspaces: [workspace], room: "/tmp/room") == "/tmp/a"
    )
  }

  @Test
  func resolvedLaunchPrefersPinThenInherited() {
    let workspace = CanvasWorkspace(
      id: UUID(),
      name: "A",
      directory: "/tmp/workspace",
      anchor: CanvasPoint(x: 0, y: 0)
    )
    let pinned = CanvasNode(
      id: CanvasNodeID(rawValue: UUID()),
      kind: .files,
      title: "Files",
      frame: CanvasRect(x: 0, y: 0, width: 10, height: 10),
      content: FilesTileConfiguration(rootPath: "/tmp/pin").contentValue,
      workspaceID: workspace.id
    )
    let inherited = CanvasNode(
      id: CanvasNodeID(rawValue: UUID()),
      kind: .terminal,
      title: "Shell",
      frame: CanvasRect(x: 0, y: 0, width: 10, height: 10),
      workspaceID: workspace.id
    )
    #expect(
      TileDirectory.resolvedLaunch(node: pinned, workspaces: [workspace], room: "/tmp/room")
        == "/tmp/pin"
    )
    #expect(
      TileDirectory.resolvedLaunch(node: inherited, workspaces: [workspace], room: "/tmp/room")
        == "/tmp/workspace"
    )
  }

  @Test
  func directoryLaggingComparesTrimmedPaths() {
    #expect(TileDirectory.isDirectoryLagging(launch: "/tmp/a", workspace: "/tmp/b"))
    #expect(!TileDirectory.isDirectoryLagging(launch: "/tmp/a", workspace: "/tmp/a"))
    #expect(!TileDirectory.isDirectoryLagging(launch: "/tmp/a", workspace: nil))
    #expect(!TileDirectory.isDirectoryLagging(launch: nil, workspace: "/tmp/a"))
  }
}
