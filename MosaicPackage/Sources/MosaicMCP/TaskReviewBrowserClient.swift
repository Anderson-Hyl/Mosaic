import Darwin
import Foundation
import MosaicCore

public enum TaskReviewBrowserClientError: Error, Equatable, LocalizedError, Sendable {
  case usage
  case missingEnvironment(String)
  case invalidReviewID
  case invalidReviewURL
  case invalidSocketPath
  case connectionFailed
  case connectionClosed
  case transportFailed
  case invalidResponse
  case rpcRejected
  case reviewRejected

  public var errorDescription: String? {
    switch self {
    case .usage:
      "Expected exactly one Plannotator review URL."
    case let .missingEnvironment(name):
      "Missing required environment variable: \(name)."
    case .invalidReviewID:
      "The task review identifier is invalid."
    case .invalidReviewURL:
      "The review URL must use HTTP on loopback with an explicit port."
    case .invalidSocketPath:
      "The Mosaic MCP socket path is invalid."
    case .connectionFailed:
      "Could not connect to the task's Mosaic MCP socket."
    case .connectionClosed:
      "Mosaic closed the task review connection."
    case .transportFailed:
      "The task review connection failed."
    case .invalidResponse:
      "Mosaic returned an invalid task review response."
    case .rpcRejected:
      "Mosaic rejected the task review request."
    case .reviewRejected:
      "Mosaic could not open this task review."
    }
  }
}

public struct TaskReviewBrowserClient: Sendable {
  private let socketPath: String
  private let capability: String
  private let reviewID: UUID
  private let reviewURL: PlannotatorReviewURL

  public init(arguments: [String], environment: [String: String]) throws {
    guard arguments.count == 1 else { throw TaskReviewBrowserClientError.usage }
    func required(_ name: String) throws -> String {
      guard let value = environment[name], !value.isEmpty else {
        throw TaskReviewBrowserClientError.missingEnvironment(name)
      }
      return value
    }
    let socketPath = try required(MCPEndpoint.environmentVariable)
    guard !socketPath.utf8.contains(0),
      socketPath.utf8.count < MemoryLayout.size(ofValue: sockaddr_un().sun_path)
    else { throw TaskReviewBrowserClientError.invalidSocketPath }
    let capability = try required(TaskReviewRoute.capabilityEnvironment)
    guard let reviewID = UUID(uuidString: try required(TaskReviewRoute.launchEnvironment)) else {
      throw TaskReviewBrowserClientError.invalidReviewID
    }
    guard let reviewURL = PlannotatorReviewURL(arguments[0]) else {
      throw TaskReviewBrowserClientError.invalidReviewURL
    }
    self.socketPath = socketPath
    self.capability = capability
    self.reviewID = reviewID
    self.reviewURL = reviewURL
  }

  public func openReview() throws {
    var connection = try TaskReviewBrowserSocket(path: socketPath)
    defer { connection.close() }
    let initialized = try connection.request(
      id: 1,
      method: "initialize",
      params: [
        "protocolVersion": .string(MCPSession.fallbackProtocolVersion),
        "capabilities": [:],
        "clientInfo": ["name": "mosaic-plannotator-browser", "version": "1"],
      ]
    )
    guard initialized["protocolVersion"]?.stringValue == MCPSession.fallbackProtocolVersion,
      initialized["capabilities"]?["tools"]?.objectValue != nil
    else { throw TaskReviewBrowserClientError.invalidResponse }
    try connection.send(["jsonrpc": "2.0", "method": "notifications/initialized"])
    let result = try connection.request(
      id: 2,
      method: "tools/call",
      params: [
        "name": .string(TaskReviewRoute.toolName),
        "arguments": [
          "capability": .string(capability),
          "review_id": .string(reviewID.uuidString),
          "url": .string(reviewURL.rawValue),
        ],
      ]
    )
    guard result.objectValue != nil else { throw TaskReviewBrowserClientError.invalidResponse }
    if let errorFlag = result["isError"] {
      guard let isError = errorFlag.boolValue else {
        throw TaskReviewBrowserClientError.invalidResponse
      }
      if isError { throw TaskReviewBrowserClientError.reviewRejected }
    }
    guard result["content"]?.arrayValue != nil else {
      throw TaskReviewBrowserClientError.invalidResponse
    }
  }
}

private struct TaskReviewBrowserSocket {
  private let fd: Int32
  private var buffer = Data()

  init(path: String) throws {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw TaskReviewBrowserClientError.connectionFailed }
    var connected = false
    defer { if !connected { Darwin.close(fd) } }
    // A review page's helper may start children; they must not hold this.
    guard fcntl(fd, F_SETFD, FD_CLOEXEC) == 0 else { throw TaskReviewBrowserClientError.connectionFailed }
    var one: Int32 = 1
    var timeout = timeval(tv_sec: 5, tv_usec: 0)
    guard setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size)) == 0,
      setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0,
      setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0
    else { throw TaskReviewBrowserClientError.transportFailed }
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of: &address.sun_path) { raw in
      raw.copyBytes(from: path.utf8)
    }
    let status = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
      }
    }
    guard status == 0 else { throw TaskReviewBrowserClientError.connectionFailed }
    self.fd = fd
    connected = true
  }

  func close() {
    Darwin.close(fd)
  }

  func send(_ message: JSONValue) throws {
    let bytes = Array((message.encodedString() + "\n").utf8)
    var offset = 0
    while offset < bytes.count {
      let written = bytes[offset...].withUnsafeBytes { raw in
        Darwin.write(fd, raw.baseAddress, raw.count)
      }
      if written < 0, errno == EINTR { continue }
      guard written > 0 else { throw TaskReviewBrowserClientError.transportFailed }
      offset += written
    }
  }

  mutating func request(id: Int, method: String, params: JSONValue) throws -> JSONValue {
    try send([
      "jsonrpc": "2.0", "id": .number(Double(id)), "method": .string(method), "params": params,
    ])
    let response = try readResponse()
    guard response["jsonrpc"] == .string("2.0"), response["id"] == .number(Double(id)) else {
      throw TaskReviewBrowserClientError.invalidResponse
    }
    guard response["error"] == nil else { throw TaskReviewBrowserClientError.rpcRejected }
    guard let result = response["result"] else {
      throw TaskReviewBrowserClientError.invalidResponse
    }
    return result
  }

  private mutating func readResponse() throws -> JSONValue {
    while true {
      if let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
        let data = Data(buffer[buffer.startIndex..<newline])
        buffer.removeSubrange(buffer.startIndex...newline)
        guard let response = try? JSONDecoder().decode(JSONValue.self, from: data) else {
          throw TaskReviewBrowserClientError.invalidResponse
        }
        return response
      }
      var chunk = [UInt8](repeating: 0, count: 4_096)
      let count = Darwin.read(fd, &chunk, chunk.count)
      if count < 0, errno == EINTR { continue }
      guard count != 0 else { throw TaskReviewBrowserClientError.connectionClosed }
      guard count > 0 else { throw TaskReviewBrowserClientError.transportFailed }
      buffer.append(contentsOf: chunk[..<count])
    }
  }
}
