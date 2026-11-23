import Foundation
import MosaicCanvas
import MosaicCore
import Testing

@testable import MosaicFeatures

@MainActor
@Suite(.serialized)
struct ClaudeTaskRuntimeTests {
  @MainActor
  private final class Fixture {
    let root: URL
    let project: URL
    let configDirectory: URL
    let bridge: URL
    let claude: URL
    let terminals: TerminalSessionStore
    let runtime: ClaudeTaskRuntime
    let sessionID = UUID()
    let ownerID = CanvasNodeID(rawValue: UUID())

    init() throws {
      root = FileManager.default.temporaryDirectory.appendingPathComponent("claude-runtime-" + UUID().uuidString)
      project = root.appendingPathComponent("project")
      configDirectory = root.appendingPathComponent("config")
      bridge = root.appendingPathComponent("mcp.mjs")
      claude = root.appendingPathComponent("claude")
      try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
      try FileManager.default.createDirectory(at: configDirectory, withIntermediateDirectories: true)
      try Data("// bridge".utf8).write(to: bridge)
      // Stands in for claude: ignores its arguments and stays alive on the PTY.
      try Data("#!/bin/sh\nexec /bin/cat\n".utf8).write(to: claude)
      try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: claude.path)
      terminals = TerminalSessionStore(configuration: .init(executable: "/bin/cat", arguments: [], workingDirectory: project.path))
      runtime = ClaudeTaskRuntime(
        terminals: terminals, supportDirectory: root, bridgeURL: bridge,
        configDirectories: { [configDirectory] in [configDirectory] },
        executable: { [claude] name in name == "claude" ? claude.path : "/bin/cat" })
      runtime.endpoint = "/tmp/test-claude-task.sock"
      runtime.browser = "/tmp/test-browser"
    }

    func cleanup() {
      runtime.removeLaunchFiles()
      terminals.closeAll()
      try? FileManager.default.removeItem(at: root)
    }

    var configuration: AgentTileConfiguration {
      .init(tool: .claude, sessionID: sessionID, workingDirectory: project.path, requiresExplicitResume: true)
    }

    func owner(_ configuration: AgentTileConfiguration) -> CanvasNode {
      CanvasNode(id: ownerID, kind: .agent, title: "Claude", frame: .zero, content: configuration.contentValue)
    }

    func transcript(in directory: URL? = nil) throws -> String {
      let folder = (directory ?? configDirectory).appendingPathComponent("projects/-project")
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let file = folder.appendingPathComponent(sessionID.uuidString.lowercased() + ".jsonl")
      let id = sessionID.uuidString.lowercased()
      try "{\"type\":\"user\",\"sessionId\":\"\(id)\",\"cwd\":\"\(project.path)\"}\n"
        .write(to: file, atomically: true, encoding: .utf8)
      return file.path
    }

    func launchFile(_ ext: String) throws -> URL {
      let directory = root.appendingPathComponent("TaskLaunches")
      return try #require(try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        .first { $0.lastPathComponent.hasSuffix(ext) && (ext == ".mcp.json" || !$0.lastPathComponent.hasSuffix(".mcp.json")) })
    }

    func script() throws -> String { try String(contentsOf: launchFile(".sh"), encoding: .utf8) }

    func payload() throws -> [String: Any] {
      try #require(JSONSerialization.jsonObject(with: Data(contentsOf: launchFile(".json"))) as? [String: Any])
    }
  }

  private func task(_ fixture: Fixture) -> MosaicTask {
    MosaicTask(title: "T", goal: "G 'quoted'", sourceTileID: fixture.ownerID, sessionTileID: fixture.ownerID)
  }

  @Test func freshLaunchChoosesTheIdAndNeedsNoConfigFiles() throws {
    let fixture = try Fixture()
    defer { fixture.cleanup() }
    let owner = fixture.owner(fixture.configuration)
    let task = task(fixture)
    try fixture.runtime.start(task: task, owner: owner, recovering: false)
    let script = try fixture.script()
    let id = fixture.sessionID.uuidString.lowercased()
    #expect(script.contains("exec '" + fixture.claude.path + "' "))
    #expect(script.contains("--session-id " + id))
    #expect(!script.contains("--resume"))
    #expect(script.contains("--mcp-config"))
    #expect(script.contains("--allowedTools 'mcp__mosaic__mosaic_task_bind' 'mcp__mosaic__mosaic_submit_plan' 'mcp__mosaic__mosaic_submit_explanation'"))
    #expect(script.contains("MCP_TOOL_TIMEOUT=86400000"))
    #expect(!script.contains("dangerously"))
    // The prompt precedes the variadic options so they cannot swallow it.
    let prompt = try #require(script.range(of: "Mosaic Task:"))
    #expect(prompt.lowerBound < (try #require(script.range(of: "--session-id"))).lowerBound)
    let mcp = try #require(JSONSerialization.jsonObject(
      with: Data(contentsOf: try fixture.launchFile(".mcp.json"))) as? [String: Any])
    let server = try #require(((mcp["mcpServers"] as? [String: Any])?["mosaic"]) as? [String: Any])
    #expect(server["args"] as? [String] == [fixture.bridge.path])
    #expect((server["env"] as? [String: String])?["MOSAIC_TASK_LAUNCH_FILE"]?.hasSuffix(".json") == true)
    let launch = try #require(JSONSerialization.jsonObject(
      with: Data(contentsOf: fixture.root.appendingPathComponent("TaskLaunches").appendingPathComponent(
        (server["env"] as? [String: String])?["MOSAIC_TASK_LAUNCH_FILE"].map { ($0 as NSString).lastPathComponent } ?? "")))
      as? [String: Any])
    #expect(launch["provider"] as? String == "claude")
    #expect(launch["sessionID"] as? String == id)
    #expect(!FileManager.default.fileExists(atPath: fixture.project.appendingPathComponent(".claude").path))
    #expect(!FileManager.default.fileExists(atPath: fixture.project.appendingPathComponent(".mcp.json").path))
    #expect(throws: ClaudeTaskRuntime.RuntimeError.alreadyRunning) {
      try fixture.runtime.start(task: task, owner: owner, recovering: false)
    }
  }

  @Test func recoveryResumesTheExactIdAndFreshRefusesABoundOwner() throws {
    let fixture = try Fixture()
    defer { fixture.cleanup() }
    let task = task(fixture)
    #expect(throws: ClaudeTaskRuntime.RuntimeError.unconfirmed) {
      try fixture.runtime.start(task: task, owner: fixture.owner(fixture.configuration), recovering: true)
    }
    var bound = fixture.configuration
    bound.sessionFile = try fixture.transcript()
    #expect(throws: ClaudeTaskRuntime.RuntimeError.unconfirmed) {
      try fixture.runtime.start(task: task, owner: fixture.owner(bound), recovering: false)
    }
    try fixture.runtime.start(task: task, owner: fixture.owner(bound), recovering: true)
    let script = try fixture.script()
    #expect(script.contains("--resume " + fixture.sessionID.uuidString.lowercased()))
    #expect(!script.contains("--session-id"))
  }

  @Test func bindConfirmsOnlyTheChosenIdWithAnExistingTranscript() throws {
    let fixture = try Fixture()
    defer { fixture.cleanup() }
    let owner = fixture.owner(fixture.configuration)
    let task = task(fixture)
    try fixture.runtime.start(task: task, owner: owner, recovering: false)
    let launch = try #require(JSONSerialization.jsonObject(
      with: Data(contentsOf: fixture.launchFile(".json"))) as? [String: Any])
    let capability = try #require(launch["capability"] as? String)
    #expect(throws: ClaudeTaskRuntime.RuntimeError.conflictingSession) {
      try fixture.runtime.bind(task: task, capability: capability, sessionID: UUID())
    }
    #expect(throws: ClaudeTaskRuntime.RuntimeError.unconfirmed) {
      try fixture.runtime.bind(task: task, capability: capability, sessionID: fixture.sessionID)
    }
    // A transcript under a config directory only the Claude process knows.
    let reported = fixture.root.appendingPathComponent("shell-config")
    let file = try fixture.transcript(in: reported)
    #expect(throws: ClaudeTaskRuntime.RuntimeError.unconfirmed) {
      try fixture.runtime.bind(task: task, capability: "wrong", sessionID: fixture.sessionID, configDirectory: reported.path)
    }
    #expect(throws: ClaudeTaskRuntime.RuntimeError.unconfirmed) {
      try fixture.runtime.bind(task: task, capability: capability, sessionID: fixture.sessionID, configDirectory: "relative")
    }
    let reference = try fixture.runtime.bind(
      task: task, capability: capability, sessionID: fixture.sessionID, configDirectory: reported.path)
    #expect(reference.sessionFile == file)
    var stored = fixture.configuration
    stored.sessionFile = file
    try fixture.runtime.requireBound(task: task, owner: fixture.owner(stored), capability: capability)
    #expect(throws: ClaudeTaskRuntime.RuntimeError.unconfirmed) {
      try fixture.runtime.requireBound(task: task, owner: fixture.owner(fixture.configuration), capability: capability)
    }
  }
}
