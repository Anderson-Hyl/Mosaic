import AppKit
import Foundation
import MosaicComponents
import MosaicCore
import Testing

@Suite
struct MarketingSceneTests {
  @Test func idsAndMembershipAreExplicitAndStable() throws {
    let scene = try MarketingScene.make()
    defer { try? FileManager.default.removeItem(at: scene.fixtureRoot) }

    #expect(scene.payments.id == MarketingID.payments)
    #expect(scene.web.id == MarketingID.web)
    #expect(scene.release.id == MarketingID.release)
    #expect(scene.release.isFolded)
    #expect(!scene.payments.isFolded)
    #expect(!scene.web.isFolded)

    #expect(scene.grokPayments.workspaceID == scene.payments.id)
    #expect(scene.gitPayments.workspaceID == scene.payments.id)
    #expect(scene.notePayments.workspaceID == scene.payments.id)
    #expect(scene.webTests.workspaceID == scene.web.id)
    #expect(scene.grokRelease.workspaceID == scene.release.id)
    #expect(scene.meetingNote.workspaceID == nil)

    #expect(scene.gitPayments.kind == .git)
    #expect(scene.grokPayments.kind == .terminal)
    #expect(scene.notePayments.kind == .note)

    let ids = scene.nodes.map(\.id)
    #expect(Set(ids).count == ids.count)
    #expect(Set(scene.workspaces.map(\.id)).count == 3)
  }

  @Test func paymentsRepositoryHasARealWorkingTreeDiff() throws {
    let scene = try MarketingScene.make()
    defer { try? FileManager.default.removeItem(at: scene.fixtureRoot) }

    let status = try MarketingScene.runGit(in: scene.gitRoot, ["status", "--porcelain=v1", "-b"])
    #expect(status.contains("RetryPolicy.swift"))
    #expect(!status.contains("??"))

    let diff = try MarketingScene.runGit(in: scene.gitRoot, ["diff", "--", "RetryPolicy.swift"])
    #expect(diff.contains("-  let window: TimeInterval = 72 * 3600"))
    #expect(diff.contains("+  let window: TimeInterval = 24 * 3600"))
    #expect(diff.contains("+    guard !delivery.isDuplicate else {"))

    let configuration = GitTileConfiguration.parse(content: scene.gitPayments.content)
    #expect(configuration.rootPath == scene.gitRoot.path)
    #expect(configuration.selectedItem == GitSelection.changed(path: "RetryPolicy.swift").itemID)
  }

  @Test @MainActor func shotFramingMatchesThePublishedSizes() {
    #expect(MarketingShot.heroHubs.logicalSize == NSSize(width: 1440, height: 900))
    #expect(MarketingShot.hubMembership.logicalSize == NSSize(width: 1080, height: 720))
    #expect(MarketingShot.lobby.logicalSize == NSSize(width: 1080, height: 720))
    #expect(MarketingShot.tourGround.logicalSize == MosaicTourView.mediaSize)
    #expect(MarketingShot.tourWaiting.logicalSize == MosaicTourView.mediaSize)
    #expect(MarketingShot.heroHubs.scale == 2)
    #expect(MarketingShot.tourGlance.scale == 2)
  }

  @Test func hiddenReleaseMemberIsFoldedNotFree() throws {
    let scene = try MarketingScene.make()
    defer { try? FileManager.default.removeItem(at: scene.fixtureRoot) }
    let hidden = WorkspaceHubProjection.hiddenMemberIDs(
      workspaces: scene.workspaces,
      nodes: scene.nodes,
      revealedIDs: []
    )
    #expect(hidden == Set([scene.grokRelease.id]))
    #expect(!hidden.contains(scene.meetingNote.id))
    #expect(!hidden.contains(scene.grokPayments.id))
  }

  @Test func foldedMembershipShotHidesPaymentsTilesWithoutMovingThem() throws {
    let scene = try MarketingScene.make()
    defer { try? FileManager.default.removeItem(at: scene.fixtureRoot) }
    let folded = MarketingShot.hubFolded.workspaces(in: scene)
    let hidden = WorkspaceHubProjection.hiddenMemberIDs(
      workspaces: folded,
      nodes: scene.nodes,
      revealedIDs: []
    )
    #expect(folded.first { $0.id == scene.payments.id }?.isFolded == true)
    #expect(MarketingShot.hubFolded.framingRect(in: scene) == MarketingShot.hubMembership.framingRect(in: scene))
    #expect(hidden.contains(scene.grokPayments.id))
    #expect(hidden.contains(scene.gitPayments.id))
    #expect(hidden.contains(scene.notePayments.id))
    #expect(hidden.contains(scene.grokRelease.id))
    #expect(!hidden.contains(scene.meetingNote.id))
  }

  @Test func waitingShotsCountTwoExplicitAsksAndOneLivesInTheFoldedHub() throws {
    let scene = try MarketingScene.make()
    defer { try? FileManager.default.removeItem(at: scene.fixtureRoot) }
    let reports = MarketingShot.attentionWaiting.attentionReports()
    #expect(reports.map(\.id) == [scene.grokPayments.id, scene.grokRelease.id])
    #expect(reports.allSatisfy { $0.report == .waiting })
    #expect(MarketingShot.attentionWaiting.waitingTitles(in: scene) == [
      scene.grokPayments.title,
      scene.grokRelease.title,
    ])
    #expect(scene.grokRelease.workspaceID == scene.release.id)
    #expect(scene.release.isFolded)
    #expect(MarketingShot.tourWaiting.attentionReports().map(\.id) == reports.map(\.id))
  }

  @Test func overviewAndLobbyDoNotReuseTheMembershipCamera() throws {
    let scene = try MarketingScene.make()
    defer { try? FileManager.default.removeItem(at: scene.fixtureRoot) }
    #expect(MarketingShot.overview.isOverviewing)
    #expect(MarketingShot.tourGlance.isOverviewing)
    #expect(MarketingShot.lobby.isLobby)
    #expect(MarketingShot.lobby.nodes(in: scene).isEmpty)
    #expect(MarketingShot.lobby.workspaces(in: scene).isEmpty)
    #expect(MarketingShot.tileMaximized.maximizedNodeID == scene.gitPayments.id)
    #expect(MarketingShot.overview.framingRect(in: scene) != .zero)
    #expect(MarketingShot.overview.framingRect(in: scene).width < scene.heroBounds.width)
    #expect(!MarketingShot.tourWaiting.showsNavigationChrome)
    #expect(!MarketingShot.tourBeside.showsNavigationChrome)
  }
}
