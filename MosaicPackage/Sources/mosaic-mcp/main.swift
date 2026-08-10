import Foundation
import MosaicControlClient
import MosaicMCP

/// MCP server over stdio for the app's control socket, so a session can drive
/// Mosaic as tools rather than by shelling out.
///
/// One JSON-RPC message per line. **Stdout carries nothing but those messages**
/// — anything else desynchronises the transport — so every diagnostic goes to
/// stderr.
///
/// Everything here is transport. The conversation itself lives in `MosaicMCP`,
/// where it can be tested without a running app.

let server = MCPServer { command, arguments in
  try ControlSocket.send(command: command, arguments: arguments)
}

func emit(_ message: [String: Any]) {
  guard var line = try? JSONSerialization.data(withJSONObject: message) else {
    FileHandle.standardError.write(Data("mosaic-mcp: could not encode a reply\n".utf8))
    return
  }
  line.append(UInt8(ascii: "\n"))
  FileHandle.standardOutput.write(line)
}

FileHandle.standardError.write(
  Data("mosaic-mcp: listening on stdio, socket \(ControlSocket.defaultPath)\n".utf8)
)

while let line = readLine(strippingNewline: true) {
  let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
  guard !trimmed.isEmpty else { continue }
  guard
    let data = trimmed.data(using: .utf8),
    let request = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
  else {
    emit(MCPServer.malformed())
    continue
  }
  if let response = server.response(to: request) { emit(response) }
}
