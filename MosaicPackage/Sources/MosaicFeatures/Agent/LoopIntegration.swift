import Darwin
import Foundation
import MosaicCore
import MosaicMCP

/// The app executable also serves its tiny local adapter before AppKit or the
/// database starts. No Python runtime or separately installed shim is required.
public enum LoopIntegration {
  public static var pluginName: String {
    MosaicSupport.folderName == MosaicSupport.debugFolderName ? "mosaic-task-loop-debug" : "mosaic-task-loop"
  }

  /// Where a Debug helper's coverage profile goes. The instrumented binary
  /// creates its profile file at launch, in the directory the agent started it
  /// in — the user's project — so the path has to be in the environment, not
  /// fixed up after the fact.
  public static var profileEnvironment: [String: String] {
    let runtime = (try? MosaicSupport.directory().appendingPathComponent("Runtime", isDirectory: true))
    guard let runtime else { return [:] }
    try? FileManager.default.createDirectory(at: runtime, withIntermediateDirectories: true)
    return ["LLVM_PROFILE_FILE": runtime.appendingPathComponent("helper-%p.profraw").path]
  }

  public static func install(executable: String, home: URL = FileManager.default.homeDirectoryForCurrentUser) throws {
    let root = home.appendingPathComponent(".grok/plugins/\(pluginName)")
    let hooks = root.appendingPathComponent("hooks")
    try FileManager.default.createDirectory(at: hooks, withIntermediateDirectories: true)
    let quote = AgentLaunch.shellQuoted(executable)!
    let socket = MCPEndpoint.socketPath()
    let profile = profileEnvironment["LLVM_PROFILE_FILE"]
      .map { "LLVM_PROFILE_FILE=\(AgentLaunch.shellQuoted($0)!) " } ?? ""
    let command = "\(profile)\(quote) --mosaic-loop-hook \(AgentLaunch.shellQuoted(socket)!)"
    var entries: [String: JSONValue] = [:]
    for event in ["SessionStart", "UserPromptSubmit", "PreToolUse", "PostToolUse", "PostToolUseFailure", "Stop", "StopCancelled", "StopFailure", "SessionEnd"] {
      entries[event] = [["hooks": [["type": "command", "command": .string(command), "timeout": 15]]]]
    }
    let files: [(URL, JSONValue)] = [
      (root.appendingPathComponent("plugin.json"), ["name": .string(pluginName), "version": "0.3.0", "description": "Task loop for sessions hosted in Mosaic."]),
      (hooks.appendingPathComponent("hooks.json"), ["hooks": .object(entries)]),
      (root.appendingPathComponent(".mcp.json"), ["mcpServers": [.init(pluginName): ["command": .string(executable),
        "args": ["--mosaic-loop-mcp", .string(socket)],
        "env": .object(profileEnvironment.mapValues { JSONValue.string($0) })]]])
    ]
    for (url, value) in files {
      let data = Data(value.encodedString().utf8)
      if (try? Data(contentsOf: url)) != data { try data.write(to: url, options: .atomic) }
    }
  }

  /// Copying a directory only makes it discoverable to `inspect`. Grok's
  /// runtime registry requires the official local installation operation.
  public static func registerPlugin(home: URL = FileManager.default.homeDirectoryForCurrentUser) throws {
    let source = home.appendingPathComponent(".grok/plugins/\(pluginName)").path
    let inventory = try JSONDecoder().decode(JSONValue.self, from: runGrok(["plugin", "list", "--json"]))
    guard let plugins = inventory.arrayValue else { throw LoopBridgeError.installFailed }
    if let existing = plugins.first(where: { $0["name"]?.stringValue == pluginName }) {
      try refreshRegisteredPlugin(existing, home: home)
      return
    }
    _ = try runGrok(["plugin", "install", source, "--trust"])
  }

  static func refreshRegisteredPlugin(_ existing: JSONValue, home: URL) throws {
    let source = home.appendingPathComponent(".grok/plugins/\(pluginName)").path
    // Reinstallation fails in Grok 1.0.52; its update command reports a
    // live symlink even for a copied local install. Refresh only our three
    // owned files, after verifying the registry's source and destination.
    guard existing["source"]?.stringValue == source else { throw LoopBridgeError.installFailed }
    guard let path = existing["path"]?.stringValue, let repo = existing["repo_key"]?.stringValue,
      !repo.contains("/"), repo != ".", repo != "..",
      URL(fileURLWithPath: path).standardizedFileURL == home.appendingPathComponent(".grok/installed-plugins/\(repo)").standardizedFileURL
    else { throw LoopBridgeError.installFailed }
    let target = URL(fileURLWithPath: path)
    let manifest = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: target.appendingPathComponent("plugin.json")))
    guard manifest["name"]?.stringValue == pluginName else { throw LoopBridgeError.installFailed }
    for file in ["plugin.json", "hooks/hooks.json", ".mcp.json"] {
      let content = try Data(contentsOf: URL(fileURLWithPath: source).appendingPathComponent(file))
      let destination = target.appendingPathComponent(file)
      if (try? Data(contentsOf: destination)) != content { try content.write(to: destination, options: .atomic) }
    }
  }

  private static func runGrok(_ arguments: [String]) throws -> Data {
    let output = FileManager.default.temporaryDirectory.appendingPathComponent("mosaic-plugin-\(UUID()).json")
    FileManager.default.createFile(atPath: output.path, contents: nil)
    defer { try? FileManager.default.removeItem(at: output) }
    let handle = try FileHandle(forWritingTo: output)
    defer { try? handle.close() }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/zsh")
    process.arguments = ["-lc", "exec grok " + arguments.map { AgentLaunch.shellQuoted($0)! }.joined(separator: " ")]
    process.standardOutput = handle
    process.standardError = FileHandle.nullDevice
    let finished = DispatchSemaphore(value: 0)
    process.terminationHandler = { _ in finished.signal() }
    try process.run()
    guard finished.wait(timeout: .now() + 20) == .success else {
      process.terminate()
      throw LoopBridgeError.installFailed
    }
    guard process.terminationStatus == 0 else { throw LoopBridgeError.installFailed }
    return try Data(contentsOf: output)
  }

  static let exposedTools = ["mosaic_loop_reply", "mosaic_loop_status", "mosaic_loop_begin", "mosaic_loop_plan", "mosaic_loop_change", "mosaic_loop_check", "mosaic_loop_run_check"]

  /// Returns before the application starts for hook and MCP child processes.
  public static func runCommandLineIfNeeded() -> Bool {
    let args = CommandLine.arguments
    guard args.count >= 3, args[1] == "--mosaic-loop-hook" || args[1] == "--mosaic-loop-mcp" else { return false }
    let environment = ProcessInfo.processInfo.environment
    let identity = LoopBridgeIdentity(environment: environment)
    if args[1] == "--mosaic-loop-hook" {
      guard let identity, environment["MOSAIC_LOOP_VARIANT"] == MosaicSupport.folderName else {
        print("{}")
        return true
      }
      let data = FileHandle.standardInput.readDataToEndOfFile()
      guard data.count <= 2 * 1024 * 1024, let event = try? JSONDecoder().decode(JSONValue.self, from: data) else {
        print("{\"decision\":\"deny\",\"reason\":\"Mosaic could not read the hook event.\"}")
        return true
      }
      do {
        var arguments = identity.arguments
        arguments["event"] = event
        let payload = try LoopSocket(path: args[2]).call("mosaic_loop_event", .object(arguments))
        print(payload.encodedString())
      } catch {
        let kind = event["hookEventName"]?.stringValue ?? ""
        let reason = "The Mosaic Task loop connection was lost. This controlled request did not continue; return to Mosaic to check the connection."
        let result: JSONValue = kind == "stop" ? ["continue": false, "stopReason": .string(reason)] :
          ["decision": kind == "user_prompt_submit" ? "block" : "deny", "reason": .string(reason)]
        print(result.encodedString())
      }
    } else {
      runMCP(path: args[2], identity: environment["MOSAIC_LOOP_VARIANT"] == MosaicSupport.folderName ? identity : nil)
    }
    return true
  }

  private static func runMCP(path: String, identity: LoopBridgeIdentity?) {
    let bridgeID = UUID().uuidString
    var timer: DispatchSourceTimer?
    func announce(_ state: String) {
      guard let identity else { return }
      var args = identity.arguments
      args["bridge_id"] = .string(bridgeID)
      args["state"] = .string(state)
      _ = try? LoopSocket(path: path).call("mosaic_loop_transport", .object(args))
    }
    defer {
      timer?.cancel()
      announce("closed")
    }
    do {
      // Keep ordinary sessions outside Mosaic usable, without exposing a way
      // to mutate another tile's current task through a global MCP server.
      let peer = try identity.map { _ in try LoopSocket(path: path) }
      while let line = readLine() {
        guard var request = try? JSONDecoder().decode(JSONValue.self, from: Data(line.utf8)) else { continue }
        let method = request["method"]?.stringValue ?? ""
        if method == "tools/call" {
          guard let identity, let name = request["params"]?["name"]?.stringValue,
            exposedTools.contains(name) else {
            writeResponse(["jsonrpc": "2.0", "id": request["id"] ?? .null,
              "error": ["code": -32602, "message": "This tool is not available on the Task loop adapter."]])
            continue
          }
          var object = request.objectValue ?? [:]
          var params = object["params"]?.objectValue ?? [:]
          var arguments = params["arguments"]?.objectValue ?? [:]
          arguments.merge(identity.arguments) { _, trusted in trusted }
          arguments["bridge_id"] = .string(bridgeID)
          params["arguments"] = .object(arguments)
          object["params"] = .object(params)
          request = .object(object)
        }
        var response: JSONValue?
        if let peer { response = try peer.exchange(request) }
        else if request["id"] != nil {
          let result: JSONValue = method == "initialize"
            ? ["protocolVersion": "2024-11-05", "capabilities": ["tools": [:]], "serverInfo": ["name": "Mosaic (inactive)", "version": "0.3.0"]]
            : ["tools": []]
          response = ["jsonrpc": "2.0", "id": request["id"]!, "result": result]
        }
        guard var response else { continue }
        if method == "tools/list", var outer = response.objectValue,
          var result = outer["result"]?.objectValue, let all = result["tools"]?.arrayValue {
          result["tools"] = .array(all.filter { exposedTools.contains($0["name"]?.stringValue ?? "") })
          outer["result"] = .object(result)
          response = .object(outer)
          announce("listed")
          if timer == nil, identity != nil {
            let heartbeat = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "mosaic.loop.heartbeat"))
            heartbeat.schedule(deadline: .now() + 2, repeating: 2)
            let credentials = identity!.arguments
            heartbeat.setEventHandler {
              var args = credentials
              args["bridge_id"] = .string(bridgeID)
              args["state"] = "heartbeat"
              let reply = try? LoopSocket(path: path).call("mosaic_loop_transport", .object(args))
              // A lease that lapsed (the host was busy, a sleep, a stall) stops
              // trusting heartbeats until the bridge lists its tools again.
              // The bridge is the one that listed them, so it may say so once
              // more instead of staying dead for the rest of the session.
              guard let reply, reply["error"] != nil else { return }
              args["state"] = "listed"
              _ = try? LoopSocket(path: path).call("mosaic_loop_transport", .object(args))
            }
            heartbeat.resume()
            timer = heartbeat
          }
        }
        writeResponse(response)
      }
    } catch {
      FileHandle.standardError.write(Data("Mosaic loop connection closed: \(error)\n".utf8))
    }
  }

  private static func writeResponse(_ value: JSONValue) {
    FileHandle.standardOutput.write(Data((value.encodedString() + "\n").utf8))
  }

}

private enum LoopBridgeError: Error { case unavailable, installFailed }

private struct LoopBridgeIdentity {
  let tile: String
  let launch: String
  let instance: String

  init?(environment: [String: String]) {
    guard let tile = environment["MOSAIC_LOOP_TILE_ID"], UUID(uuidString: tile) != nil,
      let launch = environment["MOSAIC_LOOP_LAUNCH_ID"], UUID(uuidString: launch) != nil,
      let instance = environment["MOSAIC_LOOP_INSTANCE_ID"], UUID(uuidString: instance) != nil else { return nil }
    self.tile = tile
    self.launch = launch
    self.instance = instance
  }

  var arguments: [String: JSONValue] {
    ["source_tile_id": .string(tile), "launch_id": .string(launch), "instance_id": .string(instance),
      "protocol_version": .number(Double(LoopConnectionState.protocolVersion))]
  }
}

private final class LoopSocket {
  private let fd: Int32
  private var buffer = Data()

  init(path: String) throws {
    fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw LoopBridgeError.unavailable }
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8)
    guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { close(fd); throw LoopBridgeError.unavailable }
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
    let connected = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
    guard connected == 0 else { close(fd); throw LoopBridgeError.unavailable }
    var one: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
    var timeout = timeval(tv_sec: 8, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
  }

  deinit { close(fd) }

  func call(_ name: String, _ arguments: JSONValue) throws -> JSONValue {
    let request: JSONValue = ["jsonrpc": "2.0", "id": "bridge", "method": "tools/call",
      "params": ["name": .string(name), "arguments": arguments]]
    guard let response = try exchange(request), let result = response["result"],
      result["isError"]?.boolValue != true, let payload = result["structuredContent"] else {
      throw LoopBridgeError.unavailable
    }
    return payload
  }

  func exchange(_ request: JSONValue) throws -> JSONValue? {
    // Exact check approval (2 minutes) plus bounded execution (10 minutes).
    // Heartbeats use their own sockets and continue during this one reply.
    let runningCheck = request["method"]?.stringValue == "tools/call"
      && request["params"]?["name"]?.stringValue == "mosaic_loop_run_check"
    var timeout = timeval(tv_sec: runningCheck ? 780 : 8, tv_usec: 0)
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    let data = Data((request.encodedString() + "\n").utf8)
    try data.withUnsafeBytes { raw in
      var offset = 0
      while offset < raw.count {
        let n = Darwin.write(fd, raw.baseAddress!.advanced(by: offset), raw.count - offset)
        if n < 0 && errno == EINTR { continue }
        guard n > 0 else { throw LoopBridgeError.unavailable }
        offset += n
      }
    }
    guard request["id"] != nil else { return nil }
    while true {
      if let newline = buffer.firstIndex(of: 10) {
        let line = buffer[..<newline]
        let result = try JSONDecoder().decode(JSONValue.self, from: line)
        buffer.removeSubrange(...newline)
        return result
      }
      guard buffer.count < 8 * 1024 * 1024 else { throw LoopBridgeError.unavailable }
      var bytes = [UInt8](repeating: 0, count: 16 * 1024)
      let count = Darwin.read(fd, &bytes, bytes.count)
      if count < 0 && errno == EINTR { continue }
      guard count > 0 else { throw LoopBridgeError.unavailable }
      buffer.append(contentsOf: bytes.prefix(count))
    }
  }
}
