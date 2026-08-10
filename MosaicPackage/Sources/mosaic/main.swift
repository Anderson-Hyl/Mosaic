import Darwin
import Foundation

/// Client for the app's control socket: `mosaic <command> key=value ...`.
///
/// Values are parsed as JSON when they look like it (numbers, booleans, lists),
/// so `mosaic file.drop paths='["a.png","b.png"]' x=400 y=180` works.
let socketPath =
  ProcessInfo.processInfo.environment["MOSAIC_CONTROL_SOCKET"]
  ?? NSHomeDirectory() + "/Library/Application Support/Mosaic/control.sock"

let arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first else {
  FileHandle.standardError.write(Data("usage: mosaic <command> [key=value ...]\n".utf8))
  exit(2)
}

var parameters: [String: Any] = [:]
for argument in arguments.dropFirst() {
  guard let separator = argument.firstIndex(of: "=") else { continue }
  let key = String(argument[argument.startIndex..<separator])
  let raw = String(argument[argument.index(after: separator)...])
  if let data = raw.data(using: .utf8),
    let value = try? JSONSerialization.jsonObject(
      with: data,
      options: [.fragmentsAllowed]
    ),
    !(value is NSNull)
  {
    parameters[key] = value
  } else {
    parameters[key] = raw
  }
}

let payload: [String: Any] = ["command": command, "arguments": parameters]
guard var request = try? JSONSerialization.data(withJSONObject: payload) else {
  FileHandle.standardError.write(Data("could not encode request\n".utf8))
  exit(2)
}
request.append(UInt8(ascii: "\n"))

let client = socket(AF_UNIX, SOCK_STREAM, 0)
guard client >= 0 else {
  FileHandle.standardError.write(Data("could not open socket\n".utf8))
  exit(1)
}
var address = sockaddr_un()
address.sun_family = sa_family_t(AF_UNIX)
_ = withUnsafeMutablePointer(to: &address.sun_path) { pointer in
  socketPath.withCString { source in
    strncpy(UnsafeMutableRawPointer(pointer).assumingMemoryBound(to: CChar.self), source, 104)
  }
}
let size = socklen_t(MemoryLayout<sockaddr_un>.size)
let connected = withUnsafePointer(to: &address) { pointer in
  pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(client, $0, size) }
}
guard connected == 0 else {
  FileHandle.standardError.write(
    Data("no control socket at \(socketPath) — is Mosaic running in Debug?\n".utf8)
  )
  exit(1)
}

_ = request.withUnsafeBytes { write(client, $0.baseAddress, $0.count) }

var response = Data()
var buffer = [UInt8](repeating: 0, count: 4096)
while true {
  let count = read(client, &buffer, buffer.count)
  guard count > 0 else { break }
  response.append(contentsOf: buffer[0..<count])
  if response.last == UInt8(ascii: "\n") { break }
}
close(client)

FileHandle.standardOutput.write(response)
let ok =
  (try? JSONSerialization.jsonObject(with: response) as? [String: Any])?
  .flatMap { $0["ok"] as? Bool } ?? false
exit(ok ? 0 : 1)
