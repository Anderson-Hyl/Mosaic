import Foundation
import Testing

@testable import MosaicFeatures

struct KiroTaskRuntimeTests {
  private func directory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("kiro-settings-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  private func read(_ file: URL) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
  }

  @Test func registrationBacksUpOnceAndKeepsEveryOtherEntry() throws {
    let root = try directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("mcp.json")
    let original = #"{"mcpServers":{"other":{"command":"x","args":["a"]}},"extra":true}"#
    try original.write(to: file, atomically: true, encoding: .utf8)
    try KiroTaskRuntime.registerServer(settingsFile: file, node: "/n/node", bridge: "/b/mcp.mjs")
    let settings = try read(file)
    let servers = try #require(settings["mcpServers"] as? [String: Any])
    #expect((servers["other"] as? [String: Any])?["command"] as? String == "x")
    #expect(settings["extra"] as? Bool == true)
    let mosaic = try #require(servers["mosaic"] as? [String: Any])
    #expect(mosaic["command"] as? String == "/n/node")
    #expect(mosaic["args"] as? [String] == ["/b/mcp.mjs", "--optional-launch"])
    let backup = file.appendingPathExtension("mosaic-backup")
    #expect(try String(contentsOf: backup, encoding: .utf8) == original)

    // Moving the app rewrites only the mosaic entry and keeps the first backup.
    try KiroTaskRuntime.registerServer(settingsFile: file, node: "/n/node", bridge: "/moved/mcp.mjs")
    #expect(try String(contentsOf: backup, encoding: .utf8) == original)
    let moved = try #require((try read(file)["mcpServers"] as? [String: Any])?["mosaic"] as? [String: Any])
    #expect(moved["args"] as? [String] == ["/moved/mcp.mjs", "--optional-launch"])
  }

  @Test func registrationCreatesAMissingFileAndLeavesAnUnreadableOneAlone() throws {
    let root = try directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let fresh = root.appendingPathComponent("settings/mcp.json")
    try KiroTaskRuntime.registerServer(settingsFile: fresh, node: "/n/node", bridge: "/b/mcp.mjs")
    #expect((try read(fresh)["mcpServers"] as? [String: Any])?["mosaic"] != nil)
    #expect(!FileManager.default.fileExists(atPath: fresh.appendingPathExtension("mosaic-backup").path))

    let broken = root.appendingPathComponent("broken.json")
    try "{ not json".write(to: broken, atomically: true, encoding: .utf8)
    #expect(throws: KiroTaskRuntime.RuntimeError.self) {
      try KiroTaskRuntime.registerServer(settingsFile: broken, node: "/n/node", bridge: "/b/mcp.mjs")
    }
    #expect(try String(contentsOf: broken, encoding: .utf8) == "{ not json")
  }

  @Test func permissionRuleIsAddedOnceUnderRulesAndOtherRulesStay() throws {
    let rule = KiroTaskRuntime.permissionRule
    let empty = try #require(try KiroTaskRuntime.withPermissionRule("rules: []\nworkspaceTrusted: true\n"))
    #expect(empty == "rules:\n" + rule.map { "  " + $0 + "\n" }.joined() + "workspaceTrusted: true\n")
    let block = "rules:\n- capability: shell\n  match: [\"git *\"]\n  effect: allow\n"
    let extended = try #require(try KiroTaskRuntime.withPermissionRule(block))
    #expect(extended == "rules:\n" + rule.map { $0 + "\n" }.joined() + "- capability: shell\n  match: [\"git *\"]\n  effect: allow\n")
    #expect(try KiroTaskRuntime.withPermissionRule(extended) == nil)
    let none = try #require(try KiroTaskRuntime.withPermissionRule("policies: []\n"))
    #expect(none == "policies: []\nrules:\n" + rule.map { "  " + $0 + "\n" }.joined())
    #expect(throws: KiroTaskRuntime.RuntimeError.self) { try KiroTaskRuntime.withPermissionRule("rules: [{capability: mcp}]\n") }
  }

  @Test func permissionsFileIsCreatedOrBackedUpBeforeTheFirstWrite() throws {
    let root = try directory()
    defer { try? FileManager.default.removeItem(at: root) }
    let fresh = root.appendingPathComponent("settings/permissions.yaml")
    try KiroTaskRuntime.allowServerTools(permissionsFile: fresh)
    #expect(try String(contentsOf: fresh, encoding: .utf8).contains("match: [\"mosaic/*\"]"))
    #expect(!FileManager.default.fileExists(atPath: fresh.appendingPathExtension("mosaic-backup").path))

    let existing = root.appendingPathComponent("permissions.yaml")
    let original = "rules:\n  - capability: fs_read\n    effect: allow\n"
    try original.write(to: existing, atomically: true, encoding: .utf8)
    try KiroTaskRuntime.allowServerTools(permissionsFile: existing)
    try KiroTaskRuntime.allowServerTools(permissionsFile: existing)
    let written = try String(contentsOf: existing, encoding: .utf8)
    #expect(written.components(separatedBy: "mosaic/*").count == 2)
    #expect(written.hasSuffix("  - capability: fs_read\n    effect: allow\n"))
    #expect(try String(contentsOf: existing.appendingPathExtension("mosaic-backup"), encoding: .utf8) == original)
  }
}
