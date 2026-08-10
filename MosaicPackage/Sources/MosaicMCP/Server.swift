import Foundation

/// The JSON-RPC half of the MCP server, with the socket held at arm's length so
/// the protocol can be exercised without a running app.
public struct MCPServer {
  /// Sends one command to the app and returns its raw reply. Injected rather
  /// than called directly: what this type is responsible for is the shape of
  /// the conversation, not who is on the other end of it.
  public typealias Transport = (String, [String: Any]) throws -> Data

  public static let version = "0.1.0"
  public static let fallbackProtocolVersion = "2025-06-18"

  private let send: Transport

  public init(send: @escaping Transport) {
    self.send = send
  }

  /// The reply to one request, or `nil` when there is nothing to reply to — a
  /// notification carries no id, and answering one would desynchronise the
  /// transport rather than help anybody.
  public func response(to request: [String: Any]) -> [String: Any]? {
    let method = request["method"] as? String ?? ""
    let id = request["id"]

    switch method {
    case "initialize":
      guard let id else { return nil }
      let parameters = request["params"] as? [String: Any] ?? [:]
      // Echo the version the client asked for when it named one: this server is
      // a thin pass-through with no per-version behaviour to disagree about.
      let version = parameters["protocolVersion"] as? String ?? Self.fallbackProtocolVersion
      return result(
        id,
        [
          "protocolVersion": version,
          "capabilities": ["tools": [:] as [String: Any]],
          "serverInfo": ["name": "mosaic", "version": Self.version],
        ]
      )

    case "ping":
      guard let id else { return nil }
      return result(id, [:])

    case "tools/list":
      guard let id else { return nil }
      return result(id, ["tools": ToolCatalog.tools.map(\.descriptor)])

    case "tools/call":
      guard let id else { return nil }
      return result(id, call(request["params"] as? [String: Any] ?? [:]))

    default:
      // An unimplemented notification is not an error; only a request is.
      guard let id else { return nil }
      return [
        "jsonrpc": "2.0",
        "id": id,
        "error": ["code": -32601, "message": "unknown method: \(method)"],
      ]
    }
  }

  public static func malformed() -> [String: Any] {
    [
      "jsonrpc": "2.0",
      "id": NSNull(),
      "error": ["code": -32700, "message": "malformed JSON"],
    ]
  }

  /// A tool result the caller can read either way: the socket's own JSON as
  /// text, flagged when the command did not succeed. Verbatim rather than
  /// summarised, because what a command returns — a tile list, a terminal's
  /// contents — is the answer, not evidence for one.
  private func call(_ parameters: [String: Any]) -> [String: Any] {
    guard let name = parameters["name"] as? String else {
      return Self.toolResult("no tool name given", isError: true)
    }
    guard let tool = ToolCatalog.tool(named: name) else {
      return Self.toolResult("unknown tool: \(name)", isError: true)
    }
    do {
      let response = try send(tool.command, parameters["arguments"] as? [String: Any] ?? [:])
      let text =
        String(data: response, encoding: .utf8)?
        .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      let ok =
        (try? JSONSerialization.jsonObject(with: response) as? [String: Any])?
        .flatMap { $0["ok"] as? Bool } ?? false
      return Self.toolResult(text, isError: !ok)
    } catch {
      // The app not running is a fact about the world, not a malformed
      // request, so it comes back as a tool error the caller can act on.
      return Self.toolResult("\(error)", isError: true)
    }
  }

  public static func toolResult(_ text: String, isError: Bool) -> [String: Any] {
    [
      "content": [["type": "text", "text": text]],
      "isError": isError,
    ]
  }

  private func result(_ id: Any, _ payload: [String: Any]) -> [String: Any] {
    ["jsonrpc": "2.0", "id": id, "result": payload]
  }
}
