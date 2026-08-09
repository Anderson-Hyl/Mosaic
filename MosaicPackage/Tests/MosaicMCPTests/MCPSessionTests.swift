import Foundation
import Testing

@testable import MosaicMCP

private func makeSession() -> MCPSession {
  MCPSession(
    info: MCPServerInfo(name: "Mosaic", version: "1.2.3"),
    tools: [
      MCPTool(
        name: "echo",
        description: "Echoes its argument back.",
        inputSchema: [
          "type": "object",
          "properties": ["text": ["type": "string"]],
          "required": ["text"],
        ]
      ) { arguments in
        guard let text = arguments["text"]?.stringValue else {
          throw MCPToolFailure("Missing text")
        }
        return ["echo": .string(text)]
      }
    ]
  )
}

private func decode(_ line: String?) throws -> JSONValue {
  let line = try #require(line)
  return try JSONDecoder().decode(JSONValue.self, from: Data(line.utf8))
}

@Suite
struct MCPSessionTests {
  @Test
  func initializeEchoesRequestedProtocolVersion() async throws {
    let reply = try decode(
      await makeSession().handle(
        #"""
        {"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"test","version":"0"}}}
        """#
      )
    )
    #expect(reply["id"]?.numberValue == 1)
    #expect(reply["result"]?["protocolVersion"]?.stringValue == "2025-03-26")
    #expect(reply["result"]?["serverInfo"]?["name"]?.stringValue == "Mosaic")
    #expect(reply["result"]?["serverInfo"]?["version"]?.stringValue == "1.2.3")
    #expect(reply["result"]?["capabilities"]?["tools"] != nil)
  }

  @Test
  func initializeWithoutVersionOffersFallback() async throws {
    let reply = try decode(
      await makeSession().handle(#"{"jsonrpc":"2.0","id":1,"method":"initialize"}"#)
    )
    #expect(
      reply["result"]?["protocolVersion"]?.stringValue == MCPSession.fallbackProtocolVersion
    )
  }

  @Test
  func notificationsGetNoReply() async {
    let session = makeSession()
    #expect(await session.handle(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#) == nil)
    #expect(await session.handle("") == nil)
  }

  @Test
  func toolsListDescribesRegisteredTools() async throws {
    let reply = try decode(
      await makeSession().handle(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#)
    )
    let tools = try #require(reply["result"]?["tools"]?.arrayValue)
    #expect(tools.count == 1)
    #expect(tools.first?["name"]?.stringValue == "echo")
    #expect(tools.first?["inputSchema"]?["type"]?.stringValue == "object")
  }

  @Test
  func toolsCallRunsHandlerAndReturnsStructuredContent() async throws {
    let reply = try decode(
      await makeSession().handle(
        #"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"echo","arguments":{"text":"hi"}}}"#
      )
    )
    let result = try #require(reply["result"])
    #expect(result["isError"]?.boolValue == false)
    #expect(result["structuredContent"]?["echo"]?.stringValue == "hi")
    let text = try #require(result["content"]?.arrayValue?.first?["text"]?.stringValue)
    #expect(text.contains("hi"))
  }

  @Test
  func toolFailureIsInBandNotProtocolError() async throws {
    let reply = try decode(
      await makeSession().handle(
        #"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"echo","arguments":{}}}"#
      )
    )
    let result = try #require(reply["result"])
    #expect(reply["error"] == nil)
    #expect(result["isError"]?.boolValue == true)
    #expect(result["content"]?.arrayValue?.first?["text"]?.stringValue == "Missing text")
  }

  @Test
  func unknownToolIsInvalidParams() async throws {
    let reply = try decode(
      await makeSession().handle(
        #"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"nope"}}"#
      )
    )
    #expect(reply["error"]?["code"]?.numberValue == -32602)
  }

  @Test
  func unknownMethodIsMethodNotFound() async throws {
    let reply = try decode(
      await makeSession().handle(#"{"jsonrpc":"2.0","id":6,"method":"resources/list"}"#)
    )
    #expect(reply["error"]?["code"]?.numberValue == -32601)
  }

  @Test
  func malformedJSONIsParseErrorWithNullID() async throws {
    let reply = try decode(await makeSession().handle("this is not json"))
    #expect(reply["error"]?["code"]?.numberValue == -32700)
    #expect(reply["id"] == .null)
  }

  @Test
  func pingReturnsEmptyResult() async throws {
    let reply = try decode(await makeSession().handle(#"{"jsonrpc":"2.0","id":7,"method":"ping"}"#))
    #expect(reply["result"] == .object([:]))
  }

  @Test
  func stringIDsAreEchoedAsStrings() async throws {
    let reply = try decode(
      await makeSession().handle(#"{"jsonrpc":"2.0","id":"abc","method":"ping"}"#)
    )
    #expect(reply["id"]?.stringValue == "abc")
  }
}
