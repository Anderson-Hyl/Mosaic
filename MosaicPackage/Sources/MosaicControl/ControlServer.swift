import AppKit
import Darwin
import Foundation

/// Local control socket: newline-delimited JSON in, one JSON line out.
///
/// Debug-only and unix-domain — it is a hook for scripting the UI on this
/// machine, not a remote surface.
@MainActor
public final class ControlServer {
  public static let defaultSocketPath =
    (try? FileManager.default.url(
      for: .applicationSupportDirectory,
      in: .userDomainMask,
      appropriateFor: nil,
      create: true
    ))
    .map { $0.appendingPathComponent("Mosaic/control.sock").path }
    ?? "/tmp/mosaic-control.sock"

  private let path: String
  private var listener: Int32 = -1
  private var source: DispatchSourceRead?

  public init(path: String = ControlServer.defaultSocketPath) {
    self.path = path
  }

  public func start() {
    let directory = (path as NSString).deletingLastPathComponent
    try? FileManager.default.createDirectory(
      atPath: directory,
      withIntermediateDirectories: true
    )
    unlink(path)

    listener = socket(AF_UNIX, SOCK_STREAM, 0)
    guard listener >= 0 else { return }

    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    _ = withUnsafeMutablePointer(to: &address.sun_path) { pointer in
      path.withCString { source in
        strncpy(UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: CChar.self), source, 104)
      }
    }
    let size = socklen_t(MemoryLayout<sockaddr_un>.size)
    let bound = withUnsafePointer(to: &address) { pointer in
      pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, size) }
    }
    guard bound == 0, listen(listener, 4) == 0 else {
      close(listener)
      listener = -1
      return
    }

    let source = DispatchSource.makeReadSource(fileDescriptor: listener, queue: .main)
    source.setEventHandler { [weak self] in
      MainActor.assumeIsolated { self?.acceptOne() }
    }
    source.resume()
    self.source = source
  }

  public func stop() {
    source?.cancel()
    source = nil
    if listener >= 0 { close(listener) }
    listener = -1
    unlink(path)
  }

  private func acceptOne() {
    let client = accept(listener, nil, nil)
    guard client >= 0 else { return }
    defer { close(client) }

    var request = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while true {
      let count = read(client, &buffer, buffer.count)
      guard count > 0 else { break }
      request.append(contentsOf: buffer[0..<count])
      if request.last == UInt8(ascii: "\n") { break }
    }
    guard !request.isEmpty else { return }

    var response = ControlCommand.run(request)
    response.append(UInt8(ascii: "\n"))
    _ = response.withUnsafeBytes { write(client, $0.baseAddress, $0.count) }
  }
}
