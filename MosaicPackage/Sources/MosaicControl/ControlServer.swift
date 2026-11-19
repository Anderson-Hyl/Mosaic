import AppKit
import Darwin
import Foundation
import MosaicCore

/// Local control socket: newline-delimited JSON in, one JSON line out.
///
/// Debug-only and unix-domain — it is a hook for scripting the UI on this
/// machine, not a remote surface.
public final class ControlServer: @unchecked Sendable {
  public static let defaultSocketPath =
    (try? MosaicSupport.directory())
    .map { $0.appendingPathComponent("control.sock").path }
    ?? "/tmp/mosaic-control.sock"

  private let path: String
  /// Accept and byte I/O live here so a delayed first read cannot freeze
  /// the main thread. Commands themselves still hop to the main actor.
  private let queue = DispatchQueue(label: "com.stareraadaspace.mosaic.control")
  private var listener: Int32 = -1
  private var source: DispatchSourceRead?
  /// Keeps the process out of App Nap while the socket is up. A hidden
  /// Debug app otherwise stops draining the listen queue, and the next
  /// tour command dies with a client-side timeout.
  private var socketActivity: NSObjectProtocol?

  public init(path: String = ControlServer.defaultSocketPath) {
    self.path = path
  }

  public func start() {
    queue.sync {
      guard source == nil else { return }
      let directory = (path as NSString).deletingLastPathComponent
      try? FileManager.default.createDirectory(
        atPath: directory,
        withIntermediateDirectories: true
      )
      unlink(path)

      let fd = socket(AF_UNIX, SOCK_STREAM, 0)
      guard fd >= 0 else { return }
      // Not inherited by terminal shells (see MCPSocketServer).
      guard fcntl(fd, F_SETFD, FD_CLOEXEC) == 0 else {
        close(fd)
        return
      }

      var address = sockaddr_un()
      address.sun_family = sa_family_t(AF_UNIX)
      _ = withUnsafeMutablePointer(to: &address.sun_path) { pointer in
        path.withCString { source in
          strncpy(UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: CChar.self), source, 104)
        }
      }
      let size = socklen_t(MemoryLayout<sockaddr_un>.size)
      let bound = withUnsafePointer(to: &address) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, size) }
      }
      guard bound == 0, listen(fd, 8) == 0 else {
        close(fd)
        return
      }
      chmod(path, 0o600)
      // DispatchSource can wake with nothing to accept. A blocking accept
      // would stall this queue — and, on Darwin, the accepted fd inherits
      // this flag, so the first `read` must tolerate EAGAIN.
      let flags = fcntl(fd, F_GETFL, 0)
      if flags >= 0 {
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
      }

      let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
      source.setEventHandler { [weak self] in
        self?.acceptPending()
      }
      source.setCancelHandler {
        close(fd)
      }
      source.resume()
      self.listener = fd
      self.source = source
    }
    if socketActivity == nil {
      socketActivity = ProcessInfo.processInfo.beginActivity(
        options: [.userInitiated, .idleSystemSleepDisabled],
        reason: "Mosaic Debug control socket"
      )
    }
  }

  public func stop() {
    if let socketActivity {
      ProcessInfo.processInfo.endActivity(socketActivity)
      self.socketActivity = nil
    }
    queue.sync {
      source?.cancel()
      source = nil
      listener = -1
      unlink(path)
    }
  }

  /// Runs on `queue`.
  private func acceptPending() {
    while true {
      let client = accept(listener, nil, nil)
      guard client >= 0 else { return }
      guard fcntl(client, F_SETFD, FD_CLOEXEC) == 0 else {
        close(client)
        continue
      }
      handle(client)
    }
  }

  /// Darwin copies the listener's `O_NONBLOCK` onto the accepted fd.
  /// Treating `EAGAIN` as EOF closes the socket before the tour has sent
  /// `ping` — it checks the peer PID between `connect` and `send`, and the
  /// client then dies with Broken pipe.
  ///
  /// Commands hop to the main queue *asynchronously* so this accept loop
  /// stays free. `main.sync` here used to stall every later `ping` /
  /// `sheet.info` while MusicKit or a room switch occupied the main thread.
  private func handle(_ client: Int32) {
    var one: Int32 = 1
    setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))

    var request = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while true {
      let count = read(client, &buffer, buffer.count)
      if count > 0 {
        request.append(contentsOf: buffer[0..<count])
        if request.last == UInt8(ascii: "\n") { break }
        continue
      }
      if count < 0, errno == EINTR { continue }
      if count < 0, (errno == EAGAIN || errno == EWOULDBLOCK) {
        if waitForIO(client, events: Int16(POLLIN)) { continue }
      }
      break
    }
    guard !request.isEmpty else {
      close(client)
      return
    }
    DispatchQueue.main.async { [weak self] in
      guard let self else {
        close(client)
        return
      }
      var response = MainActor.assumeIsolated { ControlCommand.run(request) }
      response.append(UInt8(ascii: "\n"))
      let reply = response
      self.queue.async {
        self.writeAll(client, reply)
        close(client)
      }
    }
  }

  private static let ioTimeoutMilliseconds: Int32 = 5_000

  private func waitForIO(_ fd: Int32, events: Int16) -> Bool {
    var descriptor = pollfd(fd: fd, events: events, revents: 0)
    while true {
      let ready = poll(&descriptor, 1, Self.ioTimeoutMilliseconds)
      if ready > 0 { return true }
      if ready < 0, errno == EINTR { continue }
      return false
    }
  }

  private func writeAll(_ fd: Int32, _ data: Data) {
    data.withUnsafeBytes { raw in
      guard let base = raw.baseAddress else { return }
      var offset = 0
      while offset < raw.count {
        let written = Darwin.write(fd, base + offset, raw.count - offset)
        if written > 0 {
          offset += written
          continue
        }
        if written < 0, errno == EINTR { continue }
        if written < 0, errno == EAGAIN || errno == EWOULDBLOCK {
          if waitForIO(fd, events: Int16(POLLOUT)) { continue }
        }
        return
      }
    }
  }
}
