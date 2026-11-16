import AppKit
import MosaicCore
import SwiftTerm
import Testing

@testable import MosaicCanvas

/// An agent tile is a terminal that has already typed its agent's name.
@MainActor
@Suite(.serialized)
struct AgentTileTests {
  private func makeCanvas(
    sessions: TerminalSessionStore
  ) -> (NSWindow, InfiniteCanvasNSView) {
    _ = NSApplication.shared
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
      styleMask: [.titled],
      backing: .buffered,
      defer: false
    )
    window.isReleasedWhenClosed = false
    let canvas = InfiniteCanvasNSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    canvas.contentFactory = DefaultCanvasNodeContentFactory(terminalSessions: sessions)
    window.contentView = canvas
    window.makeKeyAndOrderFront(nil)
    window.layoutIfNeeded()
    canvas.layoutSubtreeIfNeeded()
    return (window, canvas)
  }

  private func agentNode(_ tool: AgentTool) -> CanvasNode {
    CanvasNode(
      kind: .agent,
      title: tool.title,
      frame: CanvasRect(x: -190, y: -130, width: 380, height: 260),
      content: tool.rawValue
    )
  }

  private func live(_ node: CanvasNode) -> CanvasSceneSnapshot {
    CanvasSceneSnapshot(
      nodes: [node],
      viewport: CanvasViewport(center: .zero, zoom: 1),
      selection: [node.id],
      focusedNodeID: node.id
    )
  }

  /// `/bin/cat` instead of a shell: the tty echoes whatever is typed into it, so
  /// the startup command is observable without launching a real agent.
  private var echoingChild: TerminalSessionStore.Configuration {
    .init(executable: "/bin/cat", arguments: [], workingDirectory: NSTemporaryDirectory())
  }

  private func screenText(of terminal: LocalProcessTerminalView) -> String {
    let engine = terminal.getTerminal()
    return (0..<engine.rows)
      .compactMap { engine.getLine(row: $0)?.translateToString(trimRight: true) }
      .joined(separator: "\n")
  }

  private func wait(upTo seconds: Double = 30, for condition: () -> Bool) async -> Bool {
    let deadline = Date(timeIntervalSinceNow: seconds)
    while Date() < deadline {
      if condition() { return true }
      try? await Task.sleep(for: .milliseconds(50))
    }
    return condition()
  }

  @Test func explicitTaskReconnectAttachesTheReplacementWithoutStartingAnotherSession() throws {
    let sessions = TerminalSessionStore(configuration: echoingChild)
    var node = agentNode(.pi)
    node.content = AgentTileConfiguration(tool: .pi, sessionID: UUID(), requiresExplicitResume: true).contentValue
    let view = TerminalNodeView(node: node, tier: .live, theme: .standard, sessions: sessions)
    view.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
    defer { sessions.closeAll() }
    #expect(!sessions.hasSession(for: node.id))
    _ = sessions.startOrReuse(for: node.id)
    view.refreshSession()
    view.layoutSubtreeIfNeeded()
    let original = try #require(sessions.session(for: node.id))
    sessions.closeSession(for: node.id)
    view.processTerminated(source: original, exitCode: 0)
    _ = sessions.startOrReuse(for: node.id)
    let replacement = try #require(sessions.session(for: node.id))
    #expect(replacement !== original)
    view.refreshSession()
    view.layoutSubtreeIfNeeded()
    #expect(replacement.superview != nil)
    #expect(sessions.session(for: node.id) === replacement)
  }

  @Test func toolIsCarriedByTheNodeItself() {
    #expect(agentNode(.claude).agentTool == .claude)
    #expect(agentNode(.grok).agentTool?.command == "grok")
    #expect(
      CanvasNode(kind: .terminal, title: "Shell", frame: .zero, content: "claude").agentTool == nil,
      "only an agent tile carries a tool — a terminal's content is not a command"
    )
    #expect(
      CanvasNode(kind: .agent, title: "Agent", frame: .zero).agentTool == nil,
      "an agent tile from before tools existed stays a plain shell"
    )
    let bound = AgentTileConfiguration(tool: .codex, sessionID: UUID())
    #expect(
      CanvasNode(kind: .agent, title: "Codex", frame: .zero, content: bound.contentValue).agentTool
        == .codex
    )
  }

  @Test func agentTileIsARealTerminal() {
    let sessions = TerminalSessionStore(configuration: echoingChild)
    let (window, canvas) = makeCanvas(sessions: sessions)
    defer {
      sessions.closeAll()
      window.orderOut(nil)
    }
    let node = agentNode(.claude)

    canvas.apply(snapshot: live(node), forceViewport: true)

    #expect(
      sessions.hasSession(for: node.id),
      "an agent tile should start a session like any terminal, not stay a placeholder"
    )
  }

  @Test func focusingAnAgentTileEntersItsAgent() async throws {
    let sessions = TerminalSessionStore(configuration: echoingChild)
    let (window, canvas) = makeCanvas(sessions: sessions)
    defer {
      sessions.closeAll()
      window.orderOut(nil)
    }
    let node = agentNode(.claude)

    canvas.apply(snapshot: live(node), forceViewport: true)
    let terminal = try #require(sessions.session(for: node.id))

    let typed = await wait { screenText(of: terminal).contains("claude") }
    #expect(
      typed,
      """
      the agent's command never reached the shell — the tile opened an empty \
      terminal instead of entering its agent. Screen was:
      \(screenText(of: terminal))
      """
    )
  }

  /// A plain terminal must stay plain: nothing is typed into it.
  @Test func aTerminalTileTypesNothing() async throws {
    let sessions = TerminalSessionStore(configuration: echoingChild)
    let (window, canvas) = makeCanvas(sessions: sessions)
    defer {
      sessions.closeAll()
      window.orderOut(nil)
    }
    let node = CanvasNode(
      kind: .terminal,
      title: "Repo shell",
      frame: CanvasRect(x: -160, y: -110, width: 320, height: 220)
    )

    canvas.apply(snapshot: live(node), forceViewport: true)
    let terminal = try #require(sessions.session(for: node.id))
    try await Task.sleep(for: .milliseconds(300))

    #expect(
      screenText(of: terminal).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      "a terminal tile received input nobody typed"
    )
  }

  /// The command is typed once, into a *new* shell. Reattaching after a cull
  /// must not type it again on top of a running agent.
  @Test func reattachingDoesNotRetypeTheCommand() async throws {
    let sessions = TerminalSessionStore(configuration: echoingChild)
    let (window, canvas) = makeCanvas(sessions: sessions)
    defer {
      sessions.closeAll()
      window.orderOut(nil)
    }
    let node = agentNode(.codex)

    canvas.apply(snapshot: live(node), forceViewport: true)
    let terminal = try #require(sessions.session(for: node.id))
    _ = await wait { screenText(of: terminal).contains("codex") }

    let far = CanvasSceneSnapshot(
      nodes: [node],
      viewport: CanvasViewport(center: CanvasPoint(x: 5_000, y: 5_000), zoom: 1),
      selection: [node.id],
      focusedNodeID: node.id
    )
    canvas.apply(snapshot: far, forceViewport: true)
    canvas.apply(snapshot: live(node), forceViewport: true)
    try await Task.sleep(for: .milliseconds(300))

    let occurrences = screenText(of: terminal).components(separatedBy: "codex").count - 1
    #expect(
      occurrences <= 2,
      """
      the command was typed again on reattach — with a real agent running, that \
      line goes into the agent's prompt. Screen was:
      \(screenText(of: terminal))
      """
    )
  }
}
