import Foundation
import Testing

@testable import MosaicCore

@Suite
struct PrimeManualBindingTests {
  private struct Fixture {
    var id: UUID
    var file: String
    var directory: String
  }

  private func makeFixture(headerCwd: String? = nil) throws -> Fixture {
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("prime-manual-" + UUID().uuidString)
    let project = root.appendingPathComponent("project")
    try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    let id = UUID()
    let file = root.appendingPathComponent(id.uuidString.lowercased() + ".jsonl")
    let header = #"{"type":"session","version":3,"id":"\#(id.uuidString.lowercased())","cwd":"\#(headerCwd ?? project.path)"}"# + "\n"
    try Data(header.utf8).write(to: file)
    return Fixture(id: id, file: file.path, directory: project.path)
  }

  private func listed(
    _ fixture: Fixture, lifecycle: String = "live", isChild: Bool = false
  ) -> PrimeSessionDiscovery.ListedSession {
    .init(
      sessionID: fixture.id, sessionFile: fixture.file, workingDirectory: fixture.directory,
      workerPid: 4242, lifecycle: lifecycle, attachedClients: 0, isChild: isChild,
      firstMessage: "hello")
  }

  private func tile(_ configuration: AgentTileConfiguration, id: CanvasNodeID = CanvasNodeID()) -> CanvasNode {
    CanvasNode(
      id: id, kind: .agent, title: "Prime",
      frame: CanvasRect(x: 0, y: 0, width: 400, height: 300), content: configuration.contentValue)
  }

  @Test
  func theUsersPickBindsEvenWithoutAnyProcessEvidence() throws {
    let picked = try makeFixture()
    let unbound = tile(AgentTileConfiguration(tool: .prime))
    // Another live session exists and is newer; it is never considered.
    let decoy = try makeFixture()
    _ = decoy
    let result = PrimeManualBinding.validate(
      tileID: unbound.id, session: listed(picked), nodes: [unbound], taskOwners: [])
    let reference = try result.get()
    #expect(reference.sessionID == picked.id)
    #expect(reference.sessionFile == picked.file)
    let bound = AgentTileConfiguration(tool: .prime).bindingPrimeSession(reference)
    #expect(bound.sessionID == picked.id)
    #expect(PrimeManualBinding.isBindable(unbound, taskOwners: []))
  }

  @Test
  func aSessionHeldByAnotherTileOrTaskIsRefused() throws {
    let picked = try makeFixture()
    let unbound = tile(AgentTileConfiguration(tool: .prime))
    let holder = tile(AgentTileConfiguration(
      tool: .prime, sessionID: picked.id, workingDirectory: picked.directory, sessionFile: picked.file))
    #expect(PrimeManualBinding.validate(
      tileID: unbound.id, session: listed(picked), nodes: [unbound, holder], taskOwners: [])
      == .failure(.alreadyBoundToTile))
    #expect(PrimeManualBinding.validate(
      tileID: unbound.id, session: listed(picked), nodes: [unbound, holder], taskOwners: [holder.id])
      == .failure(.alreadyBoundToTask))
    // Any agent tool holding the same UUID blocks it too.
    let piHolder = tile(AgentTileConfiguration(tool: .pi, sessionID: picked.id))
    #expect(PrimeManualBinding.validate(
      tileID: unbound.id, session: listed(picked), nodes: [unbound, piHolder], taskOwners: [])
      == .failure(.alreadyBoundToTile))
  }

  @Test
  func onlyAnUnboundNonTaskPrimeTileCanBeBound() throws {
    let picked = try makeFixture()
    let other = try makeFixture()
    let bound = tile(AgentTileConfiguration(
      tool: .prime, sessionID: other.id, workingDirectory: other.directory, sessionFile: other.file))
    #expect(PrimeManualBinding.validate(
      tileID: bound.id, session: listed(picked), nodes: [bound], taskOwners: [])
      == .failure(.notAnUnboundPrimeTile))
    let pi = tile(AgentTileConfiguration(tool: .pi))
    #expect(PrimeManualBinding.validate(
      tileID: pi.id, session: listed(picked), nodes: [pi], taskOwners: [])
      == .failure(.notAnUnboundPrimeTile))
    let owner = tile(AgentTileConfiguration(tool: .prime))
    #expect(PrimeManualBinding.validate(
      tileID: owner.id, session: listed(picked), nodes: [owner], taskOwners: [owner.id])
      == .failure(.taskSession))
    let missing = CanvasNodeID()
    #expect(PrimeManualBinding.validate(
      tileID: missing, session: listed(picked), nodes: [], taskOwners: [])
      == .failure(.notAnUnboundPrimeTile))
  }

  @Test
  func notLiveChildAndUnvalidatedSessionsAreRefused() throws {
    let picked = try makeFixture()
    let unbound = tile(AgentTileConfiguration(tool: .prime))
    #expect(PrimeManualBinding.validate(
      tileID: unbound.id, session: listed(picked, lifecycle: "saved"), nodes: [unbound], taskOwners: [])
      == .failure(.notLive))
    #expect(PrimeManualBinding.validate(
      tileID: unbound.id, session: listed(picked, isChild: true), nodes: [unbound], taskOwners: [])
      == .failure(.childSession))
    // Header cwd differs from the listed cwd: PrimeTaskSessionReference refuses it.
    let wrong = try makeFixture(headerCwd: "/somewhere/else")
    let result = PrimeManualBinding.validate(
      tileID: unbound.id, session: listed(wrong), nodes: [unbound], taskOwners: [])
    guard case .failure(.invalidSession) = result else {
      Issue.record("expected invalidSession, got \(result)")
      return
    }
    // File name that is not <uuid>.jsonl.
    var renamed = listed(picked)
    renamed.sessionFile = URL(fileURLWithPath: picked.file).deletingLastPathComponent()
      .appendingPathComponent("latest.jsonl").path
    #expect(PrimeManualBinding.validate(
      tileID: unbound.id, session: renamed, nodes: [unbound], taskOwners: [])
      == .failure(.invalidSession(.sessionFileNameMismatch)))
  }

  @Test
  func parseKeepsTheFirstMessageForThePicker() throws {
    let json = #"{"sessions":[{"id":"a1","sessionId":"01a1ced4-fc7d-750a-8f3f-36a0b01ac4f8","sessionFile":"/x/01a1ced4-fc7d-750a-8f3f-36a0b01ac4f8.jsonl","cwd":"/work","lifecycle":"live","attachedClients":0,"firstMessage":"Fix the build"}]}"#
    let sessions = try #require(PrimeSessionDiscovery.parse(Data(json.utf8)))
    #expect(sessions.first?.firstMessage == "Fix the build")
    #expect(sessions.first?.agentID == "a1")
  }
}
