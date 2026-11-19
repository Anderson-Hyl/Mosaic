import Darwin
import Foundation
import Testing

@testable import MosaicControl

/// The control socket is a one-shot JSON line. These tests hit the real
/// Unix listener so Darwin's inherited `O_NONBLOCK` cannot silently
/// turn an empty first read into a closed connection.
struct ControlServerTests {
  @Test func pingRepliesOnTheSocket() async throws {
    try await withServer { path in
      let reply = try await roundTrip(path: path, request: #"{"command":"ping"}"#, delay: 0)
      #expect(reply["ok"] as? Bool == true)
      #expect(reply["app"] as? String == "Mosaic")
    }
  }

  /// `Scripts/tour` identifies the socket peer after `connect` and before
  /// `send`. The listen source used to accept, hit `EAGAIN`, and close.
  @Test func pingSurvivesAGapBetweenConnectAndSend() async throws {
    try await withServer { path in
      let reply = try await roundTrip(path: path, request: #"{"command":"ping"}"#, delay: 0.08)
      #expect(reply["ok"] as? Bool == true)
      let commands = reply["commands"] as? [String] ?? []
      #expect(commands.contains("ping"))
    }
  }

  /// Terminal shells must not inherit the control listener (see
  /// `SocketCloseOnExecTests` in MosaicMCPTests).
  @Test func listenerIsCloseOnExec() async throws {
    try await withServer { path in
      let listeners = (0..<Int32(getdtablesize())).filter { fd in
        var address = sockaddr_un()
        var length = socklen_t(MemoryLayout<sockaddr_un>.size)
        let ok = withUnsafeMutablePointer(to: &address) {
          $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(fd, $0, &length) }
        }
        guard ok == 0, address.sun_family == sa_family_t(AF_UNIX) else { return false }
        return withUnsafeBytes(of: address.sun_path) { raw in
          String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        } == path
      }
      #expect(!listeners.isEmpty)
      for fd in listeners { #expect(fcntl(fd, F_GETFD) & FD_CLOEXEC != 0) }
    }
  }

  private func withServer(_ body: (String) async throws -> Void) async throws {
    let path = NSTemporaryDirectory() + "mosaic-control-\(UUID().uuidString.prefix(8)).sock"
    let server = ControlServer(path: path)
    server.start()
    defer { server.stop() }
    try await body(path)
  }

  private func roundTrip(
    path: String,
    request: String,
    delay: TimeInterval
  ) async throws -> [String: Any] {
    let line = try await Task.detached {
      try clientRoundTrip(path: path, request: request, delay: delay)
    }.value
    let object = try JSONSerialization.jsonObject(with: Data(line.utf8))
    guard let reply = object as? [String: Any] else { throw ClientFailure.badReply }
    return reply
  }
}

private enum ClientFailure: Error {
  case connectFailed
  case writeFailed
  case noReply
  case badReply
}

private func clientRoundTrip(
  path: String,
  request: String,
  delay: TimeInterval
) throws -> String {
  let fd = try connectClient(path)
  defer { close(fd) }
  if delay > 0 {
    Thread.sleep(forTimeInterval: delay)
  }
  var payload = Array(request.utf8)
  payload.append(UInt8(ascii: "\n"))
  let written = payload.withUnsafeBytes { raw in
    Darwin.write(fd, raw.baseAddress, raw.count)
  }
  guard written == payload.count else { throw ClientFailure.writeFailed }
  guard let line = readReplyLine(from: fd) else { throw ClientFailure.noReply }
  return line
}

private func connectClient(_ path: String) throws -> Int32 {
  let deadline = Date().addingTimeInterval(1)
  var lastError = ClientFailure.connectFailed
  while Date() < deadline {
    do {
      return try connectOnce(path)
    } catch let error as ClientFailure {
      lastError = error
      Thread.sleep(forTimeInterval: 0.01)
    }
  }
  throw lastError
}

private func connectOnce(_ path: String) throws -> Int32 {
  let fd = socket(AF_UNIX, SOCK_STREAM, 0)
  guard fd >= 0 else { throw ClientFailure.connectFailed }
  var address = sockaddr_un()
  address.sun_family = sa_family_t(AF_UNIX)
  let capacity = MemoryLayout.size(ofValue: address.sun_path) - 1
  let pathBytes = Array(path.utf8)
  guard pathBytes.count <= capacity else {
    close(fd)
    throw ClientFailure.connectFailed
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
    throw ClientFailure.connectFailed
  }
  var timeout = timeval(tv_sec: 2, tv_usec: 0)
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
