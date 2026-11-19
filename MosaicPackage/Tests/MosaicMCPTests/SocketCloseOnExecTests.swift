import Darwin
import Foundation
import Testing

@testable import MosaicMCP

/// Terminal tiles fork shells from the app. A listener or accepted client
/// without close-on-exec is inherited by every child, and a daemon that
/// outlives the app keeps `mcp.sock` answering so the next launch cannot
/// start its server.
struct SocketCloseOnExecTests {
  @Test func mcpListenerAndAcceptedClientAreCloseOnExec() async throws {
    let path = NSTemporaryDirectory() + "mosaic-cloexec-\(UUID().uuidString.prefix(8)).sock"
    let server = MCPSocketServer(socketPath: path, info: MCPServerInfo(name: "Mosaic", version: "0"), tools: [])
    try server.start()
    defer { server.stop() }
    let client = socket(AF_UNIX, SOCK_STREAM, 0)
    defer { close(client) }
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(path.utf8)) }
    let connected = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        connect(client, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
      }
    }
    #expect(connected == 0)
    var server_side: [Int32] = []
    for _ in 0..<50 {
      server_side = descriptors(boundTo: path)
      if server_side.count >= 2 { break }
      try await Task.sleep(for: .milliseconds(20))
    }
    #expect(server_side.count >= 2, "listener and accepted client")
    for fd in server_side {
      #expect(fcntl(fd, F_GETFD) & FD_CLOEXEC != 0, "fd \(fd)")
    }
  }
}

/// This process's Unix sockets whose local name is `path`: the listener and
/// every client it accepted.
func descriptors(boundTo path: String) -> [Int32] {
  (0..<Int32(getdtablesize())).filter { fd in
    var address = sockaddr_un()
    var length = socklen_t(MemoryLayout<sockaddr_un>.size)
    let ok = withUnsafeMutablePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
    }
    guard ok == 0, address.sun_family == sa_family_t(AF_UNIX) else { return false }
    let name = withUnsafeBytes(of: address.sun_path) { raw in
      String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
    }
    return name == path
  }
}
