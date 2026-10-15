import Foundation

/// One operation an agent can call. Tools are small, semantic, and
/// data-oriented (see AGENTS.md): a tool carries intent — "create a note" —
/// never UI events.
public struct MCPTool: Sendable {
  public var name: String
  public var description: String
  /// JSON Schema describing the `arguments` object of a `tools/call`.
  public var inputSchema: JSONValue
  /// Returns the structured payload for a successful call. Throwing
  /// `MCPToolFailure` reports an in-band tool error to the agent.
  public var handler: @Sendable (JSONValue) async throws -> JSONValue

  public init(
    name: String,
    description: String,
    inputSchema: JSONValue,
    handler: @escaping @Sendable (JSONValue) async throws -> JSONValue
  ) {
    self.name = name
    self.description = description
    self.inputSchema = inputSchema
    self.handler = handler
  }
}

/// A tool failure the agent should see and react to (`isError: true` in the
/// call result), as opposed to a protocol-level JSON-RPC error.
public struct MCPToolFailure: Error, LocalizedError, Sendable {
  public var message: String
  public var errorDescription: String? { message }

  public init(_ message: String) {
    self.message = message
  }
}
