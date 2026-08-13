import Foundation
import MosaicCore
import Testing

@testable import MosaicFeatures

@Suite
@MainActor
struct GitTileTests {
  @Test
  func theCreateMenuOffersAGitTile() {
    let ids = CanvasWorkspaceViewController.createMenuEntries(
      region: nil,
      isPresentingMaximize: false
    ).compactMap(\.item?.id)
    #expect(ids.contains(CanvasNodeKind.git.rawValue))
  }

  @Test
  func agentContentForAGitTileIsNormalized() {
    #expect(AppFeature.storedContent(for: .git, "garbage") == "")
    let configuration = GitTileConfiguration(rootPath: "/tmp/repo")
    #expect(
      AppFeature.storedContent(for: .git, configuration.contentValue)
        == configuration.contentValue
    )
  }

  @Test
  func defaultTitleAndSize() {
    #expect(defaultTitle(for: .git) == "Git")
    let size = defaultSize(for: .git)
    #expect(size.width >= 280)
    #expect(size.height >= 200)
  }

  @Test
  func sidebarSymbol() {
    #expect(SidebarViewController.tileSymbol(for: .git) == "arrow.triangle.branch")
  }

  @Test
  func anUnpinnedGitTileProbesTheInheritedDirectory() {
    #expect(
      GitTileConfiguration().resolvedProbePath(
        base: TileDirectory.inherited(workspace: nil, room: "/Users/me/project")
          ?? "/should-not-use"
      ) == "/Users/me/project"
    )
  }
}
