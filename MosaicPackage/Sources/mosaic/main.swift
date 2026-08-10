import Foundation
import MosaicControlClient

/// Client for the app's control socket: `mosaic <command> key=value ...`.
///
/// Values are parsed as JSON when they look like it (numbers, booleans, lists),
/// so `mosaic file.drop paths='["a.png","b.png"]' x=400 y=180` works.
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

do {
  let response = try ControlSocket.send(command: command, arguments: parameters)
  FileHandle.standardOutput.write(response)
  exit(ControlSocket.succeeded(response) ? 0 : 1)
} catch {
  FileHandle.standardError.write(Data("\(error)\n".utf8))
  exit(1)
}
