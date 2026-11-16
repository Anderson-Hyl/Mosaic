import Foundation
import MosaicCore
import Testing

struct MosaicTaskCoreTests {
  @Test(arguments: [
    "https://localhost:4000/", "http://example.com:4000/", "http://localhost/",
    "http://user@localhost:4000/", "http://localhost.evil:4000/", "http://0.0.0.0:4000/",
  ])
  func rejectsNonLocalOrAmbiguousReviewURLs(_ raw: String) {
    #expect(PlannotatorReviewURL(raw) == nil)
  }

  @Test
  func keepsExactURLBytesAndNavigationOrigin() throws {
    let raw = "http://127.0.0.1:53421/a%2Fb?x=1&x=2#t%20s"
    let review = try #require(PlannotatorReviewURL(raw))
    #expect(review.rawValue == raw)
    #expect(review.allowsNavigation(to: URL(string: "http://127.0.0.1:53421/api/plan")!))
    #expect(!review.allowsNavigation(to: URL(string: "http://127.0.0.1:53422/")!))
  }

  @Test
  func explicitResumePolicyDisablesOrdinaryImplicitLaunch() throws {
    let config = AgentTileConfiguration(tool: .codex, sessionID: UUID(), requiresExplicitResume: true)
    let node = CanvasNode(kind: .agent, title: "Task session", frame: .zero, content: config.contentValue)
    #expect(AgentLaunch.plan(node: node, workingDirectory: "/tmp") == nil)
    #expect(node.agentConfiguration == config)
    #expect(config.forgettingSession().requiresExplicitResume == nil)
  }

  @Test
  func taskBindingNeverUsesImplicitTileUUID() {
    let node = CanvasNode(kind: .agent, title: "Unbound", frame: .zero, content: "codex")
    #expect(throws: TaskSessionError.unconfirmedSession) {
      try TaskSessionBinding.configuration(for: node)
    }
  }

  @Test
  func taskStartOffersOnlyUnboundPiConversations() {
    let piConfig = AgentTileConfiguration(tool: .pi, sessionID: UUID())
    let pi = CanvasNode(kind: .agent, title: "Pi", frame: .zero, content: piConfig.contentValue)
    let codexConfig = AgentTileConfiguration(tool: .codex, sessionID: UUID())
    let codex = CanvasNode(kind: .agent, title: "Codex", frame: .zero, content: codexConfig.contentValue)
    let unconfirmed = CanvasNode(
      kind: .agent, title: "No session", frame: .zero,
      content: AgentTileConfiguration(tool: .pi).contentValue
    )
    let bound = CanvasNode(
      kind: .agent, title: "Bound", frame: .zero,
      content: AgentTileConfiguration(tool: .pi, sessionID: UUID()).contentValue
    )
    let task = MosaicTask(
      title: "Bound", goal: "Keep", sourceTileID: bound.id, sessionTileID: bound.id
    )
    let owners = TaskSessionBinding.availableOwners(
      in: [pi, codex, unconfirmed, bound], tasks: [task]
    )
    #expect(owners.map(\.id) == [pi.id])
  }
}
