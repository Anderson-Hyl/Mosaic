import Darwin
import Foundation

public enum MCPSocketError: Error, Equatable {
  case posix(operation: String, errno: Int32)
  case pathTooLong(String)
}

/// Listens on a Unix-domain socket and speaks MCP over newline-delimited
/// JSON-RPC, one `MCPSession` per connection.
///
/// The canvas has a single writer — the app — so the MCP server lives inside
/// the app process; external agents reach it through the `mosaic-mcp` stdio
/// shim rather than through a shared database.
public final class MCPSocketServer: @unchecked Sendable {
  private let socketPath: String
  private let info: MCPServerInfo
  private let tools: [MCPTool]
  /// Guards listener and connection state; every source handler runs here.
  private let queue = DispatchQueue(label: "com.stareraadaspace.mosaic.mcp")
  private var listener: DispatchSourceRead?
  private var socketIdentity: SocketFileIdentity?
  private var connections: [Int32: Connection] = [:]

  public init(socketPath: String, info: MCPServerInfo, tools: [MCPTool]) {
    self.socketPath = socketPath
    self.info = info
    self.tools = tools
  }

  public func start() throws {
    try queue.sync {
      guard listener == nil else { return }
      var address = sockaddr_un()
      address.sun_family = sa_family_t(AF_UNIX)
      let capacity = MemoryLayout.size(ofValue: address.sun_path) - 1
      let pathBytes = Array(socketPath.utf8)
      guard pathBytes.count <= capacity else {
        throw MCPSocketError.pathTooLong(socketPath)
      }
      withUnsafeMutableBytes(of: &address.sun_path) { raw in
        raw.copyBytes(from: pathBytes)
      }

      let fd = socket(AF_UNIX, SOCK_STREAM, 0)
      guard fd >= 0 else { throw MCPSocketError.posix(operation: "socket", errno: errno) }
      // Terminal tiles fork shells from this process. Without close-on-exec
      // every child (and any daemon it leaves behind) holds the listener, and
      // the next launch sees a live socket and cannot start.
      guard fcntl(fd, F_SETFD, FD_CLOEXEC) == 0 else {
        let code = errno
        close(fd)
        throw MCPSocketError.posix(operation: "fcntl", errno: code)
      }
      var identity: SocketFileIdentity?
      var started = false
      defer {
        if !started {
          identity?.remove(at: socketPath)
          close(fd)
        }
      }

      let size = socklen_t(MemoryLayout<sockaddr_un>.size)
      func bindSocket() -> Int32 {
        withUnsafePointer(to: &address) {
          $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            Darwin.bind(fd, $0, size)
          }
        }
      }
      var bound = bindSocket()
      if bound != 0, errno == EADDRINUSE {
        try removeStaleSocket(address: &address)
        bound = bindSocket()
      }
      guard bound == 0 else {
        throw MCPSocketError.posix(operation: "bind", errno: errno)
      }
      guard let boundIdentity = SocketFileIdentity(at: socketPath) else {
        throw MCPSocketError.posix(operation: "bind", errno: EADDRINUSE)
      }
      identity = boundIdentity
      // The socket accepts semantic commands from any process that can open
      // it; keep it owner-only, like a private file.
      guard chmod(socketPath, 0o600) == 0 else {
        throw MCPSocketError.posix(operation: "chmod", errno: errno)
      }
      guard Darwin.listen(fd, 8) == 0 else {
        throw MCPSocketError.posix(operation: "listen", errno: errno)
      }
      _ = fcntl(fd, F_SETFL, O_NONBLOCK)

      let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
      source.setEventHandler { [weak self] in
        self?.acceptPending(listenerFD: fd)
      }
      source.setCancelHandler {
        close(fd)
      }
      source.resume()
      listener = source
      socketIdentity = boundIdentity
      started = true
    }
  }

  public func stop() {
    queue.sync {
      listener?.cancel()
      listener = nil
      // Unlink synchronously; an old source's delayed cancellation must not
      // remove a listener created by an immediate restart.
      socketIdentity?.remove(at: socketPath)
      socketIdentity = nil
      let open = connections
      connections.removeAll()
      for connection in open.values {
        connection.close()
      }
    }
  }

  private func removeStaleSocket(address: inout sockaddr_un) throws {
    guard let identity = SocketFileIdentity(at: socketPath) else {
      throw MCPSocketError.posix(operation: "bind", errno: EADDRINUSE)
    }
    let probe = socket(AF_UNIX, SOCK_STREAM, 0)
    guard probe >= 0 else { throw MCPSocketError.posix(operation: "socket", errno: errno) }
    defer { close(probe) }
    _ = fcntl(probe, F_SETFD, FD_CLOEXEC)
    guard fcntl(probe, F_SETFL, O_NONBLOCK) == 0 else {
      throw MCPSocketError.posix(operation: "fcntl", errno: errno)
    }
    let connected = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.connect(probe, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
      }
    }
    // Only an explicit refusal proves a socket stale. Success, a full
    // backlog, or any other error leaves the existing path untouched.
    guard connected != 0, errno == ECONNREFUSED,
      SocketFileIdentity(at: socketPath) == identity
    else {
      throw MCPSocketError.posix(operation: "bind", errno: EADDRINUSE)
    }
    guard unlink(socketPath) == 0 else {
      throw MCPSocketError.posix(operation: "unlink", errno: errno)
    }
  }

  /// Runs on `queue`.
  private func acceptPending(listenerFD: Int32) {
    while true {
      let clientFD = accept(listenerFD, nil, nil)
      if clientFD >= 0, fcntl(clientFD, F_SETFD, FD_CLOEXEC) != 0 {
        close(clientFD)
        continue
      }
      guard clientFD >= 0 else {
        // EWOULDBLOCK or a transient error; the read source fires again when
        // the next client arrives.
        return
      }
      var one: Int32 = 1
      setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
      let connection = Connection(
        fd: clientFD,
        queue: queue,
        session: MCPSession(info: info, tools: tools),
        onClose: { [weak self] fd in
          self?.connections[fd] = nil
        }
      )
      connections[clientFD] = connection
      connection.activate()
    }
  }
}

private struct SocketFileIdentity: Equatable {
  let device: dev_t
  let inode: ino_t

  init?(at path: String) {
    var status = stat()
    guard lstat(path, &status) == 0,
      status.st_mode & S_IFMT == S_IFSOCK
    else { return nil }
    device = status.st_dev
    inode = status.st_ino
  }

  func remove(at path: String) {
    guard Self(at: path) == self else { return }
    unlink(path)
  }
}

/// One connected agent: reads newline-delimited requests off the socket and
/// replies in request order.
private final class Connection: @unchecked Sendable {
  private let fd: Int32
  /// The server's queue; all reads and state changes happen here.
  private let queue: DispatchQueue
  /// Replies are written here so a slow client never stalls the listener.
  private let writeQueue: DispatchQueue
  private let session: MCPSession
  private let onClose: (Int32) -> Void
  private var readSource: DispatchSourceRead?
  private var buffer = Data()
  private var lines: AsyncStream<String>.Continuation?
  private var pump: Task<Void, Never>?
  private var isClosed = false

  init(fd: Int32, queue: DispatchQueue, session: MCPSession, onClose: @escaping (Int32) -> Void) {
    self.fd = fd
    self.queue = queue
    self.writeQueue = DispatchQueue(label: "com.stareraadaspace.mosaic.mcp.write")
    self.session = session
    self.onClose = onClose
  }

  /// Runs on `queue`.
  func activate() {
    let (stream, continuation) = AsyncStream.makeStream(of: String.self)
    lines = continuation
    // A single consumer keeps replies in request order without blocking the
    // socket: requests queue up in the stream while one executes.
    pump = Task { [session, weak self] in
      for await line in stream {
        guard let reply = await session.handle(line) else { continue }
        self?.write(reply + "\n")
      }
    }
    let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
    source.setEventHandler { [weak self] in
      self?.readPending()
    }
    source.resume()
    readSource = source
  }

  /// Runs on `queue`.
  private func readPending() {
    var chunk = [UInt8](repeating: 0, count: 65_536)
    let count = read(fd, &chunk, chunk.count)
    if count <= 0 {
      if count < 0, errno == EINTR || errno == EAGAIN { return }
      close()
      return
    }
    buffer.append(contentsOf: chunk[0..<count])
    while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
      let lineData = Data(buffer[buffer.startIndex..<newline])
      buffer.removeSubrange(buffer.startIndex...newline)
      if let line = String(data: lineData, encoding: .utf8) {
        lines?.yield(line)
      }
    }
  }

  /// How long a reply waits for a client that is not draining the socket
  /// before the connection is treated as wedged.
  private static let writeTimeoutMilliseconds: Int32 = 5_000

  private func write(_ text: String) {
    let bytes = Array(text.utf8)
    writeQueue.async { [fd] in
      var offset = 0
      while offset < bytes.count {
        let written = bytes[offset...].withUnsafeBytes { raw in
          Darwin.write(fd, raw.baseAddress, raw.count)
        }
        if written > 0 {
          offset += written
          continue
        }
        if written < 0, errno == EINTR { continue }
        // Darwin hands the accepted socket the listener's O_NONBLOCK, so any
        // reply larger than the send buffer — roughly 8 KB, which `tools/list`
        // and a busy `read_canvas` both pass — comes back EAGAIN part-way
        // through. Abandoning it there would leave a half-written JSON-RPC
        // line on the wire and the agent waiting forever for a reply that can
        // never parse, so wait for room instead.
        if written < 0, errno == EAGAIN || errno == EWOULDBLOCK {
          var descriptor = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
          let ready = poll(&descriptor, 1, Connection.writeTimeoutMilliseconds)
          if ready > 0 { continue }
          if ready < 0, errno == EINTR { continue }
        }
        // Peer is gone or wedged; the read side will notice and close.
        return
      }
    }
  }

  /// Runs on `queue`.
  func close() {
    guard !isClosed else { return }
    isClosed = true
    readSource?.cancel()
    readSource = nil
    lines?.finish()
    lines = nil
    let pump = pump
    self.pump = nil
    onClose(fd)
    // The fd must stay open until in-flight replies drain, and must not be
    // closed twice — a reused descriptor number would belong to someone else.
    Task { [fd, writeQueue] in
      await pump?.value
      writeQueue.async { _ = Darwin.close(fd) }
    }
  }
}
