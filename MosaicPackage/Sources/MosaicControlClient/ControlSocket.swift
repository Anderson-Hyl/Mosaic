import Darwin
import Foundation
import MosaicCore

/// One round-trip over the app's local control socket: a JSON line in, a JSON
/// line out. Shared by every client of the socket, so they all fail the same
/// way when the app is not running in Debug.
public enum ControlSocket {
  /// The debug build's socket, named explicitly rather than following this
  /// client's own build configuration: only a debug build opens one at all, so
  /// there is nothing else a client could usefully be pointed at.
  public static var defaultPath: String {
    ProcessInfo.processInfo.environment["MOSAIC_CONTROL_SOCKET"]
      ?? MosaicSupport.path(of: "control.sock", in: MosaicSupport.debugFolderName)
  }

  public enum Failure: Error, CustomStringConvertible {
    case unencodable
    case unopenable
    case unreachable(String)

    public var description: String {
      switch self {
      case .unencodable: "could not encode request"
      case .unopenable: "could not open socket"
      case let .unreachable(path):
        "no control socket at \(path) — is Mosaic running in Debug?"
      }
    }
  }

  public static func send(
    command: String,
    arguments: [String: Any] = [:],
    path: String = defaultPath
  ) throws -> Data {
    let payload: [String: Any] = ["command": command, "arguments": arguments]
    guard var request = try? JSONSerialization.data(withJSONObject: payload) else {
      throw Failure.unencodable
    }
    request.append(UInt8(ascii: "\n"))

    let client = socket(AF_UNIX, SOCK_STREAM, 0)
    guard client >= 0 else { throw Failure.unopenable }
    defer { close(client) }

    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    _ = withUnsafeMutablePointer(to: &address.sun_path) { pointer in
      path.withCString { source in
        strncpy(UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: CChar.self), source, 104)
      }
    }
    let size = socklen_t(MemoryLayout<sockaddr_un>.size)
    let connected = withUnsafePointer(to: &address) { pointer in
      pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(client, $0, size) }
    }
    guard connected == 0 else { throw Failure.unreachable(path) }

    _ = request.withUnsafeBytes { write(client, $0.baseAddress, $0.count) }

    var response = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while true {
      let count = read(client, &buffer, buffer.count)
      guard count > 0 else { break }
      response.append(contentsOf: buffer[0..<count])
      if response.last == UInt8(ascii: "\n") { break }
    }
    return response
  }

  /// `true` when the reply carries `"ok": true`.
  public static func succeeded(_ response: Data) -> Bool {
    (try? JSONSerialization.jsonObject(with: response) as? [String: Any])?
      .flatMap { $0["ok"] as? Bool } ?? false
  }
}
