import Foundation
import Testing

@testable import MosaicCore

@Suite
struct PrimeTaskOwnerTests {
  private struct Fixture {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("prime-owner-" + UUID().uuidString)
    let sessionID = UUID()
    var directory: String { root.appendingPathComponent("project").path }
    var sessionFile: String { root.appendingPathComponent("sessions/\(sessionID.uuidString.lowercased()).jsonl").path }

    init() throws {
      try FileManager.default.createDirectory(
        at: root.appendingPathComponent("project"), withIntermediateDirectories: true)
      try FileManager.default.createDirectory(
        at: root.appendingPathComponent("sessions"), withIntermediateDirectories: true)
      let header = #"{"type":"session","version":3,"id":"\#(sessionID.uuidString.lowercased())","cwd":"\#(directory)"}"#
      try Data((header + "\n").utf8).write(to: URL(fileURLWithPath: sessionFile))
    }

    func node(_ title: String = "Prime", sessionID: UUID? = nil, sessionFile: String? = nil,
      directory: String? = nil) -> CanvasNode {
      CanvasNode(
        kind: .agent, title: title, frame: .zero,
        content: AgentTileConfiguration(
          tool: .prime, sessionID: sessionID ?? self.sessionID,
          workingDirectory: directory ?? self.directory, sessionFile: sessionFile ?? self.sessionFile
        ).contentValue)
    }
  }

  @Test func offersAnUnboundPrimeConversationWithAnExplicitIDAndFile() throws {
    let fixture = try Fixture()
    let prime = fixture.node()
    let owners = TaskSessionBinding.availableOwners(in: [prime], tasks: [])
    #expect(owners.map(\.id) == [prime.id])
  }

  @Test func neverOffersAPrimeConversationWithoutAnExplicitDurableFile() throws {
    let fixture = try Fixture()
    let other = UUID()
    let noSession = CanvasNode(
      kind: .agent, title: "Fresh", frame: .zero, content: AgentTileConfiguration(tool: .prime).contentValue)
    let idOnly = CanvasNode(
      kind: .agent, title: "ID only", frame: .zero,
      content: AgentTileConfiguration(
        tool: .prime, sessionID: fixture.sessionID, workingDirectory: fixture.directory).contentValue)
    let fileOnly = CanvasNode(
      kind: .agent, title: "File only", frame: .zero,
      content: AgentTileConfiguration(tool: .prime, sessionFile: fixture.sessionFile).contentValue)
    let noDirectory = CanvasNode(
      kind: .agent, title: "No cwd", frame: .zero,
      content: AgentTileConfiguration(
        tool: .prime, sessionID: fixture.sessionID, sessionFile: fixture.sessionFile).contentValue)
    // A file that belongs to a different durable ID, a missing file, a wrong cwd.
    let wrongID = fixture.node("Wrong ID", sessionID: other)
    let missingFile = fixture.node(
      "Missing", sessionFile: fixture.root.appendingPathComponent("sessions/\(fixture.sessionID.uuidString.lowercased()).gone.jsonl").path)
    let wrongDirectory = fixture.node("Wrong cwd", directory: fixture.root.appendingPathComponent("elsewhere").path)
    let owners = TaskSessionBinding.availableOwners(
      in: [noSession, idOnly, fileOnly, noDirectory, wrongID, missingFile, wrongDirectory], tasks: [])
    #expect(owners.isEmpty)
  }

  @Test func doesNotOfferAPrimeConversationAlreadyBoundToATask() throws {
    let fixture = try Fixture()
    let prime = fixture.node()
    let task = MosaicTask(title: "Bound", goal: "Keep", sourceTileID: prime.id, sessionTileID: prime.id)
    #expect(TaskSessionBinding.availableOwners(in: [prime], tasks: [task]).isEmpty)
  }

  @Test func piOwnersAreUnaffectedByThePrimeAdapter() throws {
    let fixture = try Fixture()
    let pi = CanvasNode(
      kind: .agent, title: "Pi", frame: .zero,
      content: AgentTileConfiguration(tool: .pi, sessionID: UUID()).contentValue)
    let codex = CanvasNode(
      kind: .agent, title: "Codex", frame: .zero,
      content: AgentTileConfiguration(tool: .codex, sessionID: UUID()).contentValue)
    let grok = CanvasNode(
      kind: .agent, title: "Grok", frame: .zero,
      content: AgentTileConfiguration(tool: .grok, sessionID: UUID()).contentValue)
    let claude = CanvasNode(
      kind: .agent, title: "Claude", frame: .zero,
      content: AgentTileConfiguration(tool: .claude, sessionID: UUID()).contentValue)
    let prime = fixture.node()
    let owners = TaskSessionBinding.availableOwners(in: [pi, codex, grok, claude, prime], tasks: [])
    #expect(owners.map(\.id) == [pi.id, prime.id])
  }

  @Test func primeReferenceNamesOnlyTheConfiguredConversation() throws {
    let fixture = try Fixture()
    let configuration = try #require(fixture.node().agentConfiguration)
    let reference = try #require(TaskSessionBinding.primeReference(for: configuration))
    #expect(reference.sessionID == fixture.sessionID)
    #expect(reference.sessionFile == fixture.sessionFile)
    var pi = configuration
    pi.tool = .pi
    #expect(TaskSessionBinding.primeReference(for: pi) == nil)
  }
}
