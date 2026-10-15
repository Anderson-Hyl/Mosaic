import Foundation
import Testing

@testable import MosaicCore

@Suite
struct AgentSessionTests {
  @Test
  func parseKeepsTheBareCLIName() {
    #expect(AgentTileConfiguration.parse(content: "claude")?.tool == .claude)
    #expect(AgentTileConfiguration.parse(content: "claude")?.sessionID == nil)
    #expect(AgentTileConfiguration.parse(content: "claude")?.contentValue == "claude")
    #expect(AgentTileConfiguration.parse(content: "") == nil)
    #expect(AgentTileConfiguration.parse(content: "not-an-agent") == nil)
    #expect(
      CanvasNode(kind: .terminal, title: "Shell", frame: .zero, content: "claude").agentTool == nil
    )
  }

  @Test
  func jsonStoresAForeignSessionID() throws {
    let sessionID = UUID(uuidString: "AAEAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!
    let configuration = AgentTileConfiguration(tool: .codex, sessionID: sessionID)
    let parsed = try #require(AgentTileConfiguration.parse(content: configuration.contentValue))
    #expect(parsed.tool == .codex)
    #expect(parsed.sessionID == sessionID)
    #expect(parsed.contentValue.contains("sessionID"))
    #expect(parsed.workingDirectory == nil)
    #expect(parsed.forgettingSession().contentValue == "codex")
  }

  @Test
  func jsonStoresASessionDirectoryThatIsNotTheTiles() throws {
    let sessionID = UUID(uuidString: "AAEAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE")!
    let configuration = AgentTileConfiguration(
      tool: .grok,
      sessionID: sessionID,
      workingDirectory: "/tmp/other-proj"
    )
    let parsed = try #require(AgentTileConfiguration.parse(content: configuration.contentValue))
    #expect(parsed.workingDirectory == "/tmp/other-proj")
    #expect(parsed.contentValue.contains("workingDirectory"))
    #expect(parsed.forgettingSession().workingDirectory == nil)
  }

  @Test
  func launchDoesNotTreatATerminalAsAnAgent() {
    let node = CanvasNode(
      kind: .terminal,
      title: "Terminal",
      frame: .zero,
      content: "grok"
    )
    #expect(AgentLaunch.plan(node: node, workingDirectory: "/tmp/proj") == nil)
    #expect(node.agentTool == nil)
  }

  @Test
  func sessionIDIsReadFromCLIArguments() {
    let id = UUID(uuidString: "AAAAAAAA-AAAA-AAAA-AAAA-AAAAAAAAAAAA")!
    #expect(
      AgentTool.sessionID(inArguments: ["claude", "--session-id", id.uuidString.lowercased()]) == id
    )
    #expect(
      AgentTool.sessionID(inArguments: ["codex", "resume", id.uuidString]) == id
    )
    #expect(
      AgentTool.sessionID(inArguments: ["grok", "--resume=\(id.uuidString)"]) == id
    )
    #expect(AgentTool.sessionID(inArguments: ["grok"]) == nil)
    #expect(AgentTool(executableName: "/opt/homebrew/bin/grok") == .grok)
    #expect(AgentTool(executableName: "node") == nil)
  }

  @Test
  func implicitSessionIDIsTheTileID() {
    let id = CanvasNodeID()
    let node = CanvasNode(
      id: id,
      kind: .agent,
      title: "Claude",
      frame: .zero,
      content: "claude"
    )
    #expect(node.agentSessionID == id.rawValue)
  }

  @Test
  func pathEncodingMatchesTheCLIs() {
    #expect(
      AgentSessionLocator.claudeProjectSlug("/Users/anderson/Developer/Mosaic")
        == "-Users-anderson-Developer-Mosaic"
    )
    #expect(
      AgentSessionLocator.grokDirectoryName("/Users/anderson/Developer/Mosaic-music")
        == "%2FUsers%2Fanderson%2FDeveloper%2FMosaic-music"
    )
  }

  @Test
  func startupCommandSplitsFirstStartFromResume() {
    let id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    #expect(AgentTool.claude.startupCommand(sessionID: id, resuming: false)
      == "claude --session-id 00000000-0000-0000-0000-000000000001")
    #expect(AgentTool.claude.startupCommand(sessionID: id, resuming: true)
      == "claude --resume 00000000-0000-0000-0000-000000000001")
    #expect(AgentTool.grok.startupCommand(sessionID: id, resuming: false) == "grok --no-leader")
    #expect(
      AgentTool.grok.startupCommand(
        sessionID: id,
        resuming: false,
        workingDirectory: "/tmp/proj"
      ) == "grok --no-leader --cwd '/tmp/proj'"
    )
    #expect(
      AgentTool.grok.startupCommand(
        sessionID: id,
        resuming: true,
        workingDirectory: "/tmp/proj"
      ) == "grok --no-leader --cwd '/tmp/proj' --resume 00000000-0000-0000-0000-000000000001"
    )
    #expect(AgentTool.codex.startupCommand(sessionID: id, resuming: false) == "codex")
    #expect(AgentTool.codex.startupCommand(sessionID: id, resuming: true)
      == "codex resume 00000000-0000-0000-0000-000000000001")
  }

  @Test
  func grokFirstStartPinsCwdInsteadOfInventingASessionID() {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString,
      isDirectory: true
    )
    let locator = AgentSessionLocator(homeDirectory: home)
    let node = CanvasNode(
      kind: .agent,
      title: "Grok",
      frame: .zero,
      content: "grok"
    )
    let plan = AgentLaunch.plan(
      node: node,
      workingDirectory: "/tmp/mosaic-proj",
      locator: locator
    )
    #expect(plan?.isResuming == false)
    #expect(plan?.command == "grok --no-leader --cwd '/tmp/mosaic-proj'")
  }

  @Test
  func grokMatchesARunningSessionByPidNotFolder() throws {
    try withLocatorHome { home in
      let cwd = "/tmp/mosaic-grok-shared"
      let mine = UUID(uuidString: "12121212-1212-1212-1212-121212121212")!
      let other = UUID(uuidString: "34343434-3434-3434-3434-343434343434")!
      let locator = AgentSessionLocator(homeDirectory: home)
      let payload = """
        [
          {"session_id":"\(other.uuidString.lowercased())","pid":99,"cwd":"\(cwd)","opened_at":"2026-08-24T13:00:00Z"},
          {"session_id":"\(mine.uuidString.lowercased())","pid":42,"cwd":"\(cwd)","opened_at":"2026-08-24T12:00:00Z"}
        ]
        """
      try FileManager.default.createDirectory(
        at: home.appendingPathComponent(".grok", isDirectory: true),
        withIntermediateDirectories: true
      )
      try Data(payload.utf8).write(
        to: home.appendingPathComponent(".grok/active_sessions.json")
      )
      #expect(locator.grokSessionID(matchingPids: [42]) == mine)
      #expect(locator.grokSessionID(matchingPids: [99]) == other)
      #expect(locator.grokSessionID(matchingPids: [7]) == nil)
      #expect(
        locator.runningGrokSessionID(workingDirectory: cwd) == other,
        "folder matching still prefers the newest row; pid matching is what tiles use"
      )
    }
  }

  @Test
  func discoveryBindsGrokByPidEvenWhenTheProcessNameIsTheShell() throws {
    try withLocatorHome { home in
      let cwd = "/tmp/mosaic-host-grok"
      let session = UUID(uuidString: "56565656-5656-5656-5656-565656565656")!
      let other = UUID(uuidString: "78787878-7878-7878-7878-787878787878")!
      let locator = AgentSessionLocator(homeDirectory: home)
      let payload = """
        [
          {"session_id":"\(other.uuidString.lowercased())","pid":100,"cwd":"\(cwd)","opened_at":"2026-08-24T14:00:00Z"},
          {"session_id":"\(session.uuidString.lowercased())","pid":42,"cwd":"\(cwd)","opened_at":"2026-08-24T12:00:00Z"}
        ]
        """
      try FileManager.default.createDirectory(
        at: home.appendingPathComponent(".grok", isDirectory: true),
        withIntermediateDirectories: true
      )
      try Data(payload.utf8).write(
        to: home.appendingPathComponent(".grok/active_sessions.json")
      )
      let bound = AgentHostDiscovery.configuration(
        processes: [
          AgentHostDiscovery.ProcessSnapshot(pid: 1, executableName: "zsh"),
          AgentHostDiscovery.ProcessSnapshot(pid: 42, executableName: "zsh"),
        ],
        locator: locator,
        workingDirectory: cwd
      )
      #expect(bound?.tool == .grok)
      #expect(bound?.sessionID == session)
      #expect(bound?.workingDirectory == nil)

      let relocated = AgentHostDiscovery.configuration(
        processes: [
          AgentHostDiscovery.ProcessSnapshot(pid: 42, executableName: "grok")
        ],
        locator: locator,
        workingDirectory: "/tmp/room-path"
      )
      #expect(relocated?.sessionID == session)
      #expect(relocated?.workingDirectory == cwd)

      let missed = AgentHostDiscovery.configuration(
        processes: [
          AgentHostDiscovery.ProcessSnapshot(pid: 1, executableName: "zsh")
        ],
        locator: locator,
        workingDirectory: cwd
      )
      #expect(missed == nil, "a shell in the same folder must not inherit another tile's grok")
    }
  }

  @Test
  func discoveryBindsClaudeFromArgumentsOrARecentTranscript() throws {
    try withLocatorHome { home in
      let cwd = "/tmp/mosaic-host-claude"
      let parsed = UUID(uuidString: "9A9A9A9A-9A9A-9A9A-9A9A-9A9A9A9A9A9A")!
      let planted = UUID(uuidString: "8B8B8B8B-8B8B-8B8B-8B8B-8B8B8B8B8B8B")!
      let locator = AgentSessionLocator(homeDirectory: home)
      let fromArgs = AgentHostDiscovery.configuration(
        processes: [
          AgentHostDiscovery.ProcessSnapshot(
            pid: 9,
            executableName: "claude",
            arguments: ["claude", "--session-id", parsed.uuidString.lowercased()]
          )
        ],
        locator: locator,
        workingDirectory: cwd
      )
      #expect(fromArgs?.tool == .claude)
      #expect(fromArgs?.sessionID == parsed)

      try plantClaudeSession(home: home, cwd: cwd, sessionID: planted)
      let fromDisk = AgentHostDiscovery.configuration(
        processes: [
          AgentHostDiscovery.ProcessSnapshot(pid: 9, executableName: "claude")
        ],
        locator: locator,
        workingDirectory: cwd,
        createdAfter: Date().addingTimeInterval(-60)
      )
      #expect(fromDisk?.sessionID == planted)
    }
  }

  @Test
  func grokReadsARunningSessionForTheSameFolder() throws {
    try withLocatorHome { home in
      let cwd = "/tmp/mosaic-grok-live"
      let running = UUID(uuidString: "77777777-7777-7777-7777-777777777777")!
      let locator = AgentSessionLocator(homeDirectory: home)
      let payload = """
        [{"session_id":"\(running.uuidString.lowercased())","pid":1,"cwd":"\(cwd)","opened_at":"2026-08-24T12:00:00Z"}]
        """
      try FileManager.default.createDirectory(
        at: home.appendingPathComponent(".grok", isDirectory: true),
        withIntermediateDirectories: true
      )
      try Data(payload.utf8).write(
        to: home.appendingPathComponent(".grok/active_sessions.json")
      )
      #expect(
        locator.runningGrokSessionID(workingDirectory: cwd) == running
      )
    }
  }

  @Test
  func grokResumesFromTheSessionDirectoryWhenTheTileLivesInADifferentRoom() throws {
    try withLocatorHome { home in
      let sessionCwd = "/tmp/mosaic-grok-elsewhere"
      let roomCwd = "/tmp/mosaic-grok-room"
      let stored = UUID(uuidString: "ABABABAB-ABAB-ABAB-ABAB-ABABABABABAB")!
      let locator = AgentSessionLocator(homeDirectory: home)
      try plantGrokSession(home: home, cwd: sessionCwd, sessionID: stored)

      let bound = CanvasNode(
        kind: .agent,
        title: "Grok",
        frame: .zero,
        content: AgentTileConfiguration(
          tool: .grok,
          sessionID: stored,
          workingDirectory: sessionCwd
        ).contentValue
      )
      let boundPlan = try #require(
        AgentLaunch.plan(node: bound, workingDirectory: roomCwd, locator: locator)
      )
      #expect(boundPlan.isResuming)
      #expect(
        boundPlan.command
          == "grok --no-leader --cwd '\(sessionCwd)' --resume \(stored.uuidString.lowercased())"
      )

      let recovered = CanvasNode(
        kind: .agent,
        title: "Grok",
        frame: .zero,
        content: AgentTileConfiguration(tool: .grok, sessionID: stored).contentValue
      )
      let recoveredPlan = try #require(
        AgentLaunch.plan(node: recovered, workingDirectory: roomCwd, locator: locator)
      )
      #expect(recoveredPlan.isResuming)
      #expect(
        recoveredPlan.command
          == "grok --no-leader --cwd '\(sessionCwd)' --resume \(stored.uuidString.lowercased())"
      )
      #expect(
        AgentTileConfiguration.parse(content: recoveredPlan.content)?.workingDirectory
          == sessionCwd
      )
    }
  }

  @Test
  func grokResumesAStoredSessionAfterRelaunch() throws {
    try withLocatorHome { home in
      let cwd = "/tmp/mosaic-grok-stored"
      let stored = UUID(uuidString: "66666666-6666-6666-6666-666666666666")!
      let locator = AgentSessionLocator(homeDirectory: home)
      let node = CanvasNode(
        kind: .agent,
        title: "Grok",
        frame: .zero,
        content: AgentTileConfiguration(tool: .grok, sessionID: stored).contentValue
      )
      let plan = try #require(
        AgentLaunch.plan(node: node, workingDirectory: cwd, locator: locator)
      )
      #expect(plan.isResuming)
      #expect(plan.sessionID == stored)
      #expect(plan.command == "grok --no-leader --cwd '\(cwd)' --resume \(stored.uuidString.lowercased())")
    }
  }

  @Test
  func launchResumesWhenTheTranscriptIsStillOnDisk() throws {
    try withLocatorHome { home in
      let cwd = "/tmp/mosaic-agent-session"
      let id = CanvasNodeID(rawValue: UUID(uuidString: "11111111-1111-1111-1111-111111111111")!)
      let locator = AgentSessionLocator(homeDirectory: home)
      try plantGrokSession(home: home, cwd: cwd, sessionID: id.rawValue)

      let node = CanvasNode(
        id: id,
        kind: .agent,
        title: "Grok",
        frame: .zero,
        content: "grok"
      )
      let plan = try #require(
        AgentLaunch.plan(node: node, workingDirectory: cwd, locator: locator)
      )
      #expect(plan.isResuming)
      #expect(plan.command == "grok --no-leader --cwd '\(cwd)' --resume \(id.rawValue.uuidString.lowercased())")
      #expect(plan.content == "grok")
    }
  }

  @Test
  func launchStartsFreshWhenNothingWasSaved() {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString,
      isDirectory: true
    )
    let locator = AgentSessionLocator(homeDirectory: home)
    let id = CanvasNodeID(rawValue: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!)
    let node = CanvasNode(
      id: id,
      kind: .agent,
      title: "Claude",
      frame: .zero,
      content: "claude"
    )
    let plan = AgentLaunch.plan(
      node: node,
      workingDirectory: "/tmp/nowhere",
      locator: locator
    )
    #expect(plan?.isResuming == false)
    #expect(
      plan?.command == "claude --session-id \(id.rawValue.uuidString.lowercased())"
    )
  }

  @Test
  func codexAdoptsARecentCLISessionAfterACrash() throws {
    try withLocatorHome { home in
      let cwd = "/tmp/mosaic-codex-adopt"
      let adopted = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
      let locator = AgentSessionLocator(homeDirectory: home)
      try plantCodexSession(
        home: home,
        cwd: cwd,
        sessionID: adopted,
        originator: "codex-tui"
      )

      let node = CanvasNode(
        kind: .agent,
        title: "Codex",
        frame: .zero,
        content: "codex"
      )
      let plan = try #require(
        AgentLaunch.plan(node: node, workingDirectory: cwd, locator: locator)
      )
      #expect(plan.isResuming)
      #expect(plan.sessionID == adopted)
      #expect(plan.command == "codex resume \(adopted.uuidString.lowercased())")
      #expect(AgentTileConfiguration.parse(content: plan.content)?.sessionID == adopted)
    }
  }

  @Test
  func codexIgnoresDesktopSessionsAndStaleOnes() throws {
    try withLocatorHome { home in
      let cwd = "/tmp/mosaic-codex-skip"
      let desktop = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!
      let stale = UUID(uuidString: "55555555-5555-5555-5555-555555555555")!
      let locator = AgentSessionLocator(homeDirectory: home)
      try plantCodexSession(
        home: home,
        cwd: cwd,
        sessionID: desktop,
        originator: "Codex Desktop"
      )
      try plantCodexSession(
        home: home,
        cwd: cwd,
        sessionID: stale,
        originator: "codex-tui",
        modified: Date().addingTimeInterval(-AgentSessionLocator.adoptionWindow - 60)
      )

      let node = CanvasNode(
        kind: .agent,
        title: "Codex",
        frame: .zero,
        content: "codex"
      )
      let plan = try #require(
        AgentLaunch.plan(node: node, workingDirectory: cwd, locator: locator)
      )
      #expect(plan.isResuming == false)
      #expect(plan.command == "codex")
      #expect(plan.content == "codex")
    }
  }

  private func withLocatorHome(_ body: (URL) throws -> Void) throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(
      "mosaic-agent-home-\(UUID().uuidString)",
      isDirectory: true
    )
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    try body(home)
  }

  private func plantClaudeSession(home: URL, cwd: String, sessionID: UUID) throws {
    let project = home
      .appendingPathComponent(".claude/projects", isDirectory: true)
      .appendingPathComponent(AgentSessionLocator.claudeProjectSlug(cwd), isDirectory: true)
    try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    try Data("{}\n".utf8).write(
      to: project.appendingPathComponent("\(sessionID.uuidString.lowercased()).jsonl")
    )
  }

  private func plantGrokSession(home: URL, cwd: String, sessionID: UUID) throws {
    let dir = home
      .appendingPathComponent(".grok/sessions", isDirectory: true)
      .appendingPathComponent(AgentSessionLocator.grokDirectoryName(cwd), isDirectory: true)
      .appendingPathComponent(sessionID.uuidString.lowercased(), isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
  }

  private func plantCodexSession(
    home: URL,
    cwd: String,
    sessionID: UUID,
    originator: String,
    modified: Date = Date()
  ) throws {
    let day = home.appendingPathComponent(".codex/sessions/2026/08/24", isDirectory: true)
    try FileManager.default.createDirectory(at: day, withIntermediateDirectories: true)
    let id = sessionID.uuidString.lowercased()
    let file = day.appendingPathComponent("rollout-2026-08-24T12-00-00-\(id).jsonl")
    let line = """
      {"type":"session_meta","payload":{"session_id":"\(id)","cwd":"\(cwd)","originator":"\(originator)"}}
      """
    try Data(line.utf8).write(to: file)
    try FileManager.default.setAttributes(
      [.modificationDate: modified],
      ofItemAtPath: file.path
    )
  }
}
