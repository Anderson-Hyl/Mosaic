import Foundation
import Testing

@testable import MosaicCore

@Suite
struct PrimeAgentToolTests {
  private func makeSession() throws -> (id: UUID, file: String, directory: String) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("prime-tool-" + UUID().uuidString)
    let project = root.appendingPathComponent("project")
    try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    let id = UUID()
    let file = root.appendingPathComponent(id.uuidString.lowercased() + ".jsonl")
    let header = #"{"type":"session","version":3,"id":"\#(id.uuidString.lowercased())","cwd":"\#(project.path)"}"# + "\n"
    try Data(header.utf8).write(to: file)
    return (id, file.path, project.path)
  }

  @Test
  func primeIsAnAgentToolWithItsOwnExecutable() {
    #expect(AgentTool(rawValue: "prime") == .prime)
    #expect(AgentTool.prime.title == "Prime")
    #expect(AgentTool.prime.command == "prime-agent")
    #expect(AgentTool.claude.command == "claude")
    #expect(!AgentTool.promoted.contains(.prime))
  }

  @Test
  func primeStartsFreshWithoutAnInventedSessionID() {
    #expect(AgentTool.prime.startupCommand(sessionID: UUID(), resuming: false) == "prime-agent")
  }

  @Test
  func primeResumesOnlyTheExactValidatedSessionFile() throws {
    let session = try makeSession()
    let command = AgentTool.prime.startupCommand(
      sessionID: session.id, resuming: true, workingDirectory: session.directory,
      sessionFile: session.file)
    #expect(command == "prime-agent --resume $'\(session.file)'")
    #expect(AgentTool.prime.startupCommand(
      sessionID: session.id, resuming: true, workingDirectory: session.directory) == nil)
    #expect(AgentTool.prime.startupCommand(
      sessionID: UUID(), resuming: true, workingDirectory: session.directory,
      sessionFile: session.file) == nil)
    #expect(AgentTool.prime.startupCommand(
      sessionID: session.id, resuming: true, workingDirectory: "/tmp",
      sessionFile: session.file) == nil)
  }

  @Test
  func primeConfigurationRoundTripsAndLaunchesFresh() throws {
    let session = try makeSession()
    let configuration = AgentTileConfiguration(
      tool: .prime, sessionID: session.id, workingDirectory: session.directory,
      sessionFile: session.file)
    #expect(AgentTileConfiguration.parse(content: configuration.contentValue) == configuration)
    #expect(AgentTileConfiguration.parse(content: "prime")?.tool == .prime)

    let fresh = CanvasNode(kind: .agent, title: "Prime", frame: .zero,
      content: AgentTileConfiguration(tool: .prime).contentValue)
    let plan = try #require(AgentLaunch.plan(node: fresh, workingDirectory: session.directory))
    #expect(plan.command == "prime-agent")
    #expect(!plan.isResuming)

    let bound = CanvasNode(kind: .agent, title: "Prime", frame: .zero, content: configuration.contentValue)
    let resumed = try #require(AgentLaunch.plan(node: bound, workingDirectory: session.directory))
    #expect(resumed.isResuming)
    #expect(resumed.command.hasPrefix("prime-agent --resume "))
  }
}
