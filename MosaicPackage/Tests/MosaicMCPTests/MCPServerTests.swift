import Foundation
import Testing

@testable import MosaicMCP

@Suite
struct MCPServerTests {
  private func server(
    reply: @escaping (String, [String: Any]) throws -> String = { _, _ in #"{"ok":true}"# }
  ) -> MCPServer {
    MCPServer { command, arguments in Data(try reply(command, arguments).utf8) }
  }

  private func result(_ response: [String: Any]?) -> [String: Any] {
    response?["result"] as? [String: Any] ?? [:]
  }

  @Test
  func initializeAgreesToTheVersionTheClientNamed() {
    let response = server().response(
      to: [
        "jsonrpc": "2.0", "id": 1, "method": "initialize",
        "params": ["protocolVersion": "2024-11-05"],
      ]
    )
    #expect(result(response)["protocolVersion"] as? String == "2024-11-05")
    #expect((result(response)["capabilities"] as? [String: Any])?["tools"] != nil)
  }

  @Test
  func initializeFallsBackWhenTheClientNamesNoVersion() {
    let response = server().response(to: ["jsonrpc": "2.0", "id": 1, "method": "initialize"])
    #expect(result(response)["protocolVersion"] as? String == MCPServer.fallbackProtocolVersion)
  }

  /// A notification has no id, so there is nothing to reply to — answering one
  /// would put an extra message on a transport that counts them.
  @Test
  func notificationsAreNotAnswered() {
    #expect(server().response(to: ["jsonrpc": "2.0", "method": "notifications/initialized"]) == nil)
    #expect(server().response(to: ["jsonrpc": "2.0", "method": "some/unknown/notification"]) == nil)
  }

  @Test
  func everyToolIsListedWithASchema() {
    let response = server().response(to: ["jsonrpc": "2.0", "id": 1, "method": "tools/list"])
    let tools = result(response)["tools"] as? [[String: Any]] ?? []
    #expect(tools.count == ToolCatalog.tools.count)
    for tool in tools {
      #expect(tool["name"] as? String != nil)
      #expect((tool["description"] as? String)?.isEmpty == false)
      #expect((tool["inputSchema"] as? [String: Any])?["type"] as? String == "object")
    }
  }

  /// The tool name is the underscored one; what reaches the socket is the
  /// command. The two differ, which is why the catalog maps them explicitly.
  @Test
  func aCallReachesTheSocketAsItsCommand() throws {
    var reached: (command: String, arguments: [String: Any])?
    let server = server { command, arguments in
      reached = (command, arguments)
      return #"{"ok":true,"found":true}"#
    }

    let response = server.response(
      to: [
        "jsonrpc": "2.0", "id": 1, "method": "tools/call",
        "params": ["name": "wait_text", "arguments": ["text": "❯", "seconds": 5]],
      ]
    )

    #expect(reached?.command == "wait.text")
    #expect(reached?.arguments["text"] as? String == "❯")
    #expect(result(response)["isError"] as? Bool == false)
  }

  @Test
  func aCommandThatFailedIsFlaggedButStillCarriesItsAnswer() {
    let server = server { _, _ in #"{"ok":false,"error":"no context menu is open"}"# }
    let payload = result(
      server.response(
        to: [
          "jsonrpc": "2.0", "id": 1, "method": "tools/call",
          "params": ["name": "menu_select", "arguments": ["id": "note"]],
        ]
      )
    )
    #expect(payload["isError"] as? Bool == true)
    let content = payload["content"] as? [[String: Any]] ?? []
    #expect(content.first?["text"] as? String == #"{"ok":false,"error":"no context menu is open"}"#)
  }

  /// The app not being up is a fact about the world, not a malformed request,
  /// so it has to come back as something the caller can read and act on.
  @Test
  func anUnreachableAppIsAToolErrorRatherThanAProtocolError() {
    struct Unreachable: Error, CustomStringConvertible {
      var description: String { "no control socket" }
    }
    let server = MCPServer { _, _ in throw Unreachable() }
    let response = server.response(
      to: [
        "jsonrpc": "2.0", "id": 1, "method": "tools/call",
        "params": ["name": "ping", "arguments": [:]],
      ]
    )
    #expect(response?["error"] == nil)
    let payload = result(response)
    #expect(payload["isError"] as? Bool == true)
    let content = payload["content"] as? [[String: Any]] ?? []
    #expect(content.first?["text"] as? String == "no control socket")
  }

  @Test
  func anUnknownToolIsAToolErrorAndNeverReachesTheSocket() {
    var reached = false
    let server = server { _, _ in
      reached = true
      return #"{"ok":true}"#
    }
    let payload = result(
      server.response(
        to: [
          "jsonrpc": "2.0", "id": 1, "method": "tools/call",
          "params": ["name": "nope", "arguments": [:]],
        ]
      )
    )
    #expect(reached == false)
    #expect(payload["isError"] as? Bool == true)
  }

  @Test
  func anUnknownRequestIsAProtocolError() {
    let response = server().response(to: ["jsonrpc": "2.0", "id": 7, "method": "resources/list"])
    let error = response?["error"] as? [String: Any]
    #expect(error?["code"] as? Int == -32601)
  }

  @Test
  func toolNamesAreUniqueAndTransportSafe() {
    let names = ToolCatalog.tools.map(\.name)
    #expect(Set(names).count == names.count)
    let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
    for name in names {
      #expect(name.unicodeScalars.allSatisfy(allowed.contains), "\(name) is not transport-safe")
    }
  }

  /// Every declared requirement has to name a property that exists, or a client
  /// is told to send something the schema does not describe.
  @Test
  func requiredArgumentsAreDeclaredProperties() {
    for tool in ToolCatalog.tools {
      let declared = Set(tool.properties.map(\.name))
      for required in tool.required {
        #expect(declared.contains(required), "\(tool.name) requires undeclared \(required)")
      }
    }
  }
}
