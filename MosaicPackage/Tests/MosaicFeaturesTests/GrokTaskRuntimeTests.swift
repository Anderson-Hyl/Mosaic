import Foundation
import MosaicCanvas
import MosaicCore
import Testing

@testable import MosaicFeatures

@MainActor
@Suite(.serialized)
struct GrokTaskRuntimeTests {
  @MainActor
  private final class Fixture {
    let root: URL
    let project: URL
    let sessionsRoot: URL
    let trusted: URL
    let bridge: URL
    let grok: URL
    let terminals: TerminalSessionStore
    let runtime: GrokTaskRuntime
    let sessionID = UUID()

    init(trusting: Bool = true) throws {
      root = FileManager.default.temporaryDirectory.appendingPathComponent("grok-runtime-" + UUID().uuidString)
      project = root.appendingPathComponent("project")
      sessionsRoot = root.appendingPathComponent("sessions")
      trusted = root.appendingPathComponent("trusted_folders.toml")
      bridge = root.appendingPathComponent("mcp.mjs")
      grok = root.appendingPathComponent("grok")
      try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
      try FileManager.default.createDirectory(at: sessionsRoot, withIntermediateDirectories: true)
      try Data("// bridge".utf8).write(to: bridge)
      // Stands in for grok: ignores its arguments and stays alive on the PTY.
      try Data("#!/bin/sh\nexec /bin/cat\n".utf8).write(to: grok)
      try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: grok.path)
      if trusting {
        try "[folders.\"\(project.path)\"]\ntrusted = true\n".write(to: trusted, atomically: true, encoding: .utf8)
      }
      terminals = TerminalSessionStore(configuration: .init(executable: "/bin/cat", arguments: [], workingDirectory: project.path))
      runtime = GrokTaskRuntime(
        terminals: terminals, supportDirectory: root, bridgeURL: bridge, sessionsRoot: sessionsRoot,
        trustedFile: trusted, executable: { [grok] name in name == "grok" ? grok.path : "/bin/cat" })
      runtime.endpoint = "/tmp/test-grok-task.sock"
      runtime.browser = "/tmp/test-browser"
    }

    func cleanup() {
      runtime.removeLaunchFiles()
      terminals.closeAll()
      try? FileManager.default.removeItem(at: root)
    }

    var configuration: AgentTileConfiguration {
      .init(tool: .grok, sessionID: sessionID, workingDirectory: project.path, requiresExplicitResume: true)
    }

    let ownerID = CanvasNodeID(rawValue: UUID())

    func owner(_ configuration: AgentTileConfiguration) -> CanvasNode {
      CanvasNode(id: ownerID, kind: .agent, title: "Grok", frame: .zero, content: configuration.contentValue)
    }

    func summary() throws -> String {
      let directory = sessionsRoot.appendingPathComponent("%2Fproject").appendingPathComponent(sessionID.uuidString.lowercased())
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
      let file = directory.appendingPathComponent("summary.json")
      let body: [String: Any] = ["info": ["id": sessionID.uuidString.lowercased(), "cwd": project.path]]
      try JSONSerialization.data(withJSONObject: body).write(to: file)
      return file.path
    }

    func script() throws -> String {
      let directory = root.appendingPathComponent("TaskLaunches")
      let file = try #require(try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        .first { $0.pathExtension == "sh" })
      return try String(contentsOf: file, encoding: .utf8)
    }

    func payload() throws -> [String: Any] {
      let directory = root.appendingPathComponent("TaskLaunches")
      let file = try #require(try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        .first { $0.pathExtension == "json" })
      return try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
    }

    var projectConfig: URL { project.appendingPathComponent(".grok/config.toml") }
  }

  @Test func freshLaunchChoosesTheIdAndAddsAManagedBlock() throws {
    let fixture = try Fixture()
    defer { fixture.cleanup() }
    let owner = fixture.owner(fixture.configuration)
    let task = MosaicTask(title: "T", goal: "G 'quoted'", sourceTileID: owner.id, sessionTileID: owner.id)
    try fixture.runtime.start(task: task, owner: owner, recovering: false)
    let script = try fixture.script()
    #expect(script.contains("exec '" + fixture.grok.path + "' -s " + fixture.sessionID.uuidString.lowercased()))
    #expect(!script.contains(" -r "))
    #expect(script.contains("mosaic_task_bind"))
    let payload = try fixture.payload()
    #expect(payload["provider"] as? String == "grok")
    #expect(payload["sessionID"] as? String == fixture.sessionID.uuidString.lowercased())
    let config = try String(contentsOf: fixture.projectConfig, encoding: .utf8)
    #expect(config.contains("[mcp_servers.mosaic]"))
    #expect(config.contains("MOSAIC_TASK_LAUNCH_FILE = \"${MOSAIC_TASK_LAUNCH_FILE}\""))
    #expect(!config.contains(try #require(payload["capability"] as? String)))
    #expect(throws: GrokTaskRuntime.RuntimeError.alreadyRunning) {
      try fixture.runtime.start(task: task, owner: owner, recovering: false)
    }
    fixture.runtime.release(taskID: task.id)
    #expect(!FileManager.default.fileExists(atPath: fixture.projectConfig.path))
    #expect(!FileManager.default.fileExists(atPath: fixture.projectConfig.deletingLastPathComponent().path))
  }

  @Test func existingProjectConfigIsKeptAndRestored() throws {
    let fixture = try Fixture()
    defer { fixture.cleanup() }
    try FileManager.default.createDirectory(
      at: fixture.projectConfig.deletingLastPathComponent(), withIntermediateDirectories: true)
    let original = "[mcp]\nmax_output_bytes = 40000\n"
    try original.write(to: fixture.projectConfig, atomically: true, encoding: .utf8)
    let owner = fixture.owner(fixture.configuration)
    let task = MosaicTask(title: "T", goal: "G", sourceTileID: owner.id, sessionTileID: owner.id)
    try fixture.runtime.start(task: task, owner: owner, recovering: false)
    let during = try String(contentsOf: fixture.projectConfig, encoding: .utf8)
    #expect(during.hasPrefix(original))
    #expect(during.contains("[mcp_servers.mosaic]"))
    fixture.runtime.release(taskID: task.id)
    #expect(try String(contentsOf: fixture.projectConfig, encoding: .utf8) == original)
  }

  @Test func aProjectAlreadyDefiningMosaicIsNeverOverwritten() throws {
    let fixture = try Fixture()
    defer { fixture.cleanup() }
    try FileManager.default.createDirectory(
      at: fixture.projectConfig.deletingLastPathComponent(), withIntermediateDirectories: true)
    let original = "[mcp_servers.mosaic]\ncommand = \"x\"\n"
    try original.write(to: fixture.projectConfig, atomically: true, encoding: .utf8)
    let owner = fixture.owner(fixture.configuration)
    let task = MosaicTask(title: "T", goal: "G", sourceTileID: owner.id, sessionTileID: owner.id)
    #expect(throws: GrokProjectConfig.ConfigError.conflict) {
      try fixture.runtime.start(task: task, owner: owner, recovering: false)
    }
    #expect(try String(contentsOf: fixture.projectConfig, encoding: .utf8) == original)
    #expect(!fixture.terminals.isRunning(owner.id))
  }

  @Test func anUntrustedFolderIsRefusedBeforeAnythingIsWritten() throws {
    let fixture = try Fixture(trusting: false)
    defer { fixture.cleanup() }
    let owner = fixture.owner(fixture.configuration)
    let task = MosaicTask(title: "T", goal: "G", sourceTileID: owner.id, sessionTileID: owner.id)
    #expect(throws: GrokTaskRuntime.RuntimeError.untrustedFolder) {
      try fixture.runtime.start(task: task, owner: owner, recovering: false)
    }
    #expect(!FileManager.default.fileExists(atPath: fixture.projectConfig.path))
  }

  @Test func recoveryResumesTheExactIdAndFreshRefusesABoundOwner() throws {
    let fixture = try Fixture()
    defer { fixture.cleanup() }
    let owner = fixture.owner(fixture.configuration)
    let task = MosaicTask(title: "T", goal: "G", sourceTileID: owner.id, sessionTileID: owner.id)
    #expect(throws: GrokTaskRuntime.RuntimeError.unconfirmed) {
      try fixture.runtime.start(task: task, owner: owner, recovering: true)
    }
    var bound = fixture.configuration
    bound.sessionFile = try fixture.summary()
    let boundOwner = fixture.owner(bound)
    #expect(throws: GrokTaskRuntime.RuntimeError.unconfirmed) {
      try fixture.runtime.start(task: task, owner: boundOwner, recovering: false)
    }
    try fixture.runtime.start(task: task, owner: boundOwner, recovering: true)
    let script = try fixture.script()
    #expect(script.contains(" -r " + fixture.sessionID.uuidString.lowercased()))
    #expect(!script.contains(" -s "))
  }

  @Test func bindConfirmsOnlyTheChosenIdWithAnExistingSummary() throws {
    let fixture = try Fixture()
    defer { fixture.cleanup() }
    let owner = fixture.owner(fixture.configuration)
    let task = MosaicTask(title: "T", goal: "G", sourceTileID: owner.id, sessionTileID: owner.id)
    try fixture.runtime.start(task: task, owner: owner, recovering: false)
    let capability = try #require(fixture.payload()["capability"] as? String)
    #expect(throws: GrokTaskRuntime.RuntimeError.conflictingSession) {
      try fixture.runtime.bind(task: task, capability: capability, sessionID: UUID())
    }
    #expect(throws: GrokTaskRuntime.RuntimeError.unconfirmed) {
      try fixture.runtime.bind(task: task, capability: capability, sessionID: fixture.sessionID)
    }
    #expect(throws: GrokTaskRuntime.RuntimeError.unconfirmed) {
      try fixture.runtime.bind(task: task, capability: "wrong", sessionID: fixture.sessionID)
    }
    let file = try fixture.summary()
    let reference = try fixture.runtime.bind(task: task, capability: capability, sessionID: fixture.sessionID)
    #expect(reference.sessionFile == file)
    var stored = fixture.configuration
    stored.sessionFile = file
    try fixture.runtime.requireBound(task: task, owner: fixture.owner(stored), capability: capability)
    #expect(throws: GrokTaskRuntime.RuntimeError.unconfirmed) {
      try fixture.runtime.requireBound(task: task, owner: fixture.owner(fixture.configuration), capability: capability)
    }
  }
}
