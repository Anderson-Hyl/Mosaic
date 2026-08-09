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

  @Test
  func replacesAStaleSocketFile() throws {
    let path = NSTemporaryDirectory() + "mosaic-mcp-\(UUID().uuidString.prefix(8)).sock"
    // A crashed app leaves its socket file behind; the next start must not
    // trip over it.
    FileManager.default.createFile(atPath: path, contents: nil)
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
