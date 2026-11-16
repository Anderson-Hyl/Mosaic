import Darwin
import Foundation
import Testing

@testable import MosaicMCP

private func connectClient(_ path: String) -> Int32? {
  let fd = socket(AF_UNIX, SOCK_STREAM, 0)
  guard fd >= 0 else { return nil }
  var address = sockaddr_un()
  address.sun_family = sa_family_t(AF_UNIX)
  let capacity = MemoryLayout.size(ofValue: address.sun_path) - 1
  let pathBytes = Array(path.utf8)
  guard pathBytes.count <= capacity else {
    close(fd)
    return nil
  }
  withUnsafeMutableBytes(of: &address.sun_path) { raw in
    raw.copyBytes(from: pathBytes)
  }
  let size = socklen_t(MemoryLayout<sockaddr_un>.size)
  let connected = withUnsafePointer(to: &address) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
      Darwin.connect(fd, $0, size)
    }
  }
  guard connected == 0 else {
    close(fd)
    return nil
  }
  var timeout = timeval(tv_sec: 5, tv_usec: 0)
  setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
  return fd
}

private func readReplyLine(from fd: Int32) -> String? {
  var collected = [UInt8]()
  var byte: UInt8 = 0
  while true {
    let count = read(fd, &byte, 1)
    guard count == 1 else { return nil }
    if byte == UInt8(ascii: "\n") {
      return String(decoding: collected, as: UTF8.self)
    }
    collected.append(byte)
  }
}

private func bindSocketFile(_ path: String) throws -> Int32 {
  var address = sockaddr_un()
  address.sun_family = sa_family_t(AF_UNIX)
  let pathBytes = Array(path.utf8)
  #expect(pathBytes.count < MemoryLayout.size(ofValue: address.sun_path))
  withUnsafeMutableBytes(of: &address.sun_path) { raw in
    raw.copyBytes(from: pathBytes)
  }
  let fd = socket(AF_UNIX, SOCK_STREAM, 0)
  guard fd >= 0 else { throw MCPSocketError.posix(operation: "socket", errno: errno) }
  let bound = withUnsafePointer(to: &address) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
      Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
    }
  }
  guard bound == 0 else {
    let code = errno
    close(fd)
    throw MCPSocketError.posix(operation: "bind", errno: code)
  }
  return fd
}

private func expectPingReply(at path: String) throws {
  let fd = try #require(connectClient(path))
  defer { close(fd) }
  let request = #"{"jsonrpc":"2.0","id":7,"method":"ping"}"# + "\n"
  _ = Array(request.utf8).withUnsafeBytes { raw in
    write(fd, raw.baseAddress, raw.count)
  }
  let line = try #require(readReplyLine(from: fd))
  let reply = try JSONDecoder().decode(JSONValue.self, from: Data(line.utf8))
  #expect(reply["id"]?.numberValue == 7)
  #expect(reply["result"] == .object([:]))
}

@Suite
struct MCPSocketServerTests {
  @Test
  func servesASessionOverTheSocket() throws {
    let path = NSTemporaryDirectory() + "mosaic-mcp-\(UUID().uuidString.prefix(8)).sock"
    let server = MCPSocketServer(
      socketPath: path,
      info: MCPServerInfo(name: "Mosaic", version: "0"),
      tools: []
    )
    try server.start()
    defer { server.stop() }

    let fd = try #require(connectClient(path))
    defer { close(fd) }

    let request = #"{"jsonrpc":"2.0","id":7,"method":"ping"}"# + "\n"
    _ = Array(request.utf8).withUnsafeBytes { raw in
      write(fd, raw.baseAddress, raw.count)
    }

    let line = try #require(readReplyLine(from: fd))
    let reply = try JSONDecoder().decode(JSONValue.self, from: Data(line.utf8))
    #expect(reply["id"]?.numberValue == 7)
    #expect(reply["result"] == .object([:]))
  }

  /// A reply bigger than the socket's send buffer must arrive whole.
  ///
  /// Darwin gives the accepted socket the listener's O_NONBLOCK, so a long
  /// reply comes back EAGAIN part-way through; the write loop used to treat
  /// that as a dead peer and stop, leaving a truncated JSON-RPC line on the
  /// wire. `tools/list` crossed that threshold the moment the surface grew,
  /// and every agent saw the connection hang instead of an error.
  @Test
  func deliversARepliesLargerThanTheSocketBuffer() throws {
    let path = NSTemporaryDirectory() + "mosaic-mcp-\(UUID().uuidString.prefix(8)).sock"
    let filler = String(repeating: "x", count: 4_096)
    let tools = (0..<16).map { index in
      MCPTool(
        name: "tool_\(index)",
        description: filler,
        inputSchema: ["type": "object", "properties": [:]]
      ) { _ in .object([:]) }
    }
    let server = MCPSocketServer(
      socketPath: path,
      info: MCPServerInfo(name: "Mosaic", version: "0"),
      tools: tools
    )
    try server.start()
    defer { server.stop() }

    let fd = try #require(connectClient(path))
    defer { close(fd) }

    let request = #"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"# + "\n"
    _ = Array(request.utf8).withUnsafeBytes { raw in
      write(fd, raw.baseAddress, raw.count)
    }

    let line = try #require(readReplyLine(from: fd))
    #expect(line.utf8.count > 64_000, "the reply is well past one buffer's worth")
    let reply = try JSONDecoder().decode(JSONValue.self, from: Data(line.utf8))
    #expect(reply["result"]?["tools"]?.arrayValue?.count == tools.count)
  }

  @Test
  func replacesAStaleSocketFile() throws {
    let path = NSTemporaryDirectory() + "mosaic-mcp-\(UUID().uuidString.prefix(8)).sock"
    let staleFD = try bindSocketFile(path)
    close(staleFD)
    defer { unlink(path) }
    let server = MCPSocketServer(
      socketPath: path,
      info: MCPServerInfo(name: "Mosaic", version: "0"),
      tools: []
    )
    try server.start()
    defer { server.stop() }

    let fd = try #require(connectClient(path))
    close(fd)
  }

  @Test
  func rejectsASecondListenerWithoutDisruptingTheFirst() throws {
    let path = NSTemporaryDirectory() + "mosaic-mcp-\(UUID().uuidString.prefix(8)).sock"
    let first = MCPSocketServer(
      socketPath: path,
      info: MCPServerInfo(name: "Mosaic", version: "0"),
      tools: []
    )
    let second = MCPSocketServer(
      socketPath: path,
      info: MCPServerInfo(name: "Mosaic", version: "0"),
      tools: []
    )
    try first.start()
    defer { first.stop() }
    #expect(throws: MCPSocketError.posix(operation: "bind", errno: EADDRINUSE)) {
      try second.start()
    }
    second.stop()
    try expectPingReply(at: path)
  }

  @Test
  func preservesARegularFileAtTheSocketPath() throws {
    let path = NSTemporaryDirectory() + "mosaic-mcp-\(UUID().uuidString.prefix(8)).sock"
    let contents = Data("not a socket".utf8)
    try contents.write(to: URL(fileURLWithPath: path))
    defer { unlink(path) }
    let server = MCPSocketServer(
      socketPath: path,
      info: MCPServerInfo(name: "Mosaic", version: "0"),
      tools: []
    )
    #expect(throws: MCPSocketError.posix(operation: "bind", errno: EADDRINUSE)) {
      try server.start()
    }
    server.stop()
    #expect(try Data(contentsOf: URL(fileURLWithPath: path)) == contents)
  }

  @Test
  func preservesASymbolicLinkAtTheSocketPath() throws {
    let path = NSTemporaryDirectory() + "mosaic-mcp-\(UUID().uuidString.prefix(8)).sock"
    let target = path + ".target"
    let contents = Data("not a socket".utf8)
    try contents.write(to: URL(fileURLWithPath: target))
    defer { unlink(target) }
    try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: target)
    defer { unlink(path) }
    let server = MCPSocketServer(
      socketPath: path,
      info: MCPServerInfo(name: "Mosaic", version: "0"),
      tools: []
    )
    #expect(throws: MCPSocketError.posix(operation: "bind", errno: EADDRINUSE)) {
      try server.start()
    }
    server.stop()
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: path) == target)
    #expect(try Data(contentsOf: URL(fileURLWithPath: target)) == contents)
  }

  @Test
  func stopPreservesAReplacementListener() throws {
    let path = NSTemporaryDirectory() + "mosaic-mcp-\(UUID().uuidString.prefix(8)).sock"
    let original = MCPSocketServer(
      socketPath: path,
      info: MCPServerInfo(name: "Mosaic", version: "0"),
      tools: []
    )
    let replacement = MCPSocketServer(
      socketPath: path,
      info: MCPServerInfo(name: "Mosaic", version: "0"),
      tools: []
    )
    try original.start()
    defer { original.stop() }
    #expect(unlink(path) == 0)
    try replacement.start()
    defer { replacement.stop() }
    original.stop()
    try expectPingReply(at: path)
  }

  @Test
  func stopPreservesAReplacementRegularFile() throws {
    let path = NSTemporaryDirectory() + "mosaic-mcp-\(UUID().uuidString.prefix(8)).sock"
    let server = MCPSocketServer(
      socketPath: path,
      info: MCPServerInfo(name: "Mosaic", version: "0"),
      tools: []
    )
    try server.start()
    defer { server.stop() }
    #expect(unlink(path) == 0)
    let contents = Data("replacement".utf8)
    try contents.write(to: URL(fileURLWithPath: path))
    defer { unlink(path) }
    server.stop()
    #expect(try Data(contentsOf: URL(fileURLWithPath: path)) == contents)
  }

  @Test
  func keepsTheRestartedListenerReachable() throws {
    let path = NSTemporaryDirectory() + "mosaic-mcp-\(UUID().uuidString.prefix(8)).sock"
    let server = MCPSocketServer(
      socketPath: path,
      info: MCPServerInfo(name: "Mosaic", version: "0"),
      tools: []
    )
    defer { server.stop() }
    for _ in 0..<16 {
      try server.start()
      server.stop()
      try server.start()
      try expectPingReply(at: path)
      server.stop()
    }
  }

  @Test
  func makesTheSocketOwnerOnly() throws {
    let path = NSTemporaryDirectory() + "mosaic-mcp-\(UUID().uuidString.prefix(8)).sock"
    let server = MCPSocketServer(
      socketPath: path,
      info: MCPServerInfo(name: "Mosaic", version: "0"),
      tools: []
    )
    try server.start()
    defer { server.stop() }
    var status = stat()
    #expect(lstat(path, &status) == 0)
    #expect(status.st_mode & 0o777 == 0o600)
  }

  @Test
  func stopRemovesTheSocketFile() throws {
    let path = NSTemporaryDirectory() + "mosaic-mcp-\(UUID().uuidString.prefix(8)).sock"
    let server = MCPSocketServer(
      socketPath: path,
      info: MCPServerInfo(name: "Mosaic", version: "0"),
      tools: []
    )
    try server.start()
    #expect(FileManager.default.fileExists(atPath: path))
    server.stop()
    #expect(!FileManager.default.fileExists(atPath: path))
  }
}
