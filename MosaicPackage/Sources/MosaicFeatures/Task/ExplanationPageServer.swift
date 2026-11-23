import Foundation
import MosaicCore
import Network

final class ExplanationPageServer: @unchecked Sendable {
  private let lock = NSLock()
  private let queue = DispatchQueue(label: "mosaic.explanation-pages")
  private let directory: URL
  private var pages: [UUID: Data] = [:]
  private var listener: NWListener?
  private var port: UInt16?
  private var starting = false
  private var generation = 0
  private var waiters: [CheckedContinuation<UInt16, Error>] = []

  init(directory: URL? = nil) {
    if let directory {
      self.directory = directory
    } else if let support = try? MosaicSupport.directory() {
      self.directory = support.appendingPathComponent("Explanations", isDirectory: true)
    } else {
      self.directory = URL(fileURLWithPath: MosaicSupport.path(of: "Explanations"), isDirectory: true)
    }
  }

  deinit { stop() }

  func publish(id: UUID, html: String) async throws -> URL {
    try createDirectory()
    let data = Data(html.utf8)
    remember(id, data)
    try? writeHTML(id, data)
    let bound = try await ensureListening()
    return try Self.pageURL(port: bound, id: id)
  }

  func restore() async throws {
    try createDirectory()
    loadFromDisk()
    if hasPages() || readSavedPort() != nil {
      _ = try await ensureListening()
    }
  }

  func stop() {
    let pending = takeWaitersForStop()
    pending.forEach { $0.resume(throwing: CancellationError()) }
  }

  func remove(id: UUID) {
    lock.lock()
    pages.removeValue(forKey: id)
    lock.unlock()
    let url = directory.appendingPathComponent(id.uuidString.lowercased()).appendingPathExtension("html")
    try? FileManager.default.removeItem(at: url)
  }

  private func ensureListening() async throws -> UInt16 {
    try await withCheckedThrowingContinuation { continuation in
      switch decide(continuation) {
      case let .ready(port):
        continuation.resume(returning: port)
      case .wait:
        break
      case let .start(generation):
        beginListen(preferred: readSavedPort(), attempt: 0, generation: generation)
      }
    }
  }

  private enum ListenDecision {
    case ready(UInt16)
    case wait
    case start(Int)
  }

  private func decide(_ continuation: CheckedContinuation<UInt16, Error>) -> ListenDecision {
    lock.lock()
    defer { lock.unlock() }
    if let port { return .ready(port) }
    waiters.append(continuation)
    if starting { return .wait }
    starting = true
    generation += 1
    return .start(generation)
  }

  private func beginListen(preferred: UInt16?, attempt: Int, generation: Int) {
    guard isStarting(generation) else { return }
    let listener: NWListener
    do {
      listener = try makeListener(port: preferred)
    } catch {
      failOrRetry(preferred: preferred, attempt: attempt, generation: generation)
      return
    }
    retain(listener)
    listener.newConnectionHandler = { [weak self] connection in
      self?.serve(connection)
    }
    listener.stateUpdateHandler = { [weak self] state in
      guard let self else { return }
      switch state {
      case .ready:
        guard self.isStarting(generation) else { return }
        guard let raw = listener.port?.rawValue, raw != 0 else {
          self.abandon(listener)
          self.failOrRetry(preferred: preferred, attempt: attempt, generation: generation)
          return
        }
        self.finishStart(port: raw, generation: generation)
      case .failed:
        if self.isStarting(generation) {
          self.abandon(listener)
          self.failOrRetry(preferred: preferred, attempt: attempt, generation: generation)
        } else {
          self.handleRuntimeFailure(listener, generation: generation)
        }
      case .cancelled:
        if !self.isStarting(generation) {
          self.handleRuntimeFailure(listener, generation: generation)
        }
      default:
        break
      }
    }
    listener.start(queue: queue)
  }

  private func failOrRetry(preferred: UInt16?, attempt: Int, generation: Int) {
    guard isStarting(generation) else { return }
    if preferred != nil, attempt < 20 {
      queue.asyncAfter(deadline: .now() + .milliseconds(50)) { [weak self] in
        self?.beginListen(preferred: preferred, attempt: attempt + 1, generation: generation)
      }
      return
    }
    if preferred != nil {
      beginListen(preferred: nil, attempt: 0, generation: generation)
      return
    }
    finishStart(port: nil, generation: generation)
  }

  private func finishStart(port ready: UInt16?, generation: Int) {
    lock.lock()
    guard starting, self.generation == generation else {
      lock.unlock()
      return
    }
    starting = false
    let pending = waiters
    waiters.removeAll()
    if let ready {
      port = ready
      lock.unlock()
      writeSavedPort(ready)
      pending.forEach { $0.resume(returning: ready) }
    } else {
      listener?.cancel()
      listener = nil
      port = nil
      lock.unlock()
      pending.forEach { $0.resume(throwing: ExplanationChartError.pageUnavailable) }
    }
  }

  private func takeWaitersForStop() -> [CheckedContinuation<UInt16, Error>] {
    lock.lock()
    generation += 1
    starting = false
    let pending = waiters
    waiters.removeAll()
    let active = listener
    listener = nil
    port = nil
    lock.unlock()
    active?.cancel()
    return pending
  }

  private func isStarting(_ generation: Int) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    return starting && self.generation == generation
  }

  private func handleRuntimeFailure(_ failed: NWListener, generation: Int) {
    lock.lock()
    guard !starting, self.generation == generation, self.listener === failed else {
      lock.unlock()
      return
    }
    self.generation += 1
    self.listener = nil
    self.port = nil
    lock.unlock()
    failed.stateUpdateHandler = nil
    failed.newConnectionHandler = nil
    failed.cancel()
  }

  private func retain(_ listener: NWListener) {
    lock.lock()
    let previous = self.listener
    self.listener = listener
    lock.unlock()
    if let previous, previous !== listener {
      previous.cancel()
    }
  }

  private func abandon(_ listener: NWListener) {
    listener.stateUpdateHandler = nil
    listener.newConnectionHandler = nil
    listener.cancel()
    lock.lock()
    if self.listener === listener { self.listener = nil }
    lock.unlock()
  }

  private func makeListener(port: UInt16?) throws -> NWListener {
    let parameters = NWParameters.tcp
    parameters.allowLocalEndpointReuse = true
    if let port, let endpointPort = NWEndpoint.Port(rawValue: port) {
      parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: endpointPort)
    } else {
      parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
    }
    return try NWListener(using: parameters)
  }

  private final class RequestTimeout: @unchecked Sendable {
    private let item: DispatchWorkItem

    init(queue: DispatchQueue, after seconds: Int, action: @escaping @Sendable () -> Void) {
      let work = DispatchWorkItem(block: action)
      self.item = work
      queue.asyncAfter(deadline: .now() + .seconds(seconds), execute: work)
    }

    func cancel() {
      item.cancel()
    }
  }

  private func serve(_ connection: NWConnection) {
    let timeout = RequestTimeout(queue: queue, after: 5) { [weak connection] in
      connection?.cancel()
    }
    connection.stateUpdateHandler = { [weak self] state in
      guard let self else {
        timeout.cancel()
        return
      }
      switch state {
      case .ready:
        connection.stateUpdateHandler = nil
        self.receive(connection, buffer: Data(), timeout: timeout)
      case .failed, .cancelled:
        timeout.cancel()
        connection.cancel()
      default:
        break
      }
    }
    connection.start(queue: queue)
  }

  private func receive(_ connection: NWConnection, buffer: Data, timeout: RequestTimeout) {
    if buffer.range(of: Self.headerEnd) != nil || buffer.count >= Self.maxRequestBytes {
      respond(connection, request: buffer, timeout: timeout)
      return
    }
    let remaining = Self.maxRequestBytes - buffer.count
    connection.receive(minimumIncompleteLength: 1, maximumLength: remaining) { [weak self] data, _, isComplete, error in
      guard let self else {
        timeout.cancel()
        connection.cancel()
        return
      }
      var next = buffer
      if let data { next.append(data) }
      if error != nil, next.isEmpty {
        timeout.cancel()
        connection.cancel()
        return
      }
      if next.range(of: Self.headerEnd) != nil || next.count >= Self.maxRequestBytes || isComplete {
        self.respond(connection, request: next, timeout: timeout)
        return
      }
      let pending = next
      self.queue.async { [weak self] in
        self?.receive(connection, buffer: pending, timeout: timeout)
      }
    }
  }

  private func respond(_ connection: NWConnection, request: Data, timeout: RequestTimeout) {
    timeout.cancel()
    let response = httpResponse(for: request)
    connection.send(content: response, completion: .contentProcessed { _ in
      connection.cancel()
    })
  }

  private func httpResponse(for request: Data) -> Data {
    guard let header = request.range(of: Self.headerEnd) else { return Self.badRequest }
    let head = request.subdata(in: request.startIndex..<header.lowerBound)
    guard let text = String(data: head, encoding: .utf8),
      let line = text.split(separator: "\r\n", maxSplits: 1, omittingEmptySubsequences: false).first
    else { return Self.badRequest }
    let parts = line.split(separator: " ", omittingEmptySubsequences: true)
    guard parts.count >= 2 else { return Self.badRequest }
    let method = String(parts[0])
    let target = String(parts[1])
    if target.contains("?") || target.contains("#") { return Self.notFound }
    let prefix = "/charts/"
    guard target.hasPrefix(prefix) else { return Self.notFound }
    let name = String(target.dropFirst(prefix.count))
    guard let id = UUID(uuidString: name), name == id.uuidString.lowercased() else { return Self.notFound }
    if method != "GET" { return Self.methodNotAllowed }
    guard let page = page(id) else { return Self.notFound }
    return Self.http(status: "200 OK", body: page, type: "text/html; charset=utf-8")
  }

  private func page(_ id: UUID) -> Data? {
    lock.lock()
    defer { lock.unlock() }
    return pages[id]
  }

  private func remember(_ id: UUID, _ data: Data) {
    lock.lock()
    pages[id] = data
    lock.unlock()
  }

  private func hasPages() -> Bool {
    lock.lock()
    defer { lock.unlock() }
    return !pages.isEmpty
  }

  private func createDirectory() throws {
    do {
      try FileManager.default.createDirectory(
        at: directory,
        withIntermediateDirectories: true,
        attributes: [.posixPermissions: 0o700]
      )
      try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    } catch {
      throw ExplanationChartError.pageUnavailable
    }
  }

  private func writeHTML(_ id: UUID, _ data: Data) throws {
    let url = directory.appendingPathComponent(id.uuidString.lowercased()).appendingPathExtension("html")
    try data.write(to: url, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
  }

  private func loadFromDisk() {
    guard let files = try? FileManager.default.contentsOfDirectory(
      at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
    ) else { return }
    var loaded: [UUID: Data] = [:]
    for file in files where file.pathExtension == "html" {
      let name = file.deletingPathExtension().lastPathComponent
      guard let id = UUID(uuidString: name), name == id.uuidString.lowercased() else { continue }
      guard let data = try? Data(contentsOf: file) else { continue }
      loaded[id] = data
    }
    lock.lock()
    for (id, data) in loaded where pages[id] == nil {
      pages[id] = data
    }
    lock.unlock()
  }

  private func readSavedPort() -> UInt16? {
    let url = directory.appendingPathComponent("port")
    guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
    guard let value = UInt16(text.trimmingCharacters(in: .whitespacesAndNewlines)), value != 0 else {
      return nil
    }
    return value
  }

  private func writeSavedPort(_ value: UInt16) {
    let url = directory.appendingPathComponent("port")
    try? Data(String(value).utf8).write(to: url, options: .atomic)
    try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
  }

  private static let maxRequestBytes = 32_768
  private static let headerEnd = Data("\r\n\r\n".utf8)
  private static let badRequest = http(status: "400 Bad Request", body: Data("Bad request\n".utf8), type: "text/plain; charset=utf-8")
  private static let notFound = http(status: "404 Not Found", body: Data("Not found\n".utf8), type: "text/plain; charset=utf-8")
  private static let methodNotAllowed = http(
    status: "405 Method Not Allowed", body: Data("Method not allowed\n".utf8), type: "text/plain; charset=utf-8"
  )

  private static func http(status: String, body: Data, type: String) -> Data {
    var data = Data(
      "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\nCache-Control: no-store\r\nConnection: close\r\nX-Content-Type-Options: nosniff\r\nContent-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'\r\n\r\n"
        .utf8)
    data.append(body)
    return data
  }

  private static func pageURL(port: UInt16, id: UUID) throws -> URL {
    guard let url = URL(string: "http://127.0.0.1:\(port)/charts/\(id.uuidString.lowercased())") else {
      throw ExplanationChartError.pageUnavailable
    }
    return url
  }
}
