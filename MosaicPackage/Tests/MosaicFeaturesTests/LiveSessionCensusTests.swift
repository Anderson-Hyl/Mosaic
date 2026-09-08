import Foundation
import Testing

import MosaicCore

@Suite
struct LiveSessionCensusTests {
  @Test
  func ignoresIdleProcessTilesAndNotes() {
    let running = CanvasNodeID()
    let idle = CanvasNodeID()
    let note = CanvasNodeID()
    let census = LiveSessionCensus.of(
      nodes: [
        node(id: running, kind: .terminal, title: "build"),
        node(id: idle, kind: .agent, title: "grok"),
        node(id: note, kind: .note, title: "plan"),
      ],
      isRunning: { $0 == running }
    )
    #expect(census == LiveSessionCensus(agents: 0, terminals: 1, sampleTitle: "build"))
    #expect(census.total == 1)
  }

  @Test
  func countsAgentsAndTerminalsSeparately() {
    let agentA = CanvasNodeID()
    let agentB = CanvasNodeID()
    let shell = CanvasNodeID()
    let census = LiveSessionCensus.of(
      nodes: [
        node(id: agentA, kind: .agent, title: "grok"),
        node(id: agentB, kind: .agent, title: "codex"),
        node(id: shell, kind: .terminal, title: "zsh"),
      ],
      isRunning: { _ in true }
    )
    #expect(census.agents == 2)
    #expect(census.terminals == 1)
    #expect(census.sampleTitle == "grok")
  }

  @Test
  func quitPromptIsNilWhenNothingIsRunning() {
    #expect(TerminationPrompt.liveSessions(.init(), reason: .quit) == nil)
  }

  @Test
  func quitPromptNamesASingleTitledSession() {
    let prompt = TerminationPrompt.liveSessions(
      LiveSessionCensus(agents: 1, terminals: 0, sampleTitle: "Payments"),
      reason: .quit
    )
    #expect(prompt?.message == "Quit Mosaic?")
    #expect(
      prompt?.informative
        == "“Payments” is still running. Quitting ends that session."
    )
    #expect(prompt?.proceedTitle == "Quit")
  }

  @Test
  func updatePromptCountsMixedSessions() {
    let prompt = TerminationPrompt.liveSessions(
      LiveSessionCensus(agents: 1, terminals: 2),
      reason: .updateInstall
    )
    #expect(prompt?.message == "Install and Restart?")
    #expect(
      prompt?.informative
        == "1 agent and 2 terminals are still running. Restarting ends those sessions."
    )
    #expect(prompt?.proceedTitle == "Install and Restart")
  }

  @Test
  func untitledSingleTerminalUsesAGenericClause() {
    let prompt = TerminationPrompt.liveSessions(
      LiveSessionCensus(agents: 0, terminals: 1),
      reason: .quit
    )
    #expect(
      prompt?.informative
        == "A terminal is still running. Quitting ends that session."
    )
  }

  private func node(id: CanvasNodeID, kind: CanvasNodeKind, title: String) -> CanvasNode {
    CanvasNode(
      id: id,
      kind: kind,
      title: title,
      frame: CanvasRect(x: 0, y: 0, width: 120, height: 80)
    )
  }
}
