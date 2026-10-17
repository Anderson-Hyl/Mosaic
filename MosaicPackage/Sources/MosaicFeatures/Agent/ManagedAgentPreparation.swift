import Foundation
import MosaicCore
import MosaicMCP

struct ManagedAgentLaunch: Sendable {
  var executable: String
  var arguments: [String]
  var environment: [String: String]
  var planningMode: String?
  var implementationMode: String?
}

/// Installs only Mosaic-owned, versioned adapter directories. Native login
/// files and the user's CLI/plugin configuration are never rewritten.
actor ManagedAgentPreparation {
  struct Package: Sendable {
    var name: String
    var version: String
    var integrity: String
    var entrypoint: String
  }
  static let packages: [String: Package] = [
    "claude": .init(name: "@agentclientprotocol/claude-agent-acp", version: "0.90.0",
      integrity: "sha512-XgbpMB0CIVDAxZKESwUPUiuXxdzlh8Ga1gT6pBufwkD38Zclo8/GP5khCTKssvLGad2T/8iASZusWcsDzlqpQQ==", entrypoint: "dist/index.js"),
    "codex": .init(name: "@agentclientprotocol/codex-acp", version: "2.2.2",
      integrity: "sha512-vNdeNV3jxbqaH7MYvVWzyB6cMOz+YGIV9W1xyBDsQfoii92DulZLM+ahCL2T2G6uohlaB1Yma347p2kLfAab2w==", entrypoint: "dist/index.js")
  ]
  private var installs: [String: Task<URL, Error>] = [:]

  func prepare(_ configuration: ManagedAgentConfiguration,
    progress: @escaping @Sendable (String) async -> Void) async throws -> ManagedAgentLaunch {
    var environment = ProcessInfo.processInfo.environment
    // GUI processes do not necessarily inherit the user's login PATH.
    let loginPath = try await Self.command("/bin/zsh", ["-lc", "print -r -- $PATH"], timeout: 10)
      .trimmingCharacters(in: .whitespacesAndNewlines)
    environment["PATH"] = loginPath
    guard FileManager.default.fileExists(atPath: configuration.directory) else {
      throw ACPFailure(message: "The project directory does not exist. Choose it again.")
    }
    if configuration.adapterID == "custom" {
      guard let executable = configuration.executable, executable.hasPrefix("/"),
        FileManager.default.isExecutableFile(atPath: executable) else {
        throw ACPFailure(message: "Choose the absolute path of an executable ACP program.")
      }
      return .init(executable: executable, arguments: configuration.arguments ?? [], environment: environment)
    }
    if configuration.adapterID == "grok" {
      let executable = try Self.resolve("grok", path: loginPath)
      return .init(executable: executable, arguments: ["agent", "--no-leader", "stdio"], environment: environment)
    }
    if configuration.adapterID == "agy" {
      let executable = try Self.resolve("agy", path: loginPath)
      let version = try await Self.command(executable, ["--version"], timeout: 10)
      throw ACPFailure(message: "agy \(version.trimmingCharacters(in: .whitespacesAndNewlines)) was found. The current CLI streaming connection cannot yet provide verified permission answers, phase switches, and cancel receipts, so a controlled Loop cannot be turned on. Use the existing terminal, or choose an ACP adapter that provides these. The SDK uses its own authentication; Mosaic does not replace your CLI login.")
    }
    guard let package = Self.packages[configuration.adapterID] else {
      throw ACPFailure(message: "This adapter is not registered. Use the custom ACP entry.")
    }
    let node = try Self.resolve("node", path: loginPath)
    let version = try await Self.command(node, ["--version"], timeout: 10)
    guard let major = Int(version.trimmingCharacters(in: .whitespacesAndNewlines).dropFirst().split(separator: ".").first ?? ""), major >= 22 else {
      throw ACPFailure(message: "The adapter needs Node.js 22 or newer.")
    }
    let npm = try Self.resolve("npm", path: loginPath)
    await progress("Preparing \(package.name) \(package.version)…")
    let key = configuration.adapterID + "-" + package.version
    let install: Task<URL, Error>
    if let existing = installs[key] { install = existing }
    else {
      let installEnvironment = environment
      install = Task { try await Self.install(package, key: key, npm: npm, environment: installEnvironment) }
      installs[key] = install
    }
    let root: URL
    do { root = try await install.value; installs[key] = nil }
    catch { installs[key] = nil; throw error }
    try Task.checkCancellation()
    let modes: (String, String) = configuration.adapterID == "claude" ? ("plan", "default") : ("read-only", "workspace-write")
    if configuration.adapterID == "codex" { environment["INITIAL_AGENT_MODE"] = "read-only" }
    return .init(executable: node, arguments: [root.appendingPathComponent("node_modules/\(package.name)/\(package.entrypoint)").path],
      environment: environment, planningMode: modes.0, implementationMode: modes.1)
  }

  static func resolve(_ name: String, path: String) throws -> String {
    for directory in path.split(separator: ":") {
      let candidate = String(directory) + "/" + name
      if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
    }
    throw ACPFailure(message: "Could not find \(name). Install that runtime first, then press Prepare again.")
  }

  private static func install(_ package: Package, key: String, npm: String, environment: [String: String]) async throws -> URL {
    let base = try MosaicSupport.directory().appendingPathComponent("AgentAdapters")
    try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    let target = base.appendingPathComponent(key)
    if validInstallation(target, package: package) { return target }
    let staging = base.appendingPathComponent(".preparing-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: staging) }
    _ = try await command(npm, ["install", "--prefix", staging.path, "--save-exact", "--ignore-scripts", "--no-audit", "--no-fund", "--registry=https://registry.npmjs.org", "\(package.name)@\(package.version)"], environment: environment, timeout: 180)
    guard validInstallation(staging, package: package) else { throw ACPFailure(message: "The adapter version or integrity record does not match, so it is not enabled.") }
    // No running session is upgraded in place. A damaged owned version is
    // retained for diagnosis instead of merging new files into it.
    if FileManager.default.fileExists(atPath: target.path) {
      try FileManager.default.moveItem(at: target, to: base.appendingPathComponent("\(key)-invalid-\(UUID())"))
    }
    try FileManager.default.moveItem(at: staging, to: target)
    return target
  }

  static func validInstallation(_ root: URL, package: Package) -> Bool {
    guard let data = try? Data(contentsOf: root.appendingPathComponent("package-lock.json")),
      let lock = try? JSONDecoder().decode(JSONValue.self, from: data),
      let entry = lock["packages"]?["node_modules/" + package.name],
      entry["version"]?.stringValue == package.version, entry["integrity"]?.stringValue == package.integrity,
      FileManager.default.fileExists(atPath: root.appendingPathComponent("node_modules/\(package.name)/\(package.entrypoint)").path)
    else { return false }
    return true
  }

  static func command(_ executable: String, _ arguments: [String], environment: [String: String]? = nil,
    timeout: TimeInterval) async throws -> String {
    let process = Process()
    return try await withTaskCancellationHandler {
      try await Task.detached { try runCommand(process, executable, arguments, environment: environment, timeout: timeout) }.value
    } onCancel: { if process.isRunning { process.terminate() } }
  }

  private static func runCommand(_ process: Process, _ executable: String, _ arguments: [String],
    environment: [String: String]?, timeout: TimeInterval) throws -> String {
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("mosaic-adapter-\(UUID())")
        FileManager.default.createFile(atPath: output.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: output) }
        let handle = try FileHandle(forWritingTo: output)
        defer { try? handle.close() }
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = handle
        process.standardError = handle
        let completed = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in completed.signal() }
        try process.run()
        guard completed.wait(timeout: .now() + timeout) == .success else {
          process.terminate()
          throw ACPFailure(message: "Adapter preparation timed out. Try again.")
        }
        guard process.terminationStatus == 0 else { throw ACPFailure(message: "The adapter preparation command failed (exit code \(process.terminationStatus)). Check the network and the runtime, then retry.") }
        return String(decoding: try Data(contentsOf: output), as: UTF8.self)
  }
}
