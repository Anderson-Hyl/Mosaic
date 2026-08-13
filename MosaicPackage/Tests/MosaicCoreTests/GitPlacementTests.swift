import Foundation
import Testing

@testable import MosaicCore

@Suite
struct GitPlacementTests {
  @Test
  func sourcePrefersPinThenWorkspaceThenRoom() {
    #expect(
      GitDirectorySource.resolve(
        isPinned: true,
        workspaceDirectory: "/ws",
        roomDirectory: "/room"
      ) == .pin
    )
    #expect(
      GitDirectorySource.resolve(
        isPinned: false,
        workspaceDirectory: "/ws",
        roomDirectory: "/room"
      ) == .workspace
    )
    #expect(
      GitDirectorySource.resolve(
        isPinned: false,
        workspaceDirectory: nil,
        roomDirectory: "/room"
      ) == .room
    )
    #expect(
      GitDirectorySource.resolve(
        isPinned: false,
        workspaceDirectory: "  ",
        roomDirectory: nil
      ) == .home
    )
  }

  @Test
  func aPinnedTileOffersFollowBeforeAnythingElse() {
    let checkout = GitWorkspaceCandidate(id: UUID(), name: "API")
    let guidance = GitPlacementGuidance.make(
      error: "Not a git repository",
      probePath: "/tmp/old",
      source: .pin,
      currentWorkspaceID: nil,
      gitWorkspaces: [checkout]
    )
    #expect(guidance.actions.first == .followContainer(.room))
    #expect(guidance.actions.contains(.moveInto(checkout)))
    #expect(guidance.actions.contains(.bindRoom))
  }

  @Test
  func aWorkspaceThatIsAlreadyGitDoesNotOfferBind() {
    let current = GitWorkspaceCandidate(id: UUID(), name: "API")
    let guidance = GitPlacementGuidance.make(
      error: "Not a git repository",
      probePath: "/tmp/pinned",
      source: .pin,
      currentWorkspaceID: current.id,
      gitWorkspaces: [current]
    )
    #expect(guidance.actions == [.followContainer(.workspace)])
  }

  @Test
  func aFreeTileInANonGitRoomOffersMoveAndBindRoom() {
    let checkout = GitWorkspaceCandidate(id: UUID(), name: "API")
    let guidance = GitPlacementGuidance.make(
      error: "Not a git repository",
      probePath: "/Users/me",
      source: .room,
      currentWorkspaceID: nil,
      gitWorkspaces: [checkout]
    )
    #expect(guidance.actions == [.moveInto(checkout), .bindRoom])
    #expect(!guidance.actions.contains(.followContainer(.room)))
  }

  @Test
  func aTileInsideANonGitWorkspaceOffersBindWorkspace() {
    let here = UUID()
    let other = GitWorkspaceCandidate(id: UUID(), name: "Docs")
    let guidance = GitPlacementGuidance.make(
      error: "Not a git repository",
      probePath: "/tmp/notes",
      source: .workspace,
      currentWorkspaceID: here,
      gitWorkspaces: [other]
    )
    #expect(guidance.actions == [.moveInto(other), .bindWorkspace])
  }

  @Test
  func moveDestinationsExcludeTheCurrentWorkspaceAndCapAtFour() {
    let current = UUID()
    let extras = (0..<6).map { GitWorkspaceCandidate(id: UUID(), name: "Repo \($0)") }
    let guidance = GitPlacementGuidance.make(
      error: "Not a git repository",
      probePath: "/tmp",
      source: .workspace,
      currentWorkspaceID: current,
      gitWorkspaces: [GitWorkspaceCandidate(id: current, name: "Here")] + extras
    )
    let moves = guidance.actions.compactMap { action -> UUID? in
      if case let .moveInto(workspace) = action { return workspace.id }
      return nil
    }
    #expect(moves.count == 4)
    #expect(!moves.contains(current))
  }

  @Test
  func helperCopyNamesTheSource() {
    #expect(
      GitPlacementGuidance.make(
        error: "Not a git repository",
        probePath: "/tmp",
        source: .workspace,
        currentWorkspaceID: UUID(),
        gitWorkspaces: []
      ).detail.contains("workspace")
    )
  }
}

@Suite
struct GitInspectRepositoryProbeTests {
  @Test
  func emptyAndMissingPathsAreNotRepositories() {
    #expect(GitInspect.isRepository(at: "") == false)
    #expect(GitInspect.isRepository(at: "/tmp/mosaic-no-such-repo") == false)
  }

  @Test
  func aFolderWithAGitMarkerCounts() throws {
    let folder = FileManager.default.temporaryDirectory
      .appendingPathComponent("mosaic-git-marker-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    #expect(GitInspect.isRepository(at: folder.path) == false)
    try Data().write(to: folder.appendingPathComponent(".git"))
    #expect(GitInspect.isRepository(at: folder.path))
  }
}
