import Foundation
import Darwin
import MosaicMCP

struct ACPFailure: Error, LocalizedError, Sendable {
  let message: String
  var code: Int? = nil
  var errorDescription: String? { message }
}

/// One owned stdio connection. IDs, EOF, cancellation and deadlines are
/// handled here, independently of any provider or task workflow.
actor ACPConnection {
  typealias Handler = @Sendable (String, JSONValue, Bool) async throws -> JSONValue
  private let process = Process()
  private let input = Pipe()
  private let output = Pipe()
  private let errors = Pipe()
  private var pending: [Int: CheckedContinuation<JSONValue, Error>] = [:]
  private var deadlines: [Int: Task<Void, Never>] = [:]
  private var nextID = 0
  private var buffer = Data()
  private var closed = false
  private var started = false
  private var reader: Task<Void, Never>?
  private var handler: Handler?
  private(set) var diagnostic = ""
  private static let maximumFrame = 4 * 1024 * 1024

  func start(executable: String, arguments: [String], directory: String,
    environment: [String: String], handler: @escaping Handler) throws {
    guard !started, !closed else { throw ACPFailure(message: "连接已经启动或关闭。") }
    started = true
    self.handler = handler
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    process.currentDirectoryURL = URL(fileURLWithPath: directory)
    process.environment = environment
    process.standardInput = input
    process.standardOutput = output
    process.standardError = errors
    let descriptor = input.fileHandleForWriting.fileDescriptor
    _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
    _ = fcntl(descriptor, F_SETNOSIGPIPE, 1)
    // One stream consumer preserves wire order, including the last reply
    // before EOF. A Process termination callback can race that last reply.
    let (stream, continuation) = AsyncStream<(Bool, Data)>.makeStream()
    output.fileHandleForReading.readabilityHandler = { handle in
      let data = handle.availableData
      continuation.yield((false, data))
      if data.isEmpty { handle.readabilityHandler = nil; continuation.finish() }
    }
    errors.fileHandleForReading.readabilityHandler = { handle in
      let data = handle.availableData
      if data.isEmpty { handle.readabilityHandler = nil }
      else { continuation.yield((true, data)) }
    }
    reader = Task { [weak self] in
      for await (isError, data) in stream {
        guard let self else { return }
        if isError { await self.appendDiagnostic(data) }
        else if data.isEmpty { await self.finish("Agent 连接已关闭。") }
        else { await self.receive(data) }
      }
    }
    do { try process.run() }
    catch { finish("无法启动 Agent：\(error.localizedDescription)"); throw error }
  }

  func request(_ method: String, _ params: JSONValue, timeout: TimeInterval = 30) async throws -> JSONValue {
    guard started, !closed else { throw ACPFailure(message: "Agent 尚未连接。") }
    try Task.checkCancellation()
    nextID += 1
    let id = nextID
    return try await withTaskCancellationHandler {
      try await withCheckedThrowingContinuation { continuation in
        pending[id] = continuation
        deadlines[id] = Task { [weak self] in
          do { try await Task.sleep(for: .seconds(timeout)) } catch { return }
          await self?.failRequest(id, "Agent 未在限定时间内响应 \(method)。")
        }
        do { try send(["jsonrpc": "2.0", "id": .number(Double(id)), "method": .string(method), "params": params]) }
        catch { failRequest(id, error.localizedDescription) }
      }
    } onCancel: {
      Task { await self.failRequest(id, "请求已取消。") }
    }
  }

  func notify(_ method: String, _ params: JSONValue) throws {
    guard !closed else { throw ACPFailure(message: "Agent 连接已关闭。") }
    try send(["jsonrpc": "2.0", "method": .string(method), "params": params])
  }

  func close() {
    finish("会话已关闭。")
    if process.isRunning { process.terminate() }
  }

  private func send(_ value: JSONValue) throws {
    let data = Data((value.encodedString() + "\n").utf8)
    guard data.count <= Self.maximumFrame else { throw ACPFailure(message: "协议消息过大。") }
    // A peer that stops reading must not trap this actor in a pipe write and
    // prevent cancellation/close from ever being handled.
    let descriptor = input.fileHandleForWriting.fileDescriptor
    let deadline = Date().addingTimeInterval(2)
    try data.withUnsafeBytes { bytes in
      var offset = 0
      while offset < bytes.count {
        let count = Darwin.write(descriptor, bytes.baseAddress!.advanced(by: offset), bytes.count - offset)
        if count > 0 { offset += count; continue }
        if count < 0, errno == EINTR { continue }
        if count < 0, errno == EAGAIN, Date() < deadline {
          var ready = pollfd(fd: descriptor, events: Int16(POLLOUT), revents: 0)
          _ = poll(&ready, 1, 50)
          continue
        }
        throw ACPFailure(message: "Agent 输入通道无响应，消息未能完整发送。")
      }
    }
  }

  private func appendDiagnostic(_ data: Data) {
    diagnostic = String((diagnostic + String(decoding: data, as: UTF8.self)).suffix(4000))
  }

  private func receive(_ data: Data) async {
    guard !closed else { return }
    buffer.append(data)
    while let newline = buffer.firstIndex(of: 10) {
      let line = buffer.prefix(upTo: newline)
      buffer.removeSubrange(...newline)
      guard line.count <= Self.maximumFrame,
        let message = try? JSONDecoder().decode(JSONValue.self, from: line),
        message["jsonrpc"]?.stringValue == "2.0" else {
        finish("Agent 返回了无效的 ACP 消息。")
        if process.isRunning { process.terminate() }
        return
      }
      if let method = message["method"]?.stringValue {
        let params = message["params"] ?? [:]
        if let id = message["id"] {
          // Permission handlers may await user input. Do not block replies
          // or cancellation notifications behind that input.
          Task { [weak self, handler] in
            do {
              let result = try await handler?(method, params, true) ?? [:]
              try await self?.respond(id, result: result)
            } catch {
              try? await self?.respond(id, error: error.localizedDescription)
            }
          }
        } else { _ = try? await handler?(method, params, false) }
      } else if let value = message["id"]?.numberValue, let id = Int(exactly: value),
        let continuation = pending.removeValue(forKey: id) {
        deadlines.removeValue(forKey: id)?.cancel()
        if let error = message["error"] {
          continuation.resume(throwing: ACPFailure(message: error["message"]?.stringValue ?? "Agent 拒绝了请求。",
            code: error["code"]?.numberValue.flatMap(Int.init(exactly:))))
        } else if let result = message["result"] { continuation.resume(returning: result) }
        else { continuation.resume(throwing: ACPFailure(message: "Agent 响应缺少结果。")) }
      }
    }
    if buffer.count > Self.maximumFrame {
      finish("Agent 返回的协议消息过大。")
      if process.isRunning { process.terminate() }
    }
  }

  private func respond(_ id: JSONValue, result: JSONValue) throws {
    guard !closed else { return }
    try send(["jsonrpc": "2.0", "id": id, "result": result])
  }
  private func respond(_ id: JSONValue, error: String) throws {
    guard !closed else { return }
    try send(["jsonrpc": "2.0", "id": id, "error": ["code": -32601, "message": .string(error)]])
  }
  private func failRequest(_ id: Int, _ message: String) {
    deadlines.removeValue(forKey: id)?.cancel()
    pending.removeValue(forKey: id)?.resume(throwing: ACPFailure(message: message))
  }
  private func finish(_ reason: String) {
    guard !closed else { return }
    closed = true
    output.fileHandleForReading.readabilityHandler = nil
    errors.fileHandleForReading.readabilityHandler = nil
    try? input.fileHandleForWriting.close()
    for id in Array(pending.keys) { failRequest(id, reason) }
    reader?.cancel()
    let handler = handler
    Task { _ = try? await handler?("mosaic/connectionClosed", ["reason": .string(reason)], false) }
  }
}
