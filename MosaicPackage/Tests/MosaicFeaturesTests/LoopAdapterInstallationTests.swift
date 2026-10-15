import Foundation
import MosaicMCP
import Testing
@testable import MosaicFeatures

struct LoopAdapterInstallationTests {
  @Test func refreshUpdatesOnlyTheOwnedRegisteredFilesAndIsRepeatable() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("loop-install-\(UUID())")
    defer { try? FileManager.default.removeItem(at: home) }
    try LoopIntegration.install(executable: "/tmp/old Mosaic", home: home)
    let source = home.appendingPathComponent(".grok/plugins/\(LoopIntegration.pluginName)")
    let target = home.appendingPathComponent(".grok/installed-plugins/owned-repo")
    try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: source, to: target)
    try Data("keep".utf8).write(to: target.appendingPathComponent("user-note.txt"))
    let inventory: JSONValue = ["name": .string(LoopIntegration.pluginName), "source": .string(source.path),
      "repo_key": "owned-repo", "path": .string(target.path)]
    try LoopIntegration.install(executable: "/tmp/new Mosaic", home: home)
    for _ in 0..<2 { try LoopIntegration.refreshRegisteredPlugin(inventory, home: home) }
    for file in ["plugin.json", "hooks/hooks.json", ".mcp.json"] {
      #expect(try Data(contentsOf: source.appendingPathComponent(file)) == Data(contentsOf: target.appendingPathComponent(file)))
    }
    #expect(try String(contentsOf: target.appendingPathComponent("user-note.txt"), encoding: .utf8) == "keep")
    #expect(try String(contentsOf: target.appendingPathComponent(".mcp.json"), encoding: .utf8).contains("new Mosaic"))
  }

  @Test func sameNameFromAnotherSourceOrUnexpectedDestinationIsNeverOverwritten() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("loop-install-\(UUID())")
    let source = home.appendingPathComponent(".grok/plugins/\(LoopIntegration.pluginName)").path
    #expect(throws: (any Error).self) {
      try LoopIntegration.refreshRegisteredPlugin(["source": "/someone-elses-plugin"], home: home)
    }
    #expect(throws: (any Error).self) {
      try LoopIntegration.refreshRegisteredPlugin(["source": .string(source), "repo_key": "../other", "path": "/other"], home: home)
    }
  }
}
