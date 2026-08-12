import ComposableArchitecture
import Dependencies
import DependenciesTestSupport
import Foundation
import IdentifiedCollections
import MosaicCore
import MosaicPersistence
import Testing

@testable import MosaicFeatures

@Suite
struct PRReviewRecipePlanTests {
  @Test
  func planBuildsRequiredSlotsAndStickyColors() throws {
    let params = PRReviewParams(
      prNumber: "42",
      prTitle: "Fix camera jolt",
      prURL: "https://github.com/example/mosaic/pull/42",
      prBody: "Does the thing.",
      directoryPath: "/tmp/checkout",
      includeWeb: true,
      agent: .claude
    )
    let plan = PRReviewRecipe.plan(params: params)

    #expect(plan.recipeId == "prReview")
    #expect(plan.workspaceName == "Checkout")
    #expect(plan.roomName.contains("42"))
    #expect(plan.roomName.contains("fix-camera-jolt") || plan.roomName.contains("camera"))
    #expect(plan.directoryPath == "/tmp/checkout")

    let byId = Dictionary(uniqueKeysWithValues: plan.slots.map { ($0.slotId, $0) })
    for id in PRReviewRecipe.requiredSlotIds {
      #expect(byId[id] != nil, "missing required slot \(id)")
    }
    #expect(byId[PRReviewRecipe.slotFiles]?.kind == .files)
    #expect(byId[PRReviewRecipe.slotReview]?.kind == .note)
    #expect(byId[PRReviewRecipe.slotTests]?.kind == .terminal)
    #expect(byId[PRReviewRecipe.slotGit]?.kind == .terminal)
    #expect(byId[PRReviewRecipe.slotBlockers]?.stickyColor == .yellow)
    #expect(byId[PRReviewRecipe.slotNits]?.stickyColor == .pink)
    #expect(byId[PRReviewRecipe.slotPraise]?.stickyColor == .green)
    #expect(byId[PRReviewRecipe.slotPRPage]?.kind == .web)
    #expect(byId[PRReviewRecipe.slotPRPage]?.content == params.prURL)
    #expect(byId[PRReviewRecipe.slotReviewer]?.agent == .claude)
    #expect(byId[PRReviewRecipe.slotReview]?.shortcutDigit == 1)
    #expect(byId[PRReviewRecipe.slotTests]?.shortcutDigit == 2)
    #expect(byId[PRReviewRecipe.slotPRPage]?.shortcutDigit == 3)

    let review = try #require(byId[PRReviewRecipe.slotReview]?.content)
    #expect(review.contains("# PR 42"))
    #expect(review.contains("Fix camera jolt"))
    #expect(review.contains("## Blockers"))

    let ws = plan.workspaceFrame
    for slot in plan.slots where slot.placement == .workspace {
      #expect(ws.contains(slot.frame.center), "workspace slot \(slot.slotId) outside region")
    }
    for slot in plan.slots where slot.placement == .free {
      #expect(!ws.contains(slot.frame.center), "free slot \(slot.slotId) inside region")
    }
  }

  @Test
  func planOmitsOptionalSlotsWhenDisabled() {
    let params = PRReviewParams(
      prNumber: "7",
      prTitle: "PR 7",
      directoryPath: "/tmp/x",
      includeWeb: false,
      agent: nil
    )
    let plan = PRReviewRecipe.plan(params: params)
    let ids = Set(plan.slots.map(\.slotId))
    #expect(!ids.contains(PRReviewRecipe.slotPRPage))
    #expect(!ids.contains(PRReviewRecipe.slotReviewer))
    #expect(ids.isSuperset(of: PRReviewRecipe.requiredSlotIds))
  }

  @Test
  func parsePRNumberAcceptsURLAndHashForms() {
    #expect(PRReviewRecipe.parsePRNumber("42") == "42")
    #expect(PRReviewRecipe.parsePRNumber("owner/repo#99") == "99")
    #expect(
      PRReviewRecipe.parsePRNumber("https://github.com/org/repo/pull/123") == "123"
    )
    #expect(PRReviewRecipe.parsePRNumber("  #8  ") == "8")
  }
}

@Suite(
  .dependencies {
    $0.uuid = .incrementing
    $0.date = .constant(Date(timeIntervalSince1970: 1_700_000_000))
    try $0.bootstrapDatabase()
  }
)
@MainActor
struct PRReviewWorkflowTests {
  private func makeStore() async throws -> StoreOf<AppFeature> {
    let snapshot = try await RoomStore.loadOrCreateActiveRoom()
    return Store(
      initialState: AppFeature.State(
        phase: .ready,
        canvas: CanvasFeature.State(
          nodes: IdentifiedArray(uniqueElements: snapshot.nodes),
          workspaces: snapshot.workspaces,
          viewport: snapshot.viewport,
          backgroundStyle: snapshot.backgroundStyle
        ),
        roomID: snapshot.roomID,
        roomName: snapshot.roomName,
        activeWorkspaceID: snapshot.workspaceID,
        activeWorkspaceDirectory: snapshot.workspaceDirectory,
        roomDirectory: snapshot.roomDirectory
      )
    ) {
      AppFeature()
    }
  }

  private func waitUntil(
    _ description: String,
    timeout: Duration = .seconds(3),
    _ condition: @MainActor () -> Bool
  ) async throws {
    let step = Duration.milliseconds(20)
    var waited = Duration.zero
    while waited < timeout {
      if condition() { return }
      try await Task.sleep(for: step)
      waited += step
    }
    if condition() { return }
    Issue.record("Timed out waiting for \(description)")
  }

  @Test
  func runPRReviewCreatesRoomSlotsAndStickyColors() async throws {
    let store = try await makeStore()
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("mosaic-pr-review-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let params = PRReviewParams(
      prNumber: "42",
      prTitle: "Fixture PR",
      prURL: "https://example.com/pull/42",
      directoryPath: directory.path,
      includeWeb: true,
      agent: nil
    )
    let plan = PRReviewRecipe.plan(params: params)
    let roomID = UUID(900)
    let workspaceID = UUID(901)
    var slotTileIDs: [String: CanvasNodeID] = [:]
    var next = 910
    for slot in plan.slots {
      slotTileIDs[slot.slotId] = CanvasNodeID(rawValue: UUID(next))
      next += 1
    }

    store.send(
      .agent(
        .runPRReview(
          PRReviewRunSpec(
            roomID: roomID,
            workspaceID: workspaceID,
            params: params,
            slotTileIDs: slotTileIDs
          )
        )
      )
    )

    let reviewID = try #require(slotTileIDs[PRReviewRecipe.slotReview])
    try await waitUntil("PR review room and tiles") {
      store.roomID == roomID && store.canvas.nodes[id: reviewID] != nil
    }

    #expect(store.roomID == roomID)
    #expect(store.activeWorkspaceID == workspaceID)
    #expect(store.roomName == plan.roomName)

    let region = try #require(store.canvas.workspaces.first { $0.id == workspaceID })
    #expect(region.directoryPath == directory.path)
    #expect(region.name == "Checkout")
    #expect(region.frame == plan.workspaceFrame)

    for slotId in PRReviewRecipe.requiredSlotIds {
      let tileID = try #require(slotTileIDs[slotId])
      let node = try #require(store.canvas.nodes[id: tileID])
      let expected = try #require(plan.slots.first { $0.slotId == slotId })
      #expect(node.kind == expected.kind)
      #expect(node.frame == expected.frame)
      if expected.kind == .sticky {
        #expect(node.stickyColor == expected.stickyColor)
      }
    }

    let blockers = try #require(store.canvas.nodes[id: slotTileIDs[PRReviewRecipe.slotBlockers]!])
    #expect(blockers.stickyColor == .yellow)
    let nits = try #require(store.canvas.nodes[id: slotTileIDs[PRReviewRecipe.slotNits]!])
    #expect(nits.stickyColor == .pink)
    let praise = try #require(store.canvas.nodes[id: slotTileIDs[PRReviewRecipe.slotPraise]!])
    #expect(praise.stickyColor == .green)

    let review = try #require(store.canvas.nodes[id: reviewID])
    #expect(review.content.contains("# PR 42"))
    #expect(review.shortcutDigit == 1)

    let web = try #require(store.canvas.nodes[id: slotTileIDs[PRReviewRecipe.slotPRPage]!])
    #expect(web.kind == .web)
    #expect(web.content.contains("example.com/pull/42"))

    // Persist may still be in flight; give it a moment then reload.
    try await Task.sleep(for: .milliseconds(100))
    let reloaded = try await RoomStore.activateWorkspace(
      roomID: roomID,
      workspaceID: workspaceID
    )
    #expect(reloaded.nodes.count >= PRReviewRecipe.requiredSlotIds.count)
    #expect(reloaded.nodes.contains { $0.id == reviewID })
  }

  @Test
  func prReviewSubmittedRejectsMissingDirectory() async throws {
    let store = try await makeStore()
    store.send(
      .prReviewSubmitted(
        PRReviewDraft(
          pr: "1",
          directoryPath: "/path/that/does/not/exist-\(UUID().uuidString)",
          includeWeb: false
        )
      )
    )
    #expect(store.prReviewEditorError == "Directory does not exist.")
  }

  @Test
  func mosaicRunWorkflowToolReturnsSlotMap() async throws {
    let store = try await makeStore()
    let tools = MosaicAgentServer(store: store).makeTools()
    let tool = try #require(tools.first { $0.name == "mosaic_run_workflow" })

    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("mosaic-pr-mcp-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let result = try await tool.handler(
      .object([
        "recipe": .string("prReview"),
        "pr": .string("99"),
        "directory_path": .string(directory.path),
        "include_web": .bool(false),
      ])
    )
    #expect(result["recipe"] == .string("prReview"))
    #expect(result["room_id"]?.stringValue != nil)
    #expect(result["workspace_id"]?.stringValue != nil)
    let slots = try #require(result["slots"]?.objectValue)
    for id in PRReviewRecipe.requiredSlotIds {
      #expect(slots[id]?.stringValue != nil, "missing slot \(id) in MCP payload")
    }
    #expect(slots[PRReviewRecipe.slotPRPage] == nil)
  }
}
