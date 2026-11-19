import AppKit
import Foundation
import MosaicCore
import Testing

@testable import MosaicCanvas

/// The wake line goes into a live PTY, so each gate is exercised against a
/// real shell running `cat` (it echoes whatever is typed).
@MainActor
@Suite(.serialized) struct ReviewWakeGateTests {
  private let agent = AgentHostDiscovery.ProcessSnapshot(pid: 900_001, executableName: "grok", arguments: ["grok"])
  private let review = AgentHostDiscovery.ProcessSnapshot(
    pid: 900_002, executableName: "plannotator", arguments: ["plannotator", "annotate", "/tmp/p.md", "--gate"])

  private func start() async throws -> (TerminalSessionStore, CanvasNodeID) {
    _ = NSApplication.shared
    let sessions = TerminalSessionStore(configuration: .init(executable: "/bin/zsh", arguments: ["-f"]))
    sessions.stopProbingForTesting()
    let id = CanvasNodeID()
    sessions.startOrReuse(for: id, startupCommand: "exec cat")
    try await Task.sleep(for: .milliseconds(400))
    return (sessions, id)
  }

  private func screen(_ sessions: TerminalSessionStore, _ id: CanvasNodeID) throws -> String {
    try sessions.readScreen(for: id, maxBytes: 8000).text
  }

  private func settle() async throws { try await Task.sleep(for: .milliseconds(300)) }

  /// The echo can lag under load; poll before concluding it never came.
  private func eventuallyShows(_ sessions: TerminalSessionStore, _ id: CanvasNodeID) async throws -> Bool {
    for _ in 0..<40 {
      if try screen(sessions, id).contains("[Mosaic]") { return true }
      try await Task.sleep(for: .milliseconds(100))
    }
    return false
  }

  @Test func typesOnceWhenReviewEndsAndAgentIsQuiet() async throws {
    let (sessions, id) = try await start()
    defer { sessions.closeAll() }
    let later = Date().addingTimeInterval(10)
    sessions.wakeAgentsForEndedReviews(trees: [id: [agent, review]], now: later)
    sessions.wakeAgentsForEndedReviews(trees: [id: [agent]], now: later)
    sessions.wakeAgentsForEndedReviews(trees: [id: [agent]], now: later)
    #expect(try await eventuallyShows(sessions, id))
    #expect(sessions.attention.status(for: id) != .waiting)
  }

  @Test func neverTypesIntoABareShell() async throws {
    let (sessions, id) = try await start()
    defer { sessions.closeAll() }
    let later = Date().addingTimeInterval(10)
    sessions.wakeAgentsForEndedReviews(trees: [id: [review]], now: later)
    sessions.wakeAgentsForEndedReviews(trees: [id: []], now: later)
    try await settle()
    #expect(!(try screen(sessions, id)).contains("[Mosaic]"))
  }

  @Test func waitsWhileTileIsWaitingAndKeepsWaitingStatus() async throws {
    let (sessions, id) = try await start()
    defer { sessions.closeAll() }
    let later = Date().addingTimeInterval(10)
    sessions.attention.bell(for: id)
    sessions.wakeAgentsForEndedReviews(trees: [id: [agent, review]], now: later)
    sessions.wakeAgentsForEndedReviews(trees: [id: [agent]], now: later)
    try await settle()
    #expect(!(try screen(sessions, id)).contains("[Mosaic]"))
    #expect(sessions.attention.status(for: id) == .waiting)
    // Once the user has dealt with the tile, the pending wake goes out, and
    // Mosaic's own keystrokes do not count as the user answering.
    sessions.attention.focus(for: id)
    sessions.wakeAgentsForEndedReviews(trees: [id: [agent]], now: later)
    #expect(try await eventuallyShows(sessions, id))
  }

  @Test func holdsWhileAgentIsPrinting() async throws {
    let (sessions, id) = try await start()
    defer { sessions.closeAll() }
    let now = Date()
    sessions.noteOutput(for: id, now: now)
    sessions.wakeAgentsForEndedReviews(trees: [id: [agent, review]], now: now)
    sessions.wakeAgentsForEndedReviews(trees: [id: [agent]], now: now)
    try await settle()
    #expect(!(try screen(sessions, id)).contains("[Mosaic]"))
  }

  @Test func skipsTaskOwners() async throws {
    let (sessions, id) = try await start()
    defer { sessions.closeAll() }
    sessions.isTaskSession = { $0 == id }
    let later = Date().addingTimeInterval(10)
    sessions.wakeAgentsForEndedReviews(trees: [id: [agent, review]], now: later)
    sessions.wakeAgentsForEndedReviews(trees: [id: [agent]], now: later)
    try await settle()
    #expect(!(try screen(sessions, id)).contains("[Mosaic]"))
  }

  @Test func kiroBinaryCountsAsAgent() {
    let kiro = AgentHostDiscovery.ProcessSnapshot(pid: 1, executableName: "kiro-cli", arguments: ["kiro-cli"])
    #expect(TerminalSessionStore.agentTool(in: kiro) == .kiro)
    let shell = AgentHostDiscovery.ProcessSnapshot(pid: 2, executableName: "zsh", arguments: ["-zsh"])
    #expect(TerminalSessionStore.agentTool(in: shell) == nil)
  }
}
