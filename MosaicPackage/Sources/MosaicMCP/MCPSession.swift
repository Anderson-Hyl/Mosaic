import Foundation

public struct MCPServerInfo: Sendable {
  public var name: String
  public var version: String

  public init(name: String, version: String) {
    self.name = name
    self.version = version
  }
}

/// One MCP conversation: the JSON-RPC message stream of a single client.
/// Transport-agnostic — hand it lines, get reply lines back — which is what
/// keeps the protocol testable without a socket.
public actor MCPSession {
  /// Protocol revision this server was written against, offered when the
  /// client does not name one.
  public static let fallbackProtocolVersion = "2025-06-18"

  private let info: MCPServerInfo
  private let toolsByName: [String: MCPTool]
  private let toolOrder: [String]

  public init(info: MCPServerInfo, tools: [MCPTool]) {
    self.info = info
    var byName: [String: MCPTool] = [:]
    var order: [String] = []
    for tool in tools where byName[tool.name] == nil {
      byName[tool.name] = tool
      order.append(tool.name)
    }
    self.toolsByName = byName
    self.toolOrder = order
  }

  /// Handles one newline-delimited JSON-RPC message. Returns the reply line,
  /// or nil when there is nothing to say (notifications, blank lines).
  public func handle(_ line: String) async -> String? {
    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    guard
      let request = try? JSONDecoder().decode(JSONRPCRequest.self, from: Data(trimmed.utf8))
    else {
      return JSONRPCResponse.failure(.parseError, id: nil).encodedString()
    }

    switch request.method {
    case "initialize":
      // The tools surface is identical across the revisions we care about, so
      // whatever revision the client asks for is the one it gets.
      let version = request.params?["protocolVersion"]?.stringValue
      let result: JSONValue = [
        "protocolVersion": .string(version ?? Self.fallbackProtocolVersion),
        "capabilities": ["tools": [:]],
        "serverInfo": [
          "name": .string(info.name),
          "version": .string(info.version),
        ],
      ]
      return reply(.result(result, id: request.id), to: request)

    case "ping":
      return reply(.result([:], id: request.id), to: request)

    case "tools/list":
      let tools = toolOrder.compactMap { toolsByName[$0] }.map { tool in
        JSONValue.object([
          "name": .string(tool.name),
          "description": .string(tool.description),
          "inputSchema": tool.inputSchema,
        ])
      }
      return reply(.result(["tools": .array(tools)], id: request.id), to: request)

    case "tools/call":
      guard let name = request.params?["name"]?.stringValue else {
        return reply(.failure(.invalidParams("Missing tool name"), id: request.id), to: request)
      }
      guard let tool = toolsByName[name] else {
        return reply(.failure(.invalidParams("Unknown tool: \(name)"), id: request.id), to: request)
      }
      let arguments = request.params?["arguments"] ?? .object([:])
      do {
        let payload = try await tool.handler(arguments)
        var result: [String: JSONValue] = [
          "content": [["type": "text", "text": .string(payload.encodedString())]],
          "isError": false,
        ]
        if case .object = payload {
          result["structuredContent"] = payload
        }
        return reply(.result(.object(result), id: request.id), to: request)
      } catch {
        // Tool failures are data for the agent to react to, not protocol
        // errors — the conversation continues.
        let message = (error as? MCPToolFailure)?.message ?? "\(error)"
        let result: JSONValue = [
          "content": [["type": "text", "text": .string(message)]],
          "isError": true,
        ]
        return reply(.result(result, id: request.id), to: request)
      }

    default:
      guard !request.isNotification else { return nil }
      return reply(.failure(.methodNotFound(request.method), id: request.id), to: request)
    }
  }

  private func reply(_ response: JSONRPCResponse, to request: JSONRPCRequest) -> String? {
    request.isNotification ? nil : response.encodedString()
  }
}
