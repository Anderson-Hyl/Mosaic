import Foundation
import Testing

@testable import MosaicCore

@Suite
struct PrimeSessionDiscoveryTests {
  private struct Fixture {
    var id: UUID
    var file: String
    var directory: String
  }

  private func makeFixture(directory: String? = nil, headerCwd: String? = nil) throws -> Fixture {
    let root = FileManager.default.temporaryDirectory
      .appendingPathComponent("prime-discovery-" + UUID().uuidString)
    let project = directory.map { URL(fileURLWithPath: $0) } ?? root.appendingPathComponent("project")
    try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let id = UUID()
    let file = root.appendingPathComponent(id.uuidString.lowercased() + ".jsonl")
    let header = #"{"type":"session","version":3,"id":"\#(id.uuidString.lowercased())","cwd":"\#(headerCwd ?? project.path)"}"# + "\n"
    try Data(header.utf8).write(to: file)
    return Fixture(id: id, file: file.path, directory: project.path)
  }

  private func listed(_ fixture: Fixture, pid: Int32?, lifecycle: String = "live",
    clients: Int = 1, isChild: Bool = false) -> PrimeSessionDiscovery.ListedSession {
    .init(sessionID: fixture.id, sessionFile: fixture.file, workingDirectory: fixture.directory,
      workerPid: pid, lifecycle: lifecycle, attachedClients: clients, isChild: isChild)
  }

  @Test
  func singleWorkerInTheTilesProcessTreeBinds() throws {
    let mine = try makeFixture()
    let other = try makeFixture()
    let outcome = PrimeSessionDiscovery.match(
      treePids: [100, 101, 102],
      sessions: [listed(other, pid: 900), listed(mine, pid: 102)],
      tileWorkingDirectory: mine.directory)
    guard case let .bound(reference) = outcome else {
      Issue.record("expected bound, got \(outcome)")
      return
    }
    #expect(reference.sessionID == mine.id)
    #expect(reference.sessionFile == mine.file)
    #expect(reference.workingDirectory == mine.directory)

    let tile = AgentTileConfiguration(tool: .prime).bindingPrimeSession(reference)
    #expect(tile.sessionID == mine.id)
    #expect(tile.sessionFile == mine.file)
    #expect(tile.workingDirectory == mine.directory)
    #expect(AgentTileConfiguration.parse(content: tile.contentValue) == tile)
    #expect(tile.tool.startupCommand(
      sessionID: mine.id, resuming: true, workingDirectory: mine.directory,
      sessionFile: mine.file) == "prime-agent --resume $'\(mine.file)'")
  }

  @Test
  func noWorkerInTheTreeLeavesTheTileUnbound() throws {
    let other = try makeFixture()
    #expect(PrimeSessionDiscovery.match(
      treePids: [100, 101], sessions: [listed(other, pid: 900)],
      tileWorkingDirectory: other.directory) == .unbound)
    #expect(PrimeSessionDiscovery.match(
      treePids: [100], sessions: [listed(other, pid: nil)],
      tileWorkingDirectory: other.directory) == .unbound)
    #expect(PrimeSessionDiscovery.match(
      treePids: [], sessions: [listed(other, pid: 900)],
      tileWorkingDirectory: other.directory) == .unbound)
    #expect(PrimeSessionDiscovery.match(
      treePids: [100], sessions: [], tileWorkingDirectory: nil) == .unbound)
  }

  @Test
  func twoDistinctSessionsInTheTreeAreAmbiguous() throws {
    let first = try makeFixture()
    let second = try makeFixture(directory: first.directory)
    #expect(PrimeSessionDiscovery.match(
      treePids: [100, 101, 102],
      sessions: [listed(first, pid: 101), listed(second, pid: 102)],
      tileWorkingDirectory: first.directory) == .ambiguous)
  }

  @Test
  func theSameSessionListedTwiceIsNotAmbiguous() throws {
    let mine = try makeFixture()
    let outcome = PrimeSessionDiscovery.match(
      treePids: [101], sessions: [listed(mine, pid: 101), listed(mine, pid: 101)],
      tileWorkingDirectory: mine.directory)
    guard case .bound = outcome else {
      Issue.record("expected bound, got \(outcome)")
      return
    }
  }

  @Test
  func staleOrOtherFolderSessionsStayUnbound() throws {
    let mine = try makeFixture()
    let elsewhere = try makeFixture()
    #expect(PrimeSessionDiscovery.match(
      treePids: [101], sessions: [listed(elsewhere, pid: 101)],
      tileWorkingDirectory: mine.directory) == .unbound)
    #expect(PrimeSessionDiscovery.match(
      treePids: [101], sessions: [listed(mine, pid: 101, lifecycle: "saved")],
      tileWorkingDirectory: mine.directory) == .unbound)
    #expect(PrimeSessionDiscovery.match(
      treePids: [101], sessions: [listed(mine, pid: 101, clients: 0)],
      tileWorkingDirectory: mine.directory) == .unbound)
    #expect(PrimeSessionDiscovery.match(
      treePids: [101], sessions: [listed(mine, pid: 101, isChild: true)],
      tileWorkingDirectory: mine.directory) == .unbound)
    #expect(PrimeSessionDiscovery.match(
      treePids: [101], sessions: [listed(mine, pid: 101)],
      tileWorkingDirectory: mine.directory, boundElsewhere: [mine.id]) == .unbound)
  }

  @Test
  func invalidSessionFileReferenceStaysUnbound() throws {
    let mine = try makeFixture()
    var wrongName = listed(mine, pid: 101)
    wrongName.sessionFile = (mine.file as NSString).deletingLastPathComponent + "/\(UUID().uuidString.lowercased()).jsonl"
    var missing = listed(mine, pid: 101)
    missing.sessionFile = (mine.file as NSString).deletingLastPathComponent + "/\(mine.id.uuidString.lowercased()).missing.jsonl"
    var relative = listed(mine, pid: 101)
    relative.sessionFile = "sessions/\(mine.id.uuidString.lowercased()).jsonl"
    let mismatchedHeader = try makeFixture(headerCwd: "/somewhere/else")
    for candidate in [wrongName, missing, relative, listed(mismatchedHeader, pid: 101)] {
      #expect(PrimeSessionDiscovery.match(
        treePids: [101], sessions: [candidate],
        tileWorkingDirectory: candidate.workingDirectory) == .unbound)
    }
  }

  @Test
  func neverPicksTheNewestSessionInTheFolder() throws {
    let mine = try makeFixture()
    let newest = try makeFixture(directory: mine.directory)
    // `newest` is in the same folder and listed last, but it is not in the tree.
    #expect(PrimeSessionDiscovery.match(
      treePids: [101], sessions: [listed(mine, pid: 101), listed(newest, pid: 777)],
      tileWorkingDirectory: mine.directory) == .bound(
        try PrimeTaskSessionReference(
          sessionID: mine.id, sessionFile: mine.file, workingDirectory: mine.directory)))
    // With no pid evidence at all, same-folder sessions never bind.
    #expect(PrimeSessionDiscovery.match(
      treePids: [101], sessions: [listed(mine, pid: 555), listed(newest, pid: 777)],
      tileWorkingDirectory: mine.directory) == .unbound)
  }

  @Test
  func parsesListJSONAndDropsRowsWithoutADurableID() throws {
    let id = UUID().uuidString.lowercased()
    let json = """
      {"sessions":[
        {"id":"91bf442301b4","lifecycle":"live","sessionId":"\(id)",
         "sessionFile":"/s/\(id).jsonl","cwd":"/w","workerPid":42,"attachedClients":1,"rlmDepth":0},
        {"id":"x","lifecycle":"live","sessionId":"not-a-uuid","sessionFile":"/s/x.jsonl","cwd":"/w"},
        {"id":"child","lifecycle":"live","sessionId":"\(UUID().uuidString.lowercased())",
         "sessionFile":"/s/c.jsonl","cwd":"/w","workerPid":43,"attachedClients":0,
         "parentSessionId":"\(id)","rlmDepth":1}
      ]}
      """
    let rows = try #require(PrimeSessionDiscovery.parse(Data(json.utf8)))
    #expect(rows.count == 2)
    #expect(rows[0].sessionID == UUID(uuidString: id))
    #expect(rows[0].workerPid == 42)
    #expect(rows[0].attachedClients == 1)
    #expect(!rows[0].isChild)
    #expect(rows[1].isChild)
    #expect(PrimeSessionDiscovery.parse(Data("nope".utf8)) == nil)
  }
}
