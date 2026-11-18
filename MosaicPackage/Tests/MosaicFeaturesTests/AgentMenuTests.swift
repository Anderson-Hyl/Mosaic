import ComposableArchitecture
import Foundation
import MosaicCanvas
import MosaicComponents
import MosaicCore
import Testing

@testable import MosaicFeatures

/// The create menu offers the two agents used most at the top level, and all of
/// them one level down — picking any of them opens a terminal already in it.
@MainActor
@Suite
struct AgentMenuTests {
  private func topLevel() -> [MosaicContextMenuItem] {
    CanvasWorkspaceViewController
      .createMenuEntries(region: nil, isPresentingMaximize: false)
      .compactMap(\.item)
  }

  @Test func canvasTaskEntryUsesTheClickedPointWithoutMakingAnAgentTile() throws {
    let row = try #require(topLevel().first { $0.id == "task.start" })
    let fullscreen = CanvasWorkspaceViewController.createMenuEntries(region: nil, isPresentingMaximize: true)
    #expect(!fullscreen.compactMap(\.item).contains { $0.id == row.id })
    let store = Store(initialState: CanvasFeature.State(nodes: [])) { CanvasFeature() }
    let controller = CanvasWorkspaceViewController(store: store, terminalSessions: TerminalSessionStore())
    let point = CanvasPoint(x: 450, y: -260)
    var requestedPoint: CanvasPoint?
    var requestedViewport: CanvasViewport?
    controller.onStartTaskAtPoint = { requestedPoint = $0; requestedViewport = $1 }
    controller.handleCreateMenuSelection(row.id, at: point)
    #expect(requestedPoint == point)
    #expect(requestedViewport == store.viewport)
    #expect(store.nodes.isEmpty)
  }

  @Test func promotedAgentsSitAtTheTopLevel() {
    let titles = topLevel().map(\.title)
    #expect(titles.contains("Claude"))
    #expect(titles.contains("Codex"))
    #expect(titles.contains("Agent"))
    #expect(
      !titles.contains("Grok"),
      "Grok lives one level down; promoting all three would crowd the root menu"
    )
  }

  @Test func theAgentRowOpensAllOfThem() throws {
    let agentRow = try #require(topLevel().first { $0.id == CanvasWorkspaceViewController.agentMenuID })
    #expect(agentRow.accessory == .chevron, "a row with a submenu shows where it leads")
    #expect(agentRow.submenu.compactMap(\.item).map(\.title) == AgentTool.tileChoices.map(\.title))
  }

  @Test func everyAgentRowCarriesItsTool() {
    let rows = topLevel()
      .flatMap { [$0] + $0.submenu.compactMap(\.item) }
      .filter { $0.id.hasPrefix(CanvasWorkspaceViewController.agentPrefix) }
    #expect(rows.count == AgentTool.promoted.count + AgentTool.tileChoices.count)
    for row in rows {
      let raw = String(row.id.dropFirst(CanvasWorkspaceViewController.agentPrefix.count))
      #expect(AgentTool(rawValue: raw)?.title == row.title)
    }
  }

  /// The old single "agent" row created a tile with no tool, which is exactly
  /// the placeholder this replaces.
  @Test func thereIsNoToollessAgentRow() {
    #expect(!topLevel().contains { $0.id == CanvasNodeKind.agent.rawValue })
  }

  @Test func storedContentKeepsABoundSessionAndDropsGarbage() {
    #expect(AppFeature.storedContent(for: .agent, "grok") == "grok")
    #expect(AppFeature.storedContent(for: .agent, "nope") == "")
    let bound = AgentTileConfiguration(
      tool: .codex,
      sessionID: UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!
    )
    #expect(AppFeature.storedContent(for: .agent, bound.contentValue) == bound.contentValue)
  }

  @Test func creatingFromAnAgentRowCarriesTheToolIntoTheTile() async {
    let store = TestStore(initialState: CanvasFeature.State(nodes: [], viewport: .default)) {
      CanvasFeature()
    } withDependencies: {
      $0.uuid = .incrementing
    }

    await store.send(.createTile(kind: .agent, at: CanvasPoint(x: 0, y: 0), agent: .grok)) {
      let node = CanvasNode(
        id: CanvasNodeID(rawValue: UUID(0)),
        kind: .agent,
        title: "Grok",
        frame: CanvasRect(x: -190, y: -130, width: 380, height: 260),
        content: "grok"
      )
      $0.nodes = [node]
      $0.selection = [node.id]
      $0.focusedNodeID = node.id
    }
  }
}
